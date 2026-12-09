#!/usr/bin/env bash
# Ailem Nerede? — sunucuyu GitHub'daki son paketten kendiliğinden günceller.
#
# main dalı her güncellendiğinde GitHub Actions paketi "sunucu-son" sürümüne yayımlar
# (public_html.zip + SURUM.txt). Bu betik birkaç dakikada bir SURUM.txt'ye bakar; yeni sürüm varsa
# paketi indirir, denetler, public_html'e kopyalar, dosya sahibini düzeltir ve migration'ları uygular.
# Sunucudaki ayar ve anahtar dosyalarına (config.php, firebase, apple-iap, play-hizmet,
# kurulum kilidi, config/*.json) ve Let's Encrypt doğrulama klasörüne dokunmaz.
# Güncelleyici kendini güncellemez: root olarak çalıştığı için paketle gelen sürümü (deploy/otomatik-guncelle.sh)
# kendiliğinden kurmaz; farklıysa günlüğe ve --durum'a yazar. Yenilemek için kurulum adımları (KURULUM.md 4.1)
# root tarafından yeniden çalıştırılır.
#
# Depo herkese açıksa anahtar gerekmez:
#   https://github.com/<depo>/releases/download/sunucu-son/public_html.zip  (+ SURUM.txt)
# Depo gizliyse GitHub erişim anahtarı (fine-grained, yalnızca bu depo, Contents: Read-only) gerekir;
# paket GitHub API'sinden indirilir. Anahtar yalnızca root'un okuyabildiği dosyada durur, hiçbir
# çıktıda ve günlükte gösterilmez, curl'e komut satırından verilmez (süreç listesinde görünmez).
#
# Kurulum (root):  bash otomatik-guncelle.sh --kur
#   Betiği /usr/local/bin/ailemnerede-guncelle olarak kopyalar, 5 dakikada bir çalışacak
#   zamanlanmış görevi (/etc/cron.d/ailemnerede-guncelle) yazar ve bir kez çalıştırır.
# Elle güncelleme:   ailemnerede-guncelle
# Zorla yeniden kur: ailemnerede-guncelle --zorla
# Durum:             ailemnerede-guncelle --durum
# Anahtar gir:       ailemnerede-guncelle --anahtar      (gizli depo; süresi dolunca yeniden)
# Anahtarı sil:      ailemnerede-guncelle --anahtar-sil
# Apple IAP anahtarı: ailemnerede-guncelle --apple-anahtar   (abonelik doğrulaması: Issuer ID, Key ID ve .p8'i
#                     sorar, Apple'da dener, config/apple-iap*.php olarak kaydeder; config.php'ye dokunmaz)
#                     ailemnerede-guncelle --apple-anahtar --dene   (kayıtlı anahtarı Apple'da dener)
# Firebase (push):   ailemnerede-guncelle --firebase-anahtar   (hizmet hesabı JSON'unu sorar, Google'da dener,
#                     config/firebase*.php olarak kaydeder ve bildirimleri açar; config.php'ye dokunmaz)
#                     ailemnerede-guncelle --firebase-anahtar --dene   (kayıtlı hesapla erişim jetonu alır)
# Özellik bayrağı:   ailemnerede-guncelle --ozellik [premium|gold_sale|crash_detection ac|kapat]
#                     (yönetim paneli > Özellikler ile aynı; işlem günlüğüne yazılır. Argümansız: durumlar)
# Kaldırma:          ailemnerede-guncelle --kaldir
#
# Ayarlar (ortam değişkeni ya da /etc/default/ailemnerede-guncelle dosyası):
#   AN_DEPO       (varsayılan mrbalkay/AilemNerede)
#   AN_KULLANICI  Hestia kullanıcısı (varsayılan balkay)
#   AN_HEDEF      public_html yolu (varsayılan /home/$AN_KULLANICI/web/ailemnerede.balkay.net/public_html)
#   AN_PHP        PHP komutu (varsayılan: php8.3 varsa o, yoksa php)
#   AN_ANAHTAR_DOSYASI  erişim anahtarı dosyası (varsayılan /etc/ailemnerede-guncelle.anahtar)
# --kur bu ayarları zamanlanmış göreve yazar; yeniden --kur'da verilmeyenler önceki görevden alınır.
# Yalnızca testler için: AN_API (anahtar yalnızca https ya da 127.0.0.1/localhost adresine gönderilir),
#   AN_ADRES, AN_KOMUT, AN_CRON, AN_DURUM, AN_GUNLUK, AN_KILIT
set -euo pipefail

