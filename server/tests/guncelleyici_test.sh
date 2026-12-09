#!/usr/bin/env bash
# Sunucu güncelleyicisinin (deploy/otomatik-guncelle.sh) uçtan uca testi: sahte bir GitHub'a karşı çalışır
# (tests/fixtures/sahte-github.php). Gizli depo (erişim anahtarıyla) ve herkese açık depo (anahtarsız) denenir.
#   sudo bash tests/guncelleyici_test.sh
# Root gerekir: betik root denetimi yapar ve dosya sahibini değiştirir. Her şey geçici bir klasörde kalır;
# sunucudaki gerçek ayar, görev ve günlük dosyalarına dokunulmaz.
set -euo pipefail
cd "$(dirname "$0")/.."
BETIK="$PWD/deploy/otomatik-guncelle.sh"

[ "$(id -u)" -eq 0 ] || { echo "Root olarak çalıştırın: sudo bash tests/guncelleyici_test.sh"; exit 1; }
[ ! -e /etc/default/ailemnerede-guncelle ] \
  || { echo "/etc/default/ailemnerede-guncelle var; testin ayarlarını ezer. Bu testi o sunucuda çalıştırmayın."; exit 1; }

T="$(mktemp -d /tmp/guncelleyici-test.XXXXXX)"
SRV="$T/srv"
mkdir -p "$SRV" "$T/public_html" "$T/bin" "$T/etc"
# Anahtarların ayırt edici parçaları: çıktıda, günlükte, süreç listesinde ya da adreste görünmemeli
ANAHTAR='github_pat_11DOGRU0deneme_abcdefghijklmnopqrstuvwxyz0123456789'
YANLIS='github_pat_11YANLIS0deneme_zyxwvutsrqponmlkjihgfedcba9876543210'
printf '%s\n%s\n' DOGRU0deneme YANLIS0deneme > "$T/desenler"
printf '%s\n' "$ANAHTAR" > "$SRV/anahtar"
touch "$SRV/gizli"

PORT=$((20000 + RANDOM % 20000))
SAHTE_KOK="$SRV" SAHTE_GUNLUK="$T/istekler.log" \
  php -S "127.0.0.1:$PORT" tests/fixtures/sahte-github.php > "$T/sunucu.log" 2>&1 &
SUNUCU=$!
IZLEYICI=""
temizle() {
  kill "$SUNUCU" 2> /dev/null || true
  if [ -n "$IZLEYICI" ]; then kill "$IZLEYICI" 2> /dev/null || true; fi
  rm -rf "$T"
}
trap temizle EXIT
for _ in $(seq 1 40); do
  curl -s -o /dev/null "http://127.0.0.1:$PORT/" && break
  sleep 0.25
done

export AN_DEPO=deneme/depo AN_KULLANICI=root AN_PHP=php
export AN_HEDEF="$T/public_html" AN_DURUM="$T/durum" AN_GUNLUK="$T/guncelle.log" AN_KILIT="$T/kilit"
export AN_KOMUT="$T/bin/ailemnerede-guncelle" AN_CRON="$T/cron" AN_ANAHTAR_DOSYASI="$T/etc/anahtar"
export AN_API="http://127.0.0.1:$PORT" AN_ADRES="http://127.0.0.1:$PORT/deneme/depo/releases/download/sunucu-son"

basarisiz() { echo "BAŞARISIZ: $*"; exit 1; }
adim() { echo; echo "--- $*"; }
# calistir BEKLENEN_KOD komut...  (çıktı $CIKTI'da)
calistir() {
  local beklenen="$1" kod=0
  shift
  CIKTI="$("$@" 2>&1)" || kod=$?
  printf '%s\n' "$CIKTI" | sed 's/^/    | /'
  [ "$kod" -eq "$beklenen" ] || basarisiz "çıkış kodu $kod (beklenen $beklenen): $*"
}
icerir() { grep -qF -- "$2" <<< "$1" || basarisiz "\"$2\" bulunamadı"; }
icermez() { ! grep -qF -- "$2" <<< "$1" || basarisiz "\"$2\" olmamalıydı"; }
anahtar_gorunmez() { ! grep -qF -f "$T/desenler" <<< "$1" || basarisiz "Erişim anahtarı görünüyor ($2)"; }
olmali() { [ -e "$1" ] || basarisiz "Yok: $1"; }
olmamali() { [ ! -e "$1" ] || basarisiz "Olmamalı: $1"; }
kurulu_surum() { head -1 "$AN_DURUM/surum" 2> /dev/null || true; }

