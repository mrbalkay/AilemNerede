# Kurulum

Bu belge sunucuyu Hestia panelli VPS'e kurmayı, uygulamanın GitHub Actions'ta derlenmesini ve mağazalara hazırlanmasını anlatır.

## 1. Sunucu (Hestia panel)

Her şey alan adının `public_html` klasörüne kurulur; üst klasöre yazma yetkisi gerekmez. Kod, ayar ve migration klasörleri de `public_html` altında durur ama web'den açılamaz: içlerindeki PHP dosyaları doğrudan istekte hiçbir şey yapmaz, `.htaccess` erişimi kapatır, aşağıdaki nginx dosyası da bu yolları 404 yapar.

Gerekenler:

- PHP 8.1 veya üstü (Hestia > Web > alan adı > PHP sürümü), eklentiler: `pdo_mysql`, `curl`, `openssl`, `mbstring`
- MySQL 5.7.8+ veya MariaDB 10.2.7+ (JSON desteği gerekir; önerilen MySQL 8 ya da MariaDB 10.6+)
- Let's Encrypt sertifikası (Hestia > Web > alan adı > SSL'i etkinleştir)
- SSH erişimi

### 1.0 Alan adı

Asıl adres `https://ailemnerede.com.tr`. Eski adres `ailemnerede.balkay.net` çalışmayı sürdürür: mağazadaki eski sürümler ve App Review demo hesapları oraya bağlıdır. İki adres aynı `public_html` klasörünü kullanır; Hestia'da yeni adres eski web alanının **takma adı** (alias) olarak eklenir, bu yüzden klasör yolu `/home/KULLANICI/web/ailemnerede.balkay.net/public_html` olarak kalır.

1. Alan adı sağlayıcısında (DNS) `ailemnerede.com.tr` ve `www.ailemnerede.com.tr` için **A kaydı** → sunucunun IP adresi.
2. Hestia > **Web** > `ailemnerede.balkay.net` > Düzenle > **Takma adlar** kutusuna alt alta `ailemnerede.com.tr` ve `www.ailemnerede.com.tr` yazıp kaydedin.
3. Aynı ekranda **SSL** > Let's Encrypt kutusunu kaldırıp kaydedin, sonra yeniden işaretleyip kaydedin: sertifika takma adları da kapsayacak şekilde yenilenir (DNS kaydı yayılmış olmalı).
4. `config/config.php` içinde `'base_url' => 'https://ailemnerede.com.tr'` yapın (davet bağlantıları, e-postalar ve sayfalardaki asıl adres).
5. Kontrol: `https://ailemnerede.com.tr/api/v1/health` ve `https://ailemnerede.balkay.net/api/v1/health` ikisi de `{"ok":true,...}` döndürmeli.

Uygulamalar varsayılan olarak `https://ailemnerede.com.tr` adresine bağlanır (`app/lib/config.dart`). Web uygulaması hangi adresten açıldıysa o adresin sunucusunu kullanır.

### 1.1 Veritabanı

Hestia > **DB** > Veritabanı ekle. Hestia ad ve kullanıcının başına hesap adını ekler (ör. `admin_ailemnerede`). Veritabanı adını, kullanıcıyı ve şifreyi bir kenara yazın; kurulum sihirbazı bunları soracak.

### 1.2 Paketi yükleme

