# Uzaktan küçük güncelleme (OTA)

Hazırlayan: Mehmet BALKAY · Tarih: 9 Aralık 2026 · İlk sürüm: 1.2.5

Küçük hata düzeltmeleri mağaza incelemesini beklemeden telefonlara gelir. Altyapı [Shorebird](https://shorebird.dev) (code push). Uygulama yeni bir düzeltme olup olmadığına kendisi bakar, sessizce indirir, sonra ekranın üstünde **"Minik bir güncelleme var"** bildirimi gösterir.

## 1. Kullanıcı ne görür

- Yamaya yalnızca kişi **"Küçük güncellemeleri otomatik al"** rızasını verdiyse bakılır (`ota_abroad`, yurt dışı aktarım; isteğe bağlı, **varsayılan kapalı**, kayıt için gerekmez). Rıza kayıt ekranında ve Ben > Hesap ayarları'nda sorulur; kayıttan önce açılmış hesaplara mobilde ana ekranda (yolculuk rızası ve bildirim izninden sonra) bir kez "Küçük güncellemeleri otomatik al?" penceresiyle de sorulur (eşit ağırlıkta "Evet, al" / "Hayır"; kişinin geri tuşuyla ya da dışına dokunarak kapatması "Hayır" sayılır, pencereyi uygulama kapatırsa (ör. bildirime dokunulunca) yanıt sayılmaz ve sonraki açılışta yeniden sorulur; geri sayım, rıza pencereleri, sade görünüm sürerken ve uygulama ön planda değilken sorulmaz; o oturumda kaza ekranı ya da SOS açıldıysa acil durumun hemen ardından sorulmaz, sonraki açılışa kalır; bildirim izni ertelendiyse önce o sorulur; sorulduğu bilgisi cihazda hesap başına `an_ota_soruldu_<kullanıcı>` anahtarında, rıza kaydedilemezse sonraki açılışta yeniden sorulur); bildirim rızası (`push_abroad`) gibi sunucuda sürümüyle saklanır (`PUT /me/consents`, `GET /me` > `consents.ota_abroad`). Rıza varsa, giriş yapınca hemen, sonra uygulama açılınca ve öne her gelişinde (en çok 30 dakikada bir) bakılır. Rıza yoksa, giriş yapılmamışsa ya da rıza geri alınınca Shorebird'e hiç sorulmaz ve bar kalkar (`auto_update: false`, bölüm 3.2). Rıza başka cihazdan geri alındıysa uygulama bunu `/me` yüklenince öğrenir. Uygulama hiç beklemez. Hata olursa kullanıcı bir şey görmez ve 5 dakika sonra yeniden denenir.
- Yama **tamamen indikten sonra** bütün ekranların üstünde ince bir bar çıkar: **Minik bir güncelleme var**. İndirme bitmemişse bar çıkmaz, 20 saniye sonra yeniden bakılır.
  - **Android:** **Şimdi uygula** uygulamayı kapatıp yeniden açar ve yama hemen etkinleşir. Konum paylaşımı açıksa uygulama açılınca paylaşım kendiliğinden yeniden başlar; bu yüzden birkaç saniyelik bir boşluk olur. **Sonra** (×) barı kapatır; yama uygulamanın bir sonraki açılışında etkinleşir, yama hâlâ bekliyorsa bar 8 saat sonra öne gelişte yeniden çıkar.
  - **iPhone: otomatik etkinleşme YOK.** Uygulama kendini kapatmaz (Apple, uygulamanın kendini kapatmasını çökme sayar; QA1561). Barda "Uygulamayı tamamen kapatıp (uygulama değiştiriciden yukarı kaydırıp) yeniden açınca etkin olur" yazar, **Tamam** barı kapatır. Ana ekrana dönüp geri gelmek yetmez: konum paylaşımı uygulamayı arka planda günlerce canlı tutabilir, yama ancak uygulama gerçekten kapanıp açılınca etkinleşir. Yama hâlâ bekliyorsa bar 8 saat sonra öne gelişte yeniden çıkar. Shorebird yamayı süreç başlarken bir kez yüklediği için bunun yazılımla bir çözümü yok.
- Yama etkinleşince bir sonraki açılışta birkaç saniye **Güncelleme uygulandı** yazar. Bar çıkınca ekran okuyucu (TalkBack, VoiceOver) duyurur.
- Bar şu durumlarda **görünmez**: SOS geri sayımında ve SOS gönderilirken (konum alınıp istek bitene kadar), kaza "İyi misin?" ekranında, rıza pencerelerinde (yolculuk özeti, kaza algılama), konum izni bilgilendirmesinde, giriş, kayıt ve açılış sırasında, mağaza "Güncelle" barı görünürken. İndirme bu sırada da sürer, bar akış bitince çıkar.
- Başka bir pencere (onay, form, alt sayfa) açıkken bar yerinde kalır ama dokunulamaz; bar yeni çıktığında da (içerik aşağı kayarken) 0,8 saniye dokunulamaz. Böylece yanlışlıkla "Şimdi uygula"ya basılıp yarım iş kaybolmaz.
- Sade görünümde bar büyük yazılıdır ve iki büyük düğmesi vardır (Şimdi uygula / Sonra). Barın yazısı telefonun yazı boyutuyla sınırsız büyümez (sade görünümde 22/20 pt sabit, normalde en çok 1,3 kat), ekranı kaplamaz.
- Aynı yama için en çok bir kez yeniden başlatılır. Yama yeniden başlatmadan sonra da etkinleşmediyse (ör. Shorebird yamayı geri aldıysa) bar o yama için bir daha çıkmaz.

Yamayı yalnızca **yeniden başlayan uygulama** yükleyebilir; Shorebird yamayı çalışan uygulamaya uygulayamaz. Android'de konum paylaşımı uygulamayı arka planda canlı tuttuğu için, kullanıcı "Şimdi uygula"ya basmazsa yama uygulama gerçekten kapanana kadar etkinleşmeyebilir.

Kod: `app/lib/services/ota_guncelleme.dart` (akış), `app/lib/widgets/ota_bildirimi.dart` (bar), `MainActivity.kt` (Android yeniden başlatma).

## 2. Uzaktan ne gelir, ne gelmez

| Uzaktan gelir (yama) | Mağaza sürümü ister |
|---|---|
| `app/lib` altındaki Dart kodu: hata düzeltmesi, metin, küçük arayüz düzeltmesi | Swift/Kotlin kodu (`ios/`, `android/`), `MainActivity.kt`, `AppDelegate` |
| | Yeni paket ya da paket sürümü (native kodu varsa), `pubspec.yaml` bağımlılıkları |
| | `Info.plist`, `AndroidManifest.xml`, yetkiler (entitlements), izin metinleri, `PrivacyInfo.xcprivacy` |
| | Görseller, yazı tipleri, sesler (`ios/Runner/Sesler`, `assets/`): Shorebird varlık yamalamayı henüz genel olarak sunmuyor |
| | Flutter sürümü değişikliği (yama hep sürümün Flutter'ıyla derlenir) |

**Apple kuralı (2.5.2):** Uygulama, özellik ya da işlev ekleyen veya değiştiren kod indiremez. Uzaktan yalnızca **hata düzeltmesi ve küçük değişiklik** gönderin. Yeni özellik her zaman mağaza incelemesinden geçer. Shorebird'ün kullanım koşulları da mağaza kurallarını aşmak için kullanılmasını yasaklar.

## 3. Kurulum (bir kez)

Hepsi tarayıcıdan yapılır; Mac gerekmez.

### 3.1 Shorebird hesabı ve anahtar (SHOREBIRD_TOKEN)

1. https://console.shorebird.dev adresinde hesap açın (ücretsiz Hobby planı yeterli).
2. Sol menü > organizasyon > **Settings > Service accounts > Create service account**. Ad: `GitHub Actions`.
3. Rol: **App Manager**. Kurulum iş akışı uygulamayı oluşturacağı için bu rol gerekir. Kurulumdan sonra isterseniz **Developer**'a düşürün; sürüm ve yama için o yeterlidir.
4. **API keys > Create key**. Süre seçin (1 yıl önerilir; süresi dolunca CI durur, yenisini aynı secret'a yazarsınız). Anahtar (`sb_api_` ile başlar) **bir kez** gösterilir, kopyalayın.
5. GitHub > depo > **Settings > Secrets and variables > Actions > New repository secret**. Ad: `SHOREBIRD_TOKEN`, değer: anahtar.

Eski `shorebird login:ci` jetonları 1 Ekim 2026'dan beri çalışmıyor; yalnızca API anahtarı kullanılır.

### 3.2 Uygulamayı Shorebird'de oluşturma (app_id)

**Yol A (önerilen):** Actions > **Shorebird kurulumu (bir kez)** > Run workflow (girdi boş kalabilir).
- İş akışı `shorebird init` çalıştırır, `app/shorebird.yaml`'ı (app_id) oluşturur, `pubspec.yaml`'da assets'e ekler ve bir PR açar. PR'ı birleştirin.
- PR açılamazsa (Settings > Actions > General > "Allow GitHub Actions to create and approve pull requests" kapalıysa) dal yine gönderilir; PR'ı GitHub'da elle açın.
- Birden çok organizasyonda uygulama açabiliyorsanız iş akışı `org_id` ister: Shorebird konsolunun adres çubuğundaki organizasyon numarasını girin.
- `app/shorebird.yaml` zaten varsa iş akışı durur. Yeniden çalıştırmak Shorebird'de yeni bir uygulama açardı.

**Yol B (Windows'ta elle):** PowerShell:

```powershell
Set-ExecutionPolicy RemoteSigned -Scope CurrentUser
irm https://shorebird.dev/install.ps1 | iex
cd AilemNerede\app
shorebird login
shorebird init --display-name "Ailem Nerede"
```

Sonra `app/shorebird.yaml` ve `app/pubspec.yaml` değişikliğini commit edin. `shorebird.yaml`'ın sonuna `flutter_version: 3.50.2` satırını da ekleyin; Yol A bunu kendisi ekler.

`app_id` gizli değildir; Shorebird'e göre herkese açık depoda durabilir. Yama yayımlamak için anahtar gerekir.

`shorebird.yaml`'da **`auto_update: false`** olmalı (Yol A bunu kendisi yazar; Yol B'de dosyanın sonuna `auto_update: false` satırını ekleyin). Böylece motor açılışta kendiliğinden Shorebird'e sormaz:
- Denetimi yalnızca uygulama yapar, o da kişi giriş yapmış ve küçük güncelleme rızasını vermişse (KVKK, bölüm 8). Bu satır olmazsa motor her açılışta rızaya bakmadan Shorebird'e sorar; Uygulama ve OTA iş akışları bu yüzden `auto_update: false` olmayan bir `shorebird.yaml` ile Shorebird derlemesi almaz, iş hata verip durur.
- İndirmeyi uygulama yönetir; motorun kendi indirmesiyle yarışıp yama inmeden bar göstermez.
- Açılışta çöken bir yamayı motor yine kendisi geri alır (bir sonraki açılışta yamasız ya da önceki yamayla açılır). Uzaktan geri alma (bölüm 6) ise uygulama bir sonraki denetimi yaptığında gelir.

`shorebird.yaml` yokken her şey bugünkü gibi çalışır: CI düz `flutter build` alır, uygulama bar göstermez.

### 3.3 İsteğe bağlı: macOS sürümünü sabitleme

Bir iOS yaması, sürümüyle aynı macOS/Xcode ile derlenmeli. İki iş akışı da `macos-latest` kullanır; GitHub bunu yeni bir sürüme taşıdığında eski sürümlere yama derlemek sorun çıkarabilir. Sabitlemek için: Settings > Secrets and variables > Actions > **Variables** > `IOS_RUNNER` = `macos-26` (ya da o gün GitHub'ın sunduğu sürüm). Uygulama ve OTA iş akışları bu değişkeni okur. Özetteki Xcode sürümünü not edin.

## 4. Mağaza sürümü (ör. 1.2.5)

Actions > **Uygulama (Android, iOS, Web)** > Run workflow. `SHOREBIRD_TOKEN` ve `app/shorebird.yaml` varsa:

- **Android:** imza anahtarı da varsa `shorebird release android --artifact apk` tek seferde AAB'yi ve APK'yı üretir. Yollar düz derlemeyle aynıdır.
- **iOS, bulut imzası (`ios-bulut.sh`):** `shorebird release ios --no-upload --no-codesign` arşivi üretir. Arşiv bulut imzasıyla dışa aktarılır, IPA'da bildirim yetkisinin kaldığı denetlenir, sonra sürüm Shorebird'e yüklenir. TestFlight yüklemesi aynen sürer.
- **iOS, .p12:** `shorebird release ios --export-options-plist`.
- İşin özetinde yamalar için gereken sürüm yazar: `release_version = 1.2.5+<derleme no>`. Not edin.
- İmzasız derlemeler (PR, secret'sız çalıştırma) düz `flutter build` kalır; mağazaya gitmeyecek derleme için Shorebird sürümü açılmaz.

Önemli:

- **Mağazaya giden dosya Shorebird'ün derlediği dosya olmalı.** 1.2.5'i App Review'a göndermeden önce Shorebird kurulduktan **sonra** alınmış derlemeyi seçin. Daha önceki düz derleme hiçbir zaman yama alamaz.
- Google Play'de düz Flutter ile derlenmiş bir 1.2.5 zaten yayındaysa o kurulumlar yama alamaz. Shorebird'le derlenmiş yeni bir sürüm (yeni derleme numarası) yükleyin.
- Her derleme numarası Shorebird'de bir kez sürüm olur. Yeni mağaza sürümüne geçen telefon eski sürümün yamalarını bırakır.
- **"Re-run failed jobs" Shorebird yolunda çoğu zaman işe yaramaz.** Yeniden çalıştırma derleme numarasını (`github.run_number`) değiştirmez. Shorebird sürümü TestFlight yüklemesinden önce alındığı için o numara Shorebird'de zaten sürümdür ve `shorebird release` "existing release" hatasıyla durur (iş bunu günlükte söyler). Yeni bir **Run workflow** başlatın: yeni derleme numarası alınır, Android de yeniden derlenir.
- Xcode'daki "Manage Version and Build Number" kapalı kalmalı (dışa aktarma ayarlarında `manageAppVersionAndBuildNumber=false`); yoksa derleme numarası değişir ve yama kurulmaz.

## 5. Yama gönderme

1. Düzeltmeyi yalnızca Dart koduyla yapın (bölüm 2), testleri çalıştırın, ana dala birleştirin.
2. Actions > **OTA (uzaktan küçük güncelleme)** > Run workflow:
   - `platform`: both / android / ios
   - `release_version`: yamalanacak mağaza sürümü, ör. `1.2.5+123` (Uygulama iş akışının özetinde yazar)
   - `track`: **stable** herkese gider. **staging** ya da **beta** kullanıcılara gitmez; telefonda `shorebird preview --track staging` ile denenir, sonra Shorebird konsolundan stable'a alınır.
   - `rollout`: isteğe bağlı yüzde (ör. `20`); boşsa herkes alır.
   - `bayrak_farki`: varsayılan kapalı. Sürümde olmayan dart-define değerleri yamada bilerek olacaksa açın (aşağıya bakın).
3. Özet her platform için sonucu ve yama numarasını yazar.

İş akışı dart-define değerlerini sürümdeki gibi üretir (`APP_VERSION` = `1.2.5 (123)`, aynı secrets/variables) ve sürümle aynı imza yolunu kullanır (bulut imzası yolunda `--no-codesign`). Apple'a bir şey yüklenmez. Bir secret (ör. `ESRI_API_KEY`) sürümden sonra değiştiyse Shorebird dart-define farkı uyarısı verir. O durumda eski değeri geri koyun ya da yeni mağaza sürümü çıkarın.

Fark bilerek yapıldıysa `bayrak_farki` açılarak yama yine gönderilebilir (`--allow-build-flag-diffs`). Örnek: 1.2.5+140, Firebase ayarlarından önce derlendi. Firebase'in native SDK'sı ve bildirim yetkisi o sürümde zaten vardı; yama Firebase ayarlarını (yalnızca Dart sabitleri) ekleyerek App Store kullanıcılarında bildirimleri açtı. Bunu yalnızca farkın neyi değiştirdiği açıksa yapın. Yeni bir native özellik bu yolla açılamaz.

Shorebird native (Swift/Kotlin, eklenti) bir fark bulursa uyarır. Uyarıyı geçiştirmeyin, mağaza sürümü çıkarın.

## 6. Geri alma

- Shorebird konsolu > uygulama > sürüm (ör. 1.2.5+123) > yama > **Roll back**. Ya da: `shorebird patches rollback --release-version 1.2.5+123 --patch-number N`.
- Telefonlar bir sonraki denetimde yamayı kaldırır ve bir önceki yamaya ya da mağaza sürümüne döner. Bu da yeniden başlatma ister; uygulama bunun için de "Minik bir güncelleme var" barını gösterir.
- Geri alınan yama yeniden açılabilir (`shorebird patches rollforward`). Yamalar tek tek silinemez; bir sürümü silmek kalıcıdır, silmeyin.

## 7. Maliyet

- **Hobby (ücretsiz):** ayda 5.000 yama kurulumu; yalnızca hesap sahibi; sınırsız sürüm. 14 Aralık 2026'dan sonra en çok 5 uygulama.
- **Pro (aylık 20 $):** 14 Aralık 2026'dan sonra ayda 25.000 kurulum, aşan her kurulum 0,002 $, 5 ekip üyesi.
- Bir yama, onu indiren her telefon için bir kurulum sayılır. Ör. 3.000 aktif telefona iki yama ayda 6.000 kurulumdur ve Hobby'yi aşar.
- Sınır dolunca yeni yamalar kurulmaz; uygulama çalışmaya devam eder, kurulu yamalar kalır. Abonelik bırakılınca da uygulamalar çalışır.
- Güncel fiyatlar: https://shorebird.dev/pricing/

## 8. Gizlilik ve mağaza beyanları

Yama denetiminde Shorebird'e (Code Town, Inc., ABD; Google Cloud ve Cloudflare) yalnızca şunlar gider: uygulama kimliği, sürüm, platform ve işlemci türü, yüklü yama numarası, telefonda üretilen **rastgele kurulum kimliği** (yeniden kurulumda değişir, hesaba bağlanmaz). Kurulamayan yama için kısa bir hata açıklaması da gider. Ad, e-posta, hesap, **konum**, cihaz ya da reklam kimlikleri gitmez. Kaynak kod Shorebird'e yüklenmez. Ayrıntı: https://docs.shorebird.dev/system/what-shorebird-collects/

Bu sürümde güncellenenler:

- Gizlilik politikası, aydınlatma metni (TR ve EN): "Uygulama güncellemeleri" bölümü; metin sürümü `2026-12-v10` (`AuthController::TEXT_VERSION`; v10: dayanak ayrı açık rıza, varsayılan kapalı, Ben > Hesap ayarları'ndan geri alınır).
- App Store App Privacy (`docs/MAGAZA.md`, `app/magaza/app_privacy.json`, `PrivacyInfo.xcprivacy`): **Device ID** amaçlarına Analytics eklendi; **Crash Data** (hesaba bağlı değil, izleme yok, App Functionality + Analytics) eklendi. App Store Connect'te App Privacy'yi 1.2.5'i göndermeden önce güncelleyip Publish edin.
- Google Play Veri güvenliği formu: "Cihaz veya diğer kimlikler" amaçlarına analiz eklendi; "Uygulama bilgileri ve performansı > Kilitlenme günlükleri" eklendi (toplanıyor, paylaşılmıyor). İkisi de **isteğe bağlı** (Zorunlu: Hayır) beyan edilir, çünkü Shorebird verileri yalnızca kişi `ota_abroad` rızasını verirse gider (varsayılan kapalı).
- KVKK: kurulum kimliği ve hata açıklaması (ve istek sırasında IP adresi) ABD'deki bir veri işleyene gider; bu bir yurt dışı aktarımdır (KVKK m.9). Uygulama Shorebird'e yalnızca kişi giriş yapmış ve bunun için ayrı, isteğe bağlı açık rızayı (`ota_abroad`, sürüm `AuthController::OTA_CONSENT_VERSION`) vermişse sorar; rıza varsayılan kapalıdır, geri alınınca denetim hemen durur. Yönetim panelinde kullanıcı ayrıntısında ve "Verilerimi indir" çıktısında rıza kayıtları görünür.
- **Yayın öncesi hukukçuya sorun: aktarım dayanağı.** Metinler artık dayanak olarak bildirimlerdeki gibi ayrı açık rızayı yazar. Ancak denetim her açılışta yapıldığı için "arızi aktarım" sayılmayabilir; 2024 değişikliğinden sonra açık rıza yalnızca arızi aktarımlar için dayanak olabilir (m.9/6). Aynı soru Firebase bildirim aktarımı (`push_abroad`) için de geçerlidir. Gerekirse ek olarak Shorebird ile Kurul'un **standart sözleşmesini** imzalayıp imzadan sonra **5 iş günü içinde Kurul'a bildirin** (m.9/4) ve aydınlatma metnindeki (kvkk.php ve en/privacy-notice.php) "Uygulama güncellemeleri (yurt dışı aktarım)" maddesine bu dayanağı da yazın. Shorebird'ün veri işleme sözleşmesi: https://shorebird.dev/dpa
- Dayanak yayından önce kurulamazsa: SHOREBIRD_TOKEN olmadan düz derleme alın (o sürüm yama alamaz) ya da Shorebird'lü sürümü dayanak kurulana kadar göndermeyin.

Telefonun ulaştığı adresler: `api.shorebird.dev` (denetim) ve `cdn.shorebird.cloud` (indirme).

## 9. Sorunlar

| Belirti | Neden / çözüm |
|---|---|
| iOS işi "IPA'da aps-environment yetkisi yok" diye durdu | Bulut imzası imzasız arşivin yetkilerini dışa aktarmada düşürdü. IPA mağazaya gönderilmedi. Günlüğü saklayın. Geçici çözüm: `SHOREBIRD_TOKEN`'ı kaldırıp düz derleme alın (o sürüm yama alamaz) ya da .p12 yoluna geçin. |
| Android işi `signReleaseBundle` adımında "Location not within channel boundaries" diye durdu | Makinenin diski doldu (Shorebird kendi Flutter'ını ve motorunu indirir). Android işleri önce `.github/scripts/disk-ac.sh` ile kullanılmayan araçları siler; günlükte "Boş disk" satırına bakın. Yeniden denemek için yeni bir Run workflow başlatın (Re-run aynı derleme numarasını kullanır). |
| Telefonda yama hiç gelmiyor | Mağazadaki derleme Shorebird'ün derlediği mi (Uygulama iş akışı özeti "Shorebird sürümü alındı" demeli)? `release_version` doğru mu? Kanal stable mı? Aylık kurulum sınırı doldu mu? Yama yalnızca mağaza ya da TestFlight sürümünde çalışır; hata ayıklama derlemesinde, simülatörde ve `flutter run`'da çalışmaz. |
| Yama uyarısı: native fark | Yamada Swift/Kotlin, eklenti ya da iOS proje farkı var. Mağaza sürümü çıkarın. iOS'ta macOS/Xcode sürümü değiştiyse `IOS_RUNNER`'ı sürümdeki sürüme sabitleyin. |
| Yama uyarısı: dart-define farkı | Bir secret/variable sürümden sonra değişmiş. Eski değeri geri koyun. |
| Yama uyarısı: varlık (asset) farkı | Görsel, ses ya da yazı tipi değişmiş; mağaza sürümü gerekir. |
| Android'de "Şimdi uygula"dan sonra yama yine eski | Yama açılışta çalışmadıysa Shorebird onu kendiliğinden geri alır; uygulama o yama için barı bir daha göstermez. Shorebird konsolunda yamanın kurulum hatalarına bakın. |
| iPhone'da yama günlerdir etkinleşmedi | iOS'ta otomatik etkinleşme yok (bölüm 1). Kullanıcı uygulamayı uygulama değiştiriciden yukarı kaydırıp kapatmalı ve yeniden açmalı. Konsoldaki kurulum sayısı iPhone'larda Android'den yavaş artar; bu beklenen bir durum. |
| Uygulama iş akışı yeniden çalıştırınca "existing release" dedi | Derleme numarası Shorebird'de zaten sürüm. Yeni bir Run workflow başlatın (bölüm 4). |
