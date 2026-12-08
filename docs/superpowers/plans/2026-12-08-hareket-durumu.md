# Hareket durumu ve doğru takip — uygulama planı (Parça 1/4)

Hazırlayan: Mehmet BALKAY

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Kişinin duruyor/yürüyor/koşuyor/bisiklette/araçta durumunu telefonda algılayıp çembere göstermek; hareket halinde daha sık ve doğru konum göndermek; hız ve yönü yalnızca güncel yolculuk rızasıyla göstermek.

**Architecture:** Telefon tarafında saf Dart bir birleştirici (`HareketBirlestirici`) cihazın hareket algılamasını (yerel eklenti `hareket_algilama`, Android Activity Transition API + iOS CMMotionActivityManager) GPS hızıyla birleştirir; her konum noktası `activity` alanı taşır ve gönderim ayarları duruma göre değişir. Sunucu `activity`'yi saklar, son konumu doğruluğa göre seçer (`SonKonum::guncellensinMi`), üye çıktısında hız/yönü rızaya göre süzer.

**Tech Stack:** Flutter 3.50.2 (Dart 3.14), Kotlin (Play Services Location 21), Swift (CoreMotion), PHP 8.3, MySQL 8.

**Spec:** `docs/superpowers/specs/2026-12-08-hareket-harita-hesap-design.md` (§1, §2, §5, §7)

## Global Constraints

- Durum değerleri (API ve veritabanı): `still`, `walking`, `running`, `cycling`, `driving`, `unknown`.
- "Araçta" eşiği 15 km/sa (4,1667 m/sn), sunucudaki `Yolculuk::HAREKET_HIZI` ile aynı.
- Hız ve yön (`speed`, `heading`) yalnızca kişinin kendisine ya da en son `trip_summary` rızası **granted ve sürümü `AuthController::TRIP_CONSENT_VERSION` (= `'2026-12-v3'`)** olan kişiler için döner; diğerlerinde `null`. Kural `GET /circles/{id}` ve `GET /circles/{id}/members/{uid}/history` için geçerli.
- Eski sürümlü "evet" rızası `/me` içinde `trip_summary: null` döner (uygulama bir kez yeniden sorar); yolculuk algılama eski rızayla çalışmaya devam eder.
- Yeni bayraklar varsayılan açık ve ücretsiz: `activity_status`, `satellite_map`, `history_timeline`. Uygulama bu üçünü bayrak listesi yoksa açık sayar.
- Gönderim ayarları: araçta 20 m / 5 sn / yükleme aralığı 5 sn; yürüyüş-koşu-bisiklet 10 m / 10 sn / 10 sn; duruyor 30 m / 30 sn / 15 sn. Akış yeniden kurulumu en az 60 sn arayla. Nabız 10 dk.
- Konum yükleme hız sınırı: kullanıcı başına 720 istek/saat.
- Uygulama metinleri Türkçe; kod adlandırması projedeki gibi Türkçe.

## Review Focus

1. Araç kırmızı ışıkta 1-2 dk durduğunda durum `driving` kalmalı (Task 4 testi: `trafik ışığında araçta kalır`).
2. Hareket izni verilmemiş telefonda yalnızca hızla sınıflandırma çalışmalı, `unknown` takılı kalmamalı (Task 4: `izin yokken hızdan sınıflar`).
3. Baz istasyonu kaynaklı 1200 m doğruluklu nokta, 1 dk önceki 15 m'lik noktanın yerine geçmemeli; ama 10 dk sonra tek kaynak oysa geçmeli (Task 2 testleri).
4. Rızasız üyenin hızı geçmiş ucunda da görünmemeli (Task 3: `geçmişte rızasız hız gizli`).
5. Eski sürüm ile "evet" demiş kullanıcı yeniden "evet" deyince hızı görünmeli (Task 3: `yeni sürüm rızayla hız görünür`).

---

### Task 1: Veritabanı: activity sütunları ve yeni bayraklar

**Files:**
- Create: `server/database/migrations/007_hareket.php`

**Interfaces:**
- Produces: `locations.activity VARCHAR(10) NULL`, `last_locations.activity VARCHAR(10) NULL`; `feature_flags` satırları `activity_status`, `satellite_map`, `history_timeline` (enabled=1, premium_only=0).

- [ ] **Step 1:** Migration'ı 006 biçiminde yaz (`ALTER TABLE ... ADD COLUMN activity VARCHAR(10) NULL AFTER heading` iki tabloya; `INSERT INTO feature_flags ... ON DUPLICATE KEY UPDATE flag_key = flag_key`).
- [ ] **Step 2:** `php database/migrate.php` → "007_hareket uygulandı"; ikinci çalıştırmada "0 migration".
- [ ] **Step 3:** Commit `Veritabanı: hareket durumu sütunları ve yeni bayraklar`.

