# Paketler ve tam paket yol haritası

Paketlerin tasarımı: [superpowers/specs/2026-12-08-paketler-design.md](superpowers/specs/2026-12-08-paketler-design.md).

| | Ücretsiz | Pro | Gold (`gold_sale` açılınca satışta) |
|---|---|---|---|
| Harita, hareket durumu, yerler, SOS, günlük geçmiş | ✓ | ✓ | ✓ |
| Konum geçmişi | 30 gün | 90 gün | 90 gün |
| Yer sayısı (çember başına) | 30 | 100 | 100 |
| Sürüş raporu (üye başına yolculuklar, toplam km, en yüksek hız) | | ✓ | ✓ |
| Kaza algılama ve çember uyarısı (`crash_detection` bayrağı da açık olmalı) | | | ✓ |
| Sigorta önerileri, sigorta teklif talebi | herkese ön gösterimde | | |
| 7/24 yol yardımı, güvenli sürüş indirimi | | | yakında (ücretli kartta yer almaz) |

Bir abonelik bütün çemberi kapsar; satın alan kişi çemberde kaldıkça herkes yararlanır. Gold, Pro'nun her şeyini kapsar.

### Mağaza ürünleri

Dört ürün de tek abonelik grubundadır (grup adı "AilemNerede Paketler"; müşterinin gördüğü ad tr "Ailem Nerede? Paketler", en-US "Ailem Nerede? Plans"). Aynı Apple kimliği gruptan aynı anda tek abonelik tutabilir; Pro'dan Gold'a geçiş hemen (kalan süre iade edilir), Gold'dan Pro'ya geçiş dönem sonunda olur. Aile Paylaşımı kapalı (çember paylaşımı sunucuda).

| Ürün kimliği | Paket | Seviye (1 = en üst) | Süre | Türkiye fiyatı (onaylandı, 2026-12-09) |
|---|---|---|---|---|
| `ailemnerede_gold_aylik` | gold | 1 | 1 ay | ₺149,99 |
| `ailemnerede_gold_yillik` | gold | 1 | 1 yıl | ₺999,99 |
| `ailemnerede_pro_aylik` | pro | 2 | 1 ay | ₺99,99 |
| `ailemnerede_pro_yillik` | pro | 2 | 1 yıl | ₺699,99 |

Diğer ülkeler için ABD taban fiyatları (onaylandı): Pro $2.99 / $19.99, Gold $4.99 / $34.99. Ücretsiz deneme şimdilik yok: uygulama denemenin süresini ve sonraki ücretini ödeme ekranında göstermeden kurulmaz (Apple 3.1.2; bkz. MAGAZA.md). Ürün kimlikleri sonradan değiştirilemez ve yeniden kullanılamaz; sunucudaki `Magaza::PRODUCTS` ve `config.php` > `store.products` ile aynı olmalı.

## Özellik bayrakları

Yönetim paneli > Özellikler'den açılıp kapanır. Kapalıyken API `403 feature_disabled` döndürür ve uygulama ilgili girişi göstermez.

