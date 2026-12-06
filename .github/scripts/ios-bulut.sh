#!/usr/bin/env bash
# Sertifikasız iOS imzası: Apple'ın bulut imzası (cloud-managed certificate) ve App Store
# Connect API anahtarıyla arşivler, App Store için IPA üretir. .p12 ve profil gerekmez.
# Gerekli ortam değişkenleri (GitHub Secrets):
#   APP_STORE_CONNECT_API_KEY (.p8 içeriği, Admin rolü), APP_STORE_CONNECT_KEY_ID,
#   APP_STORE_CONNECT_ISSUER_ID, IOS_TEAM_ID
# Kullanım (depo kökünden): .github/scripts/ios-bulut.sh DERLEME_NO
set -euo pipefail
BUILD_NUMBER="${1:?derleme numarası gerekli}"

for v in APP_STORE_CONNECT_API_KEY APP_STORE_CONNECT_KEY_ID APP_STORE_CONNECT_ISSUER_ID IOS_TEAM_ID; do
  if [ -z "${!v:-}" ]; then echo "::error::$v secret'ı tanımlı değil (docs/KURULUM.md bölüm 5)"; exit 1; fi
done

KEY_DIR="$RUNNER_TEMP/private_keys"
KEY_PATH="$KEY_DIR/AuthKey_${APP_STORE_CONNECT_KEY_ID}.p8"
mkdir -p "$KEY_DIR"
printf '%s\n' "$APP_STORE_CONNECT_API_KEY" > "$KEY_PATH"
chmod 600 "$KEY_PATH"
AUTH=(-allowProvisioningUpdates
      -authenticationKeyPath "$KEY_PATH"
      -authenticationKeyID "$APP_STORE_CONNECT_KEY_ID"
      -authenticationKeyIssuerID "$APP_STORE_CONNECT_ISSUER_ID")

# Runner hedefi: otomatik imza, takım ve bildirim yetkisi (RunnerTests hedefine dokunma)
PBX=app/ios/Runner.xcodeproj/project.pbxproj
perl -0pi -e "s/(\t+)PRODUCT_BUNDLE_IDENTIFIER = net\.balkay\.ailemnerede;\n/\1PRODUCT_BUNDLE_IDENTIFIER = net.balkay.ailemnerede;\n\1CODE_SIGN_STYLE = Automatic;\n\1DEVELOPMENT_TEAM = $IOS_TEAM_ID;\n\1CODE_SIGN_ENTITLEMENTS = Runner\/Runner.entitlements;\n/g" "$PBX"

cd app
# Flutter ayarlarını (sürüm, dart-define) Xcode projesine yaz
flutter build ios --release --config-only --no-codesign --build-number "$BUILD_NUMBER" --dart-define-from-file=dart-defines.json
# CocoaPods yalnızca Podfile varsa (bu proje Swift Package Manager kullanıyor)
if [ -f ios/Podfile ] && [ ! -d ios/Pods ]; then (cd ios && pod install); fi

ARCHIVE="$RUNNER_TEMP/Runner.xcarchive"
xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" "${AUTH[@]}" archive | tail -n 40

cat > "$RUNNER_TEMP/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>teamID</key><string>$IOS_TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>destination</key><string>export</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath build/ios/ipa \
  -exportOptionsPlist "$RUNNER_TEMP/ExportOptions.plist" "${AUTH[@]}"
ls -la build/ios/ipa
