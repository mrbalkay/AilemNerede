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
| Destek URL'si | `https://ailemnerede.balkay.net/destek` | `https://ailemnerede.balkay.net/en/support` |
| Gizlilik politikası | `https://ailemnerede.balkay.net/gizlilik` | `https://ailemnerede.balkay.net/en/privacy` |
| Tanıtım sitesi | `https://ailemnerede.balkay.net` | `https://ailemnerede.balkay.net/en` |

## App Store Connect'e yükleme

**Mağaza (App Store Connect)** iş akışı (`.github/workflows/magaza.yml`) `app/magaza/` altındaki metinleri ve ekran görüntülerini App Store Connect'teki sürüm sayfasına yükler. `app/magaza/**` değişince kendiliğinden, ya da Actions > Mağaza > Run workflow ile çalışır. İncelemeye **göndermez**.

- Ekran görüntüleri: `app/magaza/screenshots/<dil>/1.png` … `5.png`, 6,9 inç (1320×2868). App Store aramasında ilk üçü görünür.
- **Header and Search Results** (iOS 27 ve sonrası, isteğe bağlı): `app/magaza/creative/<dil>/header.png` (3840×1646, 21:9) ve `search.png` (3840×2560, 3:2). İş akışı bunları yüklemez: App Store Connect > sürüm sayfası > Product Page Information > **Header and Search Results** sekmesinde Header ve Search Results alanlarına her dil için sürükleyip bırakın. Yeniden üretmek için `app/magaza/creative/olustur.js`.
- İnceleme notları ve demo kullanıcı adı: `app/magaza/metadata/review_information/`. Demo şifresi depoda tutulmaz (depo herkese açık): ya App Store Connect'te elle girilir ya da `DEMO_REVIEW_PASSWORD` secret'ı tanımlanır.
- İş akışının dolduramadıkları (App Store Connect'te elle): yaş derecelendirmesi, App Privacy etiketleri (aşağıdaki tablo), inceleme iletişim bilgisi (ad, telefon, e-posta), derleme seçimi, fiyat ve ülkeler.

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
| Pil düzeyi | Evet ("Diğer" olarak) | Hayır | Uygulama işlevselliği | Evet |

\* Kullanıcının kendi çember üyeleriyle paylaşımı, Google'ın tanımına göre "üçüncü tarafla paylaşım" sayılmaz (kullanıcının başlattığı aktarım).

- Veriler aktarım sırasında şifreleniyor mu? **Evet** (HTTPS).
- Kullanıcı verilerinin silinmesini isteyebilir mi? **Evet**: uygulamada Ben > Hesabımı sil, web'de https://ailemnerede.balkay.net/hesap-silme
- Hesap silme bağlantısı (Play Console > Uygulama içeriği): `https://ailemnerede.balkay.net/hesap-silme`
- Gizlilik politikası: `https://ailemnerede.balkay.net/gizlilik`

### Hedef kitle

Uygulama aileler içindir. 13 yaş altı çocuklar **hedef kitle olarak seçilmemelidir**; çocuğun telefonunda kullanım veli onayıyla (kayıtta "18 yaşından küçüğüm" + veli onayı) yapılır. "Aileler için tasarlandı" programına katılmak, ek çocuk politikası yükümlülükleri getirir; ilk sürümde önerilmez.

## App Store

### Info.plist açıklamaları (uygulamada mevcut)

- `NSLocationWhenInUseUsageDescription`: Konumunu aile çemberinle paylaşmak ve haritada göstermek için kullanılır. Konumunu yalnızca çemberindekiler görür.
- `NSLocationAlwaysAndWhenInUseUsageDescription`: Uygulama kapalıyken de konumunu çemberinle paylaşmak ve okula veya eve vardığında ailene bildirim göndermek için kullanılır. Paylaşımı uygulamadan istediğin an kapatabilirsin.

### İnceleme notları (App Review Information > Notes)

> Ailem Nerede? is a family location sharing app. Each family member installs the app on their own phone and joins the family circle with an invite code; nobody can be added or tracked without installing the app themselves. Background location is used so that family members get "arrived at school" / "left home" notifications for places they define. The app always shows the sharing status: overall on the "Ben" tab and for the selected circle at the top of the map. Each member can pause sharing per circle at any time. With While Using permission iOS shows the background location indicator; with Always permission the app does not request it (showsBackgroundLocationIndicator is off).
>
Güncel inceleme notu `app/magaza/metadata/review_information/notes.txt` dosyasındadır ve iş akışıyla yüklenir.

Demo hesap canlı sunucuda kuruludur: `review@ailemnerede.balkay.net` (Alex), "Demo Family" çemberinde Emma ve Leo ile birlikte; Home, School ve Work yerleri İstanbul'dadır. Bu üç hesabı silmeyin; şifre depoda tutulmaz.

### App Privacy (Gizlilik etiketleri)

| Veri | Kullanıcıya bağlı | İzleme (tracking) | Amaç |
|---|---|---|---|
| Precise Location | Evet | Hayır | App Functionality |
| Name, Email Address | Evet | Hayır | App Functionality |
| Other User Content (sohbet) | Evet | Hayır | App Functionality |
| Device ID (push jetonu) | Evet | Hayır | App Functionality |

"Data Used to Track You": **Hiçbiri**. Uygulamada reklam veya analitik SDK'sı yoktur.

### Hesap silme

App Store yönergesi 5.1.1(v): uygulama içinden hesap silme zorunludur. Ben > Hesabımı sil ile mevcut.

## KVKK kontrol listesi

- [x] Aydınlatma metni kayıttan önce gösteriliyor ve onaylanıyor (`kvkk_notice`)
- [x] Konum için açık rıza ayrı onay kutusu (`location`)
- [x] 18 yaş altı için veli/vasi onayı (`guardian`)
- [x] Yurt dışına aktarım (Firebase/APNs) için ayrı açık rıza (`push_abroad`), varsayılan kapalı
- [x] Rızalar sürümüyle, zamanıyla ve IP'siyle saklanıyor
- [x] Veri indirme (`/me/export`) ve hesap silme
- [x] Saklama süreleri: konum geçmişi 30 gün, akış 90 gün (cron)
- [x] Veriler sizin VPS'inizde, Türkiye'de (VPS'in fiziksel konumunu doğrulayın)
- [ ] Veri sorumlusu bilgileri `config.php` > `legal` içine girilecek
- [ ] Metinler bir hukukçu tarafından gözden geçirilecek
- [ ] VERBİS kaydı yükümlülüğü değerlendirilecek
- [x] Harita sağlayıcısı: OpenFreeMap (Macaristan, AB); aydınlatma metninde yazılı (uygulama harita isteklerinde konum değil yalnızca harita karesi koordinatı gönderir)
