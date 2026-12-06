# Kurulum

Bu belge sunucuyu VPS'e kurmayı, uygulamanın GitHub Actions'ta derlenmesini ve mağazalara hazırlanmasını anlatır.

## 1. VPS

Gerekenler:

- PHP 8.1 veya üstü, eklentiler: `pdo_mysql`, `curl`, `openssl`, `mbstring`, PHP-FPM (önerilen) veya Apache mod_php
- MySQL 8 (veya MariaDB 10.6+)
- nginx (veya `mod_rewrite` açık Apache)
- HTTPS sertifikası (Let's Encrypt)

Ubuntu örneği:

```bash
sudo apt install nginx mysql-server php8.3-fpm php8.3-mysql php8.3-curl php8.3-mbstring certbot python3-certbot-nginx rsync
```

### Dizin yapısı

Sunucu kodu `/var/www/ailemnerede/server` altına konur. Web kökü `public` klasörüdür:

```
/var/www/ailemnerede/server/
├── config/config.php        (sizin oluşturacağınız, git'te yok)
├── config/firebase-service-account.json  (isteğe bağlı, git'te yok)
├── public/                  (web kökü)
│   └── app/                 (Flutter web, yayın iş akışı koyar)
├── src/  database/  cron/
```

İlk kurulumda dosyaları GitHub Actions'taki `VPS'e yayın` iş akışı gönderir (bölüm 4). Elle kurmak isterseniz depoyu klonlayıp `server/` klasörünü bu konuma kopyalayın.

### MySQL

```sql
CREATE DATABASE ailemnerede CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER 'ailemnerede'@'localhost' IDENTIFIED BY 'guclu-bir-sifre';
GRANT ALL PRIVILEGES ON ailemnerede.* TO 'ailemnerede'@'localhost';
```

### config.php

```bash
cd /var/www/ailemnerede/server
cp config/config.example.php config/config.php
nano config/config.php
```

Doldurulması gerekenler:

| Anahtar | Açıklama |
|---|---|
| `db.*` | Veritabanı bağlantısı |
| `mail.*` | Şifre sıfırlama e-postaları için SMTP. Boş bırakılırsa PHP `mail()` kullanılır |
| `legal.controller_name`, `controller_address`, `contact_email` | KVKK aydınlatma metninde görünen veri sorumlusu bilgileri |
| `legal.map_provider` | Harita görüntülerini aldığınız sağlayıcı (bölüm 6) |
| `mobile.android_sha256_fingerprints` | Play Console > Uygulama bütünlüğü > Uygulama imzalama anahtarı sertifikası SHA-256 |
| `mobile.ios_team_id` | Apple Developer Team ID |
| `mobile.play_store_url`, `app_store_url` | Mağaza bağlantıları yayınlandıktan sonra |
| `fcm.enabled` | Firebase kurulduktan sonra `true` (bölüm 3) |

Sonra şemayı kurun:

```bash
php database/migrate.php
```

Her yayında bu komut yeni migration'ları uygular; yayın iş akışı bunu kendisi çalıştırır.

### nginx

`server/deploy/nginx.conf.example` dosyasını `/etc/nginx/sites-available/ailemnerede.balkay.net` olarak kopyalayın, PHP-FPM soket yolunu kontrol edin:

```bash
sudo ln -s /etc/nginx/sites-available/ailemnerede.balkay.net /etc/nginx/sites-enabled/
sudo certbot --nginx -d ailemnerede.balkay.net
sudo nginx -t && sudo systemctl reload nginx
```

Apache kullanıyorsanız `DocumentRoot` değerini `server/public` yapın ve `AllowOverride All` verin; `public/.htaccess` gerekli kuralları içerir.

Kontrol: `https://ailemnerede.balkay.net/api/v1/health` adresi `{"ok":true,...}` döndürmeli.

### Cron

KVKK gereği eski konum geçmişi (30 gün) ve akış kayıtları (90 gün) her gece silinir:

```bash
sudo crontab -u www-data -e
15 3 * * * php /var/www/ailemnerede/server/cron/temizlik.php >> /var/log/ailemnerede-temizlik.log 2>&1
```

Süreler `config.php` içindeki `retention` bölümünden değiştirilebilir.

### Dosya izinleri

```bash
sudo chown -R deploy:www-data /var/www/ailemnerede
sudo chmod 640 /var/www/ailemnerede/server/config/config.php
```

`deploy`, GitHub Actions'ın SSH ile bağlandığı kullanıcıdır.

## 2. GitHub Actions ayarları

Depo > Settings > Secrets and variables > Actions.

### Variables (gizli olmayan)

| Ad | Örnek | Varsayılan |
|---|---|---|
| `API_BASE` | `https://ailemnerede.balkay.net/api/v1` | aynısı |
| `SITE_BASE` | `https://ailemnerede.balkay.net` | aynısı |
| `TILE_URL` | `https://tiles.ornek.com/{z}/{x}/{y}.png` | OpenStreetMap |
| `TILE_ATTRIBUTION` | `© Sağlayıcı` | OpenStreetMap katkıcıları |

### Secrets

| Ad | Ne için |
|---|---|
| `VPS_HOST`, `VPS_USER`, `VPS_SSH_KEY`, `VPS_PATH` | Yayın. `VPS_PATH` = `/var/www/ailemnerede/server`. `VPS_SSH_KEY` bu kullanıcıya eklenmiş özel anahtar |
| `VPS_PORT`, `VPS_KNOWN_HOSTS` | İsteğe bağlı. `VPS_KNOWN_HOSTS` için: `ssh-keyscan alanadi` çıktısı |
| `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` | Android sürüm imzası |
| `IOS_CERTIFICATE_P12_BASE64`, `IOS_CERTIFICATE_PASSWORD`, `IOS_PROVISION_PROFILE_BASE64`, `IOS_TEAM_ID` | iOS imzalı IPA |
| `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_API_KEY` | TestFlight'a otomatik gönderim |
| `FIREBASE_API_KEY`, `FIREBASE_PROJECT_ID`, `FIREBASE_SENDER_ID`, `FIREBASE_ANDROID_APP_ID`, `FIREBASE_IOS_APP_ID` | Bildirimler |

Bir secret tanımlı değilse ilgili adım atlanır, derleme yine çalışır: Android debug anahtarıyla imzalanır, iOS imzasız derlenir, bildirimler yalnızca uygulama açıkken gelir, yayın atlanır.

## 3. Firebase (bildirimler)

Uygulama kapalıyken "Okula vardı", SOS gibi bildirimlerin gelmesi için Firebase Cloud Messaging gerekir. Firebase olmadan da uygulama çalışır; bildirimler uygulama açıkken görünür.

1. https://console.firebase.google.com adresinde proje oluşturun.
2. Android uygulaması ekleyin: paket adı `net.balkay.ailemnerede`. `google-services.json` dosyasını **indirmenize gerek yok**; içindeki değerleri secrets'a girin:
   - `FIREBASE_API_KEY` = `client[0].api_key[0].current_key`
   - `FIREBASE_PROJECT_ID` = `project_info.project_id`
   - `FIREBASE_SENDER_ID` = `project_info.project_number`
   - `FIREBASE_ANDROID_APP_ID` = `client[0].client_info.mobilesdk_app_id`
3. iOS uygulaması ekleyin: paket kimliği `net.balkay.ailemnerede`. `GoogleService-Info.plist` içindeki `GOOGLE_APP_ID` değerini `FIREBASE_IOS_APP_ID` secret'ına girin.
4. iOS için Firebase > Proje ayarları > Cloud Messaging > APNs kimlik doğrulama anahtarı yükleyin (Apple Developer > Keys > APNs).
5. Proje ayarları > Hizmet hesapları > Yeni özel anahtar oluştur. İnen JSON dosyasını VPS'te `server/config/firebase-service-account.json` olarak kaydedin (`chmod 640`), `config.php` içinde `fcm.enabled` değerini `true` yapın.

**KVKK notu:** Bildirim metinleri Google ve Apple sunucularından (yurt dışı) geçer. Bu yüzden uygulama push bildirimini yalnızca kullanıcı "Uygulama kapalıyken de bildirim al" seçeneğine açık rıza verdiğinde etkinleştirir (`push_abroad` rızası). Konum verisi bildirimlerle gönderilmez.

## 4. İlk yayın

1. VPS'te `deploy` kullanıcısı oluşturun, GitHub Actions için bir SSH anahtar çifti üretin, açık anahtarı `~deploy/.ssh/authorized_keys` dosyasına ekleyin.
2. `/var/www/ailemnerede/server` klasörünü oluşturup `config/config.php` dosyasını yerleştirin.
3. `VPS_*` secrets'ını girin.
4. Actions > `VPS'e yayın` > Run workflow. Ya da `main` dalına gönderin.

Yayın iş akışı `config/config.php` ve `config/*.json` dosyalarına dokunmaz.

## 5. Uygulama imzalama

### Android

```bash
keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
base64 -w0 upload-keystore.jks   # çıktıyı ANDROID_KEYSTORE_BASE64 secret'ına girin
```

Bu anahtarı ve şifresini güvenli bir yerde yedekleyin. Play Console'da **Play App Signing** açık olsun; Play'in imza sertifikası SHA-256 değerini `config.php` > `mobile.android_sha256_fingerprints` içine girin (`/.well-known/assetlinks.json` bu değerle üretilir; davet bağlantılarının doğrudan uygulamada açılması için gereken altyapıdır. Şu an davet sayfası kodu gösterir, kullanıcı kodu uygulamada girer).

### iOS

Apple Developer hesabı gerekir (yıllık ücretli).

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

Uygulama varsayılan olarak OpenStreetMap'in ücretsiz tile sunucusunu kullanır. Bu sunucunun [kullanım politikası](https://operations.osmfoundation.org/policies/tiles/) yoğun uygulama trafiğine izin vermez. Yayından önce şunlardan birini seçin:

- **Kendi tile sunucunuz** (VPS'te, ör. OpenStreetMap verisiyle tileserver-gl): veri tamamen sizde kalır, KVKK açısından en temiz yol.
- **Ücretli sağlayıcı** (MapTiler, Stadia Maps, Thunderforest vb.).

Seçiminizi `TILE_URL`, `TILE_ATTRIBUTION` değişkenlerine ve `config.php` > `legal.map_provider` alanına girin.

## 7. Sürüm çıkarma

`app/pubspec.yaml` içindeki `version` değerini artırın, sonra:

```bash
git tag v1.0.0
git push origin v1.0.0
```

Uygulama iş akışı APK, AAB, IPA ve web paketini bir GitHub sürümüne ekler. Derleme numarası çalıştırma numarasıdır, her derlemede artar.