| Bayrak | Varsayılan | Ne açar |
|---|---|---|
| `premium` | kapalı | Pro satın alma (mağaza ürünleri onaylanıp anahtarlar girilince açın). Kapalıyken Pro kartı "Çok yakında" der |
| `gold_sale` | kapalı | Gold satışı: `GET /features` > `store.items` Gold ürünlerini de verir, Paketler'de Gold kartında aylık/yıllık düğmeler çıkar ve yeni Gold satın alımı doğrulanır (kapalıyken `403 feature_disabled`; önceden Gold olarak kayıtlı aboneliğin yenilemesi sürer, kayıtlı Pro'nun Gold'a yükseltmesi sürmez). Google'da kapı satın alım mağazada onaylanmadan önce uygulanır: reddedilen Gold onaylanmaz, Play 3 gün içinde iade eder; aynı kapı Play bildirimi (RTDN) yolunda da var. Apple'da Pro'dan Gold'a geçiş (iOS Ayarlar'dan da yapılabilir) satış kapalıyken kaydı Pro bırakır; satış açılınca bir sonraki sorguda Gold olur. `premium` ve `crash_detection` de açık olmalı (ikisinden biri kapalıysa Gold bildirilmez ve doğrulanmaz). Pro'ya bağlanamaz (herkese açık bayrak). Gold mağazada onaylanınca açın |
| `driving` | açık | Sürüş raporu; erişimi çemberin paketi belirler (Pro değilse `402 plan_required`) |
| `gold_preview` | açık | Paketler ekranındaki Gold kartı, sigorta önerileri, "Gold çıkınca haber ver" (Gold satıştayken ayrı "Gold'a gelecekler" kartı, "haber ver" olmadan) |
| `insurance_requests` | açık | Sigorta teklif talebi; `config.php` > `insurance.agency_name` ve `agency_email` de dolu olmalı, yoksa uygulama "yakında" der |
| `driving_score` | kapalı | Cihazdan ayrıntılı yolculuk (`POST /trips`: fren, hızlanma, telefon kullanımı); Gold yakında |
| `chat` | kapalı | Çember sohbeti |
| `crash_detection` | kapalı | Kaza algılama; Gold çemberindekilere (ya da yönetim panelinden beta erişimi verilenlere) açılır. Gold satışa çıkarken açın |

## Güvenli sürüş puanı (Gold, yakında)

1. **Yolculuk algılama (uygulama):** Konum akışındaki hız 25 km/sa üzerine 2 dakika çıkınca yolculuk başlar, 5 dakika 5 km/sa altında kalınca biter. Android'de Activity Recognition API (`IN_VEHICLE`) ve iOS'ta `CMMotionActivityManager` pil dostu bir tetikleyici olarak eklenebilir (Android'de `ACTIVITY_RECOGNITION`, iOS'ta `NSMotionUsageDescription` izni gerekir).
2. **Olaylar:** Sert fren (> 8 km/sa/sn yavaşlama), ani hızlanma, hız aşımı (yol hız sınırı için OSM `maxspeed` verisi veya sabit eşik), telefon kullanımı (yolculukta ekran açık kalma süresi).
3. **Puan:** 100'den olay başına düşülür. Gönderim `POST /trips` (`driving_score` bayrağı). Sigortacıyla paylaşım yalnızca kişinin ayrıca vereceği açık rızayla.
4. **Ekran:** bugünkü sürüş raporuna (Pro) olay sayıları ve puan eklenir.

## Kaza algılama (Gold, yakında)

1. `sensors_plus` ile ivmeölçer: hız 25 km/sa üzerindeyken 4 g üstü ani darbe ve ardından hızın 0'a düşmesi.
2. Telefonda 30 saniyelik geri sayımlı "İyi misin?" ekranı. İptal edilmezse `POST /crash-events` (sunucu çembere SOS önceliğinde bildirir).
3. Yanlış alarm `POST /crash-events/{id}/status` ile `false_alarm` olarak işaretlenir.
4. **Uyarı:** Bu özellik tıbbi veya acil durum hizmeti değildir; mağaza metinlerinde ve uygulamada "112'yi aramanın yerini tutmaz" açıklaması zorunlu tutulmalı.

## Pro ve Gold aboneliğini açma