# paket SÜRÜM [GÜNCELLEYİCİ]: sahte GitHub'a yeni public_html.zip ve SURUM.txt koyar
paket() {
  local p="$T/paket/public_html"
  rm -rf "$T/paket" && mkdir -p "$p/config" "$p/src" "$p/deploy"
  echo '<?php echo "ok";' > "$p/index.php"
  printf "<?php\nreturn ['surum' => '%s'];\n" "$1" > "$p/config/surum.php"
  echo "<?php // $1" > "$p/src/$1.php"
  cp "${2:-$BETIK}" "$p/deploy/otomatik-guncelle.sh"
  # Sunucuda root'un sitenin kullanıcısıyla çalıştırdığı gerçek PHP komutları (--apple-anahtar, --ozellik, --durum)
  cp -a src/. "$p/src/"
  cp config/config.example.php "$p/config/"
  cp deploy/apple-iap-kur.php deploy/firebase-kur.php deploy/ozellik.php "$p/deploy/"
  rm -f "$SRV/public_html.zip"
  (cd "$T/paket" && zip -qr "$SRV/public_html.zip" public_html)
  printf '%s-abc\nSürüm: %s\n' "$1" "$1" > "$SRV/SURUM.txt"
}

# Süreç listesini (komut satırlarını) arka planda sürekli tarar; anahtar görünürse ps.log'a yazar
ps_izle() {
  : > "$T/ps.log"
  (while [ ! -e "$T/ps-dur" ]; do ps -eww -o args= | grep -F -f "$T/desenler" >> "$T/ps.log" || true; done) &
  IZLEYICI=$!
}
ps_durdur() {
  touch "$T/ps-dur"
  wait "$IZLEYICI" 2> /dev/null || true
  IZLEYICI=""
  rm -f "$T/ps-dur"
  [ ! -s "$T/ps.log" ] || { cat "$T/ps.log"; basarisiz "Anahtar süreç listesinde (komut satırında) göründü"; }
}

adim 'Betikte anahtar komut satırına konmuyor, yetki başlığı başka sunucuya taşınmıyor'
if grep -nE '(curl|wget)[^#]*\$\{?ANAHTAR([^_A-Za-z0-9]|$)' "$BETIK"; then basarisiz 'curl komut satırında anahtar değişkeni var'; fi
if grep -nE 'location-trusted|(^|[^.])(echo|yaz|hata)[^#]*\$\{?(ANAHTAR|girilen)([^_A-Za-z0-9]|$)' "$BETIK"; then basarisiz 'Anahtarı sızdırabilecek satır var'; fi
bash -n "$BETIK"

adim '--anahtar: boş ya da boşluklu anahtar reddedilir'
calistir 1 bash -c 'printf "\n" | bash "$0" --anahtar' "$BETIK"
olmamali "$AN_ANAHTAR_DOSYASI"
calistir 1 bash -c 'printf "abc def\n" | bash "$0" --anahtar' "$BETIK"
olmamali "$AN_ANAHTAR_DOSYASI"

adim '--anahtar: borudan okunur, 600 izinle kaydedilir, erişim denenir'
paket deneme1
calistir 0 bash -c 'printf "%s\n" "$1" | bash "$0" --anahtar' "$BETIK" "$ANAHTAR"
anahtar_gorunmez "$CIKTI" '--anahtar çıktısı'
icerir "$CIKTI" 'GitHub erişimi: tamam'
[ "$(stat -c %a "$AN_ANAHTAR_DOSYASI")" = 600 ] || basarisiz "Anahtar dosyasının izni 600 değil"
[ "$(cat "$AN_ANAHTAR_DOSYASI")" = "$ANAHTAR" ] || basarisiz 'Anahtar dosyası içeriği yanlış'

