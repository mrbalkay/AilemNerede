#!/usr/bin/env bash
# App Store dağıtım imzasını CI'da kurar (yalnızca macOS runner).
# Gerekli ortam değişkenleri (GitHub Secrets):
#   IOS_CERTIFICATE_P12_BASE64, IOS_CERTIFICATE_PASSWORD, IOS_PROVISION_PROFILE_BASE64, IOS_TEAM_ID
set -euo pipefail

KEYCHAIN="$RUNNER_TEMP/imza.keychain-db"
KEYCHAIN_PASS="$(uuidgen)"
CERT="$RUNNER_TEMP/dagitim.p12"
PROFILE="$RUNNER_TEMP/dagitim.mobileprovision"

echo "$IOS_CERTIFICATE_P12_BASE64" | base64 --decode > "$CERT"
echo "$IOS_PROVISION_PROFILE_BASE64" | base64 --decode > "$PROFILE"

security create-keychain -p "$KEYCHAIN_PASS" "$KEYCHAIN"
security set-keychain-settings -lut 21600 "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASS" "$KEYCHAIN"
security import "$CERT" -P "$IOS_CERTIFICATE_PASSWORD" -A -t cert -f pkcs12 -k "$KEYCHAIN"
security set-key-partition-list -S apple-tool:,apple: -k "$KEYCHAIN_PASS" "$KEYCHAIN" > /dev/null
security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"')

# Profil bilgileri
security cms -D -i "$PROFILE" > "$RUNNER_TEMP/profil.plist"
UUID=$(/usr/libexec/PlistBuddy -c 'Print UUID' "$RUNNER_TEMP/profil.plist")
NAME=$(/usr/libexec/PlistBuddy -c 'Print Name' "$RUNNER_TEMP/profil.plist")
mkdir -p "$HOME/Library/MobileDevice/Provisioning Profiles"
cp "$PROFILE" "$HOME/Library/MobileDevice/Provisioning Profiles/$UUID.mobileprovision"
echo "Profil: $NAME ($UUID)"

# Runner hedefini elle imzalamaya geçir (RunnerTests hedefine dokunma)
PBX=app/ios/Runner.xcodeproj/project.pbxproj
perl -0pi -e "s/(\t+)PRODUCT_BUNDLE_IDENTIFIER = net\.balkay\.ailemnerede;\n/\1PRODUCT_BUNDLE_IDENTIFIER = net.balkay.ailemnerede;\n\1CODE_SIGN_STYLE = Manual;\n\1DEVELOPMENT_TEAM = $IOS_TEAM_ID;\n\1PROVISIONING_PROFILE_SPECIFIER = \"$NAME\";\n\1\"CODE_SIGN_IDENTITY[sdk=iphoneos*]\" = \"Apple Distribution\";\n/g" "$PBX"

cat > "$RUNNER_TEMP/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>teamID</key><string>$IOS_TEAM_ID</string>
  <key>signingStyle</key><string>manual</string>
  <key>provisioningProfiles</key>
  <dict><key>net.balkay.ailemnerede</key><string>$NAME</string></dict>
  <key>uploadSymbols</key><true/>
  <!-- Derleme numarası CI'ınki kalsın; Shorebird yamaları yalnızca bu numaralı sürüme kurulur -->
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST
echo "EXPORT_OPTIONS=$RUNNER_TEMP/ExportOptions.plist" >> "$GITHUB_ENV"
