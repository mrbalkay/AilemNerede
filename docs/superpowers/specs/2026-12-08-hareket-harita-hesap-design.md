# Hareket durumu, harita ve hesap ayarları tasarımı

Hazırlayan: Mehmet BALKAY · 2026-12-08

## Amaç ve neden

Uygulama App Store'da yayında. Kullanıcının gördüğü sorunlar:

- Araçla gidilirken bu algılanmıyor, algılansa da uygulamada görünmüyor. Yürüyüşte de "yürüyor" yazmalı.
- Harita "diğer haritalar gibi değil": konumu tam doğru göstermiyor, bazen yönü şaşırıyor. Uydu görünümü, yol tarifi ve günlük geçmiş isteniyor.
- Haritanın sol altındaki "OpenFreeMap" yazısı "ücretsiz" izlenimi veriyor, kaldırılmalı.
- Hesap düzenleme, e-posta değiştirme, şifre değiştirme gibi hesap özellikleri eksik.

Örnek alınan uygulama Life360: işaretin üstünde yürüyüş/bisiklet/araç simgesi, araçta hız, "Evde · 15:15'ten beri", yol tarifi, kaydırma çubuklu günlük geçmiş.

## Kullanıcının kararları

- Harita: **mevcut OpenStreetMap tabanlı MapLibre haritası kalır** (ücretsiz). Uydu görünümü Esri'nin ücretsiz katmanıyla (ArcGIS Location Platform, ayda 2 milyon kare ücretsiz, ticari kullanım serbest) eklenir. Google Haritalar'a geçilmez.
- "Araçta" durumu çemberdeki herkese görünür. **Anlık hız yalnızca kişinin yolculuk özeti rızası (`trip_summary`) açıksa** çembere gösterilir.
- Konum verisi sunucuda tutulmaya devam eder ama **asla satılmaz**, reklam/analiz için üçüncü kişilerle paylaşılmaz. Bu söz gizlilik politikasına, KVKK metnine ve mağaza sayfasına açıkça yazılır.
- Sigorta ve ücretli paket ayrıntıları **sonraya** bırakıldı. Yeni özellikler bayrakla açılıp kapanabilir olmalı ki sonra pakete konabilsin.
- Yol tarifi, günlük geçmiş, uydu görünümü olacak.

## Hedefler

1. Kişinin hareket durumu (duruyor, yürüyor, koşuyor, bisiklette, araçta) telefonda algılanır, sunucuya gider, haritada ve üye kartında görünür.
2. Hareket halindeyken konum daha sık gider; harita daha canlı ve doğru görünür.
3. Haritada: uydu/hibrit görünüm, doğruluk halkası, kayarak ilerleyen işaret, araçta gidiş yönü, yol tarifi, kaydırma çubuklu günlük geçmiş, "Free" kelimesi içermeyen atıf.
4. Tek bir "Hesap" ekranı: ad ve renk, profil fotoğrafı, e-posta değiştirme (doğrulama kodlu), şifre değiştirme, bildirim tercihleri; mevcut veri indirme ve hesap silme.

## Hedef dışı

- Harita sağlayıcısını değiştirmek (Google, Apple, MapTiler).
- Ücretli paket satın alma, sigorta, kaza algılama, sürüş puanı (ayrı iş).
- Uçtan uca şifreli konum (ileride düşünülebilir).
- "X araçla yola çıktı" bildirimi (çemberi rahatsız eder; bugünkü gibi yalnızca yolculuk sonu özeti kalır).
- Telefon numarasıyla giriş, SMS doğrulaması.

## Başarısızlık sayılacaklar (çalışsa bile)

- Pil tüketiminin belirgin artması (dururken bugünkü seyrek gönderim korunmalı).
- Rızası olmayan birinin hızının herhangi bir yerde (harita, üye kartı, geçmiş, API yanıtı) görünmesi.
- Araçtaki kişinin kırmızı ışıkta/trafikte "yürüyor"a ya da "duruyor"a sık sık zıplaması.
- Mağaza incelemesinden izin gerekçesi yüzünden ret.

## Bugünkü durum (kodda)

