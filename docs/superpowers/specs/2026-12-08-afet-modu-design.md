# Afet modu ve afet hazırlığı: tasarım

Hazırlayan: Mehmet BALKAY · Tarih: 2026-12-08 · Hedef sürüm: 1.2.0

## Neden

Türkiye'de aile konum uygulamalarını WhatsApp konumu ve iPhone'un Bul uygulamasından ayıracak özellik: deprem sonrası
"ailem iyi mi?" sorusunun tek ekranda cevaplanması, Android ve iOS'ta aynı aile görünümüyle. Rakip yorumlarından
(Deprem Ağı, AKUT Güvendeyim, 236 adet 1-2 yıldız) çıkan ders: öfkenin çoğu **beklenti yönetiminden** doğuyor
(erken uyarı vaadi, "internetsiz çalışır" vaadi, ücretli özellikte sessiz kalan alarm, yanlış alarm).

## Hedefler

1. **Afet modu ("İyi misin?")**: AFAD'ın resmî deprem verisi gelince, son konumu depremin etki alanında olan üyelere
   "İyi misin?" sorusu gider; çemberin geri kalanı yanıtları canlı izler. Herhangi bir üye de elle başlatabilir
   (o zaman tüm çembere sorulur). Kimin ne yanıt verdiği, son konumu, aile buluşma noktası ve en yakın toplanma alanı
   tek ekranda ve tek haritada görünür.
2. **İnternetsiz yedek**: Yanıt sunucuya gidemezse, önceden seçilen kişilere konum bağlantısı içeren hazır SMS
   açılır; kişi "Gönder"e basar.
3. **Afet hazırlığı**: aile buluşma noktası, en yakın toplanma alanı, afet çantası listesi ve son kullanma tarihi
   hatırlatıcısı, son depremler listesi (AFAD).

## Hedef olmayanlar (bu sürüm)

- Telefon sensörüyle sarsıntı algılama (yanlış alarm, "erken uyarı" iddiasına yaklaşır).
- Kandilli verisi (ticari kullanım için Boğaziçi Üniversitesi'nin yazılı izni gerekiyor; resmî duyuru yetkisi AFAD'da,
  CBK 4 m.36/2).
- Kullanıcı dokunmadan otomatik SMS (iOS'ta mümkün değil; Google Play "Family or device locator" kullanımını SMS
  istisnası için geçersiz sayıyor). `SEND_SMS` izni eklenmez.
- iOS Critical Alerts (Apple özel yetkisi; ürün buna bağlanmaz, Time Sensitive kullanılır).
- Yaşlılar için sade görünüm ve kaza algılama: ayrı projeler, sonra.

## Anti-hedefler (çalışsa bile başarısızlık sayılır)

- "Erken uyarı", "deprem öncesi", "112 yerine geçer", "internetsiz çalışır" gibi herhangi bir ifade (uygulama,
  bildirim, mağaza metni).
- AFAD adına konuşuyormuş / AFAD onaylıymış izlenimi; AFAD logosu.
- Afet modunun ücretli pakete bağlanması (herkese ücretsiz). Uç noktalar yalnızca `enabled` değerine bakar;
  `afet_modu` ve `toplanma_alanlari` için `premium_only` yok sayılır ve yönetim panelinden işaretlenemez
  (`Features::HEP_UCRETSIZ`).
- Uzaktaki bir deprem için gece bildirim (etki alanı dışındakilere "İyi misin?" gitmez).
- Yanlışlıkla gönderilen elle başlatma (onay adımı şart).
- Paylaşımı durdurmuş üyenin konumunun afet ekranında görünmesi.

## Kısıtlar

- Atıf her ekranda: **"Kaynak: AFAD Deprem Dairesi Başkanlığı"** + deprem saati. Uyarı metni:
  "Bu bir erken uyarı sistemi değildir. Deprem bilgisi AFAD'ın yayımladığı resmî veridir. Acil durumda 112'yi arayın."
