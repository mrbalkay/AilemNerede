#!/usr/bin/env bash
# Sertifikasız iOS imzası: Apple'ın bulut imzası (cloud-managed certificate) ve App Store
# Connect API anahtarıyla arşivler, App Store için IPA üretir. .p12 ve profil gerekmez.
# Gerekli ortam değişkenleri (GitHub Secrets):
#   APP_STORE_CONNECT_API_KEY (.p8 içeriği, Admin rolü), APP_STORE_CONNECT_KEY_ID,
#   APP_STORE_CONNECT_ISSUER_ID, IOS_TEAM_ID
# Kullanım (depo kökünden): .github/scripts/ios-bulut.sh DERLEME_NO
# ESKI_SERTIFIKALAR=true: önceki çalıştırmaların bıraktığı "Created via API" geliştirme sertifikalarını
# da iptal eder (Apple'ın sertifika sınırı dolduysa bir kez; Actions > Uygulama > Run workflow).
set -euo pipefail
BUILD_NUMBER="${1:?derleme numarası gerekli}"
SERT="$(cd "$(dirname "$0")" && pwd)/asc-sertifika.rb"

for v in APP_STORE_CONNECT_API_KEY APP_STORE_CONNECT_KEY_ID APP_STORE_CONNECT_ISSUER_ID IOS_TEAM_ID; do
  if [ -z "${!v:-}" ]; then echo "::error::$v secret'ı tanımlı değil (docs/KURULUM.md bölüm 5)"; exit 1; fi
done

KEY_DIR="$RUNNER_TEMP/private_keys"
KEY_PATH="$KEY_DIR/AuthKey_${APP_STORE_CONNECT_KEY_ID}.p8"
mkdir -p "$KEY_DIR"
printf '%s\n' "$APP_STORE_CONNECT_API_KEY" > "$KEY_PATH"
chmod 600 "$KEY_PATH"
export ASC_KEY_PATH="$KEY_PATH"

# Xcode, anahtarı olmayan her yeni makinede "Created via API" adlı bir geliştirme sertifikası üretir.
# Arşivden önceki liste saklanır; iş bitince (başarısız olsa da) yalnızca bu çalıştırmanın ürettiği
# sertifikalar iptal edilir. Başka hiçbir sertifikaya dokunulmaz.
# Adı ya da görünen adı "Created via API" içerenler (ör. "Apple Development: Created via API")
apiSertifikalari() { ruby "$SERT" liste | awk -F'\t' 'index($2, "Created via API") || index($3, "Created via API") { print $1 }'; }
# Depo herkese açık: günlüğe sertifika adı değil yalnızca sayılar yazılır
TUMU="$(ruby "$SERT" liste || true)"
echo "Geliştirme sertifikası: $(printf '%s' "$TUMU" | grep -c . || true), CI'ın ürettiği (Created via API): $(apiSertifikalari 2>/dev/null | grep -c . || true)"
if [ "${ESKI_SERTIFIKALAR:-}" = true ]; then
  ESKI="$(apiSertifikalari)"
  if [ -n "$ESKI" ]; then ruby "$SERT" iptal $ESKI; else echo 'İptal edilecek eski sertifika yok.'; fi
fi
ONCE="$RUNNER_TEMP/sertifikalar-once.txt"
if ruby "$SERT" liste | cut -f1 > "$ONCE"; then
  temizle() {
    local yeni
    yeni="$(apiSertifikalari | grep -vxF -f "$ONCE" || true)"
    if [ -n "$yeni" ]; then
      ruby "$SERT" iptal $yeni || echo "::warning::Bu çalıştırmanın geliştirme sertifikası iptal edilemedi: $yeni"
    fi
  }
  trap temizle EXIT
else
  rm -f "$ONCE"
  echo "::warning::Sertifikalar listelenemedi (API anahtarının rolü Admin olmalı); bu çalıştırmanın geliştirme sertifikası iptal edilmeyecek."
fi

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
