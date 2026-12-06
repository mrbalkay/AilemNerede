# Kurulum sihirbazı ve yönetim paneli uygulama planı

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Hestia'da tüm dosyaları `public_html` altında çalışan, `setup.php` ile kurulan ve `/yonetim` panelinden izlenen bir sunucu.

**Architecture:** Tek ön denetleyici (`index.php`) tüm dinamik istekleri yönlendirir; özel klasörler web'den çıktı vermeyecek biçimde sertleştirilir. Yönetim paneli ve kurulum sihirbazı mevcut `AilemNerede\` PHP koduyla aynı yapıda sunucuda üretilen sayfalardır; grafikler PHP'de üretilen satır içi SVG'dir.

**Tech Stack:** PHP 8.1+ (Composer yok), MySQL 8, PDO; testler `php -S` + curl ile uçtan uca.

**Spec:** `docs/superpowers/specs/2026-12-06-kurulum-ve-yonetim-design.md`

## Global Constraints

- Tüm dosyalar `public_html` altında; kod hem depo yerleşiminde (`server/public` + `server/src`) hem düz pakette (`public_html/src`) çalışmalı.
- Yönetim panelinde konum, yer, konum geçmişi, sohbet içeriği **hiçbir yanıtta** bulunmaz. `locations`, `last_locations`, `places`, `place_presence`, `messages`, `trips`, `crash_events` tablolarından yönetim kodu SELECT yapmaz.
- IP adresi `visits` tablosuna veya herhangi bir ziyaretçi tablosuna yazılmaz; yalnızca `admin_audit.ip` yönetici IP'sini tutar.
- Çerez yalnızca yönetici oturumu (`__Host-an_yonetim`) ve kurulum oturumu için; ziyaretçi sayımı çerezsiz.
- Dış kaynak yok: CDN, harici font, harici JS yok. Yönetim sayfalarında CSP `default-src 'self'`.
- Kullanıcıya görünen tüm metinler Türkçe; site paleti (`--deniz #0B4F4A`, `--turkuaz #17A398`, `--simit #F6C445`, `--sos #E5484D`).
- Yönetici şifresi en az 12 karakter; oturum 12 saat hareketsizlikte biter; giriş sınırı IP başına 15 dakikada 10, kullanıcı adı başına 15 dakikada 5.
- Kurulum anahtarı 2 saat geçerli. Ziyaret ham kayıtları ve `user_activity_days` 400 gün saklanır; günlük tuz gün bitince silinir.
- Repo dosyalarına "Hazırlayan" satırı eklenmez.

## Review Focus

1. Kurulum yarıda kalırsa (ör. MySQL adımından sonra tarayıcı kapanır) sihirbaz aynı anahtarla kaldığı yerden devam edebilmeli, `config.php` yarım yazılmamalı. → Görev 5'e test: "anahtarla ikinci oturum MySQL adımını atlayıp tablolar adımına gelir".
2. Askıya alınan kullanıcının mobil uygulaması açık oturumla API'ye istek atar: 401 değil açıklayıcı 403 `account_suspended` almalı, oturumları silinmiş olmalı. → Görev 3 testi.
3. Türkçe karakterli arama (`Ayşe`, `ŞİMŞEK`) ve e-posta büyük/küçük harf: kullanıcı listesi bulmalı. → Görev 7'ye test `kullanici_arama_turkce`.
4. Bot olmayan ama JS kapalı gerçek ziyaretçi "olası bot" sayılır; bu, ziyaretçi sayfasında ayrı bir satır olarak görünmeli ve insan sayısına karışmamalı. → Görev 4 testi.
5. Yönetici sayfası çıktılarında kullanıcının girdiği ad/e-posta HTML kaçışından geçmeli (`<script>` adlı kullanıcı). → Görev 7'ye test `xss_kacis`.

---

## Dosya yerleşimi