- AFAD servisi: `https://servisnet.afad.gov.tr/apigateway/deprem/apiv2/event/filter` (eski `deprem.afad.gov.tr/apiv2/...`
  302 ile buraya gider). Anahtar yok; yalnızca en güncel 1000 olay; tüm saatler UTC; sayılar metin; `eventID` ile
  tekilleştir, `isEventUpdate`/`lastUpdateDate` güncellemeleri izle; 10 saniyeden sık sorgulama yeni veri getirmez.
  Yalnızca **sunucu** sorgular; uygulamalar kendi sunucumuza bağlanır.
- KVKK: "Yardım lazım" ve not sağlık verisi sayılabilir → yalnızca gerekli alanlar, 30 gün sonra silinir (temizlik
  cron'u). Bildirim içeriğinde not metni yer almaz (yalnızca "Yardım lazım" + ad). SMS kişileri yalnızca cihazda
  saklanır, sunucuya gitmez. Afet çantası listesi yalnızca cihazda.
- Eski uygulamalar (1.1.0) yeni bildirim türlerini bilinmeyen tür olarak gösterir. Kullanıcı kararı (2026-12-08):
  afet modu 1.2.0 ile çıkar; `afet_modu` bayrağı varsayılan **açık**, `toplanma_alanlari` hukuki kontrole kadar kapalı.
- Mevcut desenler: PHP 8.3 bağımlılıksız çekirdek (`Router`, `Db`, `Request/Response`, `V` doğrulayıcı,
  `HttpException`, `Dil::t`), `Events::emit` + `Push`, migration dosyaları `server/database/migrations/NNN_ad.php`,
  testler `server/tests/*_test.php`; Flutter tarafında `AppState` (provider), `tx('tr','en')`, `TemelHarita`,
  `Renk` teması, `LocalNotifications`.

## Yaklaşımlar

1. **Sunucu tetikli, çember başına "kontrol" kaydı (seçilen).** Sunucu AFAD'ı cron'la sorgular, etki alanındaki
   üyeleri son konumlarından bulur, çember başına bir afet kontrolü açar ve bildirim gönderir. Uygulama kontrolü
   çember detayında alır. Artı: tek doğruluk kaynağı, eşikler sunucuda test edilebilir, istemci sayısından bağımsız
   AFAD yükü. Eksi: cron kurulumu gerekir.
2. *Her istemci AFAD'ı kendisi sorgular.* Eşik ve hedefleme cihazda; arka planda çalışma iOS'ta güvenilmez, AFAD'a
   binlerce istek, aile görünümü yine sunucu ister. Elendi.
3. *Yalnızca elle başlatma.* Basit ama kullanıcının istediği "resmî veri gelince otomatik" hedefini karşılamaz. Elle
   başlatma 1. yaklaşımın parçası olarak var.

Kullanıcı kararı (2026-12-08): "İyi misin?" yalnızca etki alanındaki üyelere gider; önerilen haliyle başla.

## Tasarım

### Etki alanı (sunucu, `Afet::etkiYaricapiKm(float $m): ?int`)

| Büyüklük (AFAD) | Yarıçap |
|---|---|
| < 4,5 | yok (yalnızca listelenir) |
| 4,5 – 4,9 | 50 km |
| 5,0 – 5,4 | 80 km |
| 5,5 – 5,9 | 120 km |
| 6,0 – 6,9 | 200 km |
| ≥ 7,0 | 400 km |

Eşik `config: disaster.min_magnitude` (varsayılan 4.5) ile yükseltilebilir. Mesafe: haversine, üyenin
`last_locations` kaydı. Yalnızca o çemberde `sharing_enabled = 1` olan üyelerin konumu hedeflemede kullanılır.
Olay ilk görüldüğünde `date` 30 dakikadan eskiyse kontrol açılmaz (ilk kurulumda geçmiş depremler için bildirim
yağmaz). Güncellemeyle büyüklük eşiği geçerse ve olay 30 dakikadan yeniyse kontrol o an açılır.

### Veri modeli (migration `011_afet.php`)

- `earthquakes`: id, source ('afad'), source_event_id (UNIQUE source+id), occurred_at DATETIME (UTC), lat, lng,
  depth_km, magnitude DECIMAL(3,1), mag_type, location VARCHAR(160), province, district, updated_at, created_at.
  `processed_magnitude DECIMAL(3,1) NULL` (migration `012_afet_isleme.php`): deprem hangi büyüklükle işlendi;
  kayıttan sonra işleme hata verirse NULL/eski kalır ve sonraki tur yeniden işler.
- `disaster_checks`: id, circle_id (FK cascade), trigger ENUM('earthquake','manual'), is_test TINYINT default 0, earthquake_id NULL,
  started_by NULL (FK users SET NULL), radius_km NULL, created_at, ended_at NULL, ended_by NULL.
  Etkin: `ended_at IS NULL AND created_at > UTC_TIMESTAMP() - INTERVAL 24 HOUR`.
- `disaster_responses`: check_id, user_id, asked TINYINT, status ENUM('pending','safe','help') default pending,
  note VARCHAR(140) NULL, lat/lng/accuracy NULL, responded_at NULL. PK (check_id, user_id).
- `meeting_points`: id, circle_id, name VARCHAR(60), lat, lng, note VARCHAR(200) NULL, created_by, created_at.
  Çember başına en fazla 3.
- `assembly_areas`: id, source VARCHAR(30), source_id VARCHAR(60), name, address, district, province, lat, lng,
  license VARCHAR(60), attribution VARCHAR(200), updated_at; UNIQUE(source, source_id); INDEX(lat, lng).
- `afet_kv` (ya da mevcut bir ayar tablosu): `afad_last_poll` gibi durum değerleri, gerekiyorsa.
- `feature_flags`: `('afet_modu', 0, 0, 'Afet modu: İyi misin?, buluşma noktası, son depremler')`,
  `('toplanma_alanlari', 0, 0, 'Resmî açık veriden toplanma alanları (hukuki kontrol sonrası açın)')`.

### Sunucu akışları

- **`cron/deprem.php`** (her dakika): AFAD'dan `minmag=3`, `orderby=timedesc`, `limit=500` çeker. AFAD `start/end`'i
  olay saatine göre süzdüğü için `start = max(şimdi − 7 gün, min(son başarılı sorgu − 10 dk, şimdi − 2,5 saat))`
  (`Afad::sorguBaslangici`): her tur en az düzeltme (2 saat) + tazelik (30 dk) süresi kadar geriye bakar; böylece
  geç yayımlanan depremler ve sonradan gelen büyüklük düzeltmeleri görülür. `earthquakes`'e upsert eder
  (değişmeyenler "aynı" sayılıp geçilir); yeni, büyüklüğü güncellenen ya da kaydedilip henüz işlenmemiş
  (`processed_magnitude`) olaylar için `Afet::depremIsle(earthquakeId)` çağırır. Bir olaydaki hata diğerlerini
  durdurmaz; hata olan turda son sorgu zamanı ilerletilmez. Tek dakikada 3 tur (20 sn arayla) sorgular. HTTP
  hatası/503'te sessizce sonraki tura bırakır, `error_log`'a yazar. Komut satırından `--olay=<eventID>` ile tek olayı yeniden işleyebilir,
  `--deneme` ile yazmadan ne yapacağını basar. `afet_modu` bayrağı kapalıysa depremleri kaydeder ama kontrol açmaz.
- **`Afet::depremIsle`**: yarıçapı bulur; etki alanında en az bir paylaşan üyesi olan her çember için:
  çemberde etkin kontrol yoksa açar; varsa ve yeni deprem etkin kontrolünkinden **büyükse** eskisini kapatıp yenisini
  açar; değilse dokunmaz (artçılar yeni soru doğurmaz). Karar ve açma, çember satırı kilitliyken (`FOR UPDATE`)
  yapılır; aynı anda gelen elle başlatma ikinci bir etkin kontrol açamaz. Kontrolde tüm üyelere `disaster_responses` satırı yazılır;
  etki alanındakiler `asked = 1`. Bildirim: etki alanındaki üyelere **kişi başı bir kez** (birden çok çemberde olsa
  da) `afet_soru` (kanal `acil`, Time Sensitive); diğer üyelere çember başına `afet_durum` (kanal `uyari`).
- **Elle başlatma** `POST /circles/{id}/disaster`: üye olmak gerekir; çemberde etkin kontrol varsa onu 200 ile döndürür
  (etkin kontrol çember satırı kilitliyken okunur: iki üye aynı anda basarsa tek kontrol açılır, tek `afet_basladi` gider);
  yoksa `trigger='manual'`, başlatan dışındaki herkes `asked=1`, başlatan da `asked=1` (kendi durumunu da bildirir).
  Bildirim `afet_basladi` (kanal `acil`) başlatan dışındaki herkese. Oran sınırı kişi başı saatte 3.
- **Yanıt** `POST /disaster/{did}/respond` `{status: 'safe'|'help', note?: string ≤140, lat?, lng?, accuracy?}`:
  üye olmalı, kontrol etkin olmalı. Aynı depremden açılmış, kişinin üye olduğu diğer etkin kontrollere de aynı yanıt
  yazılır. Konum verilirse yalnızca yanıt satırına yazılır (paylaşım kapalıysa diğerlerine gösterilmez). Olay:
  `afet_iyi` (kanal `uyari`) ya da `afet_yardim` (kanal `acil`); bildirim metninde not yok. Yanıt değiştirilebilir;
  `help`→`safe` geçişi de bildirilir.
- **Düzeltme**: Deprem kaynaklı etkin bir kontrolün depremi AFAD'da güncellenir ve büyüklük eşiğin altına düşerse
  (kontrol 2 saatten yeniyse) kontrol kapatılır ve çemberin tüm üyelerine `afet_duzeltme` (kanal `uyari`) gider:
  "AFAD depremin büyüklüğünü {M} olarak güncelledi. Afet modu kapatıldı." Büyüklük güncellenip yarıçap büyürse yeni
  etki alanına giren üyelere de soru gider (yanıt satırı varsa `asked=1` yapılır, bildirim kişi başı bir kez).
- **Deneme modu**: Elle başlatmada `{"test": true}` → `disaster_checks.is_test = 1`; tüm bildirim başlıkları
  "Deneme: " önekiyle, akış metinleri de öyle. Afet ekranında üstte "DENEME" etiketi. Oran sınırı aynı.
- **Bitir** `POST /disaster/{did}/end`: herhangi bir üye; `ended_at`, `ended_by`. Olay `afet_bitti`, bildirim yok.
- **Okuma**: `GET /circles/{id}` çıktısına `disaster` alanı eklenir (etkin kontrol yoksa ya da bayrak kapalıysa `null`).
  Ayrıca `GET /circles/{id}/disaster` aynı nesneyi döndürür (afet ekranı yenilemesi için).

```jsonc
// disaster nesnesi
{
  "id": 12, "trigger": "earthquake", "created_at": "2026-12-08T21:00:05Z", "ended_at": null,
  "started_by": null,
  "earthquake": { "id": 3, "source": "afad", "event_id": "736590", "magnitude": 5.2, "mag_type": "ML",
                  "location": "Sındırgı (Balıkesir)", "lat": 39.2, "lng": 28.1, "depth_km": 9.6,
                  "occurred_at": "2026-12-08T20:59:41Z", "radius_km": 80,
                  "attribution": "AFAD Deprem Dairesi Başkanlığı" },
  "members": [
    { "user_id": 5, "asked": true, "status": "pending", "note": null, "responded_at": null,
      "distance_km": 34.2 /* yalnızca konumu paylaşılan üyelerde, yoksa null */ }
  ],
  "counts": { "asked": 2, "safe": 1, "help": 0, "pending": 1 }
}
```

`counts` yalnızca sorulan (`asked`) üyeleri sayar: `asked = safe + help + pending`. Sorulmamış üye de durumunu
bildirebilir; yanıtı `members` listesinde görünür ama sayaçlara girmez (bant "3/2 yanıt" göstermesin).

- **Buluşma noktaları**: `GET/POST /circles/{id}/meeting-points`, `PATCH/DELETE /meeting-points/{mid}`.
- **Toplanma alanları**: `GET /assembly-areas?lat=&lng=&limit=3` → 10 km içinde en yakın `limit` (≤10) alan:
  `{id,name,address,district,province,lat,lng,distance_m,source,license,attribution}` + `coverage: bool`
  (10 km içinde hiç kayıt yoksa false). `toplanma_alanlari` bayrağı kapalıysa `{"areas":[],"coverage":false}`.
- **İçe aktarma** `cron/toplanma_aktar.php izmir`: İzmir BB açık verisi (CC BY 4.0,
  `https://openfiles.izmir.bel.tr/100104/docs/izbb-afet-ve-acil-durum-toplanma-alanlari.csv`), atıf
  "Kaynak: İzmir Büyükşehir Belediyesi Açık Veri Portalı (CC BY 4.0)". Kaynak eklenebilir yapı (ör. `kaynaklar` dizisi).
  Elle çalıştırılır; haftalık cron önerilir.
- **Son depremler**: `GET /earthquakes?min=3&limit=50` (en fazla 7 gün, en fazla 100) +
  `"attribution": "AFAD Deprem Dairesi Başkanlığı"`.
- **Gizlilik metni**: `server/src/Site/Pages/gizlilik.php` (TR ve EN) ve KVKK sayfasına afet modu bölümü: hangi veri
  (yanıt, isteğe bağlı not, yanıt anındaki konum), amaç (afet sonrası aile iletişimi), hukuki sebep (hayati menfaat,
  KVKK 5/2-b ve 6/3; hizmetin ifası), saklama (30 gün), deprem verisinin kaynağı (AFAD), SMS'in kişinin kendi cihazından
  gittiği ve SMS kişilerinin yalnızca cihazda tutulduğu, afet çantası listesinin yalnızca cihazda tutulduğu.
- **Temizlik**: `cron/temizlik.php` 30 günden eski `disaster_checks` (cascade ile yanıtlar), 30 günden eski
  `afet_*` akış kayıtları (`events`; "🆘 {ad} yardım istiyor" gibi, genel akış süresini beklemez) ve 90 günden eski
  `earthquakes` (kontrol bağlı değilse) siler.
- **Akış metinleri** (`Events::text`): `afet_soru` "İyi misin?" / "Yakınında {M} büyüklüğünde deprem oldu (AFAD).
  Ailene durumunu bildir."; `afet_durum` "{yer} {M} deprem" / "Ailenden {n} kişi etki alanında. Durumlarını gör.";
  `afet_basladi` "{ad} ailene 'İyi misin?' diye soruyor" / "Durumunu bildir."; `afet_iyi` "✅ {ad} iyi olduğunu
  bildirdi"; `afet_yardim` "🆘 {ad} yardım istiyor" / "Afet ekranında konumunu gör."; İngilizceleri de.

### Uygulama

- **Modeller** (`models.dart`): `AfetKontrol`, `AfetUye`, `Deprem`, `BulusmaNoktasi`, `ToplanmaAlani`;
  `CircleDetail.disaster`.
- **Giriş noktaları**:
  - Harita sekmesi: etkin kontrol varsa SOS bandının altında kırmızı/turuncu bant "Afet modu · 3/5 yanıt" → afet ekranı.
  - Bildirime dokunma (`afet_*` türleri) → ilgili çemberin afet ekranı.
  - Ben sekmesi → "Afet hazırlığı" (bayrak açıksa).
- **Afet ekranı**: üstte deprem özeti (büyüklük, yer, AFAD saati yerel saatle, "Kaynak: AFAD Deprem Dairesi
  Başkanlığı") ya da "{ad} başlattı"; kendi durumum bekliyorsa büyük iki düğme **İyiyim** / **Yardım lazım**
  (+ isteğe bağlı kısa not); `TemelHarita` üzerinde üyeler durum rengiyle (iyi yeşil, yardım kırmızı, bekleniyor gri),
  buluşma noktaları ve en yakın toplanma alanları; altta üye listesi (durum, not, yanıt saati, son konum yaşı);
  "SMS ile bildir" bölümü; "112'yi ara" düğmesi; "Afet modunu bitir" (onaylı); uyarı metni.
  Önbellekten anında açılır (son kontrol, buluşma noktaları, yakın toplanma alanları, SMS kişileri
  `SharedPreferences`'ta), ağ gelince yenilenir; ekran açıkken 30 sn'de bir yenilenir.
- **İnternetsiz yedek** (`services/sms_yedek.dart`): Yanıt gönderilemezse (ağ hatası) "İnternet yok gibi görünüyor.
  Durumunu SMS ile bildir" paneli; her SMS kişisi için "Gönder" düğmesi → `url_launcher` `sms:` (iOS `&body=`,
  Android `?body=`). Metin: "Ailem Nerede: İyiyim." / "Ailem Nerede: Yardım lazım." + not + "Konumum:
  https://maps.google.com/?q={lat},{lng} (±{acc} m, {saat})" + varsa "Buluşma: {ad}". Konum GPS'ten (internet
  gerekmez), alınamazsa son bilinen. Metin ekranda gösterilir, "SMS ücreti ve şebeke gerekir; şebeke yoksa SMS de
  gitmeyebilir" notu. SMS'i her zaman elle de başlatabilmek için ayrı "SMS ile de bildir" düğmesi.
- **Afet hazırlığı ekranı**:
  - Buluşma noktaları (en fazla 3; haritadan ya da mevcut konumdan ekle, düzenle, sil).
  - En yakın toplanma alanı (bayrak açık ve kapsam varsa liste + atıf; yoksa "Bu bölge için resmî açık veri yok"
    + e-Devlet "Acil Toplanma Alanı Sorgulama" bağlantısı
    `https://www.turkiye.gov.tr/afet-ve-acil-durum-yonetimi-acil-toplanma-alani-sorgulama`).
  - SMS kişileri (ad + telefon, cihazda; en fazla 5).
  - Afet çantası: hazır kontrol listesi (su, konserve, ilk yardım, el feneri, pil, düdük, ilaç, belge fotokopisi,
    nakit, powerbank, battaniye vb.) + kişinin ekleyebildiği kalemler; her kaleme isteğe bağlı son kullanma tarihi;
    tarihten 30 gün ve 7 gün önce yerel bildirim (`LocalNotifications`, kanal `uyari`). Yalnızca cihazda.
  - Son depremler (AFAD, son 7 gün, M≥3) + atıf.
  - "Ailene şimdi 'İyi misin?' sor" (elle başlatma): onay penceresi "Çemberdeki herkese acil bildirim gider".
  - Uyarı metni ve 112.
  - "Bildirimlerin ulaşıyor mu?" satırı → mevcut Bildirim sesleri ekranı (SOS sesini dinle) ve telefon bildirim ayarları.
  - Elle başlatma penceresinde "Deneme olarak gönder" seçeneği.
- **Bildirimler**: `LocalNotifications.kanal` eşlemesi: `afet_soru`, `afet_basladi`, `afet_yardim` → `acil`;
  `afet_durum`, `afet_iyi`, `afet_duzeltme` → `uyari`. Sunucu tarafında `acil` zaten Time Sensitive.
- **Erişilebilirlik**: düğmelerde semantik etiketler, en az 48 dp dokunma alanı, durum renkleri yanında metin/ikon.

## Builder'a kalanlar

Ekran yerleşiminin ayrıntıları, widget bölünmesi, önbellek anahtar adları, AFAD istemcisinin HTTP ayrıntıları (cURL,
zaman aşımı 10 sn), test kapsamı (her endpoint için en az mutlu yol + yetki + doğrulama; etki yarıçapı ve hedefleme
için birim testleri; Flutter'da modeller, SMS metni, hazırlık ekranının durumları için widget testleri).

## Sonraya

Mağaza anahtar kelimesi "deprem" 1.3.0 metadata'sına eklenir ("güvendeyim" rakip adı olduğu için eklenmez).
Yaşlılar için sade görünüm ve kaza algılama ayrı tasarımlarla. AFAD'a ticari kullanım için yazılı teyit sorulur,
toplanma alanları bayrağı hukuki kontrolden sonra açılır.
