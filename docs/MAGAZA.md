# Mağaza başvurusu

Arka planda konum kullanan uygulamalar Google Play ve App Store'da ek incelemeden geçer. Bu belgedeki metinler başvuru formlarına doğrudan kopyalanabilir. Uygulamanın gerçek davranışıyla örtüşürler; uygulama değişirse metinleri de güncelleyin.

## Mağaza adları

| | Mağazada görünen ad | Telefonda görünen ad |
|---|---|---|
| App Store | `Ailem Nerede: Aile Güvenliği` ("Ailem Nerede?" adı App Store'da başka bir geliştiricide) | `Ailem Nerede?` |
| Google Play | `Ailem Nerede? Aile Konumu` | `Ailem Nerede?` |

App Store'da mağaza adı benzersiz olmalı, en çok 30 karakter. Telefondaki ad (`CFBundleDisplayName`) ondan ayrıdır ve değişmez. Alt başlık önerisi (30 karakter): `Okula vardı mı? Sormadan bil`.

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
| Pil düzeyi | Evet ("Diğer" olarak) | Hayır | Uygulama işlevselliği | Evet |
| Fitness bilgisi (hareket durumu: araçta, yürüyor, koşuyor, bisiklette; ham sensör verisi değil) | Evet | Hayır* | Uygulama işlevselliği | Hayır |
| Fotoğraflar (profil fotoğrafı) | Evet | Hayır* | Uygulama işlevselliği | Hayır |

\* Kullanıcının kendi çember üyeleriyle paylaşımı, Google'ın tanımına göre "üçüncü tarafla paylaşım" sayılmaz (kullanıcının başlattığı aktarım).

- Veriler aktarım sırasında şifreleniyor mu? **Evet** (HTTPS).
- Kullanıcı verilerinin silinmesini isteyebilir mi? **Evet**: uygulamada Ben > Hesap ayarları > Hesabımı sil, web'de https://ailemnerede.balkay.net/hesap-silme
- Hesap silme bağlantısı (Play Console > Uygulama içeriği): `https://ailemnerede.balkay.net/hesap-silme`
- Gizlilik politikası: `https://ailemnerede.balkay.net/gizlilik`

### Hedef kitle

Uygulama aileler içindir. 13 yaş altı çocuklar **hedef kitle olarak seçilmemelidir**; çocuğun telefonunda kullanım veli onayıyla (kayıtta "18 yaşından küçüğüm" + veli onayı) yapılır. "Aileler için tasarlandı" programına katılmak, ek çocuk politikası yükümlülükleri getirir; ilk sürümde önerilmez.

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
> Demo account: [e-posta] / [şifre]. The account is already in a circle with a second demo member so that the map, places and feed are populated.

İnceleme için iki demo hesabı kurun, ikisini aynı çembere ekleyin ve birkaç yer tanımlayın.

### App Privacy (Gizlilik etiketleri)

| Veri | Kullanıcıya bağlı | İzleme (tracking) | Amaç |
|---|---|---|---|
| Precise Location | Evet | Hayır | App Functionality |
| Name, Email Address | Evet | Hayır | App Functionality |
| Other User Content (sohbet) | Evet | Hayır | App Functionality |
| Device ID (push jetonu) | Evet | Hayır | App Functionality |
| Photos or Videos (profil fotoğrafı, isteğe bağlı) | Evet | Hayır | App Functionality |
| Fitness (hareket durumu etiketi: araçta, yürüyor, koşuyor, bisiklette) | Evet | Hayır | App Functionality |

Apple'ın "Fitness" tanımı Motion and Fitness API'den gelen verileri açıkça kapsar. Uygulama CoreMotion'dan yalnızca etkinlik türünü okur ve sunucuya yalnızca etiketi gönderir, yine de bu kategori işaretlenir (eksik beyan inceleme reddi sebebidir).

"Data Used to Track You": **Hiçbiri**. Uygulamada reklam veya analitik SDK'sı yoktur.

### Hesap silme

App Store yönergesi 5.1.1(v): uygulama içinden hesap silme zorunludur. Ben > Hesap ayarları > Hesabımı sil ile mevcut.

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
- [x] Uydu görüntüsü: Esri (ABD), yalnızca kullanıcı Uydu/Hibrit seçerse; aydınlatma metninde yazılı. IP adresi ve harita bölgesi yurt dışına gider: hukukçu KVKK m.9 kapsamında ayrı rıza gerekip gerekmediğini değerlendirmeli (OpenFreeMap için de aynı soru)
- [x] Hareket durumu ve profil fotoğrafı aydınlatma metninde, saklama süreleriyle
- [x] "Konum verisi asla satılmaz" taahhüdü gizlilik politikasında ve aydınlatma metninde
