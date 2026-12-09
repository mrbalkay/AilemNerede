#!/usr/bin/env bash
# Ortam değişkenlerinden (GitHub Secrets / Variables) dart-defines.json üretir.
# Boş değerler yazılmaz, uygulamadaki varsayılanlar geçerli olur.
set -euo pipefail
out="${1:-dart-defines.json}"

# Firebase uygulama ayarları gizli değildir (her uygulama paketinin içinde durur): depodaki
# app/firebase-ayarlari.json'dan okunur. Aynı adlı secret tanımlıysa o öncelikli. Sunucunun
# hizmet hesabı anahtarı (gizli) burada değil, sunucuda kurulur (docs/KURULUM.md bölüm 3).
ayar="$(cd "$(dirname "$0")/../.." && pwd)/app/firebase-ayarlari.json"
if [ -f "$ayar" ]; then
  for k in FIREBASE_API_KEY FIREBASE_IOS_API_KEY FIREBASE_PROJECT_ID FIREBASE_SENDER_ID FIREBASE_ANDROID_APP_ID FIREBASE_IOS_APP_ID; do
    if [ -z "${!k:-}" ]; then
      v="$(jq -r --arg k "$k" '.[$k] // empty' "$ayar")"
      [ -n "$v" ] && export "$k=$v"
    fi
  done
fi
jq -n \
  --arg API_BASE "${API_BASE:-}" \
  --arg SITE_BASE "${SITE_BASE:-}" \
  --arg MAP_STYLE_URL "${MAP_STYLE_URL:-}" \
  --arg MAP_ATTRIBUTION "${MAP_ATTRIBUTION:-}" \
  --arg ESRI_API_KEY "${ESRI_API_KEY:-}" \
  --arg APP_VERSION "${APP_VERSION:-}" \
  --arg FIREBASE_API_KEY "${FIREBASE_API_KEY:-}" \
  --arg FIREBASE_IOS_API_KEY "${FIREBASE_IOS_API_KEY:-}" \
  --arg FIREBASE_PROJECT_ID "${FIREBASE_PROJECT_ID:-}" \
  --arg FIREBASE_SENDER_ID "${FIREBASE_SENDER_ID:-}" \
  --arg FIREBASE_ANDROID_APP_ID "${FIREBASE_ANDROID_APP_ID:-}" \
  --arg FIREBASE_IOS_APP_ID "${FIREBASE_IOS_APP_ID:-}" \
  '$ARGS.named | with_entries(select(.value != ""))' > "$out"
echo "dart-define anahtarları: $(jq -r 'keys | join(", ")' "$out")"