[ -r /etc/default/ailemnerede-guncelle ] && . /etc/default/ailemnerede-guncelle
ETIKET=sunucu-son
ayarlari_hesapla() {
  DEPO="${AN_DEPO:-mrbalkay/AilemNerede}"
  KULLANICI="${AN_KULLANICI:-balkay}"
  HEDEF="${AN_HEDEF:-/home/$KULLANICI/web/ailemnerede.balkay.net/public_html}"
  PHP="${AN_PHP:-$(command -v php8.3 || command -v php || echo php)}"
  ADRES="${AN_ADRES:-https://github.com/$DEPO/releases/download/$ETIKET}"
  ANAHTAR_DOSYASI="${AN_ANAHTAR_DOSYASI:-/etc/ailemnerede-guncelle.anahtar}"
}
ayarlari_hesapla
API="${AN_API:-https://api.github.com}"
KOMUT="${AN_KOMUT:-/usr/local/bin/ailemnerede-guncelle}"
CRON="${AN_CRON:-/etc/cron.d/ailemnerede-guncelle}"
DURUM_DIZINI="${AN_DURUM:-/var/lib/ailemnerede-guncelle}"
GUNLUK="${AN_GUNLUK:-/var/log/ailemnerede-guncelle.log}"
KILIT="${AN_KILIT:-/run/lock/ailemnerede-guncelle.lock}"
ANAHTAR=""
KOD=""
ASAMA=""

# Günlüğe yazar; sessiz modda (cron) ekrana yazmaz: cron'un her çıktısı root'a e-posta olarak gider
yaz() {
  local satir
  satir="$(date '+%Y-%m-%d %H:%M:%S') $*"
  printf '%s\n' "$satir" >> "$GUNLUK"
  [ -n "${SESSIZ:-}" ] || printf '%s\n' "$satir"
}
# Sorun günlüğe yazılır. Sessiz modda aynı sorun ard arda tekrarlanırsa yalnızca ilkinde ekrana da
# yazılır (anahtarın süresi dolunca 5 dakikada bir e-posta gitmesin). Başarılı çalıştırma kaydı siler.
sorun() {
  yaz "$*"
  if [ -n "${SESSIZ:-}" ] && [ "$(cat "$DURUM_DIZINI/son-hata" 2> /dev/null)" != "$*" ]; then
    printf '%s\n' "$*"
    printf '%s\n' "$*" > "$DURUM_DIZINI/son-hata"
  fi
}
sorun_yok() { rm -f "$DURUM_DIZINI/son-hata"; }
hata() { sorun "HATA: $*"; exit 1; }
kok_mu() { [ "$(id -u)" -eq 0 ] || { echo "Root olarak çalıştırın."; exit 1; }; }

# Kurulu komut yerinde değil, yeni dosya + taşıma ile değiştirilir: o an çalışan kopya (bash betiği
# parça parça okur) eski dosyayı okumayı sürdürür, yarım yazılmış betik hiç çalışmaz.
komutu_yaz() {
  install -m 0755 "$1" "$KOMUT.yeni"
  mv -f "$KOMUT.yeni" "$KOMUT"
}

# --- GitHub erişimi -----------------------------------------------------------------------------

anahtar_yukle() {
  ANAHTAR=""
  if [ -r "$ANAHTAR_DOSYASI" ]; then read -r ANAHTAR < "$ANAHTAR_DOSYASI" || true; fi
}