- Uygulama: `LocationService` (Android ön plan servisi, iOS konum akışı), mesafe süzgeci 30 m, Android en sık 30 sn, nabız 10 dk. Haritayı izleyen uygulama 15 sn'de bir yokluyor (`AppConfig.pollSeconds`).
- `MemberLocation.moving` yalnızca hız > 1,5 m/sn; ekranda belirgin değil.
- Sunucu: `Yolculuk::ilerlet` araç yolculuğunu konum noktalarından algılıyor (15 km/sa eşiği), yalnızca `trip_summary` rızası varsa; sonucu yalnızca yolculuk bitince bildirim olarak gönderiyor.
- `LocationController::upload` son konumu (`last_locations`) **doğruluğa bakmadan** en yeni noktayla güncelliyor. Baz istasyonu kaynaklı 500-1500 m sapmalı bir nokta iyi GPS noktasının üstüne yazılıyor; işaret sıçrıyor ve "yön şaşırıyor". Ana doğruluk sorununun kaynağı bu.
- `CircleController::show` ve geçmiş ucu `speed` ve `heading` alanlarını **rızaya bakmadan** herkese döndürüyor (ekranda gösterilmese de API'de var). Karar gereği düzeltilmeli.
- Harita: `lib/map/aile_haritasi.dart` (MapLibre, OpenFreeMap "liberty" stili, 3B binalar). Atıf: `© OpenFreeMap · OpenMapTiles · OpenStreetMap katkıcıları` sürekli görünür.
- Hesap: sunucu `PATCH /me` ad, renk ve şifre (mevcut şifreyle) değiştirmeyi destekliyor; uygulamada şifre ekranı yok. E-posta değiştirme ve fotoğraf yok. `Mailer::send` var.

## Yaklaşımlar

### Harita sağlayıcısı (kullanıcı seçti)

| Yaklaşım | Artı | Eksi |
|---|---|---|
| **MapLibre + OpenFreeMap kalır, uydu Esri'den** (seçilen) | Ücretsiz, mevcut kod ve testler korunur, 3B binalar kalır | Görünüm Google'a benzemez; Esri anahtarı gerekir |
| Google Haritalar | Google görünümü, en iyi Türkiye verisi, mobilde ücretsiz | Harita katmanı yeniden yazılır, Google faturalandırma hesabı, Google'a harita bölgesi gider |
| MapTiler | Daha Google benzeri stil + uydu, kod korunur | Ticari kullanım ücretli (~25-30 $/ay'dan başlar) |

### Hareket algılama (Claude'un kararı)

| Yaklaşım | Artı | Eksi |
|---|---|---|
| **Kendi küçük yerel kodumuz (Kotlin + Swift), Flutter kanalıyla** (seçilen) | Android ön plan servisiyle aynı süreçte güvenilir çalışır, izin ve pil davranışı bizim denetimimizde | İki platformda yerel kod yazmak |
| Hazır pub.dev eklentisi (`flutter_activity_recognition` vb.) | Hızlı başlangıç | Arka plan isolate'iyle uyumsuzluklar, bakım belirsiz |
| Yalnızca hız ve ivme ile kendi sınıflandırıcımız | Yeni izin yok | Yürüyüş/bisiklet/araç ayrımı zayıf, trafikte zıplar |

Seçilen yaklaşımda hareket izni verilmezse yalnızca hıza dayalı yedek sınıflandırma kullanılır.

## Tasarım

### 1. Hareket durumu

**Durumlar:** `still` (duruyor), `walking` (yürüyor), `running` (koşuyor), `cycling` (bisiklette), `driving` (araçta), `unknown`.

**Telefonda algılama:**
- Android: Activity Recognition **Transition API** (`IN_VEHICLE`, `ON_BICYCLE`, `WALKING`, `RUNNING`, `STILL`) + izin `ACTIVITY_RECOGNITION`. Ön plan servisi isolate'inden okunabilmeli (yerel taraf son geçişi saklar, Dart tarafı her konum noktasında okur).
- iOS: `CMMotionActivityManager` + `NSMotionUsageDescription`. Arka planda konum akışı açık olduğu için uygulama uyanıkken son etkinlik okunur.
- **Birleştirme kuralı** (saf Dart, test edilir): telefonun etkinliği ile GPS hızı birlikte değerlendirilir.
  - `driving` için hız en az 15 km/sa ya da telefon `IN_VEHICLE` diyor ve son 2 dk içinde 15 km/sa görülmüş.
  - Araçtayken kısa duruşlar (kırmızı ışık, trafik) durumu bozmaz: `driving` en az 3 dk hareketsizlik ya da kesin `walking` geçişiyle biter.
  - İzin yoksa hız eşikleri: < 1 km/sa duruyor, 1-7 yürüyor, 7-15 koşuyor/bisiklet ayrımı yapılmaz ("hareket ediyor"), > 15 araç (mevcut sunucu eşiğiyle aynı).
- Her konum noktası `activity` alanını taşır.

**Sunucu:**
- `POST /locations` noktaları isteğe bağlı `activity` alanı alır (geçersizse yok sayılır). `locations` ve `last_locations` tablolarına `activity` sütunu (migration 007).
- Yolculuk algılama (`Yolculuk::ilerlet`) `activity = driving` bilgisini ek işaret olarak kullanabilir; mevcut kurallar ve testler korunur.
- `GET /circles/{id}` her üye için `activity` ve yerdeyse `place.since` (yer varış zamanı, `place_presence.changed_at`) döndürür.
- **Hız gizliliği:** üye kendisi değilse ve son `trip_summary` rızası verilmemişse `speed` ve `heading` `null` döner. Aynı kural geçmiş ucunda (`/history`) ve gelecekteki her uçta uygulanır. Test edilir.
- Konum 15 dk'dan eskiyse istemci durumu göstermez ("son görülme" gösterir); sunucu yine de son değeri döndürür.

**Gösterim:**
- Harita işaretinin sağ altında küçük rozet: 🚶 yürüyor, 🏃 koşuyor, 🚲 bisiklet, 🚗 araç (uygulamanın kendi çizimi, emoji fontuna bağlı değil). Duruyorken rozet yok.
- Üye kartı / alt panel satırı:
  - `Ayşe · Araçta · 62 km/sa` (hız yalnızca rıza varsa ve hız ≥ 10 km/sa)
  - `Mehmet · Yürüyor · şimdi`
  - `Zeynep · Okulda · 08:10'dan beri`
  - `Ali · 25 dk önce görüldü`
- Pil göstergesi bugünkü gibi; konum 30 dk'dan eskiyse gizlenir (Life360 davranışı).

**İzin akışı:** Konum izni açıklama ekranından sonra, ayrı ve atlanabilir bir "Hareket algılama" açıklama ekranı; ardından sistem izni. Ben/Hesap ekranından da sonradan açılabilir. Mağaza gerekçeleri (`docs/MAGAZA.md`), gizlilik politikası ve KVKK aydınlatma metni güncellenir.

### 2. Daha canlı ve doğru takip

**Gönderim sıklığı** etkinliğe göre değişir (telefonda):

| Durum | Mesafe süzgeci | En sık aralık (Android) | iOS `activityType` |
|---|---|---|---|
| Araçta | 20 m | 5 sn | `automotiveNavigation` |
| Yürüyor/koşuyor/bisiklet | 10 m | 10 sn | `fitness` |
| Duruyor | 30 m (bugünkü) | 30 sn | `other` |

Nabız 10 dk olarak kalır. Durum değişince akış yeni ayarla yeniden kurulur (sık yeniden kurmayı önlemek için en az 1 dk arayla). Yükleyicinin `_minInterval` (15 sn) araçta 5 sn'ye iner; toplu gönderim sınırı (240 istek/saat) araçta 720'ye çıkarılır.

**Sunucuda son konum seçimi:** `last_locations` yeni noktayla ancak şu durumda güncellenir: nokta daha yeni **ve** (doğruluğu ≤ 100 m **ya da** önceki son konum 5 dk'dan eski **ya da** yeni doğruluk öncekinin 3 katından kötü değil). Kötü nokta yine geçmişe yazılır, yalnızca haritadaki işareti bozmaz. Test edilir.

**Telefonda süzme:** doğruluğu 150 m'den kötü noktalar, son iyi noktadan 2 dk içinde geldiyse gönderilmez (nabız noktası hariç).

**Haritayı izleyen taraf:** uygulama öndeyken ve görünen üyelerden biri araçta ya da yürüyorsa yoklama 5 sn'ye iner; kimse hareket etmiyorsa 15 sn kalır.

### 3. Harita

- **Atıf:** sürekli yazı yerine sol altta küçük ⓘ düğmesi; dokununca `© OpenStreetMap katkıcıları · OpenMapTiles · OpenFreeMap` ve uyduda `Esri, Maxar, Earthstar Geographics` açılır, OpenStreetMap telif sayfasına bağlantı verir. OSM atıf kuralları katlanmayı ancak kullanıcı atfı bir kez gördükten sonra kabul ediyor: harita açılınca ⓘ yanında `© OpenStreetMap katkıcıları` 5 sn görünür, sonra katlanır. "OpenFreeMap" ya da "ücretsiz" yazısı hiç görünmez. `AppConfig.mapAttribution` buna göre değişir.
- **Harita türü düğmesi:** Harita / Uydu / Hibrit. Uydu: Esri World Imagery raster katmanı (`ESRI_API_KEY` derleme ayarı, `--dart-define`; boşsa düğme gizlenir). Hibrit: uydunun üstüne mevcut stilin yol ve yazı katmanları. Seçim cihazda hatırlanır. Uyduda 3B binalar kapatılır.
- **Doğruluk halkası:** doğruluğu 30 m'den kötü üyelerin çevresinde soluk, metre ölçekli halka (`cemberHalkasi` yeniden kullanılır).
- **Kayan işaret:** yeni konum gelince işaret eski yerden yenisine ~1 sn içinde kayar (araya ara noktalar). 2 km'den büyük sıçramalarda kaydırma yapılmaz, doğrudan geçilir.
- **Gidiş yönü:** yalnızca `driving` ve hız ≥ 10 km/sa iken, rıza varsa `heading` ile işaretin kenarında küçük ok. Rıza yoksa ok yok (yön de hız gibi rızaya bağlı).
- **Yol tarifi:** üye kartında "Yol tarifi" düğmesi; Google Haritalar, Apple Haritalar (iOS), Yandex Navigasyon arasından seçim (yüklü olanlar), `url_launcher` ile.
- **Günlük geçmiş:** mevcut ekrana saat kaydırma çubuğu: kaydırdıkça haritada o anki konum noktası ve saat görünür. Rota üstünde 10 dk'dan uzun duraklar işaretlenir ("Okul · 08:10-15:20"). Hareket parçaları etkinliğe göre renklendirilir (araç / yürüyüş).
- **Kendi konumum düğmesi:** haritayı kendime ortalar.

### 4. Hesap ekranı

Ben sekmesindeki "Profil" iletişim kutusunun yerine **Hesap** ekranı:

- **Ad ve renk** (mevcut `PATCH /me`).
- **Profil fotoğrafı:** galeriden/kameradan seç, kare kırp, 512 px JPEG'e küçült. `POST /me/photo` (en fazla 1 MB), `DELETE /me/photo`. Sunucu dosyayı `public_html` dışına erişilemeyen bir klasöre yazar (`server/storage/avatars/`, `.htaccess` ile kapalı) ve yalnızca aynı çemberdeki oturum sahiplerine `GET /users/{id}/photo` ile verir. Üye çıktısına `photo_version` eklenir (önbellek için). Hesap silinince fotoğraf da silinir; veri indirmede yer alır. İşarette fotoğraf varsa baş harf yerine fotoğraf.
- **E-posta değiştir:** yeni adres + mevcut şifre → `POST /me/email` yeni adrese 6 haneli kod yollar (15 dk geçerli, hız sınırlı) → `POST /me/email/verify` kodla tamamlar. Eski adrese "e-postanız değiştirildi" bilgisi gider. Adres başka hesapta kullanılıyorsa aynı genel hata (hesap varlığı sızdırılmaz).
- **Şifre değiştir:** mevcut + yeni (en az 8) + tekrar. Mevcut `PATCH /me`. Başarılıysa diğer cihazlardaki oturumlar kapatılır (bu cihaz açık kalır).
- **Bildirim tercihleri:** mevcut "uygulama kapalıyken bildirim" anahtarı buraya taşınır; ek olarak düşük pil ve yolculuk özeti bildirimlerini alma anahtarları (kişinin kendi alacağı bildirimler).
- **Hareket algılama** ve **yolculuk özeti rızası** anahtarları.
- **Verilerimi indir, Hesabımı sil, Çıkış yap** (mevcut).

### 5. Özellik bayrakları

Yeni bayraklar `feature_flags`'e eklenir (migration), varsayılan **açık ve ücretsiz**: `activity_status`, `satellite_map`, `history_timeline`. Sonra ücretli pakete taşımak tek SQL'dir.

### 6. Metinler ve mağaza

- Gizlilik politikası, KVKK aydınlatma: hareket verisi, profil fotoğrafı, Esri (uydu görüntüsü isteyen cihaz harita bölgesini Esri'ye bildirir; konum verisi gönderilmez), "konum verisi asla satılmaz" taahhüdü.
- `docs/MAGAZA.md`: Android `ACTIVITY_RECOGNITION` ve iOS hareket izni gerekçeleri; App Store gizlilik etiketleri (Fitness/Motion verisi, fotoğraf).
- `docs/API.md`: yeni ve değişen uçlar.

### 7. Gözden geçirmede netleşenler (Claude'un kararları, kullanıcı onayına sunuldu)

- **Rıza metni ve sürümü:** Bugünkü `trip_summary` rıza metni yalnızca yolculuk sonu özetini kapsıyor ve "paylaşmazsan yolculukların algılanmaz" diyor. Anlık hız ve yön bu rızaya eklendiği için metin yenilenir ve rızanın sürümü yükseltilir: "Araçtayken anlık hızım ve gidiş yönüm ile yolculuk özetlerim (mesafe, süre, en yüksek hız) çemberlerimin üyelerine gösterilsin." "Algılanmaz" cümlesi "hızın ve yolculuk özetin paylaşılmaz; 'Araçta' durumun yine görünür" olarak değişir. Daha önce "evet" diyenlere yeni metin bir kez sorulur. Yanıt verene kadar hızları **gizli kalır** (sunucu yalnızca yeni sürümde verilmiş rızayı kabul eder). Yolculuk özeti bildirimi de aynı rızaya bağlı kalır.
- **Hareket algılama anahtarı kapalıysa** yalnızca telefonun hareket algılaması (ve izni) kapanır. Hıza dayalı yedek sınıflandırma çalışır, "Araçta"/"Yürüyor" yine görünür (kullanıcı kararı: durum herkese görünür). Durumunu tamamen gizlemek isteyen, mevcut çember konum paylaşımını kapatır.
- **Esri atfı:** Esri'nin koşulları uydu görüntüsünde "Powered by Esri" yazısının görünür kalmasını istiyor. Uydu ve hibrit görünümde sol altta küçük, sürekli görünen `Powered by Esri` yazısı olur, kaynak ayrıntıları ⓘ içinde. Normal haritada yalnızca ⓘ kalır, "OpenFreeMap" yazısı görünmez. Esri hesabı faturalandırma kartı olmadan, ücretsiz kotayla açılır. Kota dolarsa uydu kareleri yüklenmez ve uygulama "Uydu görüntüsü şu an kullanılamıyor" deyip normal haritaya döner.
- **Geçmişteki duraklar:** Kayıtlı bir yerin içindeyse yerin adı ("Okul · 08:10-15:20"), değilse yalnızca "Durak · 12:05-12:40" yazar. Adres bulmak için konum dış bir servise gönderilmez (satmama/paylaşmama ilkesi).
- **Bayrakların kapsamı:** Bayrak kapalıyken özellik uygulamada görünmez. Sunucu `activity` alanını yine kabul edip saklar (veri tutarlılığı), ancak `activity_status` kapalıysa üye çıktısında döndürmez. Uygulama, bayrak listesi yüklenemezse bu üç yeni bayrağı **açık** sayar (varsayılanları açık olduğu için). Premium denetimi bugünkü gibi bakan kişinin çemberine göre yapılır; ücretli paket işinde yeniden ele alınır.
- **Web sürümü:** Uydu görünümü, geçmiş kaydırma çubuğu ve Hesap ekranı web'de de çalışır (aynı Flutter kodu). Esri anahtarı web'de görünür olduğu için Esri panelinde site adresine (`ailemnerede.balkay.net`) kısıtlanır. Mobil için ayrı, uygulama kimliğine kısıtlı anahtar kullanılır. Web hâlâ konum göndermez, hareket durumu algılamaz.

## Doğrulama

- Saf Dart: etkinlik birleştirme kuralları (trafik ışığı, izin yok, eşikler), işaret kaydırma ara noktaları, geçmiş durak çıkarımı, üye satırı metinleri.
- PHP: `activity` doğrulama, son konum seçimi kuralı, hız/yön gizliliği (rıza var/yok, kendisi), e-posta değiştirme akışı (kod, süre, hız sınırı, var olan adres), fotoğraf yükleme/erişim yetkisi.
- Mevcut `yolculuk_test.php`, `api_test.php`, Flutter testleri geçmeye devam eder.
- Gerçek cihaz denemesi kullanıcıda (araçla ve yürüyerek kısa bir tur).

## Kurucuya bırakılanlar

- Yerel kodun yapısı (MethodChannel/EventChannel, Android'de BroadcastReceiver + SharedPreferences ile isolate'ler arası paylaşım).
- İşaret kaydırmanın kare sayısı ve zamanlaması, rozet çizimleri.
- Hibrit görünümde stilin hangi katmanlarının üstte bırakılacağı.
- Migration numaraları ve tablo sütun tipleri.
- Ekran yerleşimlerinin ayrıntıları (mevcut tema ve bileşenlerle).