1. **Mağaza ürünleri.** App Store Connect'te tek abonelik grubu ("AilemNerede Paketler") içinde dört otomatik yenilenen abonelik ([Mağaza ürünleri](#mağaza-ürünleri) tablosu; Gold seviye 1, Pro seviye 2). Play Console'da aynı kimliklerle dört abonelik ürünü ve birer temel plan. Fiyatları mağazada belirleyin; uygulama fiyatı mağazadan okur. `config.php` > `store.products` varsayılan listeye eklenir (aynı kimlikte config geçerlidir): eski bir config'te Gold kimlikleri olmasa da Gold tanınır. Mağaza tanınmayan bir ürün döndürürse yenileme sorgusu kaydı kapatmaz, yalnızca günlüğe yazar. Önce yalnızca Pro'yu incelemeye gönderin; Gold ürünleri hazır kalsın, `gold_sale` kapalı kalsın.
2. **Apple anahtarı.** Sunucu Apple satın alımlarını App Store Server API'ye sorarak doğrular; bunun için bir **In-App Purchase** anahtarı gerekir (TestFlight'a yüklemede kullanılan App Store Connect API anahtarı burada geçmez).
   1. App Store Connect > **Kullanıcılar ve Erişim** (Users and Access) > **Entegrasyonlar** (Integrations) > soldaki listeden **In-App Purchase** > **+** ile anahtar oluşturun (ad: ör. `ailemnerede-sunucu`).
   2. Sayfanın üstündeki **Issuer ID**'yi ve anahtarın satırındaki 10 karakterlik **Key ID**'yi not edin.
   3. **Download** ile `.p8` dosyasını indirin. Apple bu dosyayı **yalnızca bir kez** indirtir; kaybolursa anahtarı iptal edip yenisini oluşturursunuz.
   4. Sunucuya SSH ile root olarak bağlanıp çalıştırın:
      ```bash
      ailemnerede-guncelle --apple-anahtar
      ```
      Sırayla Issuer ID'yi, Key ID'yi (dosya adı `AuthKey_KEYID.p8` da olur) ve `.p8` dosyasının tüm içeriğini sorar; `.p8` yapıştırılırken ekranda görünmez, `-----END PRIVATE KEY-----` satırından sonra Enter'a basın. Komut biçimleri denetler, anahtarı Apple'da dener (önce canlı, sonra sandbox ortamı) ve `config/apple-iap.php` ile `config/apple-iap-anahtari-KEYID.php` dosyalarını sitenin kullanıcısıyla, 640 izinle yazar; `config.php`'ye dokunmaz, güncellemeler bu dosyaları korur. `config/apple-iap.php` varsa `config.php`'deki `store.apple.issuer_id`, `key_id` ve `private_key_file` değerlerinin yerine geçer.
   5. Sonuç: "Apple bağlantısı: tamam" ise bitti. Apple anahtarı reddederse (HTTP 401) hiçbir şey kaydedilmez, önceki anahtar yerinde kalır; ekrandaki maddeleri denetleyin (anahtar türü In-App Purchase mı, Issuer ID Entegrasyonlar sayfasındaki mi, sunucu saati doğru mu; yeni oluşturulan anahtar birkaç dakika sonra geçer). Apple'a o an ulaşılamazsa anahtar kaydedilir ve uyarı verilir; sonra `ailemnerede-guncelle --apple-anahtar --dene` ile yeniden deneyin.
   6. Denetim: `ailemnerede-guncelle --durum` çıktısında `Apple IAP anahtarı: var` görünür (anahtarın kendisi ve kimliği gösterilmez).

   Güncelleyici kurulu değilse aynı işi sitenin kullanıcısıyla yapın: `cd public_html && php deploy/apple-iap-kur.php` (`--dene`, `--durum` aynı). Root ile doğrudan çalıştırmayın: başka kullanıcıya ait kod ağacında reddeder (sitenin kodu root yetkisiyle yüklenmesin). Borudan da okunur: 1. satır Issuer ID, 2. satır Key ID, sonra `.p8` içeriği. Güncelleyici gizli girdiyi root'un kabuğunda okur ve PHP'yi root'un terminalinden ayrı (yeni oturumda, girdisi boru) çalıştırır. Anahtar yenilenirken önce yeni anahtar kendi Key ID'li dosyasına, sonra ayar yazılır; eski anahtar dosyası en son silinir, yarıda kalan yenileme eski anahtarı bozmaz.