adim '--kur: gizli depodan anahtarla kurar; paketteki (farklı) güncelleyici kendiliğinden kurulmaz'
{ cat "$BETIK"; echo '# deneme: paketteki farklı güncelleyici'; } > "$T/betik-yeni.sh"
paket deneme1 "$T/betik-yeni.sh"
touch "$SRV/gecikme"
: > "$T/istekler.log"
ps_izle
calistir 0 bash "$BETIK" --kur
ps_durdur
rm -f "$SRV/gecikme"
anahtar_gorunmez "$CIKTI" '--kur çıktısı'
olmali "$AN_HEDEF/index.php"
olmali "$AN_HEDEF/src/deneme1.php"
[ "$(kurulu_surum)" = deneme1-abc ] || basarisiz "Kurulu sürüm yanlış: $(kurulu_surum)"
grep -qF "$AN_KOMUT --sessiz" "$AN_CRON" || basarisiz 'Zamanlanmış görev yazılmadı'
grep -qxF "AN_ANAHTAR_DOSYASI=$AN_ANAHTAR_DOSYASI" "$AN_CRON" || basarisiz 'Zamanlanmış göreve anahtar dosyası yazılmadı'
grep -qxF 'AN_PHP=php' "$AN_CRON" || basarisiz 'Zamanlanmış göreve verilen PHP komutu yazılmadı'
# Paket root olarak çalışan güncelleyiciyi değiştiremez: kurulu olan, --kur'un kurduğu betiktir
cmp -s "$BETIK" "$AN_KOMUT" || basarisiz 'Paketteki güncelleyici kendiliğinden kuruldu'
[ "$(stat -c %a "$AN_KOMUT")" = 755 ] || basarisiz 'Kurulu güncelleyicinin izni 755 değil'
grep -qF 'Paketteki güncelleyici kurulu olandan farklı' "$AN_GUNLUK" || basarisiz 'Farklı güncelleyici günlüğe yazılmadı'
I="$(cat "$T/istekler.log")"
icerir "$I" "/repos/deneme/depo/releases/tags/sunucu-son yetki=dogru"
icerir "$I" "/repos/deneme/depo/releases/assets/302 yetki=dogru accept=application/octet-stream"
icerir "$I" "/repos/deneme/depo/releases/assets/303 yetki=dogru accept=application/octet-stream"
icerir "$I" "/nesneler/public_html.zip?imza=gecici yetki=yok"
icermez "$I" 'SIZINTI'
icermez "$I" '/releases/download/'
[ "$(grep -c 'releases/tags/sunucu-son' <<< "$I")" -eq 1 ] || basarisiz 'Sürüm bilgisi bir çalıştırmada bir kez alınmalı'

adim 'İkinci çalıştırma (kurulu komutla): paket değişmedi'
: > "$T/istekler.log"
calistir 0 "$AN_KOMUT"
icerir "$CIKTI" 'Güncel'
icermez "$(cat "$T/istekler.log")" 'assets/303'

adim '--durum: anahtarın varlığını gösterir, kendisini göstermez'
calistir 0 bash "$BETIK" --durum
anahtar_gorunmez "$CIKTI" '--durum çıktısı'
icerir "$CIKTI" "Anahtar:    var ($AN_ANAHTAR_DOSYASI)"
icerir "$CIKTI" 'Sürüm: deneme1'
icerir "$CIKTI" 'paketteki sürümden farklı'

adim '--kur yeniden (AN_HEDEF ve AN_PHP verilmeden): önceki görevdeki ayarlar korunur'
calistir 0 env -u AN_HEDEF -u AN_PHP bash "$BETIK" --kur
grep -qxF "AN_HEDEF=$AN_HEDEF" "$AN_CRON" || basarisiz 'Yeniden kurulumda AN_HEDEF sıfırlandı'
grep -qxF 'AN_PHP=php' "$AN_CRON" || basarisiz 'Yeniden kurulumda AN_PHP sıfırlandı'

