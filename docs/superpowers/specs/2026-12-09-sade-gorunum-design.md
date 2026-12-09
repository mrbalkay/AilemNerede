# Sade görünüm (yaşlı ebeveynler için) — tasarım

Hazırlayan: Mehmet BALKAY · Tarih: 9 Aralık 2026

## Amaç

Akıllı telefonu az kullanan anne-babanın uygulamayı tek ekrandan, okuyarak ve büyük
düğmelerle kullanabilmesi. Konum paylaşımı, varış bildirimleri, SOS ve afet modu normal
görünümdekiyle aynı çalışır; değişen yalnızca arayüzdür.

## Kararlar

1. **Kim açar:** Görünüm cihaza özeldir (SharedPreferences, sunucuya gitmez). Genelde
   aileden biri kurulumda annenin telefonunda açar. Ben > Uygulama > "Sade görünüm".
   Uzaktan açıp kapatma yok (gizlilik ve karmaşıklık).
2. **Kapatma:** Sade ekranın en altında küçük "Normal görünüme dön" bağlantısı; onay
   penceresi ister. Yanlışlıkla çıkılmasın diye.
3. **Sunucu bayrağı:** `sade_gorunum` (varsayılan açık). Kapalıysa Ben'deki seçenek
   görünmez ve sade görünümdeki cihaz normal görünüme döner (yalnızca acil durumda
   kullanılacak geri alma).
4. **Yazı ve dokunma:** Ekran içinde yazı ölçeği en az 1,3 (telefonun ayarı daha büyükse
   o kullanılır, en çok 2,0). Dokunma alanları en az 64 dp. Renk tek başına anlam taşımaz,
   her durum yazıyla da söylenir. Ekran okuyucu etiketleri eksiksiz.

## Ekran (tek sayfa, alt menü yok)

Yukarıdan aşağıya:

1. **Selam ve paylaşım durumu:** "Merhaba Ayşe". Altında düz cümle:
   "Konumun ailenle paylaşılıyor" (yeşil) ya da "Konumun gönderilmiyor. Düzeltmek için
   dokun" (kırmızı; dokununca mevcut izin düzeltme akışı).
2. **Afet kontrolü açıksa (afet modu):** en üstte büyük kart: "İyi misin?" ve iki dev
   düğme "İyiyim" / "Yardım lazım" (mevcut afetYanitla akışı; SMS yedeği aynı).
3. **İki büyük düğme:**
   - **"İyiyim"** (yeşil): ailene "Ben iyiyim" bildirimi gönderir (aşağıda sunucu). Afet
     kontrolü açıkken düğme o kontrole "iyiyim" yanıtı verir, ayrıca check-in göndermez.
     Gönderince "Ailene iletildi" onayı; 60 sn içinde ikinci basış yeni bildirim üretmez.
   - **"Yardım çağır"** (kırmızı): mevcut SOS. Basılı tutma yerine tek dokunuş; 5 sn geri
     sayım penceresinde dev "Vazgeç" düğmesi (yanlış dokunuşa karşı geri sayım zaten var).
4. **Ailem:** her üye büyük kart: fotoğraf/baş harf, ad, düz durum cümlesi:
   "Evde" / "Okulda" (bulunduğu yer), değilse "Son görülme 12 dakika önce";
   konum yoksa "Konumu henüz yok"; SOS'taysa kırmızı "Yardım istiyor"; pil %15 altıysa
   "Telefonunun şarjı az". Karta dokununca tam ekran harita o üyeye odaklı açılır, üstte
   dev "Geri" düğmesi.
5. **Hızlı arama:** "Ara" başlığı altında, cihazda kayıtlı yakınlar (afet modundaki SMS
   kişileriyle aynı liste, en çok 5) her biri büyük "Ara: Mehmet" düğmesi (`tel:`), en
   altta "112 Acil". Liste boşsa "Yakınlarını ekle" düğmesi (mevcut kişi düzenleme).
   Üyelerin telefon numarası sunucuda tutulmaz; bu bilinçli.
6. **Normal görünüme dön** bağlantısı.

Bildirime dokununca açılan ekranlar (afet ekranı) değişmez; geri dönülünce sade ekran.

## Sunucu: "Ben iyiyim" (check-in)

- `POST /circles/{id}/checkin` gövde `{lat?, lng?, accuracy?}`; üye olmayan 404.
- Olay türü `checkin`: çemberdeki diğer herkese akışa yazılır ve bildirim gider
  (kanal: `varis` gibi sıradan; acil değil). Metin TR "Ayşe: Ben iyiyim", EN "Ayşe: I'm OK";
  konum varsa olay verisinde saklanır (akışta "konumu gör").
- Sınır: kişi başına çember başına 60 sn'de bir olay; aşılırsa 200 ve `{"duplicate": true}`
  (uygulama yine "iletildi" der). Ayrıca saatte 20.
- Eski uygulamalar bilinmeyen olay türünü akışta göstermeyebilir; bildirim metni sunucuda
  kurulduğu için push yine okunur.
- Veri dışa aktarma ve 90 günlük akış temizliği mevcut olay kurallarıyla aynı.

## Kapsam dışı

Uzaktan görünüm yönetimi, üyelerin telefon numaralarını sunucuda tutmak, sesli komut,
kaza algılama (ayrı iş).

## Test

- Sunucu: checkin uç noktası (yetki, sınır, olay ve push alıcıları, metin TR/EN, bayrak).
- Uygulama: tercih kaydı ve geri dönüş; bayrak kapalıyken normal görünüm; ekran öğeleri
  (durum cümleleri, afet kartının yalnızca açık kontrolde görünmesi, İyiyim'in afet
  açıkken kontrolü yanıtlaması); yazı ölçeği; 112 ve arama adresleri.