# Anahtar yalnızca https adresine (ya da testteki yerel sahte sunucuya) gönderilir
api_guvenli_mi() {
  [[ "$API" =~ ^https://[^/]+(/.*)?$ || "$API" =~ ^http://(127\.0\.0\.1|localhost)(:[0-9]+)?(/.*)?$ ]]
}

# Geçici klasör (yalnızca root) ve anahtar varsa curl'ün okuyacağı yetki başlığı dosyası (600).
# Başlık "-H @dosya" ile verilir; curl başka sunucuya yönlendirmede (GitHub dosyayı nesne deposuna
# yönlendirir) Authorization başlığını göndermez. Güvenilir sayma seçeneği bu yüzden kullanılmaz.
gecici_ac() {
  # trap çıkışta da görebilsin diye genel değişken
  gecici="$(mktemp -d /tmp/ailemnerede-guncelle.XXXXXX)"
  trap 'rm -rf "$gecici"' EXIT
  if [ -n "$ANAHTAR" ]; then
    if ! api_guvenli_mi; then
      echo "AN_API güvenli bir adres değil ($API); erişim anahtarı yalnızca https adresine gönderilir."
      exit 1
    fi
    (umask 077 && printf 'Authorization: Bearer %s\n' "$ANAHTAR" > "$gecici/yetki")
  fi
}

# al ADRES HEDEF SÜRE [curl seçenekleri...]: HTTP kodu KOD'a yazılır. 2xx değilse HEDEF silinir, 1 döner.
# Bağlantı hatasında (zaman aşımı, yarıda kopan indirme; HTTP kodu 200 görünse bile) KOD=000 olur;
# curl'ün hata iletisi $gecici/curl-hata dosyasındadır.
al() {
  local adres="$1" hedef="$2" sure="$3" cikis=0
  shift 3
  KOD="$(curl -sSL --max-time "$sure" "$@" -o "$hedef" -w '%{http_code}' "$adres" 2> "$gecici/curl-hata")" || cikis=$?
  KOD="${KOD:-000}"
  if [ "$cikis" -ne 0 ]; then KOD=000; fi
  case "$KOD" in 2??) return 0 ;; esac
  rm -f "$hedef"
  return 1
}

api_al() { # ADRES HEDEF SÜRE KABUL
  al "$1" "$2" "$3" -H @"$gecici/yetki" -H "Accept: $4" -H 'X-GitHub-Api-Version: 2022-11-28'
}

# Sürüm bilgisi (varlıkların adı ve numarası) bir çalıştırmada bir kez alınır
surum_bilgisi_al() {
  ASAMA=bilgi
  [ -s "$gecici/surum.json" ] \
    || api_al "$API/repos/$DEPO/releases/tags/$ETIKET" "$gecici/surum.json" 30 application/vnd.github+json
}

# varlik_no JSON AD: sürüm bilgisindeki dosyanın numarası (jq gerekmez, sunucuda PHP var)
varlik_no() {
  local no
  no="$("$PHP" -r '
    $s = json_decode((string) file_get_contents($argv[1]), true);
    foreach ((array) (is_array($s) ? ($s["assets"] ?? []) : []) as $v) {
        if (is_array($v) && ($v["name"] ?? null) === $argv[2] && is_int($v["id"] ?? null)) { echo $v["id"]; exit(0); }
    }
    exit(1);' -- "$1" "$2" 2> /dev/null)" || return 1
  [[ "$no" =~ ^[0-9]+$ ]] || return 1
  echo "$no"
}

# varlik_indir AD HEDEF SÜRE: sunucu-son sürümündeki dosyayı indirir.
# Anahtar varsa GitHub API'si (gizli depo), yoksa herkese açık indirme adresi kullanılır.
varlik_indir() {
  local ad="$1" hedef="$2" sure="$3" no
  if [ -z "$ANAHTAR" ]; then
    ASAMA=acik
    al "$ADRES/$ad" "$hedef" "$sure"
    return
  fi
  surum_bilgisi_al || return 1
  ASAMA=varlik
  no="$(varlik_no "$gecici/surum.json" "$ad")" || { KOD=yok; return 1; }
  api_al "$API/repos/$DEPO/releases/assets/$no" "$hedef" "$sure" application/octet-stream
}

# Son indirmenin neden olmadığını açıklar (anahtar gösterilmez)
indirme_hatasi() {
  local ad="$1"
  case "$ASAMA:$KOD" in
    *:000)
      echo "$ad indirilemedi: bağlantı hatası ($(head -1 "$gecici/curl-hata" 2> /dev/null | sed -E 's/^curl: \([0-9]+\) //'))." \
        "Sonraki çalıştırmada yeniden denenir." ;;
    bilgi:401 | bilgi:403 | bilgi:404 | varlik:401 | varlik:403)
      echo "$ad indirilemedi (HTTP $KOD): GitHub erişim anahtarı kabul edilmedi. Anahtar yanlış ya da süresi dolmuş" \
        "olabilir veya depoda \"Contents: Read-only\" izni yok. Yeni anahtar girmek için: $KOMUT --anahtar" ;;
    varlik:404) echo "$ad indirilemedi (HTTP 404): sürüm o sırada yeniden yayımlanmış olabilir; sonraki çalıştırmada yeniden denenir." ;;
    varlik:yok) echo "$ad, GitHub'daki $ETIKET sürümünde yok." ;;
    acik:401 | acik:403 | acik:404)
      echo "$ad indirilemedi (HTTP $KOD, $ADRES). Depo gizliyse erişim anahtarı gerekir: $KOMUT --anahtar" ;;
    acik:*) echo "$ad indirilemedi (HTTP $KOD, $ADRES)." ;;
    *) echo "$ad indirilemedi (HTTP $KOD, $API)." ;;
  esac
}