adim 'Güvenli olmayan AN_API adresine anahtar gönderilmez'
: > "$T/istekler.log"
calistir 1 env AN_API="http://127.0.0.2:$PORT" bash "$BETIK" --zorla
icerir "$CIKTI" 'AN_API'
anahtar_gorunmez "$CIKTI" 'güvenli olmayan AN_API çıktısı'
[ ! -s "$T/istekler.log" ] || basarisiz 'Güvenli olmayan adrese istek gitti'

adim 'Yanlış anahtar: kaydedilmez, çalışan eski anahtar yerinde kalır'
calistir 1 bash -c 'printf "%s\n" "$1" | bash "$0" --anahtar' "$BETIK" "$YANLIS"
anahtar_gorunmez "$CIKTI" '--anahtar (yanlış) çıktısı'
icerir "$CIKTI" 'HTTP 401'
icerir "$CIKTI" 'kaydedilmedi'
[ "$(cat "$AN_ANAHTAR_DOSYASI")" = "$ANAHTAR" ] || basarisiz 'Yanlış anahtar eski anahtarın üzerine yazıldı'
[ "$(stat -c %a "$AN_ANAHTAR_DOSYASI")" = 600 ] || basarisiz "Anahtar dosyasının izni 600 değil"
[ -z "$(find "$(dirname "$AN_ANAHTAR_DOSYASI")" -name "$(basename "$AN_ANAHTAR_DOSYASI").*")" ] || basarisiz 'Geçici anahtar dosyası kaldı'

adim 'Süresi dolmuş anahtar: açık bir hata verilir, hiçbir şey kurulmaz'
(umask 077 && printf '%s\n' "$YANLIS" > "$AN_ANAHTAR_DOSYASI")
paket deneme2
calistir 1 "$AN_KOMUT"
anahtar_gorunmez "$CIKTI" 'yanlış anahtarla güncelleme çıktısı'
icerir "$CIKTI" 'HTTP 401'
icerir "$CIKTI" 'Contents'
icerir "$CIKTI" "$AN_KOMUT --anahtar"
olmamali "$AN_HEDEF/src/deneme2.php"
[ "$(kurulu_surum)" = deneme1-abc ] || basarisiz 'Yanlış anahtarla sürüm değişmemeliydi'
calistir 0 bash "$BETIK" --durum
anahtar_gorunmez "$CIKTI" '--durum (yanlış anahtar) çıktısı'
icerir "$CIKTI" 'okunamadı'

adim '--sessiz (cron): hata günlüğe yazılır; ekrana (cron e-postasına) yalnızca ilk kez'
ONCE="$(grep -c 'HTTP 401' "$AN_GUNLUK")"
calistir 1 "$AN_KOMUT" --sessiz
icerir "$CIKTI" 'HTTP 401'
anahtar_gorunmez "$CIKTI" '--sessiz çıktısı'
calistir 1 "$AN_KOMUT" --sessiz
[ -z "$CIKTI" ] || basarisiz 'Aynı hata cron çıktısında tekrarlandı'
[ "$(grep -c 'HTTP 401' "$AN_GUNLUK")" -eq $((ONCE + 2)) ] || basarisiz 'Sessiz modda hata günlüğe yazılmadı'

adim '--anahtar: GitHub o an erişilemezse anahtar yine kaydedilir, uyarı verilir'
calistir 0 env AN_API=http://127.0.0.1:1 bash -c 'printf "%s\n" "$1" | bash "$0" --anahtar' "$BETIK" "$ANAHTAR"
anahtar_gorunmez "$CIKTI" '--anahtar (ağ hatası) çıktısı'
icerir "$CIKTI" 'doğrulanamadı'
[ "$(cat "$AN_ANAHTAR_DOSYASI")" = "$ANAHTAR" ] || basarisiz 'Ağ hatasında anahtar kaydedilmedi'

