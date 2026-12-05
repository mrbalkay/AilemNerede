# Tam paket yol haritası

Temel sürümün yanında aşağıdaki özelliklerin **altyapısı hazırdır**: veritabanı tabloları, API uçları, özellik bayrakları ve uygulamada yer tutucu ekranlar. Her biri `feature_flags` tablosundan açılır, kapalıyken API `403 feature_disabled` döndürür ve uygulama menüsünde görünmez.

```sql
-- Örnek: sohbeti herkese aç
UPDATE feature_flags SET enabled = 1 WHERE flag_key = 'chat';
-- Örnek: sürüş raporlarını aç, yalnızca premium çemberler kullanabilsin
UPDATE feature_flags SET enabled = 1, premium_only = 1 WHERE flag_key = 'driving';
```

| Bayrak | Varsayılan | Sunucu | Uygulama | Kalan iş |
|---|---|---|---|---|
| `chat` | kapalı, ücretsiz | Hazır: mesaj gönderme/listeleme, okundu bilgisi, push | Hazır: Ben > Çember sohbeti | Mesaj silme, resim (isteğe bağlı) |
| `driving` | kapalı, premium | Hazır: yolculuk ve olay kaydı, listeleme | Yer tutucu ekran | Yolculuk algılama (aşağıda) |
| `crash_detection` | kapalı, premium | Hazır: kaza olayı, SOS gibi çembere bildirim, durum güncelleme | Yer tutucu ekran | İvmeölçer algılama (aşağıda) |
| `premium` | kapalı | Makbuz kaydı (`pending_verification`), durum sorgusu | Yer tutucu ekran | Mağaza satın alma ve sunucu doğrulaması (aşağıda) |

## Sürüş raporları

1. **Yolculuk algılama (uygulama):** Konum akışındaki hız 25 km/sa üzerine 2 dakika çıkınca yolculuk başlar, 5 dakika 5 km/sa altında kalınca biter. Android'de Activity Recognition API (`IN_VEHICLE`) ve iOS'ta `CMMotionActivityManager` pil dostu bir tetikleyici olarak eklenebilir (Android'de `ACTIVITY_RECOGNITION`, iOS'ta `NSMotionUsageDescription` izni gerekir).
2. **Olaylar:** Sert fren (> 8 km/sa/sn yavaşlama), ani hızlanma, hız aşımı (yol hız sınırı için OSM `maxspeed` verisi veya sabit eşik), telefon kullanımı (yolculukta ekran açık kalma süresi).
3. **Puan:** 100'den olay başına düşülür. Gönderim `POST /trips`.
4. **Ekran:** üye profilinde haftalık yolculuk listesi, harita üzerinde rota ve olay işaretleri.

## Kaza algılama

1. `sensors_plus` ile ivmeölçer: hız 25 km/sa üzerindeyken 4 g üstü ani darbe ve ardından hızın 0'a düşmesi.
2. Telefonda 30 saniyelik geri sayımlı "İyi misin?" ekranı. İptal edilmezse `POST /crash-events` (sunucu çembere SOS önceliğinde bildirir).
3. Yanlış alarm `POST /crash-events/{id}/status` ile `false_alarm` olarak işaretlenir.
4. **Uyarı:** Bu özellik tıbbi veya acil durum hizmeti değildir; mağaza metinlerinde ve uygulamada "112'yi aramanın yerini tutmaz" açıklaması zorunlu tutulmalı.

## Premium abonelik

Önerilen model: **çember başına** abonelik (bir kişi öder, çemberin tamamı yararlanır).

1. Ürünler: App Store Connect ve Play Console'da aylık/yıllık otomatik yenilenen abonelik (ör. `premium_aylik`, `premium_yillik`).
2. Uygulama: `in_app_purchase` paketi. Satın alma sonrası `POST /subscriptions/verify` (`circle_id`, `platform`, `product_id`, `transaction_id`, `receipt`).
3. Sunucu doğrulaması (`PremiumController::verifySubscription` içinde eklenecek):
   - **Apple:** App Store Server API `GET /inApps/v1/transactions/{transactionId}`. ES256 JWT, App Store Connect > Users and Access > Keys'teki In-App Purchase anahtarıyla imzalanır (`openssl_sign` ile saf PHP'de yapılabilir). Yanıttaki `expiresDate` → `subscriptions.expires_at`, `status = active`.
   - **Google:** Play Developer API `purchases.subscriptionsv2.get`. Hizmet hesabı JWT'si FCM'deki gibi RS256 ile üretilir (`Push.php` içindeki kod yeniden kullanılabilir).
4. Yenileme ve iptal bildirimleri: Apple **App Store Server Notifications V2** ve Google **Real-time developer notifications** (Pub/Sub push) için `/api/v1/subscriptions/webhook/apple` ve `/google` uçları eklenir.
5. `Features::userHasPremium()` zaten durumu `active` veya `grace` olup süresi dolmamış bir çember aboneliğine bakar; doğrulama eklenince premium bayraklı özellikler kendiliğinden açılır.

## Diğer fikirler

- Yer bildirimlerinde saat aralığı (ör. yalnızca hafta içi 07:00-17:00)
- Haftalık aile özeti bildirimi
- Kendi tile sunucusu ile tamamen yerli harita
- Apple Watch / Wear OS SOS kısayolu