3. **Google hizmet hesabı.** Google Cloud'da bir hizmet hesabı oluşturup Play Console > Kullanıcılar ve izinler'de uygulamaya "Finansal verileri görüntüleme" ve "Siparişleri ve abonelikleri yönetme" izniyle ekleyin. JSON'u `config/play-hizmet-hesabi.php` olarak kaydedin (FCM dosyasıyla aynı biçim) ve `store.google.service_account_file` ile gösterin.
4. **Mağaza bildirimleri.**
   - Apple: App Store Connect > uygulama > App Information > App Store Server Notifications: **Version 2**, üretim ve sandbox adresi `https://ailemnerede.com.tr/api/v1/subscriptions/webhook/apple`.
   - Google: Play Console > Para kazanma kurulumu > Gerçek zamanlı geliştirici bildirimleri için bir Pub/Sub konusu; konuya push aboneliği, uç nokta `https://ailemnerede.com.tr/api/v1/subscriptions/webhook/google?token=GIZLI` (GIZLI = `store.google.rtdn_token`). Bu anahtar ayarlı değilse Google'da abonelik bittikten sonra yeniden abone olanın yeni jetonu eski aboneliğe bağlanmaz (uygulama açılınca yine doğrulanır).
   - Bildirimin içeriğine güvenilmez: sunucu yalnızca hangi aboneliğin değiştiğini öğrenir ve durumu mağaza API'sinden okur.