```
server/
├── public/
│   ├── index.php              ön denetleyici (yeniden yazılır)
│   ├── setup.php              kurulum sihirbazı (yeni)
│   ├── .htaccess              her şeyi index.php'ye yönlendirir
│   └── assets/yonetim.css     yönetim stili (yeni), assets/z.js (ziyaret işareti, yeni)
├── src/
│   ├── Site/Router.php        yol → işleyici (yeni)
│   ├── Site/Pages/*.php       mevcut sayfalar buraya taşınır (index, kvkk, gizlilik, kosullar, hesap-silme, davet, well-known)
│   ├── Services/Migrator.php  migration uygulayıcı (yeni)
│   ├── Services/Visits.php    ziyaret kaydı, bot ayrımı (yeni)
│   ├── Services/Accounts.php  hesap silme/askıya alma ortak kodu (yeni; AuthController::deleteMe buradan çağırır)
│   ├── Setup/Wizard.php       sihirbaz adımları (yeni)
│   ├── Setup/ConfigWriter.php config.php üretimi (yeni)
│   ├── Admin/AdminAuth.php    yönetici oturumu, CSRF, TOTP, IP kısıtı (yeni)
│   ├── Admin/Totp.php         RFC 6238 (yeni)
│   ├── Admin/View.php         yönetim düzeni + SVG grafik yardımcıları (yeni)
│   └── Admin/Pages/*.php      Ozet, Kullanicilar, Pro, Ziyaretciler, Ozellikler, Yoneticiler, Giris (yeni)
├── database/migrations/       001_temel.php, 002_tam_paket.php, 003_yonetim.php (SQL döndüren PHP)
├── deploy/paketle.sh, deploy/hestia-nginx.conf
└── tests/api_test.php, tests/yonetim_test.php, tests/dev-router.php
```

`src/`, `config/`, `database/`, `cron/` klasörlerine `.htaccess` (`Require all denied`) eklenir.

---

### Görev 1: Ön denetleyici ve düz yerleşim

