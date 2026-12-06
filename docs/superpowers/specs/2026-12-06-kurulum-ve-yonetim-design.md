# Kurulum sihirbazı ve yönetim paneli tasarımı

## Amaç

Sunucuyu Hestia paneli olan VPS'e SSH ve tarayıcıyla kolayca kurmak, ardından hizmeti tek yerden izlemek: kullanıcılar, Pro'ya geçenler, site ziyaretçileri (tekil, toplam, bot ayrımıyla) ve özellik bayrakları.

## Kararlar (kullanıcının)

- Tüm dosyalar `public_html` altında olacak; üst klasöre yazma yetkisi yok.
- Kullanıcı konumu ve konum geçmişi tamamen kullanıcıya özeldir. Yönetim panelinde konum görüntüleme yoktur; konum verisi işlenmez, satılmaz. Bu söz kullanıcılarla açıkça paylaşılır.
- SSH erişimi var, panel Hestia.
- Yönetim paneli sunucuda üretilen PHP sayfaları olarak yapılır (onaylanan tasarım).

## Hedefler

- `setup.php`: anahtarla korunan, adım adım kurulum; sonunda kilitlenir.
- `/yonetim`: ayrı yönetici hesapları, iki aşamalı doğrulama (isteğe bağlı), IP kısıtı (isteğe bağlı), işlem günlüğü.
- Çerezsiz, IP saklamayan ziyaretçi istatistiği.

## Hedef dışı

- Yöneticinin konum, konum geçmişi, yer (place) veya sohbet içeriği görmesi.
- Ülke/şehir kırılımı (IP saklanmadığı için).
- Dış analitik servisleri, CDN, JS kütüphaneleri.

## Yaklaşımlar

| Yaklaşım | Artı | Eksi |
|---|---|---|
| **Sunucuda üretilen PHP sayfaları, satır içi SVG grafikler** (seçilen) | Bağımlılık yok, hızlı, veri üçüncü tarafa gitmez, mevcut site koduyla aynı yapı | Etkileşim sınırlı (filtreler sayfa yenilemesiyle) |
| JS tek sayfa uygulama + yönetici API | Akıcı arayüz | İki kat kod, grafik kütüphanesi gerekir |
| Flutter web yönetim | Uygulamayla aynı dil | Ağır, tablo/grafik zayıf |

## Yerleşim: her şey `public_html` altında

```
public_html/
├── index.php          ön denetleyici (tüm dinamik istekler)
├── setup.php          kurulum sihirbazı
├── assets/  app/  favicon.svg  .well-known/
├── src/  config/  database/  cron/     özel klasörler
```

**Ön denetleyici.** Hestia'nın varsayılan nginx şablonu `try_files $uri $uri/ /index.php?$args` kullanır. Var olan statik dosyalar doğrudan sunulur, geri kalan her şey `index.php`'ye düşer. `index.php` yolu çözer: `/api/*`, `/davet/KOD`, `/gizlilik` gibi sayfalar, `/.well-known/*`, `/yonetim/*`, `/app/*` (web uygulaması derin bağlantıları için `app/index.html`). Böylece Hestia'da `location /` değiştirmeye gerek kalmaz. `.htaccess` ve geliştirme router'ı da aynı ön denetleyiciye yönlenir.

**Özel klasörlerin korunması (üç katman):**
1. Özel klasörlerde web'den okunabilecek PHP dışı dosya bulunmaz. Migration'lar `.php` dosyası olarak SQL döndürür. Firebase hizmet hesabı `config/` altında `.php` dosyası olarak saklanır. Tüm özel `.php` dosyaları doğrudan çağrıldığında çıktı vermez. `cron/` ve `database/migrate.php` yalnızca komut satırından çalışır.
2. Her özel klasörde `Require all denied` içeren `.htaccess` (Hestia Apache arka ucu kullanıyorsa).
3. nginx için Hestia özel yapılandırma dosyası (`/home/KULLANICI/conf/web/ALANADI/nginx.ssl.conf_ailemnerede`) içinde `location ^~ /src/ { deny all; }` vb. `setup.php` bu dosyanın içeriğini ve SSH komutunu gösterir.

`setup.php` kurulumun son adımında `/src/bootstrap.php`, `/config/config.php` gibi adreslere sunucunun kendisinden HTTP isteği atar. Herhangi biri 403/404 dışında içerik döndürürse kurulumu tamamlamaz.