5. **Cron.** Bildirim kaçarsa diye saatlik: `7 * * * * php /yol/public_html/cron/abonelik.php`.
6. **Aç.** Yönetim paneli > Özellikler > `premium`, ya da SSH'tan root olarak `ailemnerede-guncelle --ozellik premium ac` (kapatmak: `kapat`; argümansız `--ozellik` durumları gösterir). SSH'tan yalnızca `premium`, `gold_sale` ve `crash_detection` değiştirilebilir; `gold_sale`, `crash_detection` açık değilken açılmaz. Değişiklik yönetim paneli işlem günlüğüne "Özellik değişti" olarak, IP yerine `SSH` ile yazılır. Yönetim paneli > Pro sayfası satın alımları gösterir. Satın alma denemesinden (adım 7) önce açın: kapalıyken Pro kartı "Çok yakında" der, ürünler yüklenmez ve sunucu doğrulamayı `403 feature_disabled` ile reddeder.
7. **Deneme.** TestFlight ve Play iç test kanalında sandbox hesabıyla satın alın. `store.apple.environment = 'auto'` önce canlıya, bulamazsa sandbox'a sorar (App Review satın alımları sandbox'tadır). Bu yüzden TestFlight testçilerinin sandbox satın alımları da canlıda Pro açar; sandbox abonelikleri hızlı yenilenip kısa sürede kendiliğinden biter, yönetim panelinde ortamı `sandbox` görünür. Kişi başka çemberde Pro aboneliği varken Paketler'i açarsa ikinci abonelik satılmaz, aboneliği bu çembere taşıması önerilir (Android'de aylık/yıllık ikinci abonelik oluşmasın diye). Denemeyi kendi Ailem Nerede? hesabınızla yapın, inceleme demo hesabıyla (Alex) değil: abonelik çemberin tamamını kapsar, "Demo Family" Pro kalırsa inceleme ekibi satın alma düğmelerini göremez (`database/demo_seed.php` demo çemberinin sandbox kayıtlarını siler).
8. **Gold.** Göndermeden önce kullanım koşullarını (`server/src/Site/Pages/kosullar.php`, `en/terms.php`: Gold'un abonelik tanımı, Pro ↔ Gold geçişi, "Gold henüz satışta değildir" cümlesinin kaldırılması) güncelleyin ve inceleme ekibine kaza algılamanın geri sayımını gösterecek bir deneme yolu ekleyin. Gold'un iki aboneliği incelemeden geçince (ilk abonelik onaylandıktan sonra yeni uygulama sürümü gerekmez) `crash_detection` ve `gold_sale` bayraklarını açın. Uygulamanın bu sürümü Gold'u zaten satabilir; bayrak kapalıyken Gold ürünlerini hiç görmez.

Nasıl çalışır:

- Uygulama `in_app_purchase` ile satın alır, `POST /subscriptions/verify` ile sunucuya iletir (Apple: işlem kimliği, Google: satın alma jetonu). Sunucu mağazaya sorar; doğrulanmadan Pro açılmaz. Uygulama, satın alımı mağazada ancak sunucu doğruladıktan sonra tamamlar; sunucuya ulaşılamazsa bir sonraki açılışta yeniden doğrulanır (iOS satın alımı kendisi yeniden iletir; Android'de uygulama açılışta onaylanmamış satın alımları Google Play'e sorar, çünkü Play 3 gün içinde onaylanmayanı iade eder). Mağaza bildirimleri (webhook) IP başına dakikada 300 istekle sınırlıdır ve son bir dakikada sorulmuş abonelik yeniden sorulmaz. Sahte `test-…` makbuzları yalnızca test ortamında (ya da geliştirme ortamında `store.test_receipts` açıkken) kabul edilir, canlıda asla. Google satın alımını uygulama onaylayamadıysa sunucu onaylar.
- Mağaza anahtarları girilmemişse doğrulama `503 store_not_configured` döner, kişiye "Satın alımları geri yükle"yi denemesi söylenir.
- Aynı mağaza aboneliği başka bir Ailem Nerede? hesabına bağlıysa taşınmaz (`409 subscription_in_use`). Satın alan kişi aboneliğini "Satın alımları geri yükle" ile kendi başka çemberine taşıyabilir; uygulamanın kendiliğinden ilettiği yenilemeler aboneliği taşımaz.
- Satın alan kişi çemberden ayrılırsa çember ücretsize döner; geri gelirse Pro sürer.
- Pro ↔ Gold: App Store aynı gruptaki geçişi kendisi yapar (işlem kimliği aynı kalır). Google Play'de uygulama eski aboneliği `ChangeSubscriptionParam` ile değiştirir: yükseltme `withTimeProration` (hemen, kalan süre hesaba katılır), düşürme `deferred` (dönem sonunda). Yeni jeton eskisine bağlı gelir (`linkedPurchaseToken`); sunucu yükseltmede (ya da aynı paketin yenisinde) aynı kişinin eski kaydını kapatır, düşürmede eski Gold bitişine kadar sürer. Mağaza yanıtında birden çok kayıt varsa önce etkin olan, sonra üst paket, sonra en geç biten seçilir; `premium.own` da üst paketi verir.
- Eski uygulamalar `store.products` listesindeki her ürünü Pro kartında satar; bu yüzden o liste yalnızca Pro ürünlerini içerir. Yeni uygulamalar `store.items` (`[{id, tier}]`) okur.
- Saklama: Pro çembere üye olanların konum geçmişi ve yolculukları 90 gün, diğerlerininki `retention.history_days` (30) gün tutulur (`cron/temizlik.php`).
- Test ortamında (`app.env = test`) `test-<durum>-<kimlik>[-<ürün>]` biçimli makbuzlar mağazaya sorulmadan kabul edilir (`tests/paket_test.php`).

## Gold ön gösterimi: sigorta

1. `config.php` > `insurance`: `agency_name`, `agency_email` (talepler buraya gider), isteğe bağlı `agency_license` (SEDDK / levha no, uygulamada görünür) ve `agency_phone`.
2. Talepler yönetim paneli > **Sigorta** sayfasında listelenir; durum (Yeni, Arandı, Kapandı) oradan güncellenir. Aynı sayfada "Gold çıkınca haber ver" diyenlerin sayısı görünür.
3. Talepte yalnızca kişinin adı, e-postası, yazdığı telefon, sigorta türü ve notu gider. Konum, geçmiş ve sürüş verisi gitmez. Kişi gönderirken ayrı bir açık rıza verir (`consents.insurance_share`).
4. Sigorta önerileri tamamen cihazda hesaplanır (`app/lib/screens/paketler/sigorta_onerileri.dart`); yanıtlar sunucuya gitmez.
5. Talepler 2 yıl sonra `cron/temizlik.php` ile silinir.

## Diğer fikirler

- Yer bildirimlerinde saat aralığı (ör. yalnızca hafta içi 07:00-17:00)
- Haftalık aile özeti bildirimi
- Kendi tile sunucusu ile tamamen yerli harita
- Apple Watch / Wear OS SOS kısayolu
