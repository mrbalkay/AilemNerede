# Ücretli paketler: Pro ve Gold (yakında)

Tarih: 2026-12-08 · Hazırlayan: Mehmet BALKAY

## Kullanıcının istediği

- İki paket: **Pro** ve **Gold**. İkisinin özellikleri farklı.
- Gold "yakında" olarak görünsün; bazı özellikleri ön gösterimde kullanılabilsin.
- Gold'da özel sigorta önerileri ve sigorta talepleri olsun (kullanıcı ortağı olduğu acenteyle yürütecek).
- Konum verisi asla satılmaz; sürüş verisi sigortacıyla ancak kişinin açık rızasıyla paylaşılabilir.

## Paketler

| | Ücretsiz | Pro | Gold (yakında) |
|---|---|---|---|
| Bugünkü her şey (harita, hareket durumu, yerler, SOS, geçmiş) | ✓ | ✓ | ✓ |
| Konum geçmişi | 30 gün | **90 gün** | 90 gün |
| Yer sayısı (çember başına) | 30 | **100** | 100 |
| Sürüş raporu (üye başına yolculuklar, toplam km, en yüksek hız) | | **✓** | ✓ |
| Özel sigorta önerileri | | | **ön gösterimde açık** |
| Sigorta teklif talebi (acenteye iletilir) | | | **ön gösterimde açık** |
| Kaza algılama ve acil durum | | | yakında |
| 7/24 yol yardımı | | | yakında |
| Güvenli sürüşe sigorta indirimi (yalnızca açık rızayla) | | | yakında |

- Ücretsiz pakette bugün olan hiçbir şey kaldırılmaz.
- **Bir abonelik bütün çemberi kapsar.** Satın alan kişi o çemberde kaldıkça çemberin tüm üyeleri Pro'dan yararlanır.
- Gold, Pro'nun her şeyini kapsar; farkı sigorta ve güvenlik hizmetleridir.

## Satın alma (Pro)

- Apple ve Google kuralları gereği uygulama içi abonelik: App Store ve Google Play'de otomatik yenilenen iki ürün, `ailemnerede_pro_aylik` ve `ailemnerede_pro_yillik`. Fiyatlar mağazadan okunur, kodda fiyat yazmaz.
- Uygulama `in_app_purchase` ile satın alır ve makbuzu sunucuya gönderir (`POST /subscriptions/verify`).
- **Sunucu doğrulaması:**
  - Apple: App Store Server API (`GET /inApps/v1/subscriptions/{transactionId}`), ES256 JWT.
  - Google: Play Developer API (`purchases.subscriptionsv2`), hizmet hesabı.
  - Doğrulanmadan Pro açılmaz.
- **Yenileme ve iptal:** Apple Server Notifications V2 ve Google RTDN webhook'ları. Bildirimin içeriğine güvenilmez; yalnızca hangi aboneliğin yeniden sorulacağını söyler, gerçek durum mağaza API'sinden okunur. Ayrıca `cron/abonelik.php` süresi yaklaşanları saatlik yeniden sorar.
- **Satın alma ekranının görünürlüğü:** `premium` bayrağına bağlı, varsayılanı kapalı. Mağaza ürünleri onaylanıp sunucu anahtarları girilince açılır. Kapalıyken Pro kartı "çok yakında" der.
- **Mağaza kuralları:** Satın alımları geri yükleme, otomatik yenileme açıklaması, kullanım koşulları ve gizlilik bağlantıları, abonelik yönetimi bağlantısı ekranda.

## Gold ön gösterimi

- **Görünürlük:** `gold_preview` bayrağı (varsayılan açık).
- **Sigorta önerileri:** cihazda sorulan beş kısa soru (aracın var mı, ev, çocuk, yurt dışı seyahat, özel sağlık sigortası). Öneriler cihazda hesaplanır. Yanıtlar ve konum verisi sunucuya gitmez.
- **Teklif talebi:**
  - Kişi sigorta türünü, telefonunu ve isteğe bağlı bir not yazar.
  - Bilgilerinin acenteye iletilmesine **açık rıza** verir (`consents.insurance_share`).
  - Talep sunucuda saklanır, acenteye e-postayla gider ve yönetim panelinde görünür.
  - Açılış koşulları: `insurance_requests` bayrağı ve `config.php`'de acente bilgileri (`insurance.agency_name`, `insurance.agency_email`). İkisi de yoksa uygulama "yakında" der.
  - Talepte konum, geçmiş ya da sürüş verisi gitmez.
- **"Gold çıkınca haber ver":** kişinin ilgisi kaydedilir (`gold_interest`) ve yönetim panelinde sayılır.

## Veri ve metinler

- **Saklama:** Pro çembere üye kişinin konum geçmişi ve yolculukları 90 gün, diğerlerininki 30 gün saklanır (`cron/temizlik.php`).
- **Gizlilik, KVKK ve koşullar (TR ve EN):**
  - abonelik (ödeme bilgisi mağazada kalır; biz ürün, durum ve bitiş tarihini tutarız);
  - sigorta talebi (acenteye aktarım, açık rıza);
  - Gold ilgisi;
  - 90 günlük saklama.
- **App Privacy:** Purchases > Purchase History, Contact Info > Phone Number (yalnızca teklif talebinde).

## Hedef dışı

- Gold'un satın alınması (Gold yakında; fiyatı ve kapsamı acenteyle netleşecek).
- Kaza algılama, yol yardımı, sürüş puanı.
- Poliçe satışı ya da ödeme. Uygulama yalnızca talebi acenteye iletir.