## setup.php

1. **Anahtar.** `php setup.php anahtar` (SSH) rastgele anahtar üretir, özetini `config/kurulum-anahtari.php` dosyasına yazar, anahtarı ekrana basar. Web sihirbazı bu anahtarı ister. Anahtar 2 saat geçerlidir. Anahtar yoksa sihirbaz yalnızca SSH talimatını gösterir.
2. **Sunucu denetimi:** PHP ≥ 8.1, `pdo_mysql`, `curl`, `openssl`, `mbstring`; `config/` yazılabilir; HTTPS.
3. **MySQL:** sunucu, port, veritabanı, kullanıcı, şifre. Bağlantı denenir, sürüm gösterilir. `config/config.php` yazılır (dosya izni 0640).
4. **Tablolar:** migration'lar uygulanır (aynı kod `migrate.php` ile).
5. **Site ve KVKK:** site adresi, veri sorumlusu adı/adresi, iletişim e-postası, SMTP ayarları (deneme e-postası gönderilebilir).
6. **İlk yönetici:** kullanıcı adı, şifre (en az 12 karakter), isteğe bağlı iki aşamalı doğrulama (TOTP; gizli anahtar ve `otpauth://` adresi gösterilir, kod doğrulanmadan etkinleşmez), isteğe bağlı izinli IP listesi.
7. **Güvenlik denetimi** (yukarıda) ve **kilit:** `config/kurulum-kilidi.php` yazılır, anahtar dosyası silinir. Kilitliyken `setup.php` yalnızca "kurulum tamamlandı" der ve dosyanın silinmesini önerir. Cron satırı ve nginx dosyası için SSH komutları son sayfada gösterilir.

Sihirbaz her adımda CSRF jetonu kullanır; durum PHP oturumunda tutulur.

## Yönetici kimlik doğrulama

- Tablolar: `admin_users` (kullanıcı adı, şifre özeti, TOTP gizli anahtarı, devre dışı, son giriş), `admin_sessions` (jeton özeti, son kullanım, bitiş), `admin_audit` (yönetici, işlem, hedef, ayrıntı JSON, IP, zaman).
- Oturum çerezi: `__Host-an_yonetim`, HttpOnly, Secure, SameSite=Strict, 12 saat hareketsizlikte biter.
- Giriş hız sınırı: IP başına 15 dakikada 10, kullanıcı adı başına 15 dakikada 5.
- Tüm POST formlarında CSRF jetonu. Yönetici sayfaları `noindex`, `Cache-Control: no-store`, sıkı CSP (yalnızca aynı kaynak).
- `admin.allowed_ips` (config) doluysa diğer IP'lere 404.
- Yönetici olmayanlar için `/yonetim` adresi 404 değil giriş sayfası gösterir (yönetici adresi gizli değildir; güvenlik şifre, TOTP ve hız sınırına dayanır).

## Yönetim paneli sayfaları

- **Özet:** bugün / 7 / 30 gün için yeni kayıt, aktif kullanıcı (DAU/WAU/MAU), çember sayısı, Pro abone, site tekil ziyaretçi ve sayfa görüntüleme. Son 30 günün kayıt ve ziyaret grafikleri.
- **Kullanıcılar:** arama (ad, e-posta), filtre (Pro, askıda, 18 yaş altı, platform), sıralama, sayfalama. Sütunlar: ad, e-posta, kayıt, son görülme, platform(lar), çember sayısı, Pro, durum. Ayrıntı: hesap bilgileri, rızalar (tür, sürüm, tarih), cihazlar (platform, model, sürüm, son görülme), çember üyelikleri (çember adı, rol, üye sayısı). **Konum, yer, geçmiş, sohbet yok.** İşlemler: askıya al / kaldır (askıdaki kullanıcının oturumları silinir, giriş ve API reddedilir), hesabı sil (onay metni yazılarak).
- **Pro:** abonelik sayıları durumlarına göre, platform kırılımı, dönüşüm oranı (Pro kullanıcı / aktif kullanıcı), liste.
- **Ziyaretçiler:** tarih aralığı (bugün, 7, 30, 90 gün). Tekil ziyaretçi, sayfa görüntüleme, insan / imzalı bot / olası bot (JS çalıştırmayan) ayrımı ve grafiği; en çok görüntülenen sayfalar, gelinen siteler, cihaz türü, tarayıcı, işletim sistemi, bot adları.
- **Özellikler:** bayrakları aç/kapat, premium şartı.
- **Yöneticiler:** liste, yeni yönetici, devre dışı bırakma, şifre ve TOTP değiştirme (kendi hesabı), işlem günlüğü.

