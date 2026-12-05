#!/usr/bin/env bash
# Ortam değişkenlerinden (GitHub Secrets / Variables) dart-defines.json üretir.
# Boş değerler yazılmaz, uygulamadaki varsayılanlar geçerli olur.
set -euo pipefail
out="${1:-dart-defines.json}"
jq -n \
  --arg API_BASE "${API_BASE:-}" \
  --arg SITE_BASE "${SITE_BASE:-}" \
  --arg TILE_URL "${TILE_URL:-}" \
  --arg TILE_ATTRIBUTION "${TILE_ATTRIBUTION:-}" \
  --arg APP_VERSION "${APP_VERSION:-}" \
  --arg FIREBASE_API_KEY "${FIREBASE_API_KEY:-}" \
  --arg FIREBASE_PROJECT_ID "${FIREBASE_PROJECT_ID:-}" \
  --arg FIREBASE_SENDER_ID "${FIREBASE_SENDER_ID:-}" \
  --arg FIREBASE_ANDROID_APP_ID "${FIREBASE_ANDROID_APP_ID:-}" \
  --arg FIREBASE_IOS_APP_ID "${FIREBASE_IOS_APP_ID:-}" \
  '$ARGS.named | with_entries(select(.value != ""))' > "$out"
echo "dart-define anahtarları: $(jq -r 'keys | join(", ")' "$out")"
