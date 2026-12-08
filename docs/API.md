# API

Temel adres: `https://ailemnerede.balkay.net/api/v1`

- İstek ve yanıt gövdeleri JSON'dur (`Content-Type: application/json`).
- Kimlik doğrulama: `Authorization: Bearer <token>`. Jeton `register` veya `login` yanıtında gelir; sunucuda SHA-256 özeti saklanır, kullanıldıkça süresi uzar (varsayılan 180 gün hareketsizlik).
- Zamanlar ISO 8601, UTC.
- Dil: `Accept-Language` başlığı (aşağıda [Dil](#dil)). Başlık yoksa Türkçe.
- Hata biçimi:

```json
{ "error": { "code": "invalid_request", "message": "İstek dilinde açıklama", "details": { "field": "name" } } }
```

Sık hata kodları: `invalid_request` (400), `unauthorized` (401), `forbidden` (403), `account_suspended` (403, hesap yönetim panelinden askıya alındı; askı kalkana kadar açık oturumla yapılan her istek bu hatayı alır, uygulama oturumu kapatıp mesajı gösterir. Askı kalkınca eski oturumlar geçersizdir, yeniden giriş gerekir), `feature_disabled` (403), `premium_required` (402), `not_found` (404), `conflict`/`email_taken` (409), `rate_limited` (429), `invalid_image` (400, profil fotoğrafı okunamadı, 64 px'ten küçük ya da 700 KB'tan büyük).

## Dil

Sunucu Türkçe (`tr`) ve İngilizce (`en`) konuşur. Dili isteğin `Accept-Language` başlığı belirler:

- İlk dil etiketi `tr` ile başlıyorsa (`tr`, `tr-TR`) Türkçe.
- Başka bir dilse (`en-US`, `de`, ...) İngilizce. Yalnızca ilk etiket dikkate alınır; `q` değerlerine bakılmaz.
- Başlık yoksa ya da boşsa Türkçe (başlık göndermeyen eski uygulama sürümleri Türkçedir).

İstek dilinde dönenler: hata iletileri (`error.message`) ile akış olaylarının `title` ve `body` alanları. Hata kodları (`error.code`) dile göre değişmez; uygulama mantığı koda bakmalıdır.

Kullanıcının dili `users.lang` sütununda saklanır ve `user.lang` alanında (`"tr"` / `"en"`) döner. Kayıtta ve girişte istek dilinden alınır; kimlik doğrulamalı bir istekte başlık açıkça gönderilmiş ve kayıtlı dilden farklıysa güncellenir (başlıksız istek kayıtlı dili değiştirmez). Push bildirimleri ve şifre sıfırlama e-postası isteği yapanın değil **alıcının kayıtlı dilinde** gönderilir: aynı olay Türkçe üyeye Türkçe, İngilizce üyeye İngilizce bildirilir.

## Hesap

| Yöntem | Yol | Gövde | Not |
|---|---|---|---|
| GET | `/health` | | Kimlik gerekmez |
| POST | `/auth/register` | `name`, `email`, `password` (8-128), `age_group` (`adult` = 18+, `minor` = 13-17), `consents: {kvkk_notice, location, guardian?, age_13_plus?, push_abroad?, trip_summary?}`, `device?` | `kvkk_notice` ve `location` zorunlu `true`. `minor` için `age_13_plus` ("en az 13 yaşındayım" beyanı) ve `guardian` zorunlu `true`; `adult` için `age_13_plus` isteğe bağlıdır. 13 yaş altı hesap açamaz: `age_group: "child"` ya da `minor` + eksik/`false` `age_13_plus` → 400 "13 yaşından küçükler hesap açamaz." (`details.field = "age_group"`). Gönderilen rızalar `consents` tablosuna sürümüyle yazılır. `user.lang` istek dilinden alınır. 201 `{token, user}` |
| POST | `/auth/login` | `email`, `password`, `device?` | `{token, user}`. `user.lang` istek diline güncellenir |
| POST | `/auth/password/forgot` | `email` | 6 haneli kod e-postayla, hesabın kayıtlı dilinde gider. Hesap olmasa da `{ok:true}` |
| POST | `/auth/password/reset` | `email`, `code`, `password` | Tüm oturumlar kapanır |
| POST | `/auth/logout` | | Bu cihazın push jetonu da silinir |
| GET | `/me` | | Kullanıcı (`id`, `name`, `email`, `avatar_color`, `age_group`, `lang`, `created_at`), rızalar. `user` içinde ayrıca `photo_version` (fotoğraf yoksa `null`), `notify_battery_low`, `notify_trips` |
| PATCH | `/me` | `name?`, `avatar_color?` (`#RRGGBB`), `notify_battery_low?`, `notify_trips?` (bool), `password?` + `current_password` | Şifre değişince bu oturum dışındaki tüm oturumlar kapanır ve o cihazların push jetonu silinir. Bildirim tercihleri yalnızca kişinin alacağı anlık bildirimi süzer (düşük pil, yolculuk özeti); akış aynen kalır |
| POST | `/me/email` | `email`, `current_password` | Yeni adrese 6 haneli kod gider (15 dk). Adres başka hesaptaysa yanıt yine `{ok:true}`, o adrese kod değil bilgi gider. Yeni istek önceki kodu geçersiz kılar |
| POST | `/me/email/verify` | `code` | `{user}`. 5 yanlış denemede kod geçersiz olur; hata her durumda "Kod geçersiz veya süresi dolmuş.". Eski adrese maskeli yeni adresle bilgi gider |
| POST | `/me/photo` | `photo` (base64 JPEG/PNG/WebP, en fazla 700 KB) | Sunucu ortadan kare kırpar, en fazla 512 px JPEG'e çevirir (EXIF atılır). `/me` yanıtı döner |
| DELETE | `/me/photo` | | `/me` yanıtı döner |
| GET | `/users/{id}/photo` | | `image/jpeg`. Yalnızca kişinin kendisi ve onunla ortak çemberi olanlar; diğerleri ve fotoğrafsız kişi aynı 404'ü alır. Uygulama `?v=<photo_version>` ekler (önbellek) |
| DELETE | `/me` | `password` | Hesap ve tüm veriler kalıcı silinir. Yöneticisi kalmayan çemberde en eski üye yönetici olur |
| GET | `/me/export` | | KVKK veri taşınabilirliği: hesap, rızalar, çemberler, 30 günlük konumlar, profil fotoğrafı (`photo: {format, base64}`) (JSON) |
| PUT | `/me/consents` | `push_abroad` ve/veya `trip_summary` (bool), `trip_summary_version` | `push_abroad`: yurt dışı aktarım rızası, `false` ise push jetonları silinir. `trip_summary`: anlık hız/yön ve yolculuk özeti rızası. Uygulama gösterdiği metnin sürümünü `trip_summary_version` ile bildirir; yalnızca güncel sürüm (`2026-12-v4`) bildirilirse rıza o sürümle kaydedilir, yoksa eski sürümle (eski uygulama eski metni göstermiştir). Kayıtta aynı alan `consents.trip_summary_version` olarak gider. `/me` ve bu uç eski sürümde verilmiş "evet" için `null` döner, uygulama yeniden sorar |
| POST | `/devices` | `install_id`, `platform` (`android`/`ios`/`web`), `push_token?`, `app_version?`, `model?` | Push jetonu yalnızca `push_abroad` rızası varsa saklanır |

`device` nesnesi `/devices` gövdesiyle aynıdır.

## Çemberler

| Yöntem | Yol | Gövde | Not |
|---|---|---|---|
| GET | `/circles` | | Üye olunan çemberler |
| POST | `/circles` | `name` (1-60) | Kuran kişi yönetici olur, davet kodu üretilir |
| POST | `/circles/join` | `code` | 6 karakter, büyük/küçük harf ve tire önemsiz. Kod 7 gün geçerli |
| GET | `/circles/{id}` | | Üyeler (`photo_version`: profil fotoğrafı sürümü ya da `null`), son konumlar, pil, bulunduğu yer, davet kodu |
| PATCH | `/circles/{id}` | `name` | Yönetici |
| POST | `/circles/{id}/invite` | | Yeni kod, eskisi geçersiz. Yönetici |
| PUT | `/circles/{id}/sharing` | `enabled` (bool) | Konum paylaşımını bu çember için aç/kapat. Kapalıyken üyeler konumu göremez, akışa "paylaşımı durdurdu" düşer |
| PATCH | `/circles/{id}/members/{uid}` | `role` (`admin`/`member`) | Yönetici |
| DELETE | `/circles/{id}/members/{uid}` | | Yönetici başkasını çıkarır; herkes kendini (`uid` = kendi id) çıkarabilir |
| POST | `/circles/{id}/members/{uid}/ping` | | "Konumunu güncelle" isteği (push veri mesajı). Dakikada 2 |

## Konum

| Yöntem | Yol | Gövde / sorgu | Not |
|---|---|---|---|
| POST | `/locations` | `points: [{lat, lng, accuracy, speed?, heading?, altitude?, activity?, recorded_at}]` (1-200), `battery?: {level, charging}` | `activity`: `still`, `walking`, `running`, `cycling`, `driving`, `unknown` (geçersizse yok sayılır). 7 günden eski veya geleceğe ait noktalar yok sayılır. Son konum, haritadaki iyi konumu bozmayan en yeni noktadır: doğruluğu 100 m'den kötü ve öncekinin 3 katından kötü nokta, önceki son konum 5 dk'dan tazeyse son konum olmaz (geçmişe yine yazılır). Yer giriş/çıkışı ve düşük pil sunucuda hesaplanır. Sınır: 720 istek/saat |
| GET | `/circles/{id}/members/{uid}/history` | `?date=YYYY-MM-DD` | O günün noktaları (Europe/Istanbul günü), her noktada `activity`. Paylaşımı kapalı üyenin geçmişi görünmez. `speed` yalnızca hız gizliliği kuralına uyuyorsa dolu |

**Yer algılama:** Nokta, yer yarıçapı içindeyse "içeride", yarıçap + max(50, min(doğruluk, 150)) m dışındaysa "dışarıda" sayılır (titreşim önleme). Doğruluğu 200 m'den kötü ve 30 dakikadan eski noktalar algılamada kullanılmaz. İlk tespit bildirim üretmez.

**Düşük pil:** %15 ve altında bir kez bildirilir; %25'e çıkınca veya şarja takılınca sıfırlanır.

## Yerler

| Yöntem | Yol | Gövde | Not |
|---|---|---|---|
| GET | `/circles/{id}/places` | | Her yer için kendi bildirim ayarların |
| POST | `/circles/{id}/places` | `name`, `lat`, `lng`, `radius_m?` (50-2000, varsayılan 150), `icon?` | `icon`: `home`, `school`, `work`, `gym`, `shop`, `family`, `park`, `hospital`, `pin` |
| PATCH | `/places/{pid}` | aynı alanlar, isteğe bağlı | |
| DELETE | `/places/{pid}` | | |
| PUT | `/places/{pid}/alerts` | `notify_arrive`, `notify_leave` (bool) | Kişisel bildirim tercihi |

## Güvenlik ve akış

| Yöntem | Yol | Gövde / sorgu | Not |
|---|---|---|---|
| POST | `/sos` | `lat?`, `lng?`, `accuracy?`, `message?` | Kullanıcının tüm çemberlerine yüksek öncelikli bildirim. 10 dakikada 10 |
| GET | `/sos/active` | | Görülebilen aktif SOS'lar |
| POST | `/sos/{sid}/resolve` | | Gönderen veya çember üyesi kapatır. 48 saat sonra kendiliğinden kapanır |
| GET | `/circles/{id}/events` | `?after_id=` veya `?before_id=`, `limit` (1-100) | Akış. `after_id` yoklama için, `before_id` sayfalama için. `title` ve `body` istek dilindedir |

Olay türleri: `arrive`, `leave`, `sos`, `sos_resolved`, `battery_low`, `member_joined`, `member_left`, `sharing_paused`, `sharing_resumed`, `place_created`, `sos_cancelled`, `crash_detected`.

## Tam paket

Özellik kapalıysa `403 feature_disabled`, premium gerekiyorsa `402 premium_required` döner. Ayrıntılar [TAM-PAKET.md](TAM-PAKET.md).

| Yöntem | Yol | Gövde | Bayrak |
|---|---|---|---|
| GET | `/features` | | Bayraklar ve premium durumu |
| POST | `/trips` | `started_at`, `ended_at`, `start_lat/lng`, `end_lat/lng`, `distance_m`, `max_speed_kmh`, `avg_speed_kmh`, `hard_brakes`, `rapid_accels`, `speeding_events`, `phone_usage_s`, `score`, `events: [{type, lat, lng, value}]` | `driving` |
| GET | `/circles/{id}/members/{uid}/trips` | | `driving` |
| POST | `/crash-events` | `lat`, `lng`, `g_force`, `speed_kmh`, `detected_at` | `crash_detection` |
| POST | `/crash-events/{cid}/status` | `status` (`false_alarm`/`responded`) | `crash_detection` |
| GET / POST | `/circles/{id}/messages` | POST: `body` (1-2000) | `chat` |
| POST | `/subscriptions/verify` | `circle_id`, `platform` (`apple`/`google`), `product_id`, `transaction_id?`, `receipt` | `premium` |
| GET | `/subscriptions/status` | | `premium` |

## Hız sınırları

| İşlem | Sınır |
|---|---|
| Kayıt | IP başına saatte 10 |
| Giriş | IP başına 15 dakikada 30, e-posta başına 15 dakikada 10 |
| Şifre sıfırlama kodu | e-posta başına saatte 3 |
| Çembere katılma | kullanıcı başına saatte 10 |
| Konum gönderimi | kullanıcı başına saatte 720 istek |
| Veri indirme | saatte 5 |
| Sohbet | dakikada 60 mesaj |

## Hız gizliliği ve hareket durumu

`GET /circles/{id}` üye çıktısında `location.activity` (bayrak `activity_status` açıksa), yerdeki üye için `place.since` (varış zamanı, ISO 8601) bulunur. `location.speed` ve `location.heading` (ve geçmişteki `speed`) yalnızca bakan kişinin kendisi için ya da üyenin son `trip_summary` rızası verilmiş ve güncel metin sürümündeyse (`2026-12-v4`) dolu döner; aksi halde `null`.