**Files:**
- Create: `server/src/Site/Router.php`, `server/src/Site/Pages/` (mevcut sayfaların taşınmış hali), `server/src/.htaccess`, `server/config/.htaccess`, `server/database/.htaccess`, `server/cron/.htaccess`
- Modify: `server/public/index.php`, `server/public/.htaccess`, `server/tests/dev-router.php`, `server/cron/temizlik.php`, `server/database/migrate.php`, `server/deploy/nginx.conf.example`
- Delete: `server/public/{api,davet,gizlilik,hesap-silme,kosullar,kvkk,well-known}.php`
- Migrations: `001_temel.sql` → `001_temel.php`, `002_tam_paket.sql` → `002_tam_paket.php` (içerik `<?php return <<<'SQL' ... SQL;`)
- Test: `server/tests/yonetim_test.php` (yeni, Görev 9'a kadar büyür)

**Interfaces:**
- Produces: `AilemNerede\Site\Router::dispatch(string $method, string $path): void` — yanıtı yazar. Kök bulma: her giriş dosyası `require __DIR__ . (is_dir(__DIR__ . '/src') ? '' : '/..') . '/src/bootstrap.php';`. Sabit `AN_KOK` (`src`'nin üst klasörü) bootstrap'ta tanımlanır.
- Yollar: `/api/*` → `App::run()`; `/` → Pages/index; `/kvkk`, `/gizlilik`, `/kosullar`, `/hesap-silme`; `/davet/{KOD}`; `/.well-known/assetlinks.json|apple-app-site-association`; `/app` ve `/app/*` → `public/app/index.html` (yoksa 404); `/yonetim*` → Görev 6-7; `/z` (POST) → Görev 4; bilinmeyen → 404 sayfası.
- `cron/temizlik.php`, `database/migrate.php`: `PHP_SAPI !== 'cli'` ise 404 ve çık.
- Firebase hizmet hesabı: `fcm.service_account_file` varsayılanı `config/firebase-hizmet-hesabi.php` olur (dosya JSON metnini `return` eder); `Push` dosya `.php` ise `require`, `.json` ise eskisi gibi okur. KURULUM.md'ye dönüştürme komutu: `php -r 'echo "<?php return ".var_export(file_get_contents("indirilen.json"),true).";";' > config/firebase-hizmet-hesabi.php`.

- [ ] **Adım 1: Başarısız testi yaz.** `tests/yonetim_test.php` içinde `ozel_klasorler_cikti_vermez`: düz yerleşimde (testin ilk işi `deploy/paketle.sh` ile `/tmp/an-paket/public_html` üretmek ve `php -S 127.0.0.1:8090 -t /tmp/an-paket/public_html /tmp/an-paket/public_html/index.php` başlatmak) şu yolların her biri 403/404 dönmeli ya da gövdesi boş olmalı: `/src/bootstrap.php`, `/src/Core/Db.php`, `/config/config.example.php`, `/database/migrations/001_temel.php`, `/database/migrate.php`, `/cron/temizlik.php`. `sayfalar_calisir`: `/`, `/kvkk`, `/gizlilik`, `/kosullar`, `/hesap-silme`, `/davet/ABC123` 200 ve `<html` içerir; `/api/v1/health` `{"ok":true}`; `/app/olmayan/yol` web uygulaması kabuğunu (`flutter_bootstrap.js`) döndürür; `/yok-boyle-sayfa` 404.
- [ ] **Adım 2: Testi çalıştır, başarısız olduğunu gör.** `php tests/yonetim_test.php` → paketle.sh yok / sayfalar 404.
- [ ] **Adım 3: Router, sayfa taşıma, migration dönüşümü, CLI korumaları, `.htaccess` dosyaları.** `public/.htaccess`: var olan dosya değilse `index.php`'ye yönlendir. `dev-router.php`: statik dosya varsa `false`, yoksa `index.php`. `Migrator` henüz yok; `migrate.php` migration dosyalarını `require` ile okur.
- [ ] **Adım 4: `deploy/paketle.sh HEDEF [WEB_DERLEME]`.** `server/public/*` → `HEDEF/public_html/`, `src config database cron` → `HEDEF/public_html/`, `config/config.php` ve `tests/` hariç; WEB_DERLEME verilirse `HEDEF/public_html/app/`.
- [ ] **Adım 5: Testleri çalıştır.** `php tests/yonetim_test.php` ve mevcut `php tests/api_test.php` (depo yerleşiminde) → hepsi geçer.
- [ ] **Adım 6: Commit.** `Sunucu: tek ön denetleyici, public_html düz yerleşimi, özel klasör koruması`

### Görev 2: Yönetim şeması ve Migrator

**Files:**
- Create: `server/database/migrations/003_yonetim.php`, `server/src/Services/Migrator.php`
- Modify: `server/database/migrate.php`

**Interfaces:**
- Produces: `Migrator::pending(): string[]`, `Migrator::apply(): string[]` (uygulanan sürümler). `schema_migrations` tablosunu kendisi oluşturur.
- Şema (003): `users.suspended_at DATETIME NULL`; `admin_users(id, username VARCHAR(40) UNIQUE, password_hash, totp_secret VARCHAR(64) NULL, disabled TINYINT(1) DEFAULT 0, last_login_at, created_at)`; `admin_sessions(id, admin_id FK CASCADE, token_hash CHAR(64) UNIQUE, csrf CHAR(64), last_used_at, expires_at, created_at)`; `admin_audit(id, admin_id NULL FK SET NULL, action VARCHAR(60), target VARCHAR(120) NULL, details JSON NULL, ip VARCHAR(45), created_at, KEY(created_at))`; `user_activity_days(user_id FK CASCADE, day DATE, PRIMARY KEY(user_id, day), KEY(day))`; `visits(id, day DATE, created_at, visitor_hash CHAR(64), view_id CHAR(32) UNIQUE, path VARCHAR(255), referrer_host VARCHAR(190) NULL, utm_source VARCHAR(80) NULL, device ENUM('mobil','tablet','masaustu','diger'), browser VARCHAR(40), os VARCHAR(40), bot_name VARCHAR(60) NULL, js_confirmed TINYINT(1) DEFAULT 0, KEY(day), KEY(day, visitor_hash))`; `visit_salts(day DATE PRIMARY KEY, salt CHAR(64))`.

- [ ] **Adım 1: Test.** `yonetim_test.php` → `migrator_idempotent`: boş test veritabanında `php database/migrate.php` iki kez; ikinci çıktı `Veritabanı güncel.`; `SHOW TABLES` yukarıdaki 6 yeni tabloyu içerir.
- [ ] **Adım 2: Çalıştır, başarısız.**
- [ ] **Adım 3: Migration ve Migrator.** `migrate.php` yalnızca `Migrator::apply()` çağırır.
- [ ] **Adım 4: Çalıştır, geçer; `api_test.php` de geçer.**
- [ ] **Adım 5: Commit.** `Veritabanı: yönetim, ziyaret ve aktiflik tabloları`

### Görev 3: Askıya alma ve aktiflik kaydı

**Files:**
- Create: `server/src/Services/Accounts.php`
- Modify: `server/src/Core/Auth.php`, `server/src/Controllers/AuthController.php` (login ve deleteMe), `server/src/Core/HttpException.php`

**Interfaces:**
- Produces: `Accounts::suspend(int $userId): void` (`suspended_at` yazar, tüm `sessions` siler, push jetonlarını boşaltır), `Accounts::unsuspend(int $userId): void`, `Accounts::delete(int $userId): void` (mevcut deleteMe mantığı: yönetici devri + silme). `HttpException::suspended()` → 403 `account_suspended`, mesaj "Hesabın askıya alındı. Destek için: {legal.contact_email}".
- `Auth::authenticate`: kullanıcı askıdaysa `suspended()`; başarılı doğrulamada günde bir kez `INSERT IGNORE INTO user_activity_days`.
- `login`: askıdaki kullanıcıya şifre doğruysa `suspended()`.

- [ ] **Adım 1: Test.** `askiya_alma`: kayıt ol → `Accounts::suspend` (test, `php -r` ile bootstrap'ı yükleyip çağırır) → aynı jetonla `GET /me` 401 (oturum silindi); `POST /auth/login` 403 `account_suspended`; `unsuspend` sonrası giriş 200. `aktiflik_gunluk_tek_satir`: aynı gün 3 istek → `user_activity_days` satır sayısı 1.
- [ ] **Adım 2: Çalıştır, başarısız.**
- [ ] **Adım 3: Uygula.** deleteMe `Accounts::delete` çağırır.
- [ ] **Adım 4: `yonetim_test.php` ve `api_test.php` geçer.**
- [ ] **Adım 5: Commit.** `API: hesap askıya alma ve günlük aktiflik kaydı`

### Görev 4: Ziyaretçi sayımı

**Files:**
- Create: `server/src/Services/Visits.php`, `server/public/assets/z.js`
- Modify: `server/src/Site/Router.php`, `server/src/Site/Layout.php` (sayfa sonuna `<script src="/assets/z.js" data-v="{view_id}" defer>`), `server/public/app` kabuğu için `app/web/index.html` (aynı betik, `data-v` yok → sunucu `/z` isteğinde yeni kayıt açar), `server/cron/temizlik.php`

**Interfaces:**
- Produces: `Visits::record(string $path): ?string` (view_id; DNT/GPC veya `/yonetim`, `/api`, `/z` yolları için null), `Visits::confirm(string $viewId): void`, `Visits::classify(string $ua): array{device:string, browser:string, os:string, bot:?string}`, `Visits::visitorHash(string $ip, string $ua): string` (günün tuzunu `visit_salts`'tan alır, yoksa üretir).
- `POST /z` gövdesi `v=<view_id>` → 204; geçersizse yine 204 (bilgi sızdırmaz). Yalnızca son 30 dakikanın kaydını onaylar.
- Bot imzaları (büyük/küçük harf duyarsız, ilk eşleşen ad): `Googlebot, bingbot, YandexBot, Baiduspider, DuckDuckBot, Applebot, AhrefsBot, SemrushBot, MJ12bot, DotBot, PetalBot, Bytespider, GPTBot, ClaudeBot, CCBot, facebookexternalhit, Twitterbot, LinkedInBot, WhatsApp, TelegramBot, Slackbot, Discordbot, curl, Wget, python-requests, python-urllib, Go-http-client, okhttp, Java/, HeadlessChrome, Lighthouse, UptimeRobot`; ayrıca UA boşsa `bos-ua`.
- Cron: dünden eski `visit_salts` satırlarını siler; 400 günden eski `visits` ve `user_activity_days` satırlarını siler.

- [ ] **Adım 1: Test.** `ziyaret_kaydi`: `/` isteği (UA: masaüstü Chrome) → `visits` 1 satır, `bot_name` NULL, `js_confirmed` 0, sütunlarda IP yok (`SHOW COLUMNS` içinde `ip` yok); dönen HTML'deki `data-v` ile `POST /z` → `js_confirmed` 1. `bot_ayrimi`: UA `Googlebot/2.1` → `bot_name='Googlebot'`; UA `curl/8` → `curl`. `dnt_kayit_yok`: `DNT: 1` başlığıyla istek → satır yok. `ayni_gun_ayni_kisi_tekil`: aynı IP+UA ile 3 sayfa → 3 satır, 1 farklı `visitor_hash`. `tuz_silinir`: dünkü tarihli tuz satırı ekle → cron → satır yok, bugünkü duruyor. `js_yok_olasi_bot`: UA normal, `/z` gönderilmemiş, `created_at` 31 dakika önce → Görev 7'deki sınıflandırma sorgusunda "olası bot".
- [ ] **Adım 2: Çalıştır, başarısız.**
- [ ] **Adım 3: Uygula.** `z.js` 10 satırı geçmesin: `navigator.sendBeacon('/z', new URLSearchParams({v}))`.
- [ ] **Adım 4: Testler geçer.**
- [ ] **Adım 5: Commit.** `Site: çerezsiz ziyaretçi sayımı ve bot ayrımı`

### Görev 5: setup.php kurulum sihirbazı

**Files:**
- Create: `server/public/setup.php`, `server/src/Setup/Wizard.php`, `server/src/Setup/ConfigWriter.php`, `server/deploy/hestia-nginx.conf`
- Modify: `server/src/Core/Config.php` (config.php yoksa da çalışır; `Config::installed(): bool` = `config/kurulum-kilidi.php` var mı)

**Interfaces:**
- CLI: `php setup.php anahtar` → 24 karakterlik anahtar basar, `config/kurulum-anahtari.php` dosyasına `['hash'=>password_hash, 'expires'=>time()+7200]` yazar. Kilitliyse "Kurulum tamamlanmış." der, çıkış kodu 1.
- Web adımları (`?adim=`): `anahtar`, `denetim`, `mysql`, `tablolar`, `site`, `yonetici`, `guvenlik`, `bitti`. Her POST'ta CSRF; oturum `session_name('an_kurulum')`, çerez Secure+HttpOnly+SameSite=Strict. Adım sırası atlanamaz; tamamlanan adımlar oturumda ve diskte (`config.php` varlığı, `Migrator::pending()` boşluğu, `admin_users` sayısı) doğrulanır, böylece yeni oturum kaldığı yerden devam eder.
- `ConfigWriter::write(array $values): void`: `config.php`'yi geçici dosyaya yazıp `rename` eder (yarım dosya olmaz), izin 0640. Değerler `var_export` ile.
- `yonetici` adımı: TOTP seçilirse `Totp::generateSecret()` (Görev 6) ve kod doğrulanmadan kayıt yok. İzinli IP'ler virgülle ayrılmış IP/CIDR; geçersiz girdi reddedilir; kurulumu yapan kişinin mevcut IP'si listede değilse uyarı.
- `guvenlik` adımı: sunucu kendi `app.base_url` adresine curl ile `/src/bootstrap.php`, `/config/config.php`, `/database/migrations/001_temel.php`, `/cron/temizlik.php` ister; herhangi biri 200 ve boş olmayan gövde dönerse adım geçmez, `deploy/hestia-nginx.conf` içeriğini ve SSH komutunu gösterir:
  `cp public_html/deploy/hestia-nginx.conf /home/KULLANICI/conf/web/ALANADI/nginx.ssl.conf_ailemnerede && sudo systemctl reload nginx` (Hestia'da `v-restart-web` de verilir).
- `bitti`: `config/kurulum-kilidi.php` yazılır, anahtar dosyası silinir; cron satırı gösterilir: `15 3 * * * php /home/KULLANICI/web/ALANADI/public_html/cron/temizlik.php`.
- Kilitliyken her istek: "Kurulum tamamlandı. Güvenlik için setup.php dosyasını silebilirsiniz." ve 403.

- [ ] **Adım 1: Test.** `kurulum_anahtarsiz_red`: anahtar yokken `GET /setup.php` 200 ve "php setup.php anahtar" talimatı, `POST ?adim=mysql` 403. `kurulum_tam_akis`: CLI anahtar → her adım POST (çerez kavanozu, CSRF sayfadan okunur) → `config.php` oluşur ve test veritabanı bilgilerini içerir → tablolar kurulur → yönetici `deneme_yonetici` oluşur → güvenlik adımı (php -S altında özel klasörler Görev 1 sayesinde boş döner) geçer → `kurulum-kilidi.php` var, anahtar dosyası yok. `kurulum_devam`: MySQL adımından sonra çerezsiz yeni istek + aynı anahtar → `tablolar` adımı gösterilir. `kurulum_kilitli`: kilitten sonra `GET /setup.php` 403, CLI `anahtar` çıkış kodu 1. `yanlis_mysql`: yanlış şifre → aynı adım, "Bağlantı kurulamadı" mesajı, `config.php` değişmez.
- [ ] **Adım 2: Çalıştır, başarısız.**
- [ ] **Adım 3: Uygula.** Sihirbaz sayfaları site CSS'ini ve logoyu kullanır; ilerleme çubuğu adım adlarıyla.
- [ ] **Adım 4: Testler geçer.**
- [ ] **Adım 5: Commit.** `Kurulum: anahtarla korunan setup.php sihirbazı`

### Görev 6: Yönetici kimlik doğrulama

**Files:**
- Create: `server/src/Admin/AdminAuth.php`, `server/src/Admin/Totp.php`, `server/src/Admin/View.php`, `server/src/Admin/Pages/Giris.php`, `server/public/assets/yonetim.css`
- Modify: `server/src/Site/Router.php` (`/yonetim`, `/yonetim/giris`, `/yonetim/cikis`)

**Interfaces:**
- `Totp::generateSecret(): string` (base32, 32 karakter), `Totp::verify(string $secret, string $code, int $window = 1): bool`, `Totp::uri(string $secret, string $username): string` (`otpauth://totp/Ailem%20Nerede%3F:{user}?secret=..&issuer=Ailem%20Nerede%3F`).
- `AdminAuth::require(): array` (giriş yoksa `/yonetim/giris`'e 302; IP kısıtı varsa ve IP dışındaysa 404), `AdminAuth::login(string $user, string $pass, ?string $totp): bool`, `AdminAuth::logout(): void`, `AdminAuth::csrf(): string`, `AdminAuth::checkCsrf(): void` (geçersizse 400), `AdminAuth::audit(string $action, ?string $target, array $details = []): void`, `AdminAuth::hashPassword(string): string`.
- `View::page(string $title, string $active, callable $body): void` — üst menü: Özet, Kullanıcılar, Pro, Ziyaretçiler, Özellikler, Yöneticiler, Çıkış. Başlıklar: `X-Robots-Tag: noindex`, `Cache-Control: no-store`, `Content-Security-Policy: default-src 'self'; img-src 'self' data:; style-src 'self'; frame-ancestors 'none'`.
- `View::barChart(array $series, array $labels): string`, `View::lineChart(...)`: satır içi SVG, `<title>` ile erişilebilir etiket.
- Hız sınırı mevcut `RateLimiter::hit` ile: `admin-login-ip:{ip}` 10/900, `admin-login-user:{username}` 5/900.

- [ ] **Adım 1: Test.** `totp_rfc6238`: RFC 6238 SHA1 test vektörü (gizli `12345678901234567890` base32 `GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ`, T=59 → `287082`, 6 hane) doğrulanır. `yonetici_giris`: yanlış şifre → giriş sayfası "Kullanıcı adı veya şifre hatalı"; doğru şifre → 302 `/yonetim`, çerez `__Host-an_yonetim` HttpOnly; çıkış sonrası `/yonetim` 302 girişe. `giris_hiz_siniri`: aynı kullanıcı adıyla 6. deneme 429 sayfası. `csrf_red`: oturumlu ama jetonsuz POST 400. `totp_zorunlu`: TOTP'li yöneticide kodsuz giriş reddi, doğru kodla kabul. `ip_kisiti`: `admin.allowed_ips=['10.0.0.0/8']` iken 127.0.0.1'den `/yonetim` 404.
- [ ] **Adım 2: Çalıştır, başarısız.**
- [ ] **Adım 3: Uygula.**
- [ ] **Adım 4: Testler geçer.**
- [ ] **Adım 5: Commit.** `Yönetim: giriş, iki aşamalı doğrulama, CSRF ve IP kısıtı`

### Görev 7: Yönetim sayfaları

**Files:**
- Create: `server/src/Admin/Pages/{Ozet,Kullanicilar,KullaniciDetay,Pro,Ziyaretciler,Ozellikler,Yoneticiler}.php`, `server/src/Admin/Stats.php`
- Modify: `server/src/Site/Router.php`

**Interfaces:**
- `Stats::signups(int $days): array<string,int>` (gün → sayı, eksik günler 0), `Stats::activeUsers(int $days): int` (`user_activity_days`), `Stats::visits(string $from, string $to): array{unique:int, views:int, human:int, bot:int, likely_bot:int, daily:array}` — sınıflandırma: `bot_name IS NOT NULL` → bot; değilse `js_confirmed=1` → insan; değilse `created_at < NOW()-30dk` → olası bot; son 30 dakikadaki onaysızlar "bekleyen" sayılır ve insana eklenmez. `Stats::top(string $column, string $from, string $to, int $limit = 10)` yalnızca izinli sütunlar (`path, referrer_host, utm_source, device, browser, os, bot_name`).
- Yollar: `/yonetim` (Özet), `/yonetim/kullanicilar?q=&filtre=&sira=&sayfa=`, `/yonetim/kullanicilar/{id}`, POST `/yonetim/kullanicilar/{id}/askiya-al|askidan-cikar|sil` (sil: onay alanına kullanıcının e-postası yazılmalı), `/yonetim/pro`, `/yonetim/ziyaretciler?aralik=bugun|7|30|90`, `/yonetim/ozellikler` (POST bayrak güncelleme), `/yonetim/yoneticiler` (POST ekle / devre dışı / kendi şifre / kendi TOTP), `/yonetim/gunluk`.
- Kullanıcı araması: `name LIKE ? OR email LIKE ?` (utf8mb4_unicode_ci ile Türkçe büyük/küçük duyarsız), e-posta arama girdisi `mb_strtolower`.
- Her değiştirme işlemi `AdminAuth::audit` çağırır.

- [ ] **Adım 1: Test.** `ozet_sayilar`: 3 kullanıcı kaydı, 1'i askıda → Özet sayfası "3" yeni kayıt içerir. `kullanici_arama_turkce`: "Ayşe Şimşek" kaydı; `q=ŞİMŞEK` ve `q=ayşe` ikisi de bulur. `kullanici_detay_konum_yok`: kullanıcı konum gönderir (`POST /locations` lat 41.0123, lng 29.0456) ve yer ekler ("Okul") → detay sayfası ve liste gövdesinde `41.0123`, `29.0456`, `Okul`, `lat`, `lng` geçmez. `askiya_al_islem`: POST askıya al → kullanıcının API jetonu 401, `admin_audit` satırı `user.suspend`. `sil_onaysiz_red`: yanlış e-posta onayıyla silme → kullanıcı durur. `xss_kacis`: adı `<script>alert(1)</script>` olan kullanıcı → liste gövdesi `&lt;script&gt;` içerir, ham `<script>alert` içermez. `ziyaretci_sayfasi`: Görev 4 test verisiyle tekil/çoğul/insan/bot/olası bot sayıları sayfada. `ozellik_degistir`: `chat` aç → `GET /api/v1/features` `chat.enabled=true`; `admin_audit` `feature.update`. `yonetici_ekle`: 11 karakter şifre reddi, 12 karakter kabul.
- [ ] **Adım 2: Çalıştır, başarısız.**
- [ ] **Adım 3: Uygula.** Tablolar mobilde yatay kayar; grafikler `View` yardımcılarıyla.
- [ ] **Adım 4: Testler geçer. Ekran görüntüsü:** Playwright ile Özet, Kullanıcılar, Ziyaretçiler sayfaları masaüstü (1280) ve mobil (390) genişlikte; taşma ve okunabilirlik gözle denetlenir.
- [ ] **Adım 5: Commit.** `Yönetim: özet, kullanıcılar, Pro, ziyaretçiler, özellikler, yöneticiler`

### Görev 8: Kullanıcıya konum sözü ve gizlilik metinleri

**Files:**
- Modify: `server/src/Site/Pages/index.php` (gizlilik bölümü), `server/src/Site/Pages/kvkk.php`, `server/src/Site/Pages/gizlilik.php`

**Metin (aynen):** "Konumun ve konum geçmişin yalnızca senin ve çemberindekilerin içindir. Yönetim panelimizde konum görüntüleme yoktur; ekibimiz konumuna bakmaz, konum verini işlemez, satmaz, reklam için kullanmaz. Konum geçmişin 30 gün sonra kendiliğinden silinir."
Gizlilik politikasına ziyaret istatistiği paragrafı: çerez kullanılmadığı, IP adresinin saklanmadığı, günlük değişen anahtarla geri çevrilemez özet alındığı, "Do Not Track" gönderenlerin sayılmadığı, kayıtların 400 gün tutulduğu.

- [ ] **Adım 1: Test.** `konum_sozu_yayinda`: `/`, `/kvkk`, `/gizlilik` gövdeleri "Yönetim panelimizde konum görüntüleme yoktur" içerir; `/gizlilik` "IP adresini saklamayız" içerir.
- [ ] **Adım 2: Çalıştır, başarısız. Adım 3: Metinleri ekle. Adım 4: Geçer.**
- [ ] **Adım 5: Commit.** `Site: konum gizliliği sözü ve ziyaret istatistiği açıklaması`

### Görev 9: CI, paket ve belgeler

**Files:**
- Modify: `.github/workflows/sunucu.yml` (`yonetim_test.php` adımı), `.github/workflows/uygulama.yml` (web işi sonunda `paketle.sh` ile `sunucu-paketi` artifact'ı), `.github/workflows/yayin.yml` (paketi `VPS_PATH`'e rsync; `config/config.php`, `config/kurulum-*.php`, `config/firebase*.php` hariç; ardından `php database/migrate.php`), `docs/KURULUM.md` (Hestia bölümü: paket yükleme, `php setup.php anahtar`, sihirbaz, nginx dosyası, cron), `docs/API.md` (`account_suspended`), `README.md`

- [ ] **Adım 1:** Yerelde `php tests/api_test.php` ve `php tests/yonetim_test.php` geçer.
- [ ] **Adım 2:** Push; `Sunucu (PHP + MySQL)` ve `Uygulama` iş akışları yeşil; `sunucu-paketi` artifact'ı `public_html/setup.php` ve `public_html/app/index.html` içerir.
- [ ] **Adım 3: Commit.** `CI: yönetim testleri ve public_html sunucu paketi; Hestia kurulum belgesi`