### Task 2: Sunucu: son konum seçimi ve activity kabulü

**Files:**
- Create: `server/src/Services/SonKonum.php`, `server/tests/son_konum_test.php`
- Modify: `server/src/Controllers/LocationController.php` (upload), `.github/workflows/sunucu.yml` (birim test adımı)

**Interfaces:**
- Produces: `SonKonum::guncellensinMi(?array $onceki, array $yeni): bool` — `$onceki`/`$yeni`: `['accuracy' => ?float, 'ts' => int]`; `SonKonum::AKTIVITELER = ['still','walking','running','cycling','driving','unknown']`.

- [ ] **Step 1: Birim testleri yaz** (`son_konum_test.php`, `yolculuk_test.php` biçiminde, DB'siz):
  - önceki yok → true
  - yeni daha eski ya da eşit ts → false
  - yeni doğruluk 15, önceki 10 (1 dk önce) → true
  - yeni 1200, önceki 15, 60 sn önce → false
  - yeni 1200, önceki 15, 301 sn önce → true
  - yeni 40, önceki 15, 60 sn önce → true (3 katından kötü değil, ≤ 100)
  - yeni 120, önceki 30, 60 sn önce → false (> 100 ve 3 katından kötü)
  - yeni 80, önceki 30, 60 sn önce → true (≤ 100)
  - yeni doğruluk null → true
- [ ] **Step 2:** `php tests/son_konum_test.php` → sınıf yok hatası.
- [ ] **Step 3:** Kural: `yeni.ts > onceki.ts && (yeni.acc === null || yeni.acc <= 100 || onceki.acc === null || yeni.ts - onceki.ts > 300 || yeni.acc <= 3 * onceki.acc)`.
- [ ] **Step 4:** Test geçer.
- [ ] **Step 5:** `upload`: noktalara `activity` (izinli listede değilse `null`), `locations` ve `last_locations` INSERT'lerine `activity`; son konum güncellemesi için `$latest` yerine güncellemeye uygun **en yeni** nokta seçilir (noktalar sondan geriye taranır, `SonKonum::guncellensinMi($prev, $p)` true olan ilk nokta); hiçbiri uymazsa son konuma dokunulmaz (pil bilgisi yine güncellenir). `RateLimiter::hit('loc:'.$uid, 720, 3600)`.
- [ ] **Step 6:** `api_test.php`'ye: activity'li nokta yüklenir, `GET /circles/{id}` üye `location.activity === 'walking'`; geçersiz activity (`'ucuyor'`) 200 döner ve `activity` null; 1 dk arayla 15 m sonra 1200 m nokta → son konum ilk noktada kalır.
- [ ] **Step 7:** Sunucu testleri (`api_test.php`, `yolculuk_test.php`, `son_konum_test.php`) geçer; `sunucu.yml`'ye `php tests/son_konum_test.php` adımı.
- [ ] **Step 8:** Commit `Sunucu: son konum doğruluğa göre seçilir, hareket durumu saklanır`.

### Task 3: Sunucu: yolculuk rızası sürümü, hız gizliliği, üye çıktısı

**Files:**
- Modify: `server/src/Controllers/AuthController.php`, `server/src/Controllers/CircleController.php` (show), `server/src/Controllers/LocationController.php` (history), `server/src/Services/Circles.php`, `server/tests/api_test.php`, `docs/API.md`

**Interfaces:**
- Produces: `AuthController::TRIP_CONSENT_VERSION = '2026-12-v3'`; `Circles::hizGorunur(int $userId): bool` (son trip_summary kaydı granted ve version = TRIP_CONSENT_VERSION); üye JSON'unda `location.activity: ?string` (bayrak `activity_status` kapalıysa alan yok), `place.since: ?string` (ISO, `place_presence.changed_at`).

- [ ] **Step 1: api_test'e testler:**
  - `rızasız üyenin hızı gizli`: rızasız B 20 m/sn hızla nokta yükler; A'nın `GET /circles` çıktısında B `speed === null && heading === null`; B kendi çıktısında hızını görür.
  - `yeni sürüm rızayla hız görünür`: kayıtta `trip_summary: true` veren C'nin hızı A'ya görünür.
  - `eski sürüm rıza yeniden sorulur`: test veritabanında C'nin rızasının sürümü `2026-12-v2` yapılır (test DB'ye `AN_DB_*` ile PDO bağlantısı; `api_test.php`'nin mevcut DB erişimi yoksa küçük bir `db()` yardımcısı eklenir) → `/me` `trip_summary === null`, hız A'ya `null`; `PUT /me/consents {trip_summary:true}` sonrası hız görünür.
  - `geçmişte rızasız hız gizli`: A, B'nin geçmişini çeker, her noktada `speed === null`.
  - `yerde olduğu zaman`: yere giren üyenin `place.since` dolu.
- [ ] **Step 2:** Testler başarısız.
- [ ] **Step 3:** Uygula: kayıt ve `updateConsents` trip_summary kayıtlarını `TRIP_CONSENT_VERSION` ile yazar; `me`/`updateConsents` yanıtındaki `trip_summary`: son kayıt granted ve eski sürümse `null`; `show` ve `history` hız/yönü `$uid === $viewerId || Circles::hizGorunur($uid)` değilse `null`; `show` SELECT'ine `ll.activity` ve yerin `changed_at` değeri.
- [ ] **Step 4:** Tüm sunucu testleri geçer.
- [ ] **Step 5:** `docs/API.md`: `points[].activity`, üye `location.activity`, `place.since`, hız/yön kuralı.
- [ ] **Step 6:** Commit `Sunucu: hız ve yön yalnızca güncel yolculuk rızasıyla görünür`.

### Task 4: Uygulama: hareket birleştirici (saf Dart)

**Files:**
- Create: `app/lib/services/hareket.dart`, `app/test/hareket_test.dart`

**Interfaces:**
- Produces:
  - `enum Hareket { still, walking, running, cycling, driving, unknown }` + `String get api` (enum adı) + `static Hareket? apiden(String?)`.
  - `class HareketBirlestirici { Hareket get durum; Hareket guncelle({Hareket? cihaz, double? hizMs, required DateTime zaman}); }`
  - `class GonderimAyari { final int mesafeM; final Duration aralik; final Duration yukleme; }` ve `GonderimAyari gonderimAyari(Hareket h)` (Global Constraints'teki değerler; `unknown` → duruyor ayarı).
- [ ] **Step 1: Testler:**
  - `izin yokken hızdan sınıflar`: cihaz null; hız 0,1 → still; 1,2 m/sn → walking; 3,0 → running (7-15 km/sa = 1,94-4,17 m/sn: running); 5,0 → driving.
  - `cihaz yürüyor, hız 1,3` → walking; `cihaz IN_VEHICLE ama hiç 15 km/sa görülmedi` → walking değil, son durum korunur (still'den başlarsa still).
  - `cihaz araç + hız 6` → driving.
  - `trafik ışığında araçta kalır`: driving iken 2 dk boyunca hız 0 ve cihaz still → driving; 3 dk 1 sn sonra → still.
  - `araçtan inip yürüyünce yürüyor`: driving iken cihaz walking ve hız 1,4 → hemen walking.
  - `cihaz bisiklet, hız 4` → cycling; `cihaz bisiklet, hız 8` → driving değil cycling (cihaz önceliği bisiklette 30 km/sa'e kadar).
  - `gonderimAyari(driving)` = 20 m, 5 sn, 5 sn; `still` = 30, 30, 15; `walking` = 10, 10, 10.
- [ ] **Step 2:** Testler başarısız (`flutter test test/hareket_test.dart`).
- [ ] **Step 3:** Uygula. Kurallar: araç = (cihaz driving ve son 120 sn içinde hız ≥ 4,1667) ya da (cihaz yok/still/unknown ve hız ≥ 4,1667) ya da (cihaz bisiklet değil ve hız ≥ 8,33); araçtan çıkış = kesin walking/running/cycling cihaz geçişi ya da 180 sn boyunca hız < 1,4 m/sn; cihaz yoksa hız eşikleri < 0,3 still, < 1,94 walking, < 4,1667 running.
- [ ] **Step 4:** Testler geçer.
- [ ] **Step 5:** Commit `Uygulama: hareket durumu birleştirici`.

### Task 5: Yerel eklenti `hareket_algilama`

**Files:**
- Create: `app/packages/hareket_algilama/pubspec.yaml`, `lib/hareket_algilama.dart`, `android/build.gradle`, `android/src/main/AndroidManifest.xml`, `android/src/main/kotlin/net/balkay/hareket_algilama/HareketAlgilamaPlugin.kt`, `android/src/main/kotlin/net/balkay/hareket_algilama/GecisAlici.kt`, `ios/hareket_algilama.podspec`, `ios/Classes/HareketAlgilamaPlugin.swift`
- Modify: `app/pubspec.yaml` (path bağımlılığı), `app/ios/Runner/Info.plist` (`NSMotionUsageDescription`), `app/android/app/src/main/AndroidManifest.xml` (`ACTIVITY_RECOGNITION`)

**Interfaces:**
- Produces (Dart, `MethodChannel('net.balkay/hareket_algilama')`):
  - `static Future<bool> destekleniyor()`
  - `static Future<bool> izinVar()`
  - `static Future<bool> izinIste()` (Android: `permission_handler` `Permission.activityRecognition` Dart tarafında; iOS: eklenti CoreMotion sorgusuyla sistem penceresini açar)
  - `static Future<void> baslat()` / `durdur()`
  - `static Future<String?> son()` → `still|walking|running|cycling|driving|unknown` ya da null; 10 dk'dan eski geçiş null.
- Android: `ActivityRecognition.getClient(ctx).requestActivityTransitionUpdates` (ENTER geçişleri: IN_VEHICLE, ON_BICYCLE, WALKING, RUNNING, STILL), `PendingIntent` → `GecisAlici` (BroadcastReceiver) son geçişi ve zamanını uygulamanın kendi `SharedPreferences("hareket_algilama")` dosyasına yazar; `son()` oradan okur — böylece ön plan servisinin ayrı Flutter motorunda da çalışır (eklenti her motora kaydolur). Bağımlılık `com.google.android.gms:play-services-location:21.3.0`.
- iOS: `CMMotionActivityManager.startActivityUpdates(to: .main)`; en güvenilir sınıf (automotive > cycling > running > walking > stationary), `confidence == .low` ise yok sayılır.
- Info.plist metni: `Araçta, yürürken ya da dururken olduğunu çemberine göstermek ve pili korumak için hareket durumun kullanılır. Hareket verin kimseyle paylaşılmaz, yalnızca durumun (ör. "Araçta") görünür.`
- [ ] **Step 1:** Eklentiyi yaz; `flutter pub get` ve `flutter analyze` temiz.
- [ ] **Step 2:** Commit `Uygulama: hareket algılama eklentisi (Android, iOS)`. (Yerel derleme CI'da doğrulanır: Task 8.)

### Task 6: Konum servisine bağlama

**Files:**
- Modify: `app/lib/services/location_service.dart`, `app/lib/services/uploader.dart`, `app/test/konum_gostergesi_test.dart` (gerekirse)
- Create: `app/lib/services/hareket_takibi.dart`, `app/test/hareket_takibi_test.dart`

**Interfaces:**
- Consumes: Task 4 `HareketBirlestirici`, `gonderimAyari`; Task 5 `HareketAlgilama.son()`.
- Produces: `class HareketTakibi { Future<Hareket> nokta(Position p); bool ayarDegisti(DateTime simdi); GonderimAyari get ayar; }` (birleştirici + son yeniden kurulum zamanı; ayar değişikliğini en az 60 sn arayla bildirir); `LocationUploader.add(Position p, {bool force = false, String? activity})`; `LocationUploader.toPoint(Position p, {String? activity})`; `static bool gonderilsinMi(Position p, DateTime? sonIyiZaman)` (doğruluk > 150 m ve son iyi noktadan 120 sn içinde → false).
- [ ] **Step 1: Testler** (`hareket_takibi_test.dart`): ayar araç durumuna geçince değişir; 60 sn içinde ikinci değişiklik bildirilmez; `gonderilsinMi` 200 m doğruluk + 60 sn önce iyi nokta → false, 200 m + 200 sn → true; `toPoint(..., activity: 'driving')['activity'] == 'driving'`.
- [ ] **Step 2:** Başarısız.
- [ ] **Step 3:** Uygula: Android `LocationTaskHandler` ve iOS akışı her noktada `HareketTakibi.nokta` → `LocationUploader.add(p, activity: ...)`; `ayarDegisti` true ise akış yeni `mesafeM`/`aralik` ile yeniden kurulur (iOS'ta `activityType`: driving→`automotiveNavigation`, walking/running/cycling→`fitness`, diğer→`other`); uploader'ın `_minInterval` değeri `ayar.yukleme`. Nabız noktası (force) süzgeçten muaf.
- [ ] **Step 4:** `flutter test` tamamı geçer.
- [ ] **Step 5:** Commit `Uygulama: konum sıklığı hareket durumuna göre ayarlanır`.

### Task 7: Gösterim: model, durum satırı, harita rozeti, canlı yoklama, rıza metni

**Files:**
- Modify: `app/lib/api/models.dart`, `app/lib/widgets/common.dart` (`memberStatus`), `app/lib/map/aile_haritasi.dart` (`HaritaResmi.uye`), `app/lib/map/harita_verisi.dart` (`uyeIkonAdi`), `app/lib/state/app_state.dart` (yoklama, bayrak varsayılanı), `app/lib/screens/yolculuk_rizasi.dart`, `app/lib/screens/auth_screens.dart`, `app/lib/screens/me_tab.dart`, `app/test/models_test.dart`, `app/test/harita_verisi_test.dart`, `app/test/yolculuk_rizasi_test.dart`

**Interfaces:**
- Produces: `MemberLocation.activity: Hareket?`, `MemberLocation.heading: double?`, `PlaceRef.since: DateTime?`; `String memberStatus(Member m, {DateTime? simdi})`; `bool AppState.feature(String key)` → yeni üç bayrak için varsayılan true; `Duration AppState.yoklamaAraligi` (öndeyken görünen bir üye `walking|running|cycling|driving` ve konumu 15 dk'dan tazeyse 5 sn, değilse 15 sn).
- `memberStatus` metinleri (testlerde birebir):
  - paylaşım kapalı → `Konum paylaşımı kapalı`; konum yok → `Henüz konum yok`
  - konum 15 dk'dan eski → `{timeAgo} görüldü` (ör. `25 dk önce görüldü`)
  - driving, hız ≥ 10 km/sa → `Araçta · 62 km/sa`; hız yok/düşük → `Araçta · şimdi`
  - walking → `Yürüyor · {timeAgo}`; running → `Koşuyor · …`; cycling → `Bisiklette · …`
  - yerde → `{yer} · 08:10'dan beri` (since yoksa `{yer} · {timeAgo}`)
  - diğer → `Güncellendi: {timeAgo}`
- Harita rozeti: `HaritaResmi.uye` işaretin sağ altına 22 px beyaz daire içinde `Icons.directions_car_rounded` / `directions_walk_rounded` / `directions_run_rounded` / `directions_bike_rounded`; konum 15 dk'dan eskiyse rozet yok. `uyeIkonAdi` sonuna `-{hareket kısaltması}` eklenir (`a`, `y`, `k`, `b`, `-`).
- Rıza metni (kayıt ekranı, `yolculukRizasiSor`, Ben sekmesi alt yazısı): `Araçtayken anlık hızım ve gidiş yönüm ile yolculuk özetlerim (mesafe, süre, en yüksek hız) çemberlerimin üyelerine gösterilsin.`; açıklama: `Paylaşmazsan hızın ve yolculuk özetin paylaşılmaz; "Araçta" durumun yine görünür.`
- [ ] **Step 1:** Testleri yaz (models_test: activity/since/heading ayrıştırma ve yukarıdaki her metin; harita_verisi_test: ikon adı sonekleri; yolculuk_rizasi_test: yeni metin).
- [ ] **Step 2:** Başarısız.
- [ ] **Step 3:** Uygula; yoklama zamanlayıcısı her `refreshDetail` sonrası `yoklamaAraligi` değiştiyse yeniden kurulur.
- [ ] **Step 4:** `flutter analyze` temiz, `flutter test` geçer.
- [ ] **Step 5:** Commit `Uygulama: hareket durumu haritada ve üye listesinde görünür`.

### Task 8: İzin akışı ve CI doğrulaması

**Files:**
- Modify: `app/lib/screens/onboarding_screens.dart`, `app/lib/screens/me_tab.dart`, `app/lib/services/location_service.dart`

**Interfaces:**
- Consumes: Task 5 `HareketAlgilama.izinIste/izinVar/baslat/durdur`.
- Produces: konum izni ekranından sonra atlanabilir `HareketIzniEkrani` (başlık `Hareket algılama`; maddeler: araçta/yürürken olduğun çemberine görünür, pil korunur, hareket verin paylaşılmaz; düğmeler `İzin ver`, `Şimdi değil`); Ben sekmesinde `Hareket algılama` anahtarı (izin varsa açık; kapatmak eklentiyi durdurur ve tercihi `an_hareket_kapali` olarak saklar).
- [ ] **Step 1:** Uygula; `flutter analyze`, `flutter test` geçer.
- [ ] **Step 2:** Commit, `git push`; `Uygulama (Android, iOS, Web)` ve `Sunucu (PHP + MySQL)` iş akışları yeşil (gh api ile denetlenir). Kırmızıysa yerel kod düzeltilir.
- [ ] **Step 3:** Commit `Uygulama: hareket algılama izni`.