adim '--anahtar-sil; gizli depo anahtarsız: anahtar gerektiği söylenir'
calistir 0 bash "$BETIK" --anahtar-sil
olmamali "$AN_ANAHTAR_DOSYASI"
calistir 1 "$AN_KOMUT"
icerir "$CIKTI" '--anahtar'
olmamali "$AN_HEDEF/src/deneme2.php"
calistir 0 bash "$BETIK" --durum
icerir "$CIKTI" 'Anahtar:    yok'

adim 'Herkese açık depo, anahtarsız: eski adresten indirir'
rm -f "$SRV/gizli"
: > "$T/istekler.log"
calistir 0 "$AN_KOMUT"
olmali "$AN_HEDEF/src/deneme2.php"
olmamali "$AN_HEDEF/src/deneme1.php"
[ "$(kurulu_surum)" = deneme2-abc ] || basarisiz 'Anahtarsız kurulum olmadı'
I="$(cat "$T/istekler.log")"
icerir "$I" '/deneme/depo/releases/download/sunucu-son/public_html.zip yetki=yok'
icermez "$I" '/repos/'
[ ! -e "$AN_DURUM/son-hata" ] || basarisiz 'Başarılı çalıştırmadan sonra son hata kaydı silinmedi'

adim 'İndirme yarıda kesilirse bağlantı hatası denir, paket bozuk denmez'
paket deneme3
touch "$SRV/yarim"
calistir 1 "$AN_KOMUT"
rm -f "$SRV/yarim"
icerir "$CIKTI" 'bağlantı'
icermez "$CIKTI" 'Paket bozuk'
olmamali "$AN_HEDEF/src/deneme3.php"

adim 'Gizli depo, anahtarla yarıda kesilen indirme de aynı'
calistir 0 bash -c 'printf "%s\n" "$1" | bash "$0" --anahtar' "$BETIK" "$ANAHTAR"
touch "$SRV/gizli" "$SRV/yarim"
calistir 1 "$AN_KOMUT"
rm -f "$SRV/yarim"
icerir "$CIKTI" 'bağlantı'
icermez "$CIKTI" 'Paket bozuk'
calistir 0 "$AN_KOMUT"
olmali "$AN_HEDEF/src/deneme3.php"
cmp -s "$BETIK" "$AN_KOMUT" || basarisiz 'Kurulu güncelleyici değişmemeliydi'

adim '--help: Apple anahtarı ve özellik seçenekleri yazılı'
calistir 0 bash "$BETIK" --help
icerir "$CIKTI" '--apple-anahtar'
icerir "$CIKTI" '--firebase-anahtar'
icerir "$CIKTI" '--ozellik'

adim '--durum: Apple IAP anahtarı yok'
calistir 0 bash "$BETIK" --durum
icerir "$CIKTI" 'Apple IAP anahtarı: yok'
icerir "$CIKTI" 'Firebase hizmet hesabı: yok'

# Deneme anahtarı (EC P-256); Apple'a hiçbir adımda istek gitmez: girdiler Apple'a sormadan önce reddedilir
APPLE_PEM="$(openssl ecparam -name prime256v1 -genkey -noout 2> /dev/null | openssl pkcs8 -topk8 -nocrypt)"
APPLE_PARCA="$(printf '%s\n' "$APPLE_PEM" | sed -n 3p | cut -c5-40)"
[ -n "$APPLE_PARCA" ] || basarisiz 'Deneme anahtarı üretilemedi'

adim "--apple-anahtar: borudan okur; yanlış girdi kaydedilmez, Apple'a sorulmaz, anahtar görünmez"
calistir 1 bash -c 'printf "yanlis\nKISA\n%s\n" "$1" | "$0" --apple-anahtar' "$AN_KOMUT" "$APPLE_PEM"
icerir "$CIKTI" 'Issuer ID biçimi yanlış'
icerir "$CIKTI" 'Key ID biçimi yanlış'
icerir "$CIKTI" 'kaydedilmedi'
icermez "$CIKTI" "Apple'a soruluyor"
icermez "$CIKTI" "$APPLE_PARCA"
icermez "$CIKTI" 'BEGIN'
olmamali "$AN_HEDEF/config/apple-iap.php"
olmamali "$AN_HEDEF/config/apple-iap-anahtari.php"
calistir 2 "$AN_KOMUT" --apple-anahtar --bilinmeyen < /dev/null

