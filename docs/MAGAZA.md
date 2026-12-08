# Mağaza başvurusu

Arka planda konum kullanan uygulamalar Google Play ve App Store'da ek incelemeden geçer. Bu belgedeki metinler başvuru formlarına doğrudan kopyalanabilir. Uygulamanın gerçek davranışıyla örtüşürler; uygulama değişirse metinleri de güncelleyin.

## Mağaza adları

| | Mağazada görünen ad | Telefonda görünen ad |
|---|---|---|
| App Store | `Ailem Nerede: Aile Güvenliği` ("Ailem Nerede?" adı App Store'da başka bir geliştiricide) | `Ailem Nerede?` |
| Google Play | `Ailem Nerede? Aile Konumu` | `Ailem Nerede?` |

App Store'da mağaza adı benzersiz olmalı, en çok 30 karakter. Telefondaki ad (`CFBundleDisplayName`) ondan ayrıdır ve değişmez. Alt başlık önerisi (30 karakter): `Okula vardı mı? Sormadan bil`.

## Diller ve cihazlar

- Uygulama **Türkçe ve İngilizce**dir. Telefonun dili Türkçeyse Türkçe, diğer bütün dillerde İngilizce açılır; Ben > Dil'den sabitlenebilir. Sunucu hata mesajlarını ve akışı isteğin diline, bildirimleri alıcının kayıtlı diline göre üretir.
- iOS sürümü **yalnızca iPhone**'dur (iPad ekran görüntüsü gerekmez).
- Mağaza metinleri iki dilde `app/magaza/metadata/tr` ve `app/magaza/metadata/en-US` altındadır; İngilizce (ABD) sayfa, Türkçe dışındaki bütün ülkelerde gösterilir.

| | Türkçe | İngilizce |
|---|---|---|
| Destek URL'si | `https://ailemnerede.com.tr/destek` | `https://ailemnerede.com.tr/en/support` |
| Gizlilik politikası | `https://ailemnerede.com.tr/gizlilik` | `https://ailemnerede.com.tr/en/privacy` |
| Tanıtım sitesi | `https://ailemnerede.com.tr` | `https://ailemnerede.com.tr/en` |

## App Store Connect'e yükleme

**Mağaza (App Store Connect)** iş akışı (`.github/workflows/magaza.yml`) `app/magaza/` altındaki metinleri ve ekran görüntülerini App Store Connect'teki sürüm sayfasına yükler. Yalnızca elle çalışır: Actions > Mağaza > Run workflow. İncelemeye **göndermez**. Push ile çalışmaz, çünkü fastlane incelemede bekleyen sürümü de düzenler. Bir sürüm incelemedeyken bu iş akışını çalıştırmayın ve `app/pubspec.yaml` sürümünü yükseltmeyin; yeni sürümü, önceki sürüm yayımlandıktan sonra hazırlayın.

- Ekran görüntüleri: `app/magaza/screenshots/<dil>/1.png` … `5.png`, 6,9 inç (1320×2868). App Store aramasında ilk üçü görünür.
- **Header and Search Results** (iOS 27 ve sonrası, isteğe bağlı): `app/magaza/creative/<dil>/header.png` (3840×1646, 21:9) ve `search.png` (3840×2560, 3:2). İş akışı bunları yüklemez: App Store Connect > sürüm sayfası > Product Page Information > **Header and Search Results** sekmesinde Header ve Search Results alanlarına her dil için sürükleyip bırakın. Yeniden üretmek için `app/magaza/creative/olustur.js`.
- İnceleme notları ve demo kullanıcı adı: `app/magaza/metadata/review_information/`. Demo şifresi depoda tutulmaz (depo herkese açık): ya App Store Connect'te elle girilir ya da `DEMO_REVIEW_PASSWORD` secret'ı tanımlanır.
- "App Store Connect hazırlığı" iş akışı (`.github/scripts/asc_hazirla.py`) API anahtarıyla en yeni build'i seçer, yaş derecelendirmesini, ücretsiz fiyatı, tüm ülkeleri, içerik haklarını ve inceleme bilgisini (REVIEW_* ve DEMO_REVIEW_PASSWORD secret'larıyla) yazar. "App Store incelemesine gönder" iş akışı (`.github/scripts/asc_gonder.py`, yalnızca elle) gönderimi yapar.
- Apple'ın API'ye kapalı tuttukları (App Store Connect'te bir kez elle): App Privacy etiketleri (aşağıdaki tablo, sonra Publish), App Information'daki uyum formları (yapay zekâ içeriği, güvenlik), Header / Search Results görselleri.

### Yaş derecelendirmesi (Age Rating)

App Store Connect > uygulama > App Information > **Age Rating** > Edit:

- **Made for Kids** seçilmez ve uygulama **Kids** kategorisine konmaz. Uygulama aileler içindir ama hedef kitlesi çocuklar değildir; Kids kategorisi reklamsızlık dışında ek yükümlülükler (üçüncü taraf bağlantı ve satın alma kısıtları, veli kapısı vb.) getirir.
- Anketi dürüst yanıtlayın: şiddet, cinsellik, küfür, korku, kumar, alkol/uyuşturucu, tıbbi bilgi gibi içerik soruları → **None**.
- "Unrestricted Web Access" → **No** (uygulama genel web tarayıcısı içermez; yalnızca kendi sayfalarımız ve mağaza bağlantısı açılır).
- Kullanıcıların birbirine konum paylaştığı ve kullanıcı içeriği (çember/yer adları) bulunduğu sorulursa → **Yes**; bu uygulamanın temel işlevidir. Sohbet özelliği kapalıyken açık uçlu kullanıcıdan kullanıcıya mesajlaşma yoktur.
- Beklenen sonuç: içerik açısından en düşük sınıf (4+); App Store'un yeni yaş sınıflarında konum paylaşımı nedeniyle daha yüksek bir sınıf (ör. 9+/13+) önerilirse kabul edin, düşürmeye çalışmayın.

## Güncelleme barı

Uygulama her açılışta ve öne her gelişte (en çok saatte bir) `GET /api/v1/app/version` ile mağazadaki son sürümü sorar; kurulu sürüm eskiyse ekranın üstünde "Yeni sürüm hazır · Güncelle" barı çıkar, Güncelle mağaza sayfasını açar.

- **iOS:** sürüm App Store'dan kendiliğinden öğrenilir (saatte bir). Yeni sürüm onaylanıp yayımlandıktan sonra App Store'un sürüm bilgisini güncellemesi birkaç saat sürebilir. Hemen göstermek ya da bir sürümü atlamak için `config.php` > `mobile.ios_latest_version`.
- **Android:** Play'in herkese açık sürüm sorgusu yoktur; Play'de yeni sürüm yayımlanınca `config.php` > `mobile.android_latest_version` elle yazılır (ör. `'1.0.1'`).
- Uygulama kodu kablosuz (OTA) güncellenmez; her değişiklik mağazadan yeni sürümle gelir. Bar, bu yeni sürümü kullanıcıya haber verir.

## Temel ilke

Ailem Nerede? bir **aile konum paylaşım** uygulamasıdır, gizli takip uygulaması değildir:

- Her aile üyesi uygulamayı kendi telefonuna kendisi kurar ve davet koduyla kendisi katılır. Kimse başkasının telefonuna uzaktan eklenemez.
- Konum paylaşılırken Android'de kalıcı bildirim görünür. iOS'ta "Uygulamayı Kullanırken" izninde ekranın üstündeki konum göstergesini iOS kendisi gösterir; "Her zaman" izninde gösterge istenmez (`showsBackgroundLocationIndicator` kapalı). Her iki platformda genel paylaşım durumu Ben sekmesinde, seçili çemberdeki durum haritanın üstünde her zaman yazar.
- Her üye paylaşımını istediği an, çember bazında kapatabilir; kapattığında diğer üyelere bildirilir.
- Uygulama simgesi gizlenmez, uygulama kendini saklamaz.

## Google Play

### Konum izinleri beyanı (Permissions declaration form)

**Arka planda konum erişimi gerektiren temel özellik:**

> Ailem Nerede? aile üyelerinin birbirlerinin konumunu bir aile çemberi içinde paylaşmasını sağlar. Kullanıcı "Okul" veya "Ev" gibi yerler tanımladığında, aile üyesi bu yerlere vardığında veya ayrıldığında ("Okula vardı", "Evden çıktı") ailesine bildirim gider. Bu bildirimlerin uygulama kapalıyken de çalışması için arka planda konum erişimi gerekir. Konum yalnızca kullanıcının kendisinin katıldığı çemberlerdeki aile üyeleriyle paylaşılır, reklam veya başka amaçla kullanılmaz ve satılmaz.

**Video için akış (30 sn yeterli):**

1. Uygulamayı aç, kayıt ol (aydınlatma metni ve açık rıza onay kutuları görünür).
2. Çember kur, davet kodunu göster.
3. "Konumunu çemberinle paylaş" tanıtım ekranı (ön plan açıklaması) → "Devam et" → sistem izin penceresi → "Uygulamayı kullanırken" → ikinci açıklama → ayarlarda "Her zaman izin ver".
4. Bildirim çubuğundaki kalıcı "Konumun çemberinle paylaşılıyor" bildirimini göster.
5. Yerler sekmesinde "Okul" ekle, başka bir telefonda "Okula vardı" bildirimini göster.
6. Ben sekmesinde paylaşımı kapat.

### Fiziksel etkinlik izni (`ACTIVITY_RECOGNITION`)

Play Console'da ayrı izin beyan formu istenmez; Veri güvenliği formunda "Sağlık ve fitness > Fitness bilgisi" işaretlenir (fiziksel etkinlik bilgisi). Gerekçe (inceleme sorulursa):

> The app shows family members whether a member is driving, walking, running or cycling ("Araçta", "Yürüyor"), and uses Android's Activity Recognition Transition API to detect this reliably and to save battery while the phone is still. Raw sensor data never leaves the phone; only the resulting status label is sent with the location point to the user's own family circle. The permission is optional: the app asks for it on a separate explanation screen and works without it, estimating the status from speed.

### Ön plan hizmeti (Foreground service) beyanı

- Tür: `location`
- Açıklama: "Kullanıcının konumunu ailesiyle paylaşması ve yer bildirimlerinin uygulama kapalıyken çalışması için. Hizmet çalıştığı sürece kalıcı bildirim gösterilir, kullanıcı paylaşımı uygulama içinden kapatabilir."

### Veri güvenliği (Data safety) formu

| Veri türü | Toplanıyor | Paylaşılıyor | Amaç | Zorunlu |
|---|---|---|---|---|
| Tam konum | Evet | Hayır* | Uygulama işlevselliği | Evet |
| Yaklaşık konum | Evet | Hayır* | Uygulama işlevselliği | Evet |
| Ad | Evet | Hayır | Hesap yönetimi, uygulama işlevselliği | Evet |
| E-posta adresi | Evet | Hayır | Hesap yönetimi | Evet |
| Uygulama içi mesajlar (sohbet açıksa) | Evet | Hayır | Uygulama işlevselliği | Hayır |
| Cihaz veya diğer kimlikler (bildirim jetonu) | Evet | Hayır | Uygulama işlevselliği | Hayır |
| Pil düzeyi ve şarj durumu | Evet ("Diğer" > "Diğer veri türleri" olarak; iOS'ta Other Data) | Hayır | Uygulama işlevselliği | Evet |
| Uygulama etkinliği > Uygulama etkileşimleri (günlük aktiflik günü; iOS'ta Usage Data > Product Interaction) | Evet | Hayır | Analiz | Evet |
| Uygulama bilgileri ve performansı > Tanılama (cihaz platformu, modeli, uygulama sürümü; iOS'ta Diagnostics > Other Diagnostic Data) | Evet | Hayır | Uygulama işlevselliği, analiz | Evet |
| Fitness bilgisi (hareket durumu: araçta, yürüyor, koşuyor, bisiklette; ham sensör verisi değil) | Evet | Hayır* | Uygulama işlevselliği | Hayır |
| Fotoğraflar (profil fotoğrafı) | Evet | Hayır* | Uygulama işlevselliği | Hayır |
| Finansal bilgiler > Satın alma geçmişi (Pro aboneliği: ürün, durum, bitiş tarihi; ödeme bilgisi Google Play'de kalır) | Evet | Hayır | Uygulama işlevselliği | Hayır |
| Kişisel bilgiler > Telefon numarası (yalnızca sigorta teklif talebinde, kişinin isteğiyle acenteye iletilir) | Evet | Hayır** | Uygulama işlevselliği | Hayır |

\* Kullanıcının kendi çember üyeleriyle paylaşımı, Google'ın tanımına göre "üçüncü tarafla paylaşım" sayılmaz (kullanıcının başlattığı aktarım).
\** Teklif talebi kişinin kendi başlattığı ve acenteye gideceğini açıkça onayladığı bir aktarımdır; Google bunu "paylaşım" saymaz. Konum ve sürüş verisi acenteye gitmez.

- Veriler aktarım sırasında şifreleniyor mu? **Evet** (HTTPS).
- Kullanıcı verilerinin silinmesini isteyebilir mi? **Evet**: uygulamada Ben > Hesap ayarları > Hesabımı sil, web'de https://ailemnerede.com.tr/hesap-silme
- Hesap silme bağlantısı (Play Console > Uygulama içeriği): `https://ailemnerede.com.tr/hesap-silme`
- Gizlilik politikası: `https://ailemnerede.com.tr/gizlilik`

### Hedef kitle

Uygulama aileler içindir. 13 yaş altı çocuklar **hedef kitle olarak seçilmemelidir**; çocuğun telefonunda kullanım veli onayıyla yapılır: kayıtta yaş grubu seçilir; 13-17 yaş için "en az 13 yaşındayım" beyanı (`age_13_plus`) ve veli onayı (`guardian`) zorunludur, 13 yaşından küçükler kendi hesabını açamaz (sunucu da reddeder). "Aileler için tasarlandı" programına katılmak, ek çocuk politikası yükümlülükleri getirir; ilk sürümde önerilmez.

## App Store

### Info.plist açıklamaları (uygulamada mevcut)

- `NSLocationWhenInUseUsageDescription`: Konumunu aile çemberinle paylaşmak ve haritada göstermek için kullanılır. Konumunu yalnızca çemberindekiler görür.
- `NSLocationAlwaysAndWhenInUseUsageDescription`: Uygulama kapalıyken de konumunu çemberinle paylaşmak ve okula veya eve vardığında ailene bildirim göndermek için kullanılır. Paylaşımı uygulamadan istediğin an kapatabilirsin.
- `NSMotionUsageDescription`: Araçta, yürürken ya da dururken olduğunu çemberine göstermek ve pili korumak için hareket durumun kullanılır. Hareket verin kimseyle paylaşılmaz, yalnızca durumun (ör. "Araçta") görünür.
- `NSPhotoLibraryUsageDescription`: Profil fotoğrafı seçmek için kullanılır. Fotoğrafın yalnızca çemberindekilere görünür.
- `NSCameraUsageDescription`: Profil fotoğrafı çekmek için kullanılır. Fotoğrafın yalnızca çemberindekilere görünür.

### İnceleme notları (App Review Information > Notes)

> Ailem Nerede? is a family location sharing app. Each family member installs the app on their own phone and joins the family circle with an invite code; nobody can be added or tracked without installing the app themselves. Background location is used so that family members get "arrived at school" / "left home" notifications for places they define. The app always shows the sharing status: overall on the "Ben" tab and for the selected circle at the top of the map. Each member can pause sharing per circle at any time. With While Using permission iOS shows the background location indicator; with Always permission the app does not request it (showsBackgroundLocationIndicator is off).
>
Güncel inceleme notu `app/magaza/metadata/review_information/notes.txt` dosyasındadır ve iş akışıyla yüklenir.

Demo hesap canlı sunucuda kuruludur: `review@ailemnerede.balkay.net` (Alex), "Demo Family" çemberinde Emma (`review.emma@ailemnerede.balkay.net`) ve Leo (`review.leo@ailemnerede.balkay.net`) ile birlikte; Home, School ve Work yerleri İstanbul'dadır. Bu üç hesabı silmeyin; şifre depoda tutulmaz. Emma ve Leo'nun şifresi rastgeledir, yalnızca Alex ile giriş yapılır.

### Göndermeden önce kontrol listesi

- [ ] Demo verisini incelemeye **göndermeden önce** yenileyin (konumlar, pil, akış güncel görünsün); inceleme sürerken çalıştırmayın (tazeleme cron'u yeter). Sunucuda `public_html` dizininden; şifre ekrana, kabuk geçmişine ve depoya yazılmaz:
  `read -rs AN_DEMO_PASSWORD; export AN_DEMO_PASSWORD; php database/demo_seed.php`
  Tekrar çalıştırılabilir. 6 saat içinde yeniden çalıştırılırsa akış olayları korunur (yeni olay kimliği ve bildirim yok); daha uzun aradan sonra akış olayları yeniden oluşturulur.
- [ ] Demo verisinin inceleme süresince taze kalması için cron satırı kurulu olsun (15 dakikada bir):
  `*/15 * * * * php /yol/public_html/cron/demo_tazele.php`
- [ ] Demo hesabıyla uygulamaya girip haritada Emma ve Leo'nun göründüğünü kontrol edin.
- [ ] App Privacy etiketleri ve yaş derecelendirmesi bu belgeyle aynı.

### Uygulama içi abonelik (Pro)

Pro satışı yönetim panelindeki `premium` bayrağıyla açılır; açmadan önce:

- [ ] App Store Connect > Abonelikler: "Ailem Nerede? Pro" grubu, `ailemnerede_pro_aylik` ve `ailemnerede_pro_yillik`; her biri için görünen ad, açıklama, fiyat ve **inceleme ekran görüntüsü** (Paketler ekranı). İlk abonelik, uygulamanın bir sürümüyle birlikte incelemeye gönderilir.
- [ ] Paid Applications sözleşmesi, banka ve vergi bilgileri App Store Connect'te etkin.
- [ ] Play Console'da aynı kimliklerle abonelikler ve temel planlar etkin; ödeme profili hazır.
- [ ] Sunucu anahtarları ve bildirim adresleri [TAM-PAKET.md](TAM-PAKET.md)'deki gibi girildi, sandbox satın alımı denendi.
- [ ] İnceleme notundaki "PLANS" ve "NOT IN THIS VERSION" paragrafları satışın açık olduğuna göre güncellendi (`app/magaza/metadata/review_information/notes.txt`).
- Paketler ekranı Apple'ın istediklerini gösterir: fiyat ve süre (mağazadan), otomatik yenileme açıklaması, Kullanım koşulları ve Gizlilik politikası bağlantıları, "Satın alımları geri yükle", Pro etkinken "Aboneliği yönet".

**Gold ve sigorta için uyarı:** Gold kartı "Yakında" olarak görünür ve ön gösterimdeki iki özellik (öneriler, teklif talebi) gerçekten çalışır. Teklif talebi bir sigorta acentesine kişisel bilgi iletir; Apple 5.1.1(ix), düzenlemeye tabi finansal hizmetlerin uygulamasının bu hizmeti sunan **tüzel kişi** hesabından yayımlanmasını ister. Uygulama bireysel geliştirici hesabındaysa teklif talebini (`insurance_requests` bayrağı ya da acente ayarı) incelemeden önce kapalı tutun ya da uygulamayı acentenin/şirketin hesabına taşıyın.

### App Privacy (Gizlilik etiketleri)

Bu tablo `app/ios/Runner/PrivacyInfo.xcprivacy` ve `app/magaza/app_privacy.json` (App Privacy iş akışı) ile birebir aynıdır; biri değişirse ötekiler de güncellenmelidir.

| App Store Connect'teki kategori > veri türü | Bizde ne | Kullanıcıya bağlı | İzleme (tracking) | Amaç |
|---|---|---|---|---|
| Location > **Precise Location** | Paylaşılan konum | Evet | Hayır | App Functionality |
| Contact Info > **Name** | Profil adı | Evet | Hayır | App Functionality |
| Contact Info > **Email Address** | Hesap e-postası | Evet | Hayır | App Functionality |
| Identifiers > **Device ID** | Cihaz kaydı / push jetonu | Evet | Hayır | App Functionality |
| User Content > **Other User Content** | Çember ve yer adları (sohbet açılırsa mesajlar). SOS yalnızca konum gönderir, metin içermez | Evet | Hayır | App Functionality |
| Other Data > **Other Data Types** | Pil düzeyi ve şarj durumu (çember üyelerine gösterilir) | Evet | Hayır | App Functionality |
| Usage Data > **Product Interaction** | Günlük aktiflik günü (yönetici paneli DAU/MAU) | Evet | Hayır | Analytics |
| Diagnostics > **Other Diagnostic Data** | Cihaz platformu, modeli, uygulama sürümü | Evet | Hayır | App Functionality, Analytics |
| Health & Fitness > **Fitness** | Hareket durumu etiketi (araçta, yürüyor, koşuyor, bisiklette). CoreMotion'dan yalnızca etkinlik türü okunur, ham sensör verisi gönderilmez; Apple'ın tanımı Motion and Fitness API verisini kapsadığı için işaretlenir | Evet | Hayır | App Functionality |
| User Content > **Photos or Videos** | Profil fotoğrafı (isteğe bağlı; yalnızca çember üyelerine gösterilir) | Evet | Hayır | App Functionality |
| Purchases > **Purchase History** | Pro aboneliği: ürün, durum, bitiş tarihi (ödeme bilgisi Apple'da kalır) | Evet | Hayır | App Functionality |
| Contact Info > **Phone Number** | Yalnızca sigorta teklif talebinde (Gold ön gösterimi), kişinin açık rızasıyla acenteye iletilir | Evet | Hayır | App Functionality |

App Store Connect > uygulama > **App Privacy** > Get Started (ya da Edit) adımları:

1. "Do you or your third-party partners collect data from this app?" sorusuna **Yes, we collect data from this app**.
2. Veri türleri listesinde **yalnızca** tablodaki on iki kutuyu işaretleyin: Precise Location, Name, Email Address, Device ID, Other User Content, Other Data Types, Product Interaction, Other Diagnostic Data, Fitness, Photos or Videos, Purchase History, Phone Number. Coarse Location, Crash Data, Performance Data, Advertising Data ve diğerlerini **işaretlemeyin**.
3. Her veri türü için açılan sorularda:
   - Amaç: tablodaki "Amaç" sütununda yazanları işaretleyin (App Functionality ve/veya Analytics); Third-Party Advertising, Developer's Advertising or Marketing, Product Personalization **işaretlenmez**.
   - "Is this data linked to the user's identity?" → **Yes** (hepsi).
   - "Do you or your third-party partners use this data for tracking purposes?" → **No** (hepsi).
4. Publish ile yayımlayın.

"Data Used to Track You": **Hiçbiri**. Uygulamada reklam SDK'sı veya üçüncü taraf analitik SDK'sı yoktur; tek istatistik, sunucunun kendi tuttuğu günlük aktiflik sayımıdır (konum içermez, kimseyle paylaşılmaz).

### Hesap silme

App Store yönergesi 5.1.1(v): uygulama içinden hesap silme zorunludur. Ben > Hesap ayarları > Hesabımı sil ile mevcut.

## KVKK kontrol listesi

- [x] Aydınlatma metni kayıttan önce gösteriliyor ve onaylanıyor (`kvkk_notice`)
- [x] Konum için açık rıza ayrı onay kutusu (`location`)
- [x] En az 13 yaş: 13-17 yaş için "en az 13 yaşındayım" beyanı (`age_13_plus`) ve veli/vasi onayı (`guardian`); 13 yaş altı kayıt sunucuda reddedilir
- [x] Yurt dışına aktarım (Firebase/APNs) için ayrı açık rıza (`push_abroad`), varsayılan kapalı
- [x] Rızalar sürümüyle, zamanıyla ve IP'siyle saklanıyor
- [x] Veri indirme (`/me/export`) ve hesap silme
- [x] Saklama süreleri: konum geçmişi 30 gün, akış 90 gün (cron)
- [x] Veriler sizin VPS'inizde, Türkiye'de (VPS'in fiziksel konumunu doğrulayın)
- [ ] Veri sorumlusu bilgileri `config.php` > `legal` içine girilecek
- [ ] Metinler bir hukukçu tarafından gözden geçirilecek
- [ ] VERBİS kaydı yükümlülüğü değerlendirilecek
- [x] Harita sağlayıcısı: OpenFreeMap (Macaristan, AB); aydınlatma metninde yazılı (uygulama harita isteklerinde konum değil yalnızca harita karesi koordinatı gönderir)
- [x] Uydu görüntüsü: Esri (ABD), yalnızca kullanıcı Uydu/Hibrit seçerse; aydınlatma metninde yazılı. IP adresi ve harita bölgesi yurt dışına gider: hukukçu KVKK m.9 kapsamında ayrı rıza gerekip gerekmediğini değerlendirmeli (OpenFreeMap için de aynı soru)
- [x] Hareket durumu ve profil fotoğrafı aydınlatma metninde, saklama süreleriyle
- [x] "Konum verisi asla satılmaz" taahhüdü gizlilik politikasında ve aydınlatma metninde
