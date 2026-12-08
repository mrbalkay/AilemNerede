#!/usr/bin/env bash
# Ailem Nerede? — sunucuyu GitHub'daki son paketten kendiliğinden günceller.
#
# main dalı her güncellendiğinde GitHub Actions paketi sabit adrese yayımlar:
#   https://github.com/<depo>/releases/download/sunucu-son/public_html.zip  (+ SURUM.txt)
# Bu betik birkaç dakikada bir SURUM.txt'ye bakar; yeni sürüm varsa paketi indirir,
# denetler, public_html'e kopyalar, dosya sahibini düzeltir ve migration'ları uygular.
# Sunucudaki ayar ve anahtar dosyalarına (config.php, firebase, apple-iap, play-hizmet,
# kurulum kilidi, config/*.json) ve Let's Encrypt doğrulama klasörüne dokunmaz.
#
# Kurulum (root):  bash otomatik-guncelle.sh --kur
#   Betiği /usr/local/bin/ailemnerede-guncelle olarak kopyalar, 5 dakikada bir çalışacak
#   zamanlanmış görevi (/etc/cron.d/ailemnerede-guncelle) yazar ve bir kez çalıştırır.
# Elle güncelleme:   ailemnerede-guncelle
# Zorla yeniden kur: ailemnerede-guncelle --zorla
# Durum:             ailemnerede-guncelle --durum
# Kaldırma:          ailemnerede-guncelle --kaldir
#
# Ayarlar (ortam değişkeni ya da /etc/default/ailemnerede-guncelle dosyası):
#   AN_DEPO       (varsayılan mrbalkay/AilemNerede)
#   AN_KULLANICI  Hestia kullanıcısı (varsayılan balkay)
#   AN_HEDEF      public_html yolu (varsayılan /home/$AN_KULLANICI/web/ailemnerede.balkay.net/public_html)
#   AN_PHP        PHP komutu (varsayılan: php8.3 varsa o, yoksa php)
set -euo pipefail

[ -r /etc/default/ailemnerede-guncelle ] && . /etc/default/ailemnerede-guncelle
DEPO="${AN_DEPO:-mrbalkay/AilemNerede}"
KULLANICI="${AN_KULLANICI:-balkay}"
HEDEF="${AN_HEDEF:-/home/$KULLANICI/web/ailemnerede.balkay.net/public_html}"
PHP="${AN_PHP:-$(command -v php8.3 || command -v php || echo php)}"
ADRES="${AN_ADRES:-https://github.com/$DEPO/releases/download/sunucu-son}"
KOMUT="${AN_KOMUT:-/usr/local/bin/ailemnerede-guncelle}"
CRON="${AN_CRON:-/etc/cron.d/ailemnerede-guncelle}"
DURUM_DIZINI="${AN_DURUM:-/var/lib/ailemnerede-guncelle}"
GUNLUK="${AN_GUNLUK:-/var/log/ailemnerede-guncelle.log}"
KILIT=/run/lock/ailemnerede-guncelle.lock

yaz() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" | tee -a "$GUNLUK"; }
hata() { yaz "HATA: $*"; exit 1; }

kur() {
  [ "$(id -u)" -eq 0 ] || { echo "Root olarak çalıştırın."; exit 1; }
  for k in curl unzip rsync flock runuser; do
    if ! command -v "$k" > /dev/null; then
      echo "$k kuruluyor..."
      apt-get install -y "$k" > /dev/null || { echo "$k kurulamadı. Elle kurun: apt-get install -y $k"; exit 1; }
    fi
  done
  [ -d "$HEDEF" ] || { echo "public_html bulunamadı: $HEDEF  (AN_HEDEF ile verin)"; exit 1; }
  id "$KULLANICI" > /dev/null 2>&1 || { echo "Kullanıcı yok: $KULLANICI  (AN_KULLANICI ile verin)"; exit 1; }
  if [ "$(readlink -f "$0")" != "$KOMUT" ]; then
    install -m 0755 "$0" "$KOMUT"
  fi
  mkdir -p "$DURUM_DIZINI"
  cat > "$CRON" <<EOF
# Ailem Nerede? sunucu güncelleyici: GitHub'daki son paketi 5 dakikada bir denetler.
# Kaldırmak için: $KOMUT --kaldir
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
AN_DEPO=$DEPO
AN_KULLANICI=$KULLANICI
AN_HEDEF=$HEDEF
*/5 * * * * root $KOMUT --sessiz
EOF
  chmod 0644 "$CRON"
  echo "Zamanlanmış görev yazıldı: $CRON (5 dakikada bir)."
  echo "Günlük: $GUNLUK"
  echo "Şimdi bir kez çalıştırılıyor..."
  guncelle "${1:-}"
}

kaldir() {
  rm -f "$CRON"
  echo "Zamanlanmış görev kaldırıldı. Betik yerinde duruyor: $KOMUT (silmek için: rm $KOMUT)"
}

durum() {
  echo "Hedef:      $HEDEF"
  echo "Kurulu:     $(head -2 "$DURUM_DIZINI/surum" 2>/dev/null | tail -1 || echo bilinmiyor)"
  echo "GitHub'da:  $(curl -fsSL --max-time 20 "$ADRES/SURUM.txt" 2>/dev/null | sed -n 2p || echo okunamadı)"
  echo "Görev:      $([ -f "$CRON" ] && echo "açık ($CRON)" || echo kapalı)"
  echo "Son günlük satırları:"
  tail -n 8 "$GUNLUK" 2>/dev/null || echo "  (henüz yok)"
}