adim '--durum: kayıtlı Apple anahtarı "var" görünür (kimliği ve kendisi görünmez)'
printf '<?php return %s;\n' "$(printf '%s\n' "$APPLE_PEM" | php -r 'var_export(stream_get_contents(STDIN));')" > "$AN_HEDEF/config/apple-iap-anahtari.php"
printf '%s\n' "<?php return ['issuer_id' => '57246542-96fe-1a63-e053-0824d011072a', 'key_id' => '2X9R4HXF34', 'private_key_file' => __DIR__ . '/apple-iap-anahtari.php'];" \
  > "$AN_HEDEF/config/apple-iap.php"
calistir 0 bash "$BETIK" --durum
icerir "$CIKTI" 'Apple IAP anahtarı: var'
icermez "$CIKTI" "$APPLE_PARCA"
icermez "$CIKTI" '57246542'

# Deneme hizmet hesabı (RSA); Google'a hiçbir adımda istek gitmez: girdiler Google'a sormadan önce reddedilir
FB_PEM="$(openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 2> /dev/null)"
FB_PARCA="$(printf '%s\n' "$FB_PEM" | sed -n 3p | cut -c5-40)"
[ -n "$FB_PARCA" ] || basarisiz 'Deneme hizmet hesabı üretilemedi'
FB_JSON="$(printf '%s\n' "$FB_PEM" | php -r 'echo json_encode(["type" => "service_account", "project_id" => "ailem-nerede-1a2b3", "private_key" => stream_get_contents(STDIN),
  "client_email" => "x@ailem-nerede-1a2b3.iam.gserviceaccount.com", "token_uri" => "https://oauth2.googleapis.com/token"], JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES);')"

adim "--firebase-anahtar: borudan okur; yanlış girdi kaydedilmez, Google'a sorulmaz, anahtar görünmez"
calistir 1 bash -c 'printf "%s\n" "$1" | sed "s/service_account/authorized_user/" | "$0" --firebase-anahtar' "$AN_KOMUT" "$FB_JSON"
icerir "$CIKTI" 'service_account'
icerir "$CIKTI" 'kaydedilmedi'
icermez "$CIKTI" "Google'a soruluyor"
icermez "$CIKTI" "$FB_PARCA"
icermez "$CIKTI" 'BEGIN'
olmamali "$AN_HEDEF/config/firebase.php"
olmamali "$AN_HEDEF/config/firebase-hizmet-hesabi.php"
calistir 2 "$AN_KOMUT" --firebase-anahtar --bilinmeyen < /dev/null
calistir 1 "$AN_KOMUT" --firebase-anahtar --dene < /dev/null
icerir "$CIKTI" 'Firebase hizmet hesabı: yok'

adim '--durum: kayıtlı Firebase hizmet hesabı "var" görünür (kendisi görünmez)'
printf '<?php return %s;\n' "$(printf '%s' "$FB_JSON" | php -r 'var_export(stream_get_contents(STDIN));')" > "$AN_HEDEF/config/firebase-hizmet-hesabi.php"
printf '%s\n' "<?php return ['enabled' => true, 'service_account_file' => __DIR__ . '/firebase-hizmet-hesabi.php'];" > "$AN_HEDEF/config/firebase.php"
calistir 0 bash "$BETIK" --durum
icerir "$CIKTI" 'Firebase hizmet hesabı: var'
icermez "$CIKTI" "$FB_PARCA"
icermez "$CIKTI" 'ailem-nerede-1a2b3'