# --- Komutlar -----------------------------------------------------------------------------------

anahtar_kaydet() {
  kok_mu
  local girilen="" gec
  # -s: yazılanlar ekranda görünmez; istem yalnızca terminalde gösterilir (borudan da okunabilir)
  IFS=$' \t' read -rsp 'GitHub erişim anahtarını yapıştırın (görünmez), Enter: ' girilen || true
  if [ -t 0 ]; then echo; fi
  if [ -z "$girilen" ] || [[ "$girilen" =~ [[:space:]] ]]; then
    echo "Anahtar boş ya da boşluk içeriyor; kaydedilmedi."
    exit 1
  fi
  ANAHTAR="$girilen"
  girilen=""
  # Önce denenir: GitHub reddederse kaydedilmez, çalışan eski anahtar yerinde kalır
  gecici_ac
  local sonuc=tamam
  if ! surum_bilgisi_al; then
    case "$KOD" in
      401 | 403 | 404)
        echo "GitHub erişimi: başarısız. $(indirme_hatasi 'Sürüm bilgisi')"
        echo "Anahtar kaydedilmedi; önceki anahtar (varsa) yerinde duruyor."
        exit 1 ;;
    esac
    # Ağ ya da GitHub kaynaklı geçici hata: anahtarın yanlış olduğu bilinmiyor, yine kaydedilir
    sonuc="$(indirme_hatasi 'Sürüm bilgisi')"
  fi
  mkdir -p "$(dirname "$ANAHTAR_DOSYASI")"
  # mktemp dosyayı 600 izinle açar; taşıma yarım yazılmış anahtar dosyası bırakmaz
  gec="$(umask 077 && mktemp "$ANAHTAR_DOSYASI.XXXXXX")"
  (umask 077 && printf '%s\n' "$ANAHTAR" > "$gec")
  chmod 600 "$gec"
  mv -f "$gec" "$ANAHTAR_DOSYASI"
  echo "Anahtar kaydedildi: $ANAHTAR_DOSYASI (yalnızca root okuyabilir)."
  if [ "$sonuc" = tamam ]; then
    echo "GitHub erişimi: tamam ($DEPO, $ETIKET sürümü okunabildi)."
  else
    echo "UYARI: GitHub erişimi şimdi doğrulanamadı. $sonuc"
    echo "Durumu sonra denetleyin: $KOMUT --durum"
  fi
}

# Yeniden --kur'da verilmeyen ayarlar var olan zamanlanmış görevden alınır (özel AN_HEDEF sıfırlanmasın)
onceki_ayarlari_al() {
  [ -r "$CRON" ] || return 0
  local satir ad deger
  while IFS= read -r satir; do
    [[ "$satir" =~ ^(AN_(DEPO|KULLANICI|HEDEF|PHP|ANAHTAR_DOSYASI))=(.+)$ ]] || continue
    ad="${BASH_REMATCH[1]}"
    deger="${BASH_REMATCH[3]}"
    if [ -z "${!ad:-}" ]; then printf -v "$ad" '%s' "$deger"; fi
  done < "$CRON"
  ayarlari_hesapla
}

