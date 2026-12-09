#!/usr/bin/env bash
# Runner hedefini Apple bulut imzasına (otomatik imza) hazırlar: takım ve bildirim yetkisi dosyası.
# ios-bulut.sh (mağaza derlemesi) ve ota.yml (iOS yaması) kullanır: Shorebird yamayı sürümle aynı
# proje ayarıyla derlemeli, yoksa native fark var sanabilir. Gerekli: IOS_TEAM_ID. Depo kökünden çalışır.
set -euo pipefail
: "${IOS_TEAM_ID:?IOS_TEAM_ID gerekli}"
PBX=app/ios/Runner.xcodeproj/project.pbxproj
perl -0pi -e "s/(\t+)PRODUCT_BUNDLE_IDENTIFIER = net\.balkay\.ailemnerede;\n/\1PRODUCT_BUNDLE_IDENTIFIER = net.balkay.ailemnerede;\n\1CODE_SIGN_STYLE = Automatic;\n\1DEVELOPMENT_TEAM = $IOS_TEAM_ID;\n\1CODE_SIGN_ENTITLEMENTS = Runner\/Runner.entitlements;\n/g" "$PBX"