guncelle() {
  local zorla="${1:-}" sessiz="${SESSIZ:-}"
  [ "$(id -u)" -eq 0 ] || { echo "Root olarak çalıştırın."; exit 1; }
  mkdir -p "$DURUM_DIZINI"
  exec 9> "$KILIT"
  flock -n 9 || { [ -n "$sessiz" ] || echo "Başka bir güncelleme sürüyor."; exit 0; }

  # trap çıkışta da görebilsin diye genel değişken
  gecici="$(mktemp -d /tmp/ailemnerede-guncelle.XXXXXX)"
  trap 'rm -rf "$gecici"' EXIT

  if ! curl -fsSL --max-time 30 "$ADRES/SURUM.txt" -o "$gecici/SURUM.txt"; then
    # Ağ hatası geçici olabilir: sessiz modda yalnızca günlüğe yazılır
    yaz "SURUM.txt indirilemedi ($ADRES)."
    exit 1
  fi
  local yeni eski=""
  yeni="$(head -1 "$gecici/SURUM.txt")"
  [ -n "$yeni" ] || hata "SURUM.txt boş."
  [ -f "$DURUM_DIZINI/surum" ] && eski="$(head -1 "$DURUM_DIZINI/surum")"
  if [ "$yeni" = "$eski" ] && [ "$zorla" != "--zorla" ]; then
    [ -n "$sessiz" ] || echo "Güncel: $(sed -n 2p "$gecici/SURUM.txt")"
    exit 0
  fi

  yaz "Yeni paket: $(sed -n 2p "$gecici/SURUM.txt")"
  curl -fsSL --max-time 300 "$ADRES/public_html.zip" -o "$gecici/paket.zip" || hata "Paket indirilemedi."
  unzip -tq "$gecici/paket.zip" > /dev/null || hata "Paket bozuk (zip denetimi geçmedi)."
  unzip -q "$gecici/paket.zip" -d "$gecici/acik"
  local yeni_kok="$gecici/acik/public_html"
  [ -f "$yeni_kok/index.php" ] && [ -f "$yeni_kok/config/surum.php" ] && [ -d "$yeni_kok/src" ] \
    || hata "Paket eksik (index.php, config/surum.php ya da src/ yok)."
  [ ! -e "$yeni_kok/config/config.php" ] || hata "Pakette config.php var; güvenlik için kurulmadı."

  # Ayar ve anahtar dosyaları hiçbir adımda değiştirilmez ya da silinmez
  local koru=(--exclude '/config/config.php' --exclude '/config/kurulum-*.php' --exclude '/config/firebase*'
              --exclude '/config/apple-iap*' --exclude '/config/play-hizmet*' --exclude '/config/*.json'
              --exclude '/.well-known/acme-challenge/')
  # 1) Kökteki dosyalar: yenileri yazılır, sunucuda elle eklenmiş başka dosyalar (doğrulama dosyası vb.) silinmez
  rsync -a "${koru[@]}" "$yeni_kok/" "$HEDEF/"
  # 2) Kod klasörleri pakettekinin aynısı olur (kaldırılmış eski dosyalar silinir).
  #    config/ içindeki ayar ve anahtar dosyaları dışarıda bırakılır; dışarıda bırakılan silinmez.
  local d
  for d in src database cron deploy app assets; do
    if [ -d "$yeni_kok/$d" ]; then rsync -a --delete "$yeni_kok/$d/" "$HEDEF/$d/"; fi
  done
  rsync -a --delete --exclude '/config.php' --exclude '/kurulum-*.php' --exclude '/firebase*' \
    --exclude '/apple-iap*' --exclude '/play-hizmet*' --exclude '/*.json' \
    "$yeni_kok/config/" "$HEDEF/config/"
  chown -R "$KULLANICI:$KULLANICI" "$HEDEF"

  if [ -f "$HEDEF/config/config.php" ]; then
    local cikti
    if cikti="$(cd "$HEDEF" && runuser -u "$KULLANICI" -- "$PHP" database/migrate.php 2>&1)"; then
      yaz "Migration: $(printf '%s' "$cikti" | tr '\n' ' ')"
    else
      # Sürüm kaydedilmez: sonraki çalıştırma aynı paketi yeniden kurar ve migration'ı yeniden dener
      yaz "UYARI: Migration hata verdi (sonraki çalıştırmada yeniden denenecek): $(printf '%s' "$cikti" | tr '\n' ' ')"
      return 1
    fi
  else
    yaz "config.php yok (kurulum yapılmamış): migration atlandı."
  fi

  cp "$gecici/SURUM.txt" "$DURUM_DIZINI/surum"
  yaz "Kuruldu: $(sed -n 2p "$gecici/SURUM.txt")"
}

case "${1:-}" in
  --kur) kur "${2:-}" ;;
  --kaldir) kaldir ;;
  --durum) durum ;;
  --sessiz) SESSIZ=1 guncelle ;;
  --zorla) guncelle --zorla ;;
  '') guncelle ;;
  -h|--help) sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) echo "Bilinmeyen seçenek: $1 (yardım: --help)"; exit 2 ;;
esac