# Paketteki PHP komutunu sitenin kullanıcısıyla, site klasöründen ve root'un terminalinden ayrı çalıştırır.
# Paketin kodu (sitenin kullanıcısının yazabildiği dosyalar; zararlı bir paket de getirebilir) root yetkisi almaz
# ve root'un oturumuna ulaşamaz: setsid yeni oturum açar (kontrol terminali yok; TIOCSTI ile root'un terminaline
# komut itilemez), girdi hiçbir zaman terminal değildir (çağıranın borusu ya da /dev/null), çıktı ve hata akışı
# boruyla alınır ve denetim karakterleri (terminal kaçış dizileri) silinerek gösterilir. Yazılan dosyaların
# sahibi PHP-FPM'in kullanıcısı olur. Çıkış kodu PHP'ninkidir.
site_php() {
  local betik="$1"
  shift
  if [ ! -f "$HEDEF/$betik" ]; then
    echo "$HEDEF/$betik yok: sunucudaki paket eski. Önce güncelleyin: $KOMUT"
    return 1
  fi
  (
    cd "$HEDEF" || exit 1
    [ ! -t 0 ] || exec < /dev/null
    exec setsid -w runuser -u "$KULLANICI" -- "$PHP" "$betik" "$@" 2>&1
  ) | tr -d '\000-\010\013-\037\177'
  return "${PIPESTATUS[0]}"
}

# Apple anahtarının gizli girdisi root'un kabuğunda okunur (paketteki koda terminal verilmez), PHP'ye boruyla
# verilir: Issuer ID, Key ID (boş satırlar atlanır), sonra .p8 satırları END satırına kadar. İstemler yalnızca
# terminalde gösterilir; .p8 yazılırken ekranda görünmez. Değerler süreç listesinde görünmez (printf iç komut).
apple_girdisi_oku() {
  local s="" n=0
  APPLE_ISSUER="" APPLE_KEY="" APPLE_PEM=""
  if [ -t 0 ]; then echo "App Store Connect > Kullanıcılar ve Erişim > Entegrasyonlar > In-App Purchase"; fi
  while IFS= read -r -p 'Issuer ID (sayfanın üstündeki kimlik): ' s || [ -n "$s" ]; do
    if [[ "$s" =~ [^[:space:]] ]]; then APPLE_ISSUER="$s"; break; fi
    s=""
  done
  s=""
  while IFS= read -r -p 'Key ID (10 karakter): ' s || [ -n "$s" ]; do
    if [[ "$s" =~ [^[:space:]] ]]; then APPLE_KEY="$s"; break; fi
    s=""
  done
  if [ -t 0 ]; then echo ".p8 dosyasının tüm içeriğini yapıştırın (görünmez; END PRIVATE KEY satırından sonra Enter):"; fi
  s=""
  while [ "$n" -lt 200 ] && { IFS= read -rs s || [ -n "$s" ]; }; do
    APPLE_PEM+="$s"$'\n'
    n=$((n + 1))
    if [[ "$s" == *-----END* ]]; then break; fi
    s=""
  done
  if [ -t 0 ]; then echo; fi
}

apple_anahtar() {
  kok_mu
  if [ ! -f "$HEDEF/deploy/apple-iap-kur.php" ] || [ "$#" -gt 0 ]; then
    site_php deploy/apple-iap-kur.php "$@" < /dev/null
    return
  fi
  apple_girdisi_oku
  printf '%s\n%s\n%s' "$APPLE_ISSUER" "$APPLE_KEY" "$APPLE_PEM" | site_php deploy/apple-iap-kur.php
}

