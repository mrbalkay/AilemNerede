# API

Temel adres: `https://ailemnerede.com.tr/api/v1`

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
| GET | `/me/export` | | KVKK veri taşınabilirliği: hesap, rızalar, çemberler, saklanan konumlar (30 gün; Pro çember üyelerinde 90 gün), yolculuklar, profil fotoğrafı (`photo: {format, base64}`), abonelikler (makbuzsuz), sigorta talepleri, Gold ilgisi (JSON) |
| PUT | `/me/consents` | `push_abroad` ve/veya `trip_summary` (bool), `trip_summary_version`, `push_abroad_version` | `push_abroad`: yurt dışı aktarım rızası, `false` ise push jetonları silinir. Uygulama ana ekrandaki ayrı bildirim rızası sorusunun metnini gösterdiyse `push_abroad_version` (`2026-12-push-v1`) gönderir; rıza o metin sürümüyle kaydedilir (yalnızca ispat için; geçerlilik sürüme bağlı değildir), yoksa genel sürümle. `trip_summary`: anlık hız/yön ve yolculuk özeti rızası. Uygulama gösterdiği metnin sürümünü `trip_summary_version` ile bildirir; yalnızca güncel sürüm (`2026-12-v4`) bildirilirse rıza o sürümle kaydedilir, yoksa eski sürümle (eski uygulama eski metni göstermiştir). Kayıtta aynı alan `consents.trip_summary_version` olarak gider. `/me` ve bu uç eski sürümde verilmiş "evet" için `null` döner, uygulama yeniden sorar |
| POST | `/devices` | `install_id`, `platform` (`android`/`ios`/`web`), `push_token?`, `app_version?`, `model?`, `channel_schema?` | Push jetonu yalnızca `push_abroad` rızası varsa saklanır. Yanıt `{ok, device_id, channel_schema, push_token_saved}`: `push_token_saved` istekte `push_token` varsa ve saklandıysa `true`, saklanmadıysa (rıza yok) `false`, istekte jeton yoksa `null`. `ok` her durumda `true`; uygulama `false` görünce push'u çalışıyor saymaz |
| POST | `/me/push-test` | | Bildirim denemesi: kişinin kendi (web dışı) jetonlu cihazlarına yanıttan önce, istek dilinde bir deneme bildirimi gider; önce isteği yapan cihaza, en çok 5 cihaza, toplam yaklaşık 15 saniyelik süre içinde (cihaz başına 5 saniye). Yanıt `{fcm_enabled, consent, devices, with_token, current_has_token, results: [{platform, app_version, current, ok, status, error}]}`: `devices` web dışı cihaz sayısı, `with_token` jetonlu olanlar, `current_has_token` isteği yapan cihazın (oturumun cihazı) sunucuda jetonu var mı (cihaz bilinmiyorsa ya da web ise `null`), `current` sonucun isteği yapan cihaza ait olup olmadığı, `status` FCM'in HTTP durumu (ağ hatasında 0), `error` FCM hata kodu (`UNREGISTERED`, `THIRD_PARTY_AUTH_ERROR`, `SENDER_ID_MISMATCH`, `INVALID_ARGUMENT`…), ağ hatasında `NETWORK`, sunucuda hizmet hesabı okunamadıysa `SERVER_CONFIG`, Google erişim jetonu alınamadıysa `AUTH_TOKEN`, süre yetmediyse `SKIPPED`. Jeton dönmez. FCM kapalıysa ya da `push_abroad` rızası yoksa gönderilmez (`results: []`). Kayıtsız jetonlar silinir. 10 dakikada 5 |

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
| POST | `/locations` | `points: [{lat, lng, accuracy, speed?, heading?, altitude?, activity?, recorded_at}]` (1-200), `battery?: {level, charging}` | `activity`: `still`, `walking`, `running`, `cycling`, `driving`, `unknown` (geçersizse yok sayılır). 7 günden eski veya geleceğe ait noktalar yok sayılır. Son konum, haritadaki iyi konumu bozmayan en yeni noktadır: doğruluğu 100 m'den kötü ve öncekinin 3 katından kötü nokta, önceki son konum 5 dk'dan tazeyse son konum olmaz (geçmişe yine yazılır). Yer giriş/çıkışı ve düşük pil sunucuda hesaplanır. Yanıt: `{accepted, server_time, active_sos}`; `active_sos` `GET /sos/incoming` ile aynıdır (Firebase'siz SOS yedeği). Sınır: 720 istek/saat |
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
| GET | `/sos/incoming` | | Çemberlerdeki **başkalarının** son 2 saatte açılmış etkin SOS'ları, bildirim için gereken kadarı: `{active_sos: [{id, user_id, name, circle_id, created_at, pressed_at}], server_time}` (konum yok). `pressed_at` son basış zamanıdır: 30 dk içinde yeniden basılınca aynı SOS güncellenir ve bu alan ilerler (uygulama yeniden çalar). Android arka plan servisi push olmadan dakikada bir, push çalışırken 10 dakikada bir sorar; iOS push çalışırken sormaz. Olay push'larının verisinde de olay zamanı (`created_at`) vardır. Sınır: 300 istek/saat |
| POST | `/sos/{sid}/resolve` | | Gönderen veya çember üyesi kapatır. 48 saat sonra kendiliğinden kapanır |
| GET | `/circles/{id}/events` | `?after_id=` veya `?before_id=`, `limit` (1-100) | Akış. `after_id` yoklama için, `before_id` sayfalama için. `title` ve `body` istek dilindedir |

Olay türleri: `arrive`, `leave`, `sos`, `sos_resolved`, `battery_low`, `member_joined`, `member_left`, `sharing_paused`, `sharing_resumed`, `place_created`, `sos_cancelled`, `crash_detected`.

## Paketler ve tam paket

Özellik kapalıysa `403 feature_disabled`, paket gerekiyorsa `402 plan_required` (eski uçlarda `402 premium_required`) döner. Ayrıntılar [TAM-PAKET.md](TAM-PAKET.md).

`GET /circles/{id}` çıktısında `circle.plan`: `{tier: free|pro|gold, history_days, max_places, driving_report}`. Günlük geçmiş (`retention_days`) ve yer sınırı bu plana göre uygulanır.

| Yöntem | Yol | Gövde | Not |
|---|---|---|---|
| GET | `/features` | | `flags`, `premium.active` (üye olunan çemberlerden biri Pro mu), `store.products` (mağaza ürün kimlikleri), `gold.interested`, `insurance` (`available`, `agency_name`, `agency_license`, `agency_phone`, `types`, `consent_version`) |
| POST | `/subscriptions/verify` | `circle_id`, `platform` (`apple`/`google`), Apple: `transaction_id`, Google: `purchase_token`, `move` (bool, varsayılan `true`) | Bayrak `premium`. Sunucu mağazaya sorar. Yanıt: `subscription` (`status`, `expires_at`, `auto_renew`...), `plan`. `move: false`: uygulamanın kendiliğinden ilettiği yenileme, abonelik bağlı olduğu çemberde kalır. Hatalar: `400 invalid_receipt`, `409 subscription_in_use` (başka hesaba bağlı), `502 store_unavailable`, `503 store_not_configured` |
| GET | `/subscriptions/status` | | `premium`, kişinin çemberlerindeki abonelikler (`mine`), `plans` (çember kimliği → plan) |
| POST | `/subscriptions/webhook/apple` | App Store Server Notifications V2 (`signedPayload`) | Oturumsuz. İçerik yalnızca yeniden sorgulamayı tetikler |
| POST | `/subscriptions/webhook/google?token=` | Pub/Sub push (`message.data`) | Oturumsuz. `store.google.rtdn_token` ayarlıysa `token` zorunlu |
| GET | `/circles/{id}/members/{uid}/trips` | | Sürüş raporu (Pro). Bayrak `driving`. Yanıt: `days`, `consent` (üyenin güncel yolculuk rızası), `summary` (`trips`, `distance_m`, `duration_s`, `max_speed_kmh`), `trips` |
| GET | `/insurance/config` | | `/features` içindeki `insurance` ile aynı |
| POST | `/insurance/requests` | `type` (`trafik`, `kasko`, `konut`, `dask`, `saglik`, `tamamlayici_saglik`, `seyahat`, `ferdi_kaza`, `diger`), `phone`, `note?` (≤1000), `consent: true` | Gold ön gösterimi. Bayraklar `gold_preview` ve `insurance_requests` + acente ayarı. Açık rıza `consents.insurance_share` olarak kaydedilir; acenteye ve kişiye e-posta gider. Günde 5 |
| GET | `/insurance/requests` | | Kişinin kendi talepleri |
| POST / DELETE | `/gold/interest` | | "Gold çıkınca haber ver" |
| POST | `/trips` | `started_at`, `ended_at`, `start_lat/lng`, `end_lat/lng`, `distance_m`, `max_speed_kmh`, `avg_speed_kmh`, `hard_brakes`, `rapid_accels`, `speeding_events`, `phone_usage_s`, `score`, `events: [{type, lat, lng, value}]` | Cihazdan ayrıntılı yolculuk; bayrak `driving_score` (kapalı) |
| POST | `/crash-events` | `lat`, `lng`, `g_force`, `speed_kmh`, `detected_at` | `crash_detection` |
| POST | `/crash-events/{cid}/status` | `status` (`false_alarm`/`responded`) | `crash_detection` |
| GET / POST | `/circles/{id}/messages` | POST: `body` (1-2000) | `chat` |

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

