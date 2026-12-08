# Paketler ve tam paket yol haritası

Paketlerin tasarımı: [superpowers/specs/2026-12-08-paketler-design.md](superpowers/specs/2026-12-08-paketler-design.md).

| | Ücretsiz | Pro | Gold (yakında) |
|---|---|---|---|
| Harita, hareket durumu, yerler, SOS, günlük geçmiş | ✓ | ✓ | ✓ |
| Konum geçmişi | 30 gün | 90 gün | 90 gün |
| Yer sayısı (çember başına) | 30 | 100 | 100 |
| Sürüş raporu (üye başına yolculuklar, toplam km, en yüksek hız) | | ✓ | ✓ |
| Sigorta önerileri, sigorta teklif talebi | | | ön gösterimde açık |
| Kaza algılama, 7/24 yol yardımı, güvenli sürüş indirimi | | | yakında |

Bir abonelik bütün çemberi kapsar; satın alan kişi çemberde kaldıkça herkes yararlanır.

## Özellik bayrakları

Yönetim paneli > Özellikler'den açılıp kapanır. Kapalıyken API `403 feature_disabled` döndürür ve uygulama ilgili girişi göstermez.

| Bayrak | Varsayılan | Ne açar |
|---|---|---|
| `premium` | kapalı | Pro satın alma (mağaza ürünleri onaylanıp anahtarlar girilince açın). Kapalıyken Pro kartı "Çok yakında" der |
| `driving` | açık | Sürüş raporu; erişimi çemberin paketi belirler (Pro değilse `402 plan_required`) |
| `gold_preview` | açık | Paketler ekranındaki Gold kartı, sigorta önerileri, "Gold çıkınca haber ver" |
| `insurance_requests` | açık | Sigorta teklif talebi; `config.php` > `insurance.agency_name` ve `agency_email` de dolu olmalı, yoksa uygulama "yakında" der |
| `driving_score` | kapalı | Cihazdan ayrıntılı yolculuk (`POST /trips`: fren, hızlanma, telefon kullanımı); Gold yakında |
| `chat` | kapalı | Çember sohbeti |
| `crash_detection` | kapalı | Kaza olayı uçları; Gold yakında |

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

## Pro aboneliğini açma

1. **Mağaza ürünleri.** App Store Connect'te bir abonelik grubu ("Ailem Nerede? Pro") içinde iki otomatik yenilenen abonelik: `ailemnerede_pro_aylik` (1 ay) ve `ailemnerede_pro_yillik` (1 yıl). Play Console'da aynı kimliklerle iki abonelik ürünü ve birer temel plan. Fiyatları mağazada belirleyin; uygulama fiyatı mağazadan okur. Başka kimlik kullanırsanız `config.php` > `store.products` altına yazın.
2. **Apple anahtarı.** App Store Connect > Kullanıcılar ve Erişim > Entegrasyonlar > **In-App Purchase** anahtarı oluşturun. `.p8` içeriğini sunucuda `config/apple-iap-anahtari.php` olarak kaydedin (`<?php return '-----BEGIN PRIVATE KEY-----...';`), `store.apple.issuer_id` ve `key_id` değerlerini girin.
3. **Google hizmet hesabı.** Google Cloud'da bir hizmet hesabı oluşturup Play Console > Kullanıcılar ve izinler'de uygulamaya "Finansal verileri görüntüleme" ve "Siparişleri ve abonelikleri yönetme" izniyle ekleyin. JSON'u `config/play-hizmet-hesabi.php` olarak kaydedin (FCM dosyasıyla aynı biçim) ve `store.google.service_account_file` ile gösterin.
4. **Mağaza bildirimleri.**
   - Apple: App Store Connect > uygulama > App Information > App Store Server Notifications: **Version 2**, üretim ve sandbox adresi `https://ailemnerede.balkay.net/api/v1/subscriptions/webhook/apple`.
   - Google: Play Console > Para kazanma kurulumu > Gerçek zamanlı geliştirici bildirimleri için bir Pub/Sub konusu; konuya push aboneliği, uç nokta `https://ailemnerede.balkay.net/api/v1/subscriptions/webhook/google?token=GIZLI` (GIZLI = `store.google.rtdn_token`). Bu anahtar ayarlı değilse Google'da abonelik bittikten sonra yeniden abone olanın yeni jetonu eski aboneliğe bağlanmaz (uygulama açılınca yine doğrulanır).
   - Bildirimin içeriğine güvenilmez: sunucu yalnızca hangi aboneliğin değiştiğini öğrenir ve durumu mağaza API'sinden okur.
5. **Cron.** Bildirim kaçarsa diye saatlik: `7 * * * * php /yol/public_html/cron/abonelik.php`.
6. **Deneme.** TestFlight ve Play iç test kanalında sandbox hesabıyla satın alın. `store.apple.environment = 'auto'` önce canlıya, bulamazsa sandbox'a sorar (App Review satın alımları sandbox'tadır). Bu yüzden TestFlight testçilerinin sandbox satın alımları da canlıda Pro açar; sandbox abonelikleri hızlı yenilenip kısa sürede kendiliğinden biter, yönetim panelinde ortamı `sandbox` görünür. Kişi başka çemberde Pro aboneliği varken Paketler'i açarsa ikinci abonelik satılmaz, aboneliği bu çembere taşıması önerilir (Android'de aylık/yıllık ikinci abonelik oluşmasın diye).
7. **Aç.** Yönetim paneli > Özellikler > `premium`. Yönetim paneli > Pro sayfası satın alımları gösterir.

Nasıl çalışır:

- Uygulama `in_app_purchase` ile satın alır, `POST /subscriptions/verify` ile sunucuya iletir (Apple: işlem kimliği, Google: satın alma jetonu). Sunucu mağazaya sorar; doğrulanmadan Pro açılmaz. Uygulama, satın alımı mağazada ancak sunucu doğruladıktan sonra tamamlar; sunucuya ulaşılamazsa bir sonraki açılışta yeniden doğrulanır (iOS satın alımı kendisi yeniden iletir; Android'de uygulama açılışta onaylanmamış satın alımları Google Play'e sorar, çünkü Play 3 gün içinde onaylanmayanı iade eder). Mağaza bildirimleri (webhook) IP başına dakikada 300 istekle sınırlıdır ve son bir dakikada sorulmuş abonelik yeniden sorulmaz. Sahte `test-…` makbuzları yalnızca test ortamında (ya da geliştirme ortamında `store.test_receipts` açıkken) kabul edilir, canlıda asla. Google satın alımını uygulama onaylayamadıysa sunucu onaylar.
- Mağaza anahtarları girilmemişse doğrulama `503 store_not_configured` döner, kişiye "Satın alımları geri yükle"yi denemesi söylenir.
- Aynı mağaza aboneliği başka bir Ailem Nerede? hesabına bağlıysa taşınmaz (`409 subscription_in_use`). Satın alan kişi aboneliğini "Satın alımları geri yükle" ile kendi başka çemberine taşıyabilir; uygulamanın kendiliğinden ilettiği yenilemeler aboneliği taşımaz.
- Satın alan kişi çemberden ayrılırsa çember ücretsize döner; geri gelirse Pro sürer.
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