# Firebase hizmet hesabı JSON'u root'un kabuğunda okunur (paketteki koda terminal verilmez), PHP'ye boruyla verilir.
# Süslü ayraçlar dengelenince (JSON bitti) okuma biter; en çok 200 satır. İstem yalnızca terminalde gösterilir;
# JSON yazılırken ekranda görünmez. Değer süreç listesinde görünmez (printf iç komut).
firebase_girdisi_oku() {
  local s="" n=0 d=0 basladi="" ac kapa
  FIREBASE_JSON=""
  if [ -t 0 ]; then
    echo "Firebase konsolu > Proje ayarları > Hizmet hesapları > Yeni özel anahtar oluştur"
    echo "İnen JSON dosyasının tüm içeriğini yapıştırın (görünmez; son } satırından sonra Enter):"
  fi
  while [ "$n" -lt 200 ] && { IFS= read -rs s || [ -n "$s" ]; }; do
    FIREBASE_JSON+="$s"$'\n'
    n=$((n + 1))
    ac="${s//[^\{]/}"
    kapa="${s//[^\}]/}"
    d=$((d + ${#ac} - ${#kapa}))
    if [ -n "$ac" ]; then basladi=1; fi
    if [ -n "$basladi" ] && [ "$d" -le 0 ]; then break; fi
    s=""
  done
  if [ -t 0 ]; then echo; fi
}

firebase_anahtar() {
  kok_mu
  if [ ! -f "$HEDEF/deploy/firebase-kur.php" ] || [ "$#" -gt 0 ]; then
    site_php deploy/firebase-kur.php "$@" < /dev/null
    return
  fi
  firebase_girdisi_oku
  printf '%s' "$FIREBASE_JSON" | site_php deploy/firebase-kur.php
}

ozellik() {
  kok_mu
  site_php deploy/ozellik.php "$@" < /dev/null
}

# "var" / "yok" (anahtarın kendisi ve kimliği gösterilmez)
apple_durum() {
  local d=""
  if [ -f "$HEDEF/deploy/apple-iap-kur.php" ]; then
    d="$(site_php deploy/apple-iap-kur.php --durum < /dev/null 2> /dev/null \
      | sed -n 's/^Apple IAP anahtarı: \(var\|yok\)$/\1/p')" || true
  fi
  echo "${d:-bilinmiyor (sunucudaki paket eski ya da PHP çalışmadı; root olarak çalıştırın)}"
}

# "var" / "yok" (hizmet hesabının kendisi ve projesi gösterilmez)
firebase_durum() {
  local d=""
  if [ -f "$HEDEF/deploy/firebase-kur.php" ]; then
    d="$(site_php deploy/firebase-kur.php --durum < /dev/null 2> /dev/null \
      | sed -n 's/^Firebase hizmet hesabı: \(var\|yok\)$/\1/p')" || true
  fi
  echo "${d:-bilinmiyor (sunucudaki paket eski ya da PHP çalışmadı; root olarak çalıştırın)}"
}

anahtar_sil() {
  kok_mu
  rm -f "$ANAHTAR_DOSYASI"
  echo "Anahtar silindi: $ANAHTAR_DOSYASI (depo gizliyse güncelleme artık indiremez)."
}

kur() {
  kok_mu
  onceki_ayarlari_al
  local k paket
  for k in curl unzip rsync flock runuser setsid; do
    if ! command -v "$k" > /dev/null; then
      paket="$k"
      case "$k" in flock | runuser | setsid) paket=util-linux ;; esac
      echo "$k kuruluyor ($paket)..."
      apt-get install -y "$paket" > /dev/null || { echo "$k kurulamadı. Elle kurun: apt-get install -y $paket"; exit 1; }
    fi
  done
  [ -d "$HEDEF" ] || { echo "public_html bulunamadı: $HEDEF  (AN_HEDEF ile verin)"; exit 1; }
  id "$KULLANICI" > /dev/null 2>&1 || { echo "Kullanıcı yok: $KULLANICI  (AN_KULLANICI ile verin)"; exit 1; }
  if [ "$(readlink -f "$0")" != "$KOMUT" ]; then
    komutu_yaz "$0"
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
AN_ANAHTAR_DOSYASI=$ANAHTAR_DOSYASI
${AN_PHP:+AN_PHP=$AN_PHP
}*/5 * * * * root $KOMUT --sessiz
EOF
  chmod 0644 "$CRON"
  echo "Zamanlanmış görev yazıldı: $CRON (5 dakikada bir)."
  if [ -s "$ANAHTAR_DOSYASI" ]; then
    echo "Erişim anahtarı: var ($ANAHTAR_DOSYASI)."
  else
    echo "Erişim anahtarı: yok (depo gizliyse: $KOMUT --anahtar)."
  fi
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
  if [ -r "$ANAHTAR_DOSYASI" ]; then
    echo "Anahtar:    var ($ANAHTAR_DOSYASI)"
    anahtar_yukle
  elif [ -e "$ANAHTAR_DOSYASI" ]; then
    echo "Anahtar:    var ($ANAHTAR_DOSYASI), okunamadı: root olarak çalıştırın"
  else
    echo "Anahtar:    yok (depo herkese açıksa gerekmez; gizliyse: $KOMUT --anahtar)"
  fi
  echo "Apple IAP anahtarı: $(apple_durum)"
  echo "Firebase hizmet hesabı: $(firebase_durum)"
  gecici_ac
  if varlik_indir SURUM.txt "$gecici/SURUM.txt" 20; then
    echo "GitHub'da:  $(sed -n 2p "$gecici/SURUM.txt")"
  else
    echo "GitHub'da:  okunamadı. $(indirme_hatasi SURUM.txt)"
  fi
  echo "Görev:      $([ -f "$CRON" ] && echo "açık ($CRON)" || echo kapalı)"
  if [ -f "$HEDEF/deploy/otomatik-guncelle.sh" ] && [ -f "$KOMUT" ] && ! cmp -s "$HEDEF/deploy/otomatik-guncelle.sh" "$KOMUT"; then
    echo "Güncelleyici: kurulu olan, paketteki sürümden farklı (kendiliğinden yenilenmez; KURULUM.md 4.1)"
  fi
  echo "Son günlük satırları:"
  tail -n 8 "$GUNLUK" 2>/dev/null || echo "  (henüz yok)"
}

# Paketteki güncelleyici kurulmaz, yalnızca farklıysa bildirilir: kurulu betik cron'da root olarak çalışır.
# GitHub'daki paket değiştirilse bile sunucuda root yetkisi elde edilemesin (paket kodu Hestia
# kullanıcısıyla çalışır).
guncelleyiciyi_karsilastir() {
  local paketteki="$1"
  [ -f "$paketteki" ] && [ -f "$KOMUT" ] || return 0
  ! cmp -s "$paketteki" "$KOMUT" || return 0
  yaz "Bilgi: Paketteki güncelleyici kurulu olandan farklı ($KOMUT). Güvenlik için kendiliğinden kurulmaz;" \
    "yenilemek için KURULUM.md 4.1'deki kurulum adımlarını root olarak yeniden çalıştırın."
}

guncelle() {
  local zorla="${1:-}" sessiz="${SESSIZ:-}"
  kok_mu
  mkdir -p "$DURUM_DIZINI"
  exec 9> "$KILIT"
  flock -n 9 || { [ -n "$sessiz" ] || echo "Başka bir güncelleme sürüyor."; exit 0; }

  anahtar_yukle
  gecici_ac

  if ! varlik_indir SURUM.txt "$gecici/SURUM.txt" 30; then
    sorun "$(indirme_hatasi SURUM.txt)"
    exit 1
  fi
  local yeni eski=""
  yeni="$(head -1 "$gecici/SURUM.txt")"
  [ -n "$yeni" ] || hata "SURUM.txt boş."
  [ -f "$DURUM_DIZINI/surum" ] && eski="$(head -1 "$DURUM_DIZINI/surum")"
  if [ "$yeni" = "$eski" ] && [ "$zorla" != "--zorla" ]; then
    [ -n "$sessiz" ] || echo "Güncel: $(sed -n 2p "$gecici/SURUM.txt")"
    sorun_yok
    exit 0
  fi

  yaz "Yeni paket: $(sed -n 2p "$gecici/SURUM.txt")"
  varlik_indir public_html.zip "$gecici/paket.zip" 300 || hata "Paket indirilemedi. $(indirme_hatasi public_html.zip)"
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
    if cikti="$(site_php database/migrate.php < /dev/null)"; then
      yaz "Migration: $(printf '%s' "$cikti" | tr '\n' ' ')"
    else
      # Sürüm kaydedilmez: sonraki çalıştırma aynı paketi yeniden kurar ve migration'ı yeniden dener
      sorun "UYARI: Migration hata verdi (sonraki çalıştırmada yeniden denenecek): $(printf '%s' "$cikti" | tr '\n' ' ')"
      return 1
    fi
  else
    yaz "config.php yok (kurulum yapılmamış): migration atlandı."
  fi

  cp "$gecici/SURUM.txt" "$DURUM_DIZINI/surum"
  yaz "Kuruldu: $(sed -n 2p "$gecici/SURUM.txt")"
  sorun_yok
  guncelleyiciyi_karsilastir "$yeni_kok/deploy/otomatik-guncelle.sh"
}

case "${1:-}" in
  --kur) kur "${2:-}" ;;
  --kaldir) kaldir ;;
  --durum) durum ;;
  --anahtar) anahtar_kaydet ;;
  --anahtar-sil) anahtar_sil ;;
  --apple-anahtar) shift; apple_anahtar "$@" ;;
  --firebase-anahtar) shift; firebase_anahtar "$@" ;;
  --ozellik) shift; ozellik "$@" ;;
  --sessiz) SESSIZ=1 guncelle ;;
  --zorla) guncelle --zorla ;;
  '') guncelle ;;
  -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//' ;;
  *) echo "Bilinmeyen seçenek: $1 (yardım: --help)"; exit 2 ;;
esac
