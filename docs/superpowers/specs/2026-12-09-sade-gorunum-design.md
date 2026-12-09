# Sade görünüm (yaşlı ebeveynler için) — tasarım

Hazırlayan: Mehmet BALKAY · Tarih: 9 Aralık 2026

## Amaç

Akıllı telefonu az kullanan anne-babanın uygulamayı tek ekrandan, okuyarak ve büyük
düğmelerle kullanabilmesi. Konum paylaşımı, varış bildirimleri, SOS ve afet modu normal
görünümdekiyle aynı çalışır; değişen yalnızca arayüzdür.

## Kararlar

1. **Kim açar:** Görünüm cihaza özeldir (SharedPreferences, sunucuya gitmez). Genelde
   aileden biri kurulumda annenin telefonunda açar. Ben > Uygulama > "Sade görünüm".
   Uzaktan açıp kapatma yok (gizlilik ve karmaşıklık). Ayar yalnızca bilerek çıkışta ve
   hesap silmede temizlenir; oturum düşmesi (401) ayarı silmez.
2. **Kapatma:** Sade ekranın en altında küçük "Normal görünüme dön" bağlantısı; onay
   penceresi ister. Yanlışlıkla çıkılmasın diye.
3. **Sunucu bayrağı:** `sade_gorunum` (varsayılan açık). Kapalıysa Ben'deki seçenek
   görünmez ve sade görünümdeki cihaz normal görünüme döner (yalnızca acil durumda
   kullanılacak geri alma). Bayraklar uygulama öne gelince ve "özellik kapalı" yanıtında
   yenilenir. Cihazdaki ayar korunur; bayrak yeniden açılınca sade görünüm geri gelir.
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
     Sade pencerede "Hemen gönder" yok, dil düz ("Ailene yardım çağrısı gidiyor").
   - "İyiyim" check-in'i SOS gibi kişinin bütün çemberlerine gider (sade ekranda çember
     seçici yok). Konum yalnızca paylaşımı açık çembere eklenir; hiçbir çember paylaşmıyorsa
     GPS hiç sorulmaz. Çemberlerden birine ulaştıysa "iletildi" denir.
4. **Ailem:** her üye büyük kart: fotoğraf/baş harf, ad, düz durum cümlesi:
   "Şu an: Ev" (bulunduğu yer; yer adları kullanıcı tanımlı olduğundan Türkçe ek
   eklenmez), değilse "Son görülme 12 dakika önce";
   konum yoksa "Konumu henüz yok"; SOS'taysa kırmızı "Yardım istiyor"; pil %15 altıysa
   "Telefonunun şarjı az". Karta dokununca tam ekran harita o üyeye odaklı açılır, üstte
   dev "Geri" düğmesi. Kartlar seçili çemberin üyelerini gösterir; kişinin kendi kartı yok.
5. **Hızlı arama:** "Ara" başlığı altında, cihazda kayıtlı yakınlar (afet modundaki SMS
   kişileriyle aynı liste, en çok 5) her biri büyük "Ara: Mehmet" düğmesi (`tel:`), en
   altta "112 Acil". Liste boşsa "Yakınlarını ekle" düğmesi (mevcut kişi düzenleme).
   Üyelerin telefon numarası sunucuda tutulmaz; bu bilinçli.
6. **Normal görünüme dön** bağlantısı.

Bildirime dokununca açılan ekranlar (afet ekranı) değişmez; geri dönülünce sade ekran.

## Sunucu: "Ben iyiyim" (check-in)

- `POST /circles/{id}/checkin` gövde `{lat?, lng?, accuracy?}`; üye olmayan 404.
- Olay türü `checkin`: çemberdeki diğer herkese akışa yazılır ve bildirim gider
  (kanal: `uyari`, "afet_iyi" ile aynı; acil değil). Başlık TR "Ayşe: Ben iyiyim",
  EN "Ayşe: I'm OK"; gövde boş. Konum yalnızca o çemberde paylaşım açıksa olay verisinde
  saklanır (ileride "konumu gör" eklenebilir; şimdilik uygulamada gösterilmiyor).
- Sınır: kişi başına çember başına 60 sn'de bir olay; aşılırsa 200 ve `{"duplicate": true}`
  (uygulama yine "iletildi" der). Ayrıca saatte 20 (aşılırsa 429). Başarıda 201.
- Bayrak kapalıysa 403 `feature_disabled`.
- Gizlilik politikası ve KVKK aydınlatma metni bu bildirimi anlatır (metin sürümü v7).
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