1. `main` dalının son paketi hep aynı adrestedir: `https://github.com/mrbalkay/AilemNerede/releases/download/sunucu-son/public_html.zip` (hangi commit'ten derlendiği yanındaki `SURUM.txt` içinde). Depo gizliyse bu adres yalnızca depoya erişimi olan hesapla GitHub'a giriş yapılmış tarayıcıda açılır. Diğer dallar için: GitHub > **Actions** > `Sunucu (PHP + MySQL)` > yeşil çalıştırma > **Artifacts** > `sunucu-paketi`.
2. Zip'i açın. İçinde `public_html/` klasörü vardır: sunucu, tanıtım sitesi ve web uygulaması (`/app/`).
3. Hestia'nın `public_html` içine koyduğu örnek `index.html` dosyasını silin, paketin `public_html/` içeriğini oraya yükleyin (SFTP veya Hestia dosya yöneticisi). Gizli dosyalar da (`.htaccess`) gitmeli.
4. Dosyaları **Hestia kullanıcısı** olarak yükleyin, root olarak değil. PHP o kullanıcıyla çalışır ve `config/` klasörüne yazabilmelidir. Root ile yüklediyseniz: `chown -R KULLANICI:KULLANICI /home/KULLANICI/web/ailemnerede.balkay.net/public_html`

```
/home/KULLANICI/web/ailemnerede.balkay.net/public_html/
├── index.php  setup.php  .htaccess  assets/  app/   (web'den açılır)
├── src/  config/  database/  cron/  deploy/          (web'den açılmaz)
```

**Windows'ta kolay güncelleme:** `araclar/guncelle.bat` dosyasını depo dışında kendi klasörüne (ör. `C:\...\PROJELER\AilemNerede`) kopyalayıp çift tıklayın. O klasöre kaynak kodu (`repo\`; git kuruluysa `git pull` ile, değilse zip olarak her seferinde yenilenir) ve son paketi (`vps\public_html\`) indirir; paket değişmediyse söyler. Paketi sunucuya yükledikten sonra her seferinde `php database/migrate.php` çalıştırın: yalnızca eksik veritabanı adımlarını uygular, gerek yoksa "Veritabanı güncel." der.

Sunucuda hangi sürümün çalıştığını `https://alanadi/api/v1/health` adresi (`version` alanı) ve yönetim panelinin alt satırı gösterir; `vps\SURUM.txt` içindeki `Sürüm:` satırıyla karşılaştırabilirsiniz.

Son paket yalnızca paketi etkileyen main güncellemelerinde yenilenir. GitHub değişkenlerini ya da secret'larını değiştirdiyseniz paketi yenilemek için: Actions → Sunucu (PHP + MySQL) → Run workflow (main).

Sonraki güncellemeleri `VPS'e yayın` iş akışı da yükleyebilir (bölüm 4). Yayın, sunucudaki `config/config.php`, `config/kurulum-*.php`, `config/firebase*` ve mağaza anahtarı (`config/apple-iap*`, `config/play-hizmet*`) dosyalarına dokunmaz.

### 1.3 nginx ek dosyası

Özel klasörleri nginx düzeyinde de kapatın. Hestia `conf/` klasörüne yalnızca root yazabildiği için bu komutları root olarak (veya `sudo` ile) çalıştırın:

```bash
cp /home/KULLANICI/web/ailemnerede.balkay.net/public_html/deploy/hestia-nginx.conf /home/KULLANICI/conf/web/ailemnerede.balkay.net/nginx.ssl.conf_ailemnerede
```

```bash
cp /home/KULLANICI/web/ailemnerede.balkay.net/public_html/deploy/hestia-nginx.conf /home/KULLANICI/conf/web/ailemnerede.balkay.net/nginx.conf_ailemnerede
```

```bash
v-restart-web
```

Hestia bu dosyaları alan adının nginx yapılandırmasına kendisi ekler ve panelden yapılan değişikliklerde korur. Alan adının web şablonu PHP-FPM'li `default` olmalı: bütün istekler `index.php` üzerinden yönlenir.

### 1.4 Kurulum sihirbazı

Kurulum bir anahtar ister; anahtarı yalnızca SSH erişimi olan siz üretebilirsiniz. Böylece siteyi sizden önce bulan biri kurulumu ele geçiremez.

```bash
cd /home/KULLANICI/web/ailemnerede.balkay.net/public_html
php setup.php anahtar
```

Komutu Hestia kullanıcısıyla çalıştırın; root iseniz `sudo -u KULLANICI php setup.php anahtar`. Root'un yazdığı anahtar dosyasını PHP okuyamaz.

Komut 24 karakterlik bir anahtar yazar, 2 saat geçerlidir. Sonra tarayıcıda `https://ailemnerede.com.tr/setup.php` adresini açın:

1. **Anahtar:** az önceki anahtar.
2. **Denetim:** PHP sürümü, eklentiler ve `config/` klasörüne yazma izni denetlenir.
3. **MySQL:** 1.1'deki bilgiler. Bağlantı denenir, sonra `config/config.php` yazılır.
4. **Tablolar:** migration'lar uygulanır.
5. **Site:** adres, veri sorumlusu (KVKK metinlerinde görünür), iletişim e-postası, e-posta gönderimi.
6. **Yönetici:** yönetim paneline girecek ilk hesap ve şifresi. İki aşamalı doğrulama (önerilir) seçilirse bir otpauth adresi gösterilir; doğrulama uygulamanıza ekleyip ürettiği kodu girersiniz. Aynı ekranda panele erişebilecek IP adreslerini de verebilirsiniz (boş bırakılırsa her yerden, ör. `85.105.0.0/16, 1.2.3.4`). Listedeki adresler dışından `/yonetim` 404 verir.
7. **Güvenlik:** sunucu kendi adresine `src/`, `config/`, `database/`, `cron/` altındaki dosyalar için istek atar ve hepsinin kapalı olduğunu doğrular. Biri açıksa 1.3'teki nginx dosyasını gösterir.

Bitirme ekranı cron satırını ve nginx komutunu sizin yollarınızla yazar.

Bitince sihirbaz kilitlenir (`config/kurulum-kilidi.php`) ve anahtar silinir. Kilitli `setup.php` yalnızca "Kurulum tamamlanmış" der; isterseniz silebilirsiniz (otomatik yayın yeniden koyar, yine kilitli kalır). Yeniden kurmak için kilit dosyasını SSH ile silmeniz gerekir.

Kontrol: `https://ailemnerede.com.tr/api/v1/health` adresi `{"ok":true,...}` döndürmeli.

### 1.5 Yönetim paneli

`https://ailemnerede.com.tr/yonetim` adresinden girilir. Panelde kullanıcılar, Pro'ya geçenler, site ziyaretçileri (tekil/toplam, insan/bot ayrımı), özellik bayrakları ve yönetici hesapları bulunur.

Panelde **konum görüntüleme yoktur**. Kullanıcıların konumu ve konum geçmişi yalnızca kendilerinin ve çemberlerinindir; panel bu tablolara hiç sorgu atmaz. Panelden yapılan her işlem (giriş, askıya alma, silme, ayar değişikliği) kayıt altındadır: **Yöneticiler** > İşlem günlüğü.

Yeni yönetici eklemek, şifre değiştirmek ve iki adımlı doğrulamayı açmak için: panel > **Yöneticiler**. IP listesini sonradan değiştirmek için `config/config.php` > `admin.allowed_ips`.

### 1.6 Cron

KVKK gereği eski konum geçmişi (30 gün), akış kayıtları (90 gün) ve ziyaret istatistikleri (400 gün) her gece silinir; ziyaretçi sayımında kullanılan günlük anahtar da gün bitince silinir. Yönetim paneli işlem günlüğü 730 gün tutulur, süresi dolan yönetici oturumları da silinir. Hestia > **Cron** > İş ekle:

| Dakika | Saat | Gün | Ay | Haftanın günü | Komut |
|---|---|---|---|---|---|
| 15 | 3 | * | * | * | `php /home/KULLANICI/web/ailemnerede.balkay.net/public_html/cron/temizlik.php` |
| 7 | * | * | * | * | `php /home/KULLANICI/web/ailemnerede.balkay.net/public_html/cron/abonelik.php` (yalnızca Pro satışı açıksa; [TAM-PAKET.md](TAM-PAKET.md)) |
| * | * | * | * | * | `php /home/KULLANICI/web/ailemnerede.balkay.net/public_html/cron/deprem.php` (afet modu: AFAD depremleri, her dakika) |
| 40 | 4 | * | * | 1 | `php /home/KULLANICI/web/ailemnerede.balkay.net/public_html/cron/toplanma_aktar.php izmir` (toplanma alanları, haftalık) |

Kurulum sihirbazının son ekranı ilk satırı sizin yollarınızla yazar. Süreler `config.php` içindeki `retention` bölümünden değiştirilebilir. Pro paketteki çemberlerin üyelerinin konum geçmişi ve yolculukları 90 gün tutulur.

**Afet modu (`deprem.php`).** AFAD Deprem Dairesi Başkanlığı'nın deprem servisini dakikada 3 kez (20 saniye arayla) sorgular, depremleri kaydeder ve yönetim panelinde `afet_modu` bayrağı açıksa etki alanındaki ailelere "İyi misin?" sorar. Bayrak kapalıyken de depremler kaydedilir (son depremler listesi için), kontrol açılmaz. Önceki çalışma sürüyorsa yenisi atlanır; AFAD'a ulaşılamazsa sessizce sonraki tura bırakır ve PHP hata günlüğüne yazar. Çıktı yalnızca bir aileye soru gidince ya da kontrol kapanınca yazılır. AFAD adresi `config.php` > `disaster.afad_url`, etki alanı eşiği `disaster.min_magnitude` (varsayılan 4.5, yalnızca yükseltilebilir).

- Kurmadan önce deneyin (hiçbir şey yazmaz, ne yapacağını basar): `php cron/deprem.php --deneme -v`
- Kayıtlı tek olayı yeniden işlemek: `php cron/deprem.php --olay=<AFAD eventID>`
- İlk çalıştırma son 7 günün depremlerini kaydeder; 30 dakikadan eski depremler için kimseye soru gitmez.
- Her tur en az son 2,5 saatin depremlerini çeker: AFAD'ın geç yayımladığı depremler ve sonradan düzelttiği büyüklükler kaçmaz. Kaydedilip işlenemeyen deprem (ör. veritabanı hatası) sonraki turda yeniden işlenir.

**Toplanma alanları (`toplanma_aktar.php`).** İzmir Büyükşehir Belediyesi açık verisini (CC BY 4.0) içe aktarır; ilk kez elle çalıştırın, sonra haftalık yeter. Uygulamada gösterim `toplanma_alanlari` bayrağıyla açılır (lisans ve hukuki kontrolden sonra). Kaynaklar: `php cron/toplanma_aktar.php --liste`; yeni kaynak `src/Services/ToplanmaAlanlari.php` > `KAYNAKLAR`'a eklenir.

`deploy/otomatik-guncelle.sh` (bölüm 4.1) yalnızca paketi kurar ve migration'ları uygular; cron satırlarını eklemez. Yukarıdaki satırları Hestia > **Cron** bölümüne siz eklersiniz. `deprem.php` satırı eklenmezse afet modu elle başlatma dışında çalışmaz; son depremler listesi de boş kalır.

### 1.7 Dosya izinleri

```bash
chmod 640 /home/KULLANICI/web/ailemnerede.balkay.net/public_html/config/config.php
```

Sihirbaz `config.php` dosyasını zaten `640` izniyle yazar.

### Hestia dışında (nginx/Apache)

Aynı paket her sunucuda çalışır: paketi web köküne açın, `deploy/nginx.conf.example` dosyasını örnek alın (veya Apache'de `AllowOverride All`), sonra 1.4'ten devam edin.

## 2. GitHub Actions ayarları

Depo > Settings > Secrets and variables > Actions.

### Variables (gizli olmayan)

| Ad | Örnek | Varsayılan |
|---|---|---|
| `API_BASE` | `https://ailemnerede.com.tr/api/v1` | aynısı |
| `SITE_BASE` | `https://ailemnerede.com.tr` | aynısı |
| `MAP_STYLE_URL` | `https://harita.ornek.com/styles/liberty` | OpenFreeMap Liberty |
| `MAP_ATTRIBUTION` | `Sağlayıcı · OpenStreetMap katkıcıları` | OpenFreeMap · OpenMapTiles · OpenStreetMap katkıcıları |
| `IOS_RUNNER` | `macos-26` | `macos-latest` (iOS sürümü ve OTA yamaları aynı macOS/Xcode'la derlensin diye sabitlenir, [OTA.md](OTA.md)) |

### Secrets

| Ad | Ne için |
|---|---|
| `VPS_HOST`, `VPS_USER`, `VPS_SSH_KEY`, `VPS_PATH` | Yayın. `VPS_USER` = Hestia kullanıcısı, `VPS_PATH` = `/home/KULLANICI/web/ailemnerede.balkay.net/public_html`. `VPS_SSH_KEY` bu kullanıcıya eklenmiş özel anahtar |
| `VPS_PORT`, `VPS_KNOWN_HOSTS` | İsteğe bağlı. `VPS_KNOWN_HOSTS` için: `ssh-keyscan alanadi` çıktısı |
| `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` | Android sürüm imzası |
| `IOS_CERTIFICATE_P12_BASE64`, `IOS_CERTIFICATE_PASSWORD`, `IOS_PROVISION_PROFILE_BASE64`, `IOS_TEAM_ID` | iOS imzalı IPA |
| `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_API_KEY` | TestFlight'a otomatik gönderim |
| `FIREBASE_API_KEY`, `FIREBASE_IOS_API_KEY`, `FIREBASE_PROJECT_ID`, `FIREBASE_SENDER_ID`, `FIREBASE_ANDROID_APP_ID`, `FIREBASE_IOS_APP_ID` | Bildirimler. İsteğe bağlı: aynı değerler `app/firebase-ayarlari.json`'da da durabilir (gizli değiller); secret tanımlıysa o öncelikli |
| `SHOREBIRD_TOKEN` | Uzaktan küçük güncelleme (OTA, Shorebird API anahtarı). Kurulum ve kullanım: [OTA.md](OTA.md) |

Bir secret tanımlı değilse ilgili adım atlanır, derleme yine çalışır: Android debug anahtarıyla imzalanır, iOS imzasız derlenir, bildirimler yalnızca uygulama açıkken gelir, yayın atlanır, `SHOREBIRD_TOKEN` yoksa düz flutter derlemesi alınır (o sürüme uzaktan yama gönderilemez).

## 3. Firebase (bildirimler)

Uygulama kapalıyken "Okula vardı", SOS gibi bildirimlerin anında gelmesi için Firebase Cloud Messaging gerekir. Firebase olmadan da uygulama çalışır:

- **SOS (Firebase'siz yedek):** Android'de konum paylaşımı açık olan telefon, uygulama kapalı (kaydırılarak kapatılmış) olsa bile arka plan servisiyle çemberdeki etkin SOS'u en geç yaklaşık 1 dakika içinde öğrenir ve alarm sesli yerel bildirim gösterir. Servis her konum gönderiminde ve konum gönderilmese de dakikada bir kendi sunucumuza (`GET /sos/incoming`) sorar; aynı SOS bir kez çalar. iOS'ta bu yalnızca uygulama açıkken ya da arka planda konum güncellerken çalışır. Konum paylaşmayan (yalnızca izleyen) üyelerin telefonunda arka plan servisi olmadığı için Firebase'siz SOS uygulama açılınca görünür.
- **Diğer bildirimler** (varış, ayrılış, pil vb.) Firebase olmadan yalnızca uygulama açıkken (ya da arka planda canlıyken) görünür.
- **Firebase ile** SOS ve diğer bildirimler anında gelir. Yedek yine çalışır: push ile gelen SOS ikinci kez çalmaz.

1. https://console.firebase.google.com adresinde proje oluşturun.
2. Android uygulaması ekleyin: paket adı `net.balkay.ailemnerede`. `google-services.json` dosyasını **indirmenize gerek yok**; içindeki değerleri secrets'a girin ya da `app/firebase-ayarlari.json` dosyasına aynı anahtar adlarıyla yazın (Firebase uygulama ayarları gizli değildir, her uygulama paketinin içinde durur; gizli olan yalnızca 5. adımdaki hizmet hesabı anahtarıdır):
   - `FIREBASE_API_KEY` = `client[0].api_key[0].current_key`
   - `FIREBASE_PROJECT_ID` = `project_info.project_id`
   - `FIREBASE_SENDER_ID` = `project_info.project_number`
   - `FIREBASE_ANDROID_APP_ID` = `client[0].client_info.mobilesdk_app_id`
3. iOS uygulaması ekleyin: paket kimliği `net.balkay.ailemnerede`. `GoogleService-Info.plist` içindeki `GOOGLE_APP_ID` değeri `FIREBASE_IOS_APP_ID`, `API_KEY` değeri `FIREBASE_IOS_API_KEY` olur (Firebase iOS için ayrı anahtar üretir; boş bırakılırsa iOS'ta da `FIREBASE_API_KEY` kullanılır). Değerleri girdikten sonra uygulamayı yeniden derleyin (Actions > Uygulama > Run workflow); yayımdaki sürüme Shorebird yamasıyla da ulaşır (docs/OTA.md).
4. iOS için Firebase > Proje ayarları > Cloud Messaging > APNs kimlik doğrulama anahtarı yükleyin (Apple Developer > Keys > APNs).
5. Proje ayarları > Hizmet hesapları > **Yeni özel anahtar oluştur**. İnen JSON dosyasını sunucuya kurun; dosyayı sunucuya yüklemeniz ya da `config.php`'yi elle değiştirmeniz gerekmez. Sunucuda root olarak:
   ```bash
   ailemnerede-guncelle --firebase-anahtar
   ```
   İstemde JSON dosyasının tüm içeriğini yapıştırıp son `}` satırından sonra Enter'a basın (yapıştırılan metin ekranda görünmez). Komut biçimi denetler, Google'dan bildirim izni olan bir erişim jetonu alarak hesabı dener (hiçbir bildirim gönderilmez) ve `config/firebase-hizmet-hesabi.php` ile `config/firebase.php` dosyalarını yazar (izin 640). Bildirimler bununla açılır; `config.php` değişmez. Google hesabı reddederse hiçbir şey yazılmaz. Anahtar çıktıda, günlükte ve süreç listesinde görünmez; güncellemeler bu dosyalara dokunmaz.
   - Kayıtlı hesabı yeniden dene: `ailemnerede-guncelle --firebase-anahtar --dene`
   - Durum: `ailemnerede-guncelle --durum` ("Firebase hizmet hesabı: var/yok")
   - Güncelleyici bu seçeneği tanımıyorsa (eski kurulum) bölüm 4.1'deki kurulum adımlarını root olarak yeniden çalıştırın; güncelleyici kendini güncellemez.
   - Güncelleyici kurulu değilse sitenin kullanıcısıyla: `cd public_html && php deploy/firebase-kur.php < indirilen.json && rm indirilen.json`

**KVKK notu:** Bildirim metinleri Google ve Apple sunucularından (yurt dışı) geçer. Bu yüzden uygulama push bildirimini yalnızca kullanıcı "Uygulama kapalıyken de bildirim al" seçeneğine açık rıza verdiğinde etkinleştirir (`push_abroad` rızası). Konum verisi bildirimlerle gönderilmez.

## 4. Otomatik yayın

İlk kurulumu bölüm 1'deki gibi elle yapın. Sonraki güncellemeler için iki yol var.

### 4.1 Sunucu kendisi çeker (önerilen)

`main` her güncellendiğinde GitHub Actions paketi `sunucu-son` sürümüne yayımlar (`public_html.zip` + `SURUM.txt`). `server/deploy/otomatik-guncelle.sh` betiği sunucuda 5 dakikada bir bu paketin sürümüne bakar. Yeni sürüm varsa paketi indirir, denetler ve `public_html`'e kopyalar; dosya sahibini Hestia kullanıcısı yapar ve migration'ları uygular. `config/config.php`, kurulum kilidi, Firebase ve mağaza anahtarları, `config/*.json` ve Let's Encrypt klasörü korunur. Sunucuya elle eklenmiş kök dosyalar (doğrulama dosyası gibi) silinmez.

Güncelleyici kendini güncellemez. Sunucuda root olarak çalıştığı için paketle gelen yeni sürümü kendiliğinden kurmaz; böylece GitHub'daki paket değiştirilse bile sunucuda root yetkisi elde edilemez (paketin kodu yalnızca Hestia kullanıcısıyla çalışır). Paketteki güncelleyici kurulu olandan farklıysa günlüğe ve `--durum` çıktısına yazılır. Yenilemek için aşağıdaki kurulum adımlarını root olarak yeniden çalıştırın.

Depo herkese açıksa kurulum (root, bir kez):

```bash
curl -fsSL https://raw.githubusercontent.com/mrbalkay/AilemNerede/main/server/deploy/otomatik-guncelle.sh -o /root/otomatik-guncelle.sh && AN_KULLANICI=balkay bash /root/otomatik-guncelle.sh --kur
```

Depo gizliyse bu adres çalışmaz; aşağıdaki "Gizli depo" adımlarını izleyin.

Varsayılan hedef `/home/$AN_KULLANICI/web/ailemnerede.balkay.net/public_html`'dir; başka bir klasör için `AN_HEDEF=...` verin. `--kur` bu ayarları (ve verildiyse `AN_PHP`, `AN_ANAHTAR_DOSYASI`) zamanlanmış göreve yazar; yeniden `--kur` çalıştırıldığında verilmeyen ayarlar önceki görevden alınır. Sonra:

- Durum: `ailemnerede-guncelle --durum` (kurulu ve GitHub'daki sürüm, anahtar var mı, son günlük satırları; anahtarın kendisi gösterilmez)
- Hemen güncelle: `ailemnerede-guncelle`
- Aynı paketi yeniden kur: `ailemnerede-guncelle --zorla`
- Erişim anahtarını gir ya da yenile: `ailemnerede-guncelle --anahtar` (sil: `--anahtar-sil`)
- Günlük: `/var/log/ailemnerede-guncelle.log`. Zamanlanmış görev ayrıntıyı yalnızca günlüğe yazar; bir hata ilk kez çıktığında cron root'a bir e-posta gönderir, aynı hata tekrarlandıkça yeniden göndermez.
- Kapat: `ailemnerede-guncelle --kaldir`
- Apple In-App Purchase anahtarını kur ya da yenile: `ailemnerede-guncelle --apple-anahtar` (bölüm 4.3)
- Firebase hizmet hesabını kur ya da yenile: `ailemnerede-guncelle --firebase-anahtar` (bölüm 3)
- Mağaza bayrağını aç/kapat: `ailemnerede-guncelle --ozellik premium ac` (bölüm 4.3)

#### Gizli depo

Depo gizliyse paket herkese açık adresten inmez (404). Sunucu, yalnızca bu depoyu okuyabilen bir GitHub erişim anahtarıyla GitHub API'sinden indirir. Anahtar `/etc/ailemnerede-guncelle.anahtar` dosyasında durur (izin 600, yalnızca root okur); ekranda, günlükte ve süreç listesinde görünmez.

1. GitHub > **Settings** > **Developer settings** > **Personal access tokens** > **Fine-grained tokens** > **Generate new token**:
   - **Repository access:** Only select repositories > `mrbalkay/AilemNerede`
   - **Permissions:** Repository permissions > **Contents** > **Read-only** (başka izin vermeyin)
   - **Expiration:** en çok 1 yıl seçilebilir; bitiş tarihinden önce yenilemek için takviminize hatırlatma koyun.
2. Sunucuda root olarak; ilk kurulum da, güncelleyiciyi yenilemek de aynıdır. Önce **yalnızca bu satırı** yapıştırıp çalıştırın. Anahtarı görünmeden okur: `GitHub anahtarı:` isteminde anahtarı yapıştırıp Enter'a basın.

```bash
read -rsp 'GitHub anahtarı: ' T; echo
```

3. Sonra bu bloğu yapıştırın. Adımlar `&&` ile bağlıdır: indirme başarısız olursa (yanlış anahtar, izin eksik, bağlantı) eski bir betik çalıştırılmaz, sonraki adımlar hiç çalışmaz.

```bash
[ -n "$T" ] && rm -f /root/otomatik-guncelle.sh \
  && printf 'header = "Authorization: Bearer %s"\n' "$T" | curl -fsSL -K - -H 'Accept: application/vnd.github.raw' -H 'X-GitHub-Api-Version: 2022-11-28' -o /root/otomatik-guncelle.sh 'https://api.github.com/repos/mrbalkay/AilemNerede/contents/server/deploy/otomatik-guncelle.sh?ref=main' \
  && printf '%s\n' "$T" | bash /root/otomatik-guncelle.sh --anahtar \
  && AN_KULLANICI=balkay bash /root/otomatik-guncelle.sh --kur; unset T
```

Hiçbir şey olmazsa ya da `curl: (22) ... 401/404` görürseniz anahtar yanlış, süresi dolmuş ya da bu depoda Contents okuma izni yok demektir; yeni anahtarla 2. adımdan başlayın. Anahtarı asla komut istemine (`#` işaretinin yanına) yapıştırmayın: komut olarak çalışır ve kabuk geçmişine (`~/.bash_history`) yazılır. Yanlışlıkla yaptıysanız `history -c` çalıştırın, `~/.bash_history` dosyasından o satırı silin ve anahtarı GitHub'da iptal edip yenisini üretin.

Anahtar komut satırına yazılmaz (sunucudaki diğer kullanıcılar süreç listesini görebilir): curl'e standart girdiden verilir. `--anahtar` anahtarı önce dener, GitHub kabul ederse kaydeder; reddederse (401/403/404) kaydetmez ve önceki anahtar yerinde kalır. `--kur` aynı dosyayı kullanır.

Anahtarın süresi dolarsa ya da silinirse güncelleyici günlüğe açık bir hata yazar ("GitHub erişim anahtarı kabul edilmedi", HTTP 401/403/404). Yeni anahtar üretip `ailemnerede-guncelle --anahtar` çalıştırın (anahtarı görünmeden sorar).

### 4.2 GitHub Actions gönderir (SSH)

1. Hestia > Kullanıcı > düzenle: **SSH erişimi** `bash` olsun.
2. Bilgisayarınızda yalnızca yayın için bir anahtar çifti üretin, açık anahtarı Hestia kullanıcısının `~/.ssh/authorized_keys` dosyasına ekleyin (Hestia > Kullanıcı > SSH anahtarları).
3. `VPS_*` secrets'ını girin (bölüm 2), özel anahtar `VPS_SSH_KEY` olur.
4. Actions > `VPS'e yayın` > Run workflow. Ya da `main` dalına gönderin.

Yayın; web uygulamasını derler, `public_html` paketini üretir, `rsync` ile yükler ve yeni migration'ları uygular. `config/config.php`, kurulum kilidi, Firebase ve mağaza anahtarları sunucuda kalır. Kurulum sihirbazı henüz çalıştırılmadıysa migration adımı atlanır.

### 4.3 Apple abonelik anahtarı ve mağaza bayrakları (SSH)

Pro aboneliğinin Apple satın alımları sunucuda App Store Server API ile doğrulanır. Anahtar PHP dosyası elle düzenlenmeden tek komutla kurulur.

1. App Store Connect > **Kullanıcılar ve Erişim** (Users and Access) > **Entegrasyonlar** (Integrations) > **In-App Purchase** > **+** ile anahtar oluşturun. TestFlight'a yükleme için kullanılan App Store Connect API anahtarı (Team Keys) bu iş için geçmez.
2. Sayfanın üstündeki **Issuer ID**'yi ve anahtarın 10 karakterlik **Key ID**'sini not edin, `.p8` dosyasını indirin. Apple bu dosyayı **yalnızca bir kez** indirtir; güvenli bir yerde saklayın.
3. Sunucuda root olarak:
   ```bash
   ailemnerede-guncelle --apple-anahtar
   ```
   Issuer ID, Key ID ve `.p8` içeriğini sorar (`.p8` yapıştırılırken görünmez; `-----END PRIVATE KEY-----` satırından sonra Enter). Biçimleri denetler, anahtarı Apple'da dener, `config/apple-iap.php` ve `config/apple-iap-anahtari-KEYID.php` dosyalarını sitenin kullanıcısıyla (PHP-FPM okuyabilsin diye) 640 izinle yazar. `config.php` değişmez; güncellemeler ve `VPS'e yayın` bu dosyalara dokunmaz. Apple anahtarı reddederse (HTTP 401) kaydedilmez ve nedenleri sıralanır.
4. Kayıtlı anahtarı yeniden denemek: `ailemnerede-guncelle --apple-anahtar --dene`. Var mı: `ailemnerede-guncelle --durum` (`Apple IAP anahtarı: var/yok`; anahtar gösterilmez).

Ayrıntı ve sonraki adımlar: [TAM-PAKET.md](TAM-PAKET.md) > "Pro ve Gold aboneliğini açma".

Mağaza bayrakları yönetim paneli dışında SSH'tan da açılıp kapatılabilir; sitenin veritabanı ayarları kullanılır, değişiklik yönetim paneli işlem günlüğüne yazılır (IP yerine `SSH`):

```bash
ailemnerede-guncelle --ozellik                  # premium, gold_sale, crash_detection durumları
ailemnerede-guncelle --ozellik premium ac       # ya da: kapat
```

Yalnızca bu üç bayrak değiştirilebilir; `gold_sale`, `crash_detection` açık değilken açılmaz. Güncelleyici kurulu değilse sitenin kullanıcısıyla `php deploy/apple-iap-kur.php` ve `php deploy/ozellik.php premium ac` aynı işi yapar.

## 5. Uygulama imzalama

### Android

```bash
keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
base64 -w0 upload-keystore.jks   # çıktıyı ANDROID_KEYSTORE_BASE64 secret'ına girin
```

Bu anahtarı ve şifresini güvenli bir yerde yedekleyin. Play Console'da **Play App Signing** açık olsun; Play'in imza sertifikası SHA-256 değerini `config.php` > `mobile.android_sha256_fingerprints` içine girin (`/.well-known/assetlinks.json` bu değerle üretilir; davet bağlantılarının doğrudan uygulamada açılması için gereken altyapıdır. Şu an davet sayfası kodu gösterir, kullanıcı kodu uygulamada girer).

### iOS

Apple Developer hesabı gerekir (yıllık ücretli).

İki imza yolu var. **Önerilen: Apple bulut imzası.** Sertifika (.p12) ve profil gerekmez; anahtarı Apple tutar.

1. Certificates, Identifiers & Profiles > **Identifiers** > **+** > App IDs > App. Description `Ailem Nerede`, Bundle ID **Explicit** `net.balkay.ailemnerede`. Capabilities: **Push Notifications** işaretli.
2. App Store Connect > Uygulamalar > **+** > Yeni uygulama: platform iOS, ad `Ailem Nerede?`, birincil dil Türkçe, Bundle ID listeden `net.balkay.ailemnerede`, SKU `ailemnerede-ios`, kullanıcı erişimi Full Access.
3. App Store Connect > Kullanıcılar ve Erişim > Entegrasyonlar > App Store Connect API > anahtar oluşturun, rol **Admin** (bulut imzası bunu ister).
4. Secrets: `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_API_KEY` (.p8 dosyasının tüm içeriği), `IOS_TEAM_ID` (Developer sayfasında adınızın yanındaki 10 karakter).

Bu dört secret varsa her derleme bulut imzasıyla IPA üretir ve TestFlight'a yükler. `.p12` secret'ları da girilirse onlar kullanılır.

**Elle imza (.p12):** Mac'te Anahtar Zinciri'nden dışa aktarılabilen bir dağıtım sertifikanız varsa:

1. Certificates > **Apple Distribution** sertifikası oluşturun, Anahtar Zinciri'nden `.p12` olarak dışa aktarın.
2. Identifiers > `net.balkay.ailemnerede` (Push Notifications yeteneği açık).
3. Profiles > **App Store** dağıtım profili.
4. Secrets:
   ```bash
   base64 -i dagitim.p12 | pbcopy             # IOS_CERTIFICATE_P12_BASE64
   base64 -i AilemNerede.mobileprovision | pbcopy  # IOS_PROVISION_PROFILE_BASE64
   ```
   `IOS_CERTIFICATE_PASSWORD` (p12 şifresi), `IOS_TEAM_ID` (10 karakter).

İmzalı IPA, Actions çalıştırmasının `ios` artifact'ında olur.

### TestFlight'a otomatik gönderim

1. App Store Connect > Uygulamalar > **+** > Yeni uygulama: paket kimliği `net.balkay.ailemnerede`.
2. App Store Connect > Kullanıcılar ve Erişim > Entegrasyonlar > **App Store Connect API** > anahtar oluşturun (rol: App Manager). `.p8` dosyası yalnızca bir kez indirilebilir.
3. Secrets:
   - `APP_STORE_CONNECT_ISSUER_ID`: sayfanın üstündeki Issuer ID
   - `APP_STORE_CONNECT_KEY_ID`: anahtarın Key ID değeri
   - `APP_STORE_CONNECT_API_KEY`: `.p8` dosyasının içeriği (BEGIN/END satırlarıyla birlikte)

Bu secrets ve iOS imza secrets'ı tanımlıysa her derleme TestFlight'a yüklenir. Apple'ın işlemesi 10-30 dakika sürer, sonra TestFlight uygulamasında görünür. Derleme numarası her çalıştırmada artar.

## 6. Harita sağlayıcısı

Uygulama MapLibre vektör haritası kullanır: harita eğilip döndürülebilir, binalar 3B görünür. Varsayılan stil [OpenFreeMap](https://openfreemap.org) Liberty'dir. Anahtar, kayıt ve çerez gerektirmez, istek sınırı yoktur. İşleten Hyperknot Software Kft. (Macaristan); [gizlilik politikasına](https://openfreemap.org/privacy/) göre erişim kayıtlarında IP adresi tutulmaz.

Uygulama stili açılışta indirir ve etiketleri Türkçe ada çevirir, binaları uygulamanın tonuna boyar. Stil indirilemezse olduğu gibi kullanılır.

Web sürümü harita kütüphanesini (maplibre-gl-js) unpkg.com'dan yükler. Telefon uygulamaları bunu yapmaz, kütüphane uygulamanın içindedir.

Başka bir sağlayıcıya ya da kendi sunucunuza geçmek için:

- **Kendi harita sunucunuz** (VPS'te, ör. OpenFreeMap'in açık kaynak kurulumu ya da Türkiye kesitiyle bir PMTiles dosyası): harita istekleri de sizde kalır, KVKK açısından en temiz yol.
- **Ücretli sağlayıcı** (MapTiler, Stadia Maps vb.): MapLibre uyumlu bir stil adresi verir.

Seçiminizi `MAP_STYLE_URL`, `MAP_ATTRIBUTION` değişkenlerine ve `config.php` > `legal.map_provider` alanına girin. Bu alan aydınlatma metninde görünür; eski kurulumlarda kalan "OpenStreetMap Vakfı" değeri kendiliğinden OpenFreeMap olarak yazılır.

## 7. Sürüm çıkarma

`app/pubspec.yaml` içindeki `version` değerini artırın, sonra:

```bash
git tag v1.0.0
git push origin v1.0.0
```

Uygulama iş akışı APK, AAB, IPA ve web paketini bir GitHub sürümüne ekler. Derleme numarası çalıştırma numarasıdır, her derlemede artar.
