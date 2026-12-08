# Ailem Nerede?

Aileler için konum paylaşım uygulaması. Çemberdeki herkes uygulamayı **kendi telefonuna kurar**, davet koduyla katılır ve paylaştığını her zaman görür. Gizli takip yoktur.

- **Tanıtım sitesi, web uygulaması ve API:** https://ailemnerede.com.tr (eski adres ailemnerede.balkay.net de çalışır)
- **Sunucu:** saf PHP 8.1+ ve MySQL 8, kendi VPS'inizde (Hestia panelde her şey `public_html` altında). Composer veya üçüncü taraf bulut veritabanı gerekmez. Kurulum `setup.php` sihirbazıyla yapılır.
- **Yönetim paneli:** `/yonetim`. Kullanıcılar, Pro'ya geçenler, site ziyaretçileri (tekil/toplam, insan/bot). İki aşamalı doğrulama, IP kısıtı, işlem günlüğü. Panelde konum görüntüleme yoktur: konum ve konum geçmişi yalnızca kullanıcının ve çemberinindir.
- **Mobil:** Flutter (Android, iPhone). Web sürümü yalnızca görüntüler, konum paylaşmaz.
- **Diller:** Türkçe ve İngilizce (uygulama, API mesajları, bildirimler, site). Telefonun dili izlenir, Ben > Dil'den değiştirilir.
- **Derleme:** tüm derlemeler GitHub Actions'ta yapılır. Her push'ta yalnızca analiz, test ve web derlemesi çalışır; Android/iOS mağaza derlemesi (TestFlight yüklemesi dahil) Actions > "Uygulama (Android, iOS, Web)" > Run workflow ile ya da `v*` etiketiyle alınır.

## Özellikler

| Temel (hazır) | Tam paket (altyapı hazır, bayrakla kapalı) |
|---|---|
| Davet kodlu aile çemberleri, roller | Sürüş raporları (`driving`) |
| Canlı harita, pil durumu | Kaza algılama (`crash_detection`) |
| Yer bildirimleri: "Okula vardı", "Evden çıktı" | Çember sohbeti (`chat`) |
| SOS düğmesi (basılı tut + geri sayım) | Premium abonelik (`premium`) |
| Günlük konum geçmişi (30 gün) | |
| "Konumunu güncelle" isteği, akış | |
| KVKK: rızalar, veri indirme, hesap silme | |

Tam paket özellikleri `feature_flags` tablosundan açılır, ayrıntılar [docs/TAM-PAKET.md](docs/TAM-PAKET.md).

## Klasörler

```
server/   PHP API, tanıtım sitesi, yasal sayfalar, kurulum sihirbazı, yönetim paneli, migration'lar, cron
app/      Flutter uygulaması (Android, iOS, web)
docs/     Kurulum, API, mağaza başvurusu, tam paket yol haritası
.github/  CI ve yayın iş akışları
```

## GitHub Actions

| İş akışı | Ne yapar |
|---|---|
| `Sunucu (PHP + MySQL)` | PHP sözdizimi denetimi, MySQL 8 üzerinde migration, uçtan uca API testi, kurulum sihirbazı ve yönetim paneli testi. Testler geçerse Hestia'ya yüklenecek `sunucu-paketi` (public_html) artifact'ını üretir |
| `Uygulama (Android, iOS, Web)` | `flutter analyze` ve `flutter test`, APK + AAB, iOS (imzasız veya imzalı IPA), web. `v*` etiketinde GitHub sürümü oluşturur |
| `Mağaza (App Store Connect)` | `app/magaza/` altındaki mağaza metinlerini ve ekran görüntülerini App Store Connect'e yükler (incelemeye göndermez) |
| `VPS'e yayın` | `main` dalına gönderimde public_html paketini üretir, sunucuya rsync ile yükler (ayar dosyalarına dokunmaz), migration uygular |

Derlenen dosyalar her çalıştırmanın **Artifacts** bölümündedir. Gerekli secrets ve ayarlar için [docs/KURULUM.md](docs/KURULUM.md).

## Belgeler

- [Kurulum: Hestia, setup.php sihirbazı, yönetim paneli, Firebase, imzalama, GitHub secrets](docs/KURULUM.md)
- [API başvurusu](docs/API.md)
- [Mağaza başvurusu: arka plan konum gerekçeleri, veri güvenliği formları](docs/MAGAZA.md)
- [Tam paket yol haritası](docs/TAM-PAKET.md)
- [Tasarım belgesi](docs/superpowers/specs/2026-12-05-ailem-nerede-design.md)

## Yerelde çalıştırma

```bash
cd server
export AN_APP_ENV=development AN_APP_DEBUG=true AN_DB_HOST=127.0.0.1 AN_DB_NAME=ailemnerede AN_DB_USER=an AN_DB_PASS=an
php database/migrate.php
php -S 127.0.0.1:8080 -t public tests/dev-router.php
```

```bash
cd app
flutter run --dart-define=API_BASE=http://10.0.2.2:8080/api/v1
```

> Yasal metinler (KVKK aydınlatma, gizlilik politikası, kullanım koşulları) taslaktır. Yayından önce bir hukukçuya inceletin ve `server/config/config.php` içindeki veri sorumlusu bilgilerini doldurun.