adim 'Güncelleme Apple anahtar dosyalarına dokunmaz'
cp -p "$AN_HEDEF/config/apple-iap.php" "$AN_HEDEF/config/apple-iap-anahtari.php" "$T/"
cp -p "$AN_HEDEF/config/firebase.php" "$AN_HEDEF/config/firebase-hizmet-hesabi.php" "$T/"
paket deneme4
calistir 0 "$AN_KOMUT"
olmali "$AN_HEDEF/src/deneme4.php"
cmp -s "$T/apple-iap.php" "$AN_HEDEF/config/apple-iap.php" || basarisiz 'config/apple-iap.php değişti'
cmp -s "$T/apple-iap-anahtari.php" "$AN_HEDEF/config/apple-iap-anahtari.php" || basarisiz 'config/apple-iap-anahtari.php değişti'
cmp -s "$T/firebase.php" "$AN_HEDEF/config/firebase.php" || basarisiz 'config/firebase.php değişti'
cmp -s "$T/firebase-hizmet-hesabi.php" "$AN_HEDEF/config/firebase-hizmet-hesabi.php" || basarisiz 'config/firebase-hizmet-hesabi.php değişti'

adim '--apple-anahtar: sunucudaki paket eskiyse (komut yoksa) önce güncellemesi söylenir'
mv "$AN_HEDEF/deploy/apple-iap-kur.php" "$T/apple-iap-kur.php"
calistir 1 "$AN_KOMUT" --apple-anahtar < /dev/null
icerir "$CIKTI" 'güncelleyin'
calistir 0 bash "$BETIK" --durum
icerir "$CIKTI" 'Apple IAP anahtarı: bilinmiyor'
mv "$T/apple-iap-kur.php" "$AN_HEDEF/deploy/apple-iap-kur.php"
mv "$AN_HEDEF/deploy/firebase-kur.php" "$T/firebase-kur.php"
calistir 1 "$AN_KOMUT" --firebase-anahtar < /dev/null
icerir "$CIKTI" 'güncelleyin'
calistir 0 bash "$BETIK" --durum
icerir "$CIKTI" 'Firebase hizmet hesabı: bilinmiyor'
mv "$T/firebase-kur.php" "$AN_HEDEF/deploy/firebase-kur.php"

adim '--ozellik: izin listesi dışındaki bayrak ve yanlış işlem reddedilir (veritabanına bağlanmadan)'
calistir 2 "$AN_KOMUT" --ozellik chat ac
icerir "$CIKTI" 'premium, gold_sale, crash_detection'
calistir 2 "$AN_KOMUT" --ozellik premium belki
icerir "$CIKTI" 'ac|kapat'

adim "Paketteki PHP root'un terminalinden ayrı çalışır (TIOCSTI ile terminale komut itilip root olunamasın)"
# Komutlar gerçek bir terminalde (script) çalıştırılır. Paketteki betiklerin yerine konan yoklayıcı, kontrol
# terminaline (/dev/tty) ulaşıp ulaşamadığını ve girdisinin terminal olup olmadığını yazar.
YOKLAMA="$T/yoklama"
cp -p "$AN_HEDEF/deploy/apple-iap-kur.php" "$AN_HEDEF/deploy/firebase-kur.php" "$AN_HEDEF/deploy/ozellik.php" "$T/"
mkdir -p "$AN_HEDEF/database"
for f in deploy/apple-iap-kur.php deploy/firebase-kur.php deploy/ozellik.php database/migrate.php; do
  printf '<?php $t = @fopen("/dev/tty", "r"); file_put_contents(%s, "%s tty=" . ($t !== false ? "acik" : "yok") . " girdi=" . (stream_isatty(STDIN) ? "terminal" : "degil") . "\\n", FILE_APPEND); echo "Apple IAP anahtarı: yok\\n";\n' \
    "'$YOKLAMA'" "$f" > "$AN_HEDEF/$f"
