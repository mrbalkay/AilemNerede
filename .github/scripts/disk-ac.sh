#!/usr/bin/env bash
# GitHub'ın Ubuntu makinesinde yer açar. Shorebird sürümü kendi Flutter'ını, motorunu ve Android
# NDK/CMake'i indirdiğinde disk doluyor ("Location not within channel boundaries", 57 MB kalmıştı).
# Yalnızca bu projenin kullanmadığı araçlar silinir; Android SDK, Java ve Flutter'a dokunulmaz.
# PowerShell (/usr/local/share/powershell, /opt/microsoft) silinmez: setup-shorebird adımlarında pwsh kullanıyor.
set -uo pipefail
once=$(df -BG --output=avail / | tail -1 | tr -dc '0-9')
for d in /usr/share/dotnet /opt/ghc /usr/local/.ghcup /opt/hostedtoolcache/CodeQL \
         /usr/local/share/boost /usr/share/swift /usr/local/julia* \
         /opt/google/chrome /usr/local/share/chromium; do
  [ -e "$d" ] && sudo rm -rf "$d"
done
docker image prune --all --force >/dev/null 2>&1 || true
sonra=$(df -BG --output=avail / | tail -1 | tr -dc '0-9')
echo "Boş disk: ${once} GB -> ${sonra} GB"