## Aktiflik ölçümü

`user_activity_days (user_id, day)` tablosu: kimliği doğrulanmış her API isteğinde günde bir kez `INSERT IGNORE`. DAU/WAU/MAU ve "son görülme" buradan ve `devices.last_seen_at`'ten gelir. Konum içermez. 400 gün saklanır.

## Ziyaretçi sayımı

- Ön denetleyici HTML sayfa görüntülemelerini (`/`, yasal sayfalar, davet, `/app/` kabuğu) `visits` tablosuna yazar: gün, zaman, ziyaretçi özeti, yol, gelinen site (yalnızca alan adı), `utm_source`, cihaz, tarayıcı, işletim sistemi, bot adı, JS onayı, görüntüleme kimliği.
- **Ziyaretçi özeti:** `sha256(günlük_tuz + IP + User-Agent)`. Günlük tuz `visit_salts` tablosunda tutulur ve gün bitince cron tarafından silinir; sonrasında özet hiçbir IP'ye geri bağlanamaz. IP hiçbir yerde saklanmaz.
- **Bot ayrımı:** User-Agent bilinen bot imzalarıyla eşleşirse "imzalı bot" (Googlebot, Bingbot, YandexBot, AhrefsBot, SemrushBot, facebookexternalhit, curl, python-requests vb.). Sayfadaki küçük bir betik `navigator.sendBeacon('/z', kimlik)` ile görüntülemeyi "JS onaylı" işaretler. İmzasız ve 30 dakika içinde JS onayı gelmeyen görüntülemeler "olası bot" sayılır.
- Çerez kullanılmaz; çerez onay penceresi gerekmez. `Do Not Track` / `Sec-GPC` gönderen ziyaretçiler kaydedilmez.
- Ham kayıtlar 400 gün saklanır (cron).

## Kullanıcıya söz

Ana sayfanın gizlilik bölümüne, KVKK aydınlatma metnine ve gizlilik politikasına:

> Konumun ve konum geçmişin yalnızca senin ve çemberindekilerin içindir. Yönetim panelimizde konum görüntüleme yoktur; ekibimiz konumuna bakmaz, konum verini işlemez, satmaz, reklam için kullanmaz. Konum geçmişin 30 gün sonra kendiliğinden silinir.

Gizlilik politikasına ziyaretçi istatistiğinin nasıl yapıldığı (çerezsiz, IP saklanmadan) eklenir.

## Yayın paketi

`server/deploy/paketle.sh` deponun `server/` klasöründen ve Flutter web derlemesinden `dist/public_html` yapısını üretir (`public/*` köke, özel klasörler köke, `tests/` hariç). CI bunu `sunucu-paketi` olarak yayımlar; `VPS'e yayın` iş akışı `VPS_PATH` (Hestia: `/home/KULLANICI/web/ALANADI/public_html`) hedefine rsync eder, `config/config.php` ve kilit dosyalarına dokunmaz.

## Test

- Mevcut `tests/api_test.php` yeni yerleşimle çalışmaya devam eder.
- Yeni `tests/yonetim_test.php`: kurulum anahtarı olmadan sihirbazın reddi, anahtarla tam kurulum (test veritabanında), kilit sonrası red, yönetici girişi (yanlış şifre, hız sınırı, TOTP), CSRF reddi, kullanıcı askıya alma etkisi (API 401/403), sayfalarda konum verisi bulunmadığı (yanıt gövdesinde koordinat alanı yok), ziyaret kaydı ve bot sınıflandırması, DNT'de kayıt yapılmaması, özel klasörlerin doğrudan çağrıda çıktı vermemesi.
- CI'da her iki test de MySQL 8 ile çalışır.

## Yapıcıya kalanlar

- Grafiklerin görsel ayrıntıları (site paletiyle).
- Bot imza listesinin tam içeriği.