done
terminalde() { timeout 20 script -qec "$1" /dev/null < /dev/null > /dev/null 2>&1 || true; }
terminalde "bash '$BETIK' --durum"
terminalde "'$AN_KOMUT' --ozellik"
terminalde "'$AN_KOMUT' --apple-anahtar --dene"
terminalde "'$AN_KOMUT' --firebase-anahtar --dene"
# Gizli girdi root'un kabuğunda okunur, PHP'ye borudan verilir (terminalden yapıştırma yolu)
timeout 20 script -qec "'$AN_KOMUT' --apple-anahtar" /dev/null <<< $'57246542-96fe-1a63-e053-0824d011072a\n2X9R4HXF34\n-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----' > /dev/null 2>&1 || true
timeout 20 script -qec "'$AN_KOMUT' --firebase-anahtar" /dev/null <<< $'{\n"type": "service_account"\n}' > /dev/null 2>&1 || true
# Elle güncelleme: migration da (config.php varken) terminalden ayrı çalışır
printf '<?php return [];\n' > "$AN_HEDEF/config/config.php"
paket deneme5
terminalde "'$AN_KOMUT'"
printf '%s\n' "$(cat "$YOKLAMA" 2> /dev/null)" | sed 's/^/    | /'
for f in deploy/apple-iap-kur.php deploy/firebase-kur.php deploy/ozellik.php database/migrate.php; do
  icerir "$(cat "$YOKLAMA" 2> /dev/null)" "$f tty="
done
# --durum (Apple + Firebase), --ozellik, Apple --dene ve girdi, Firebase --dene ve girdi, güncelleme (migration)
[ "$(grep -c . "$YOKLAMA")" -eq 8 ] || basarisiz 'Sekiz çalıştırmanın sekizi de yoklanmalıydı'
icermez "$(cat "$YOKLAMA")" 'tty=acik'
icermez "$(cat "$YOKLAMA")" 'girdi=terminal'
rm -rf "$AN_HEDEF/database" "$AN_HEDEF/config/config.php"
cp -p "$T/apple-iap-kur.php" "$T/firebase-kur.php" "$T/ozellik.php" "$AN_HEDEF/deploy/"

adim "--apple-anahtar terminalde: istemler root'un kabuğundan gelir, girdi PHP'ye borudan ulaşır"
CIKTI="$(timeout 20 script -qec "'$AN_KOMUT' --apple-anahtar" /dev/null <<< $'yanlis\n2X9R4HXF34\n'"$APPLE_PEM" 2>&1 || true)"
printf '%s\n' "$CIKTI" | grep -v -- '-----\|^[A-Za-z0-9+/=]\{20,\}' | sed 's/^/    | /'
icerir "$CIKTI" 'Issuer ID (sayfanın üstündeki kimlik)'
icerir "$CIKTI" 'Issuer ID biçimi yanlış'
icermez "$CIKTI" 'Key ID biçimi yanlış'
icermez "$CIKTI" "Apple'a soruluyor"

adim "--firebase-anahtar terminalde: istem root'un kabuğundan gelir, JSON PHP'ye borudan ulaşır, ekranda görünmez"
CIKTI="$(timeout 20 script -qec "'$AN_KOMUT' --firebase-anahtar" /dev/null <<< "${FB_JSON/service_account/authorized_user}" 2>&1 || true)"
# (script girdiyi okuma başlamadan terminale yazar; o anki yankı testin yapaylığıdır, gösterilmez)
printf '%s\n' "$CIKTI" | grep -v -- '-----\|PRIVATE\|^[A-Za-z0-9+/=]\{20,\}' | sed 's/^/    | /'
icerir "$CIKTI" 'Hizmet hesapları > Yeni özel anahtar oluştur'
icerir "$CIKTI" 'service_account'
icermez "$CIKTI" "Google'a soruluyor"

adim 'Günlüklerde ve isteklerde anahtar yok'
anahtar_gorunmez "$(cat "$AN_GUNLUK")" 'güncelleyici günlüğü'
icermez "$(cat "$AN_GUNLUK")" "$APPLE_PARCA"
icermez "$(cat "$AN_GUNLUK")" "$FB_PARCA"
anahtar_gorunmez "$(cat "$T/istekler.log" "$T/sunucu.log")" 'sahte GitHub günlüğü (istek adresleri)'
olmamali "$AN_KOMUT.yeni"
[ -z "$(find /tmp -maxdepth 1 -name 'ailemnerede-guncelle.*' -newer "$T/desenler" 2> /dev/null)" ] \
  || basarisiz 'Geçici klasör kaldı'

echo
echo 'Tüm güncelleyici testleri geçti.'
