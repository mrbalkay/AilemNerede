# Kaza algılama (Gold) — tasarım

Hazırlayan: Mehmet BALKAY · Tarih: 9 Aralık 2026

## Amaç

Araç kullanırken ciddi bir darbe ve ardından aracın durması algılanırsa kişiye "İyi misin?"
diye sorulur; yanıt gelmezse ya da kişi yardım isterse çemberlerine acil bildirim gider.
Bu bir acil çağrı hizmeti değildir: her kazayı algılamaz, 112'yi aramaz, onun yerini tutmaz.

## Kararlar (önerilen varsayılanlar)

1. **Kimler kullanır:** Gold paket. Mağazada Gold ürünü henüz yok; bu yüzden yönetim
   panelinden kullanıcıya verilen **beta erişimi** (`users.kaza_beta`) de açar. Pro açmaz.
2. **Rıza:** ayrı, sürümlü rıza ekranı (yolculuk rızasından bağımsız). Rıza geri alınınca
   algılama durur ve kişinin kaza kayıtları silinir.
3. **Yalnızca sürüşte çalışır:** mevcut hareket algılama "sürüş" dediği sürece sensör açık;
   sürüş bitince kapanır.
4. **Algılama eşikleri (beta'da ayarlanacak):**
   - Kapı: son 10 sn içinde GPS hızı ≥ 30 km/sa (doğruluk ≤ 30 m).
   - Darbe: yerçekimi çıkarılmış ivme tepe ≥ 4 g (ya da sensör tavanı) ve ≥ 2,5 g'nin
     ≥ 60 ms sürmesi ya da hız değişimi ≥ 15 km/sa.
   - Doğrulama (20 sn içinde): hız < 5 km/sa ve yer değişimi < 50 m, geçerli konumla.
     Konum kaybolduysa (tünel, otopark) tetiklenmez.
   - Bekleme: herhangi bir geri sayımdan sonra 10 dk yeni tetik yok.
5. **Geri sayım:** 30 sn. Android'de `acil` kanalında, iOS'ta zamana duyarlı (time-sensitive)
   bildirim; "İyiyim" ve "Yardım çağır" eylemleriyle. Uygulama öndeyse tam ekran
   "İyi misin?" sayfası. Tam ekran intent ve kritik uyarı (critical alert) kullanılmaz.
6. **İyiyim:** sunucuya hiçbir şey gitmez; aday yalnızca telefonda kaydedilir (beta ayarı).
7. **Yardım çağır ya da yanıt yok:** `POST /crash-events` → bütün çemberlere `crash_detected`
   (SOS gibi, paylaşımdan bağımsız; konum eklenir). Ekranda kişinin kendisinin basacağı
   "112'yi ara" düğmesi ve SMS yedeği. Uygulama 112'yi kendiliğinden aramaz.
8. **Sonradan "Aslında iyiyim":** `false_alarm` → çembere `crash_cancelled` ("… iyi olduğunu
   bildirdi").
9. **Ham sensör verisi telefondan çıkmaz.** Sunucuya yalnızca zaman, konum, tepe g, hız ve
   tetik türü (`no_response` / `user_help`) gider.
10. **Saklama:** kaza kayıtları 90 gün. Veri dışa aktarmaya dahil.

## Mimari

- **Yerel örnekleyici** (`app/packages/hareket_algilama`): Android'de mevcut konum ön plan
  hizmeti içinde ivmeölçer (~50 Hz, donanım toplu iletimi), iOS'ta `CMMotionManager`
  (ayrı kuyrukta). ~4 sn halka tampon; yalnızca ön tetikte (≥ 2,5 g ya da tavan değer)
  Dart'a öncesi/sonrası ~2'şer sn pencere gönderir. Yeni izin yok (iOS'ta hareket izni metni
  gerekiyorsa `NSMotionUsageDescription`).
- **Karar** saf Dart `KazaDedektoru` içinde (saat ve hız geçmişi dışarıdan verilir);
  birim testleri kayıtlı örnek izlerle.
- **Geri sayım durum makinesi** ayrı ve test edilebilir (iptal, yardım, süre dolumu, bekleme).
- **Sunucu:** `crash()` Gold ya da beta denetimi, 30 dk içinde tekrar gelirse yeni olay yerine
  açık kaydı günceller, `trigger` alanı; `crashStatus()` `false_alarm` için `crash_cancelled`
  yayar. `crash_cancelled` olay türü (TR/EN metin, `uyari` kanalı) uygulamada da tanınır.
  Rıza sürümü, dışa aktarma, 90 gün temizlik, yönetim panelinde beta anahtarı.
- **Bayrak:** `crash_detection` sunucu bayrağı kapalı kalır (bugünkü gibi); beta kullanıcıları
  için açılır. Bayrak kapalıyken dedektör hiç kaydolmaz.

## Metin ve mağaza

- Uygulama ve gizlilik metinlerinde: "Her kazayı algılamaz; 112'nin yerini tutmaz. Acil
  durumda 112'yi arayın." "Hayat kurtarır", "her kazayı algılar" gibi ifadeler yok.
- Gold kartındaki madde "Kaza algılama ve çember uyarısı".
- Sağlık sorusu sorulmaz (yalnızca İyiyim / Yardım).
- Kaza verisi sigortacıya verilmez, satılmaz.
- Mağaza metinleri ve inceleme notları bu iş kapsamında değişmez (1.2.0 incelemede);
  özellik bayrakla kapalı gider.

## Kapsam dışı (sonra)

Apple SafetyKit kaza algılama yetkisi başvurusu, kritik uyarı yetkisi, konum kaybında
tetikleme, sürücü/yolcu ayrımı.

## Test

- Dart: dedektör (pozitif darbe izleri, düşen telefon, tutucu, hız kasisi, çukur, sert fren,
  tünel, yürürken düşme), durum makinesi, ağ geçidi (bayrak/Gold/beta/rıza).
- Sunucu: Gold/beta denetimi (Pro ve paketsiz 402/403), 30 dk tekrar, `crash_cancelled`,
  sınır, dışa aktarma, temizlik, rıza geri alma.
- Yerel kod: derlenebiliyorsa derleme; değilse elle deneme listesi.
