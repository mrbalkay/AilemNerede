#!/usr/bin/env bash
# Sunucu paketini Hestia'ya uygun düz yerleşimde üretir: her şey public_html altında.
#   bash server/deploy/paketle.sh HEDEF [WEB_DERLEME]
# HEDEF/public_html/ içine: public/* (kök), src/ config/ database/ cron/ deploy/
# WEB_DERLEME verilirse (ör. app/build/web) HEDEF/public_html/app/ olarak eklenir.
# config/config.php, config/kurulum-*.php, Firebase ve mağaza anahtarları (config/firebase*, apple-iap*,
# play-hizmet*) ve tests/ pakete girmez.
# AN_SURUM (ör. "1.0.0 (22)"), AN_COMMIT, AN_DERLENDI verilirse config/surum.php yazılır.
set -euo pipefail
HEDEF="${1:?Kullanım: paketle.sh HEDEF [WEB_DERLEME]}"
WEB="${2:-}"
KOK="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$HEDEF/public_html"

rm -rf "$OUT"
mkdir -p "$OUT"
cp -a "$KOK/public/." "$OUT/"
for d in src config database cron deploy; do
  cp -a "$KOK/$d" "$OUT/$d"
done
# Yerel çalışma kopyasında yazılmış anahtar dosyaları (deploy/apple-iap-kur.php vb.) pakete asla girmez
rm -f "$OUT/config/config.php" "$OUT"/config/kurulum-*.php "$OUT"/config/firebase*.php "$OUT"/config/*.json \
  "$OUT"/config/apple-iap* "$OUT"/config/play-hizmet*
rm -rf "$OUT/app"
# Sürüm bilgisi (CI verir): /api/v1/health ve yönetim paneli gösterir
if [ -n "${AN_SURUM:-}" ]; then
  # PHP dizgesini bozabilecek tırnak, ters bölü ve satır sonları atılır (Türkçe harfler kalır)
  temiz() { printf '%s' "$1" | tr -d "'\\\\\n\r"; }
  printf "<?php\nreturn ['surum' => '%s', 'commit' => '%s', 'derlendi' => '%s'];\n" \
    "$(temiz "$AN_SURUM")" "$(temiz "${AN_COMMIT:-}")" "$(temiz "${AN_DERLENDI:-}")" > "$OUT/config/surum.php"
fi
if [ -n "$WEB" ]; then
  cp -a "$WEB" "$OUT/app"
fi
echo "Paket hazır: $OUT"
