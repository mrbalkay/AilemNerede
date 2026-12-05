# Ailem Nerede? tasarım belgesi

## Amaç

Ailelerin, özellikle çocuklarının nerede olduğunu merak eden ebeveynlerin, birbirlerinin konumunu rızaya dayalı ve şeffaf biçimde paylaştığı bir uygulama. Türü aile konum paylaşımıdır; ad, renkler, menüler ve metinler bu projeye özgüdür.

## Hedefler

- Davet kodlu aile çemberi, canlı harita, pil durumu, yer bildirimleri ("Okula vardı", "Evden çıktı"), SOS, günlük konum geçmişi.
- Veriler kullanıcının kendi VPS'inde: saf PHP + MySQL, https://ailemnerede.balkay.net (tanıtım sitesi, web uygulaması ve API aynı alan adında).
- Tüm derlemeler GitHub Actions'ta.
- Tam paket altyapısı: sürüş raporları, kaza algılama, sohbet, premium abonelik.

## Hedef dışı / kaçınılacaklar

- Gizli takip: uygulama başkasının telefonuna habersiz kurulamaz, kendini gizlemez, paylaşım her zaman görünür.
- Üçüncü taraf bulut veritabanı (Supabase vb.) veya Composer bağımlılıkları.
- Reklam ve analitik SDK'ları.

## Kısıtlar

- KVKK: aydınlatma, konum için açık rıza, 18 yaş altı için veli onayı, yurt dışı aktarım (Firebase/APNs) için ayrı rıza, veri indirme, hesap silme, saklama süreleri.
- Google Play arka plan konum politikası ve App Store inceleme kuralları (belirgin açıklama ekranı, ön plan hizmeti bildirimi, iOS mavi gösterge).

## Seçilen yaklaşımlar

| Konu | Seçim | Neden |
|---|---|---|
| Sunucu | Saf PHP 8.1+, PDO, kendi router'ı, opak oturum jetonları | Kullanıcının isteği; paylaşımlı/VPS hostingde ek kurulum gerektirmez |
| Yer algılama | Sunucuda (haversine + histerezis) | Tek doğruluk kaynağı, platform sınırı yok (iOS 20 bölge sınırı), tüm üyeler aynı sonucu görür |
| Bildirim | FCM HTTP v1 (saf PHP JWT) + uygulama açıkken akış yoklaması | Firebase rızası olmadan da uygulama çalışır |
| Mobil | Flutter; Android'de ön plan hizmeti (ayrı isolate), iOS'ta arka plan konum akışı | Tek kod tabanı, web sürümü aynı koddan |
| Harita | flutter_map + yapılandırılabilir tile adresi | Google Maps anahtarı ve veri aktarımı gerekmez; kendi tile sunucusuna geçilebilir |
| Tam paket | Özellik bayrakları + premium bayrağı | Altyapı hazır, özellik hazır olunca tek SQL ile açılır |

## Yapıcıya kalanlar

- Yasal metinlerin hukukçu incelemesi ve veri sorumlusu bilgileri.
- Üretim için tile sağlayıcısı seçimi.
- Firebase projesi, mağaza hesapları ve imza anahtarları.
- Tam paket özelliklerinin istemci tarafı (bkz. `docs/TAM-PAKET.md`).
