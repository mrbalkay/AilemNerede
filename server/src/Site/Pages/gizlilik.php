<?php
declare(strict_types=1);

// Yalnızca ön denetleyiciden (Site\Router) çağrılır; doğrudan istekte çıktı vermez.
defined('AN_SAYFA') || exit;

use AilemNerede\Controllers\AuthController;
use AilemNerede\Core\Config;
use AilemNerede\Services\Plans;
use AilemNerede\Services\Sigorta;
use AilemNerede\Site\Layout;

$days = (int) Config::get('retention.history_days', 30);
$proDays = max(Plans::PRO_HISTORY_DAYS, $days);
$acente = Sigorta::agencyName();
Layout::head('Gizlilik politikası', 'Ailem Nerede? hangi verileri neden topladığını ve nasıl koruduğunu anlatır.');
?>
<article class="kap belge">
  <h1>Gizlilik politikası</h1>
  <p class="tarih">Sürüm <?= AuthController::TEXT_VERSION ?></p>

  <p>Ailem Nerede?, aile üyelerinin birbirinin konumunu karşılıklı ve bilerek paylaşması için yapılmış bir uygulamadır. Bu politika, verilerinizi nasıl kullandığımızı sade bir dille anlatır. Yasal ayrıntılar <a href="/kvkk">KVKK aydınlatma metninde</a> yer alır.</p>

  <h2>Kısaca</h2>
  <ul>
    <li>Konumunuzu yalnızca katıldığınız çemberlerin üyeleri görür.</li>
    <li>Konum paylaşırken bunu her zaman görürsünüz ve tek dokunuşla durdurabilirsiniz.</li>
    <li>Uygulama başka birinin telefonunu gizlice izlemek için kullanılamaz. Her üye uygulamayı kendisi kurar ve katılmayı kendisi seçer.</li>
    <li>Verileriniz Türkiye'deki sunucumuzda tutulur. Konum geçmişi <?= $days ?> gün (Pro paketteki çemberlerde <?= $proDays ?> gün) sonra otomatik silinir.</li>
    <li>Reklam göstermeyiz. Konum verinizi ve diğer verilerinizi hiçbir koşulda satmayız, kiralamayız, reklam veya pazarlama için kimseye vermeyiz.</li>
  </ul>
  <p class="konum-sozu">Konumun ve konum geçmişin yalnızca senin ve çemberindekilerin içindir. Yönetim panelimizde konum görüntüleme yoktur; ekibimiz konumuna bakmaz, konum verini işlemez, satmaz, reklam için kullanmaz, sigorta şirketlerine ya da acentelere vermez. Konum geçmişin <?= $days ?> gün (Pro pakette <?= $proDays ?> gün) sonra kendiliğinden silinir.</p>

  <h2>Arka planda konum</h2>
  <p>"Okula vardı", "Evden çıktı" bildirimleri ve canlı haritanın çalışabilmesi için uygulama, kapalıyken veya kullanılmıyorken de konumunuzu toplar ve çemberinize iletir. Bu sırada:</p>
  <ul>
    <li>Android'de bildirim alanında "Konumun çemberinle paylaşılıyor" bildirimi sürekli görünür.</li>
    <li>iPhone'da konum izni "Uygulamayı Kullanırken" ise ekranın üstünde konum göstergesi görünür. "Her zaman" izninde bu gösterge gösterilmez; uygulamanın konum iznini ve konumu yakın zamanda kullandığını iPhone Ayarları'ndaki Konum Servisleri bölümünde görebilirsiniz.</li>
    <li>Uygulamanın ana ekranında hangi çemberlerle paylaşım yaptığınız yazar.</li>
  </ul>
  <p>Konum paylaşımını uygulamadan kapatırsanız veya telefon ayarlarından konum iznini geri alırsanız konum toplanmaz. Paylaşımı kapattığınızda çember üyeleri bunu görür, ancak son konumunuzu göremez.</p>

  <h2>Hareket durumu</h2>
  <p>Çemberindekiler haritada "Araçta", "Yürüyor", "Koşuyor" ya da "Bisiklette" olduğunu görür. Bunun için:</p>
  <ul>
    <li>"Hareket algılama" açıksa telefonun kendi hareket algılaması (Android'de "Fiziksel etkinlik", iPhone'da "Hareket ve Fitness" izni) kullanılır. Hareket sensörlerinin ham verisi telefondan çıkmaz; sunucuya yalnızca durum etiketi (ör. "araçta") konum noktasıyla birlikte gönderilir.</li>
    <li>Hareket algılama kapalıysa durum, konumun hızından tahmin edilir.</li>
    <li>Durum etiketi konum geçmişiyle aynı sürede (<?= $days ?> gün) silinir. Durumunu tamamen gizlemek istersen konum paylaşımını kapatabilirsin.</li>
  </ul>

  <h2>Hız ve yolculuk özetleri</h2>
  <p>Ayrıca izin verirsen araçtayken anlık hızın ve gidiş yönün, vardığında da yolculuk özetin (mesafe, süre, en yüksek hız) çemberine gösterilir. İzin vermezsen bunlar paylaşılmaz ve yolculuk özetlerin saklanmaz; "Araçta" durumun yine görünür. İzni Ben &gt; Hesap ayarları bölümünden istediğin an geri alabilirsin; o zaman saklanan özetlerin silinir.</p>

  <h2>Pro abonelik</h2>
  <p>Pro'yu App Store ya da Google Play üzerinden satın alırsın. Ödeme ve kart bilgilerin mağazada kalır, biz göremeyiz. Aboneliğin geçerli olup olmadığını mağazaya sorarız ve yalnızca mağazayı, ürünü, abonelik durumunu, bitiş tarihini, otomatik yenileme durumunu, mağazanın işlem numarasını ve Google Play'de mağazanın satın alma jetonunu saklarız. Bir abonelik bütün çemberi kapsar: çemberindekiler çemberin Pro olduğunu görür, ödeme bilgini görmez. Pro çemberin üyelerinin konum geçmişi ve yolculuk özetleri <?= $proDays ?> gün saklanır. Sürüş raporu yalnızca yolculuk özeti paylaşımına izin veren üyelerin yolculuklarını gösterir.</p>

  <h2>Gold ön gösterimi: sigorta</h2>
  <p>Gold henüz satışta değil; bazı özellikleri ön gösterimde ücretsiz denenebilir.</p>
  <ul>
    <li><strong>Sigorta önerileri:</strong> sorulan beş soru ve yanıtların yalnızca telefonunda kalır; bize ya da bir acenteye gönderilmez.</li>
    <li><strong>Teklif talebi:</strong> teklif istersen adın, e-posta adresin, yazdığın telefon numarası, seçtiğin sigorta türü ve notun, ayrıca verdiğin açık rızayla <?= $acente !== '' ? Layout::e($acente) . ' acentesine' : 'iş birliği yaptığımız lisanslı sigorta acentesine' ?> e-postayla iletilir. Talebin bizde 2 yıl saklanır; acentenin elindeki bilgiler için acenteye başvurabilirsin.</li>
    <li>Konumun, konum geçmişin, hareket durumun ve yolculukların acenteye ya da herhangi bir sigorta şirketine gönderilmez. Sürüş bilgilerinin bir sigortacıyla paylaşılması, ileride ancak sen ayrıca ve açıkça izin verirsen mümkün olur.</li>
    <li>"Gold çıkınca haber ver" dersen yalnızca bunu istediğin bilgisi saklanır; istediğin an vazgeçebilirsin.</li>
  </ul>

  <h2>Kaza algılama</h2>
  <p>Kaza algılama Gold paketin parçasıdır (şimdilik beta erişimiyle de denenebilir) ve yalnızca ayrıca izin verirsen çalışır. Her kazayı algılamaz; 112'nin yerini tutmaz. Acil durumda 112'yi arayın.</p>
  <ul>
    <li>Yalnızca araçtayken çalışır: telefonun hareket sensörü ciddi bir darbe ve ardından aracın durduğunu görürse sana "İyi misin?" diye sorulur.</li>
    <li>"İyiyim" dersen sunucuya hiçbir şey gönderilmez. "Yardım çağır" dersen ya da 30 saniye içinde yanıt vermezsen bütün çemberlerine acil bildirim gider; konum paylaşımın kapalı olsa da o anki konumun eklenir (SOS gibi).</li>
    <li>Sunucuya yalnızca algılama zamanı, konumun, ölçülen en yüksek darbe (g), hızın ve tetik türü (yanıt yok / yardım istendi) gider. Hareket sensörünün ham verisi telefondan çıkmaz.</li>
    <li>Kaza kayıtların 90 gün sonra kendiliğinden silinir ve veri indirmeye dahildir. Kaza verilerin sigorta şirketlerine ya da acentelere verilmez, satılmaz.</li>
    <li>Uygulama 112'yi kendiliğinden aramaz; "112'yi ara" düğmesine sen basarsın. İzni istediğin an geri alabilirsin; algılama durur ve kaza kayıtların silinir.</li>
  </ul>

  <h2>Profil fotoğrafı</h2>
  <p>Profil fotoğrafı eklemek isteğe bağlıdır. Fotoğraf sunucumuzda küçültülüp yeniden kaydedilir; bu sırada fotoğrafın içindeki konum ve cihaz bilgileri (EXIF) silinir. Fotoğrafını yalnızca seninle aynı çemberde olanlar görür, herkese açık bir adresi yoktur. Fotoğrafı istediğin an kaldırabilirsin; hesabını silersen fotoğraf da silinir.</p>

  <h2>Harita ve uydu görüntüsü</h2>
  <p>Harita görüntüleri OpenFreeMap'ten, uydu görüntüleri (Uydu ya da Hibrit görünümü seçersen) Esri'den yüklenir. Bu sağlayıcılar telefonunun IP adresini ve ekranda baktığın harita bölgesini görür. Hesabın, konum kayıtların ve konum geçmişin onlara gönderilmez. Adresler de dış bir servise sorulmaz: geçmişteki durakların adı yalnızca senin tanımladığın yerlerden gelir.</p>

  <h2>SOS</h2>
  <p>SOS butonuna bastığınızda, paylaşımınız kapalı olsa bile o anki konumunuz tüm çemberlerinize acil bildirim olarak gönderilir. Bunu kendiniz başlattığınız için bu bir istisnadır.</p>

  <h2>"Ben iyiyim" bildirimi</h2>
  <p>Sade görünümdeki "İyiyim" düğmesine bastığınızda tüm çemberlerinize "Ben iyiyim" bildirimi gider. O anki konumunuz yalnızca konum paylaşımınızın açık olduğu çemberlere eklenir; paylaşımı kapalı çembere konumsuz gider. Kayıt, çember akışının diğer kayıtlarıyla aynı süre saklanır. Sade görünüm ayarı yalnızca telefonunuzda tutulur.</p>

  <h2>Afet modu</h2>
  <p>Afet modu, deprem sonrasında ailenin birbirinin durumunu tek ekranda görmesi içindir. Bu bir erken uyarı sistemi değildir: yalnızca AFAD Deprem Dairesi Başkanlığı'nın yayımladığı, gerçekleşmiş depremlerin resmî verisine göre çalışır. Acil durumda 112'yi arayın.</p>
  <ul>
    <li>AFAD'ın yayımladığı bir depremden sonra son konumu depremin etki alanında olan üyelere "İyi misin?" sorusu gider. Bunun için yalnızca konumunu o çemberle paylaşan üyelerin son konumu kullanılır. Çemberden biri soruyu elle de başlatabilir; o zaman çemberdeki herkese sorulur.</li>
    <li>Yanıt verirsen yanıtın ("İyiyim" ya da "Yardım lazım"), isteğe bağlı kısa notun ve yanıtı gönderirken telefonun konumu varsa o konum saklanır ve çemberine gösterilir. Konum paylaşımın kapalıysa yanıt anındaki konumun da gösterilmez. Bildirimlerde notun yer almaz; yalnızca adın ve durumun yazar.</li>
    <li>"Yardım lazım" ve not sağlık bilgisi içerebilir. Bu yüzden afet modu kayıtları (çember akışındakiler dahil) ve yanıtlar 30 gün sonra kendiliğinden silinir.</li>
    <li>Deprem bilgisi (büyüklük, yer, saat) AFAD'ın yayımladığı resmî veridir. Deprem verisini yalnızca sunucumuz AFAD'dan alır; AFAD'a senin hakkında bir bilgi gönderilmez.</li>
    <li>Yanıtın sunucuya ulaşamazsa uygulama durumunu SMS ile bildirmen için hazır bir mesaj açar. SMS'i sen "Gönder"e basınca kendi telefonundan, kendi hattınla gönderirsin; SMS için şebeke gerekir ve ücretlendirilebilir. SMS gönderilecek kişiler yalnızca telefonunda saklanır, bize gönderilmez.</li>
    <li>Afet çantası listesi ve son kullanma tarihleri yalnızca telefonunda saklanır.</li>
    <li>Aile buluşma noktaları çemberinle paylaşılır. Yakındaki toplanma alanları belediyelerin resmî açık verisinden, kaynağı belirtilerek gösterilir.</li>
  </ul>

  <h2>Çocuklar</h2>
  <p>Hesap açmak için en az 13 yaşında olmak gerekir. 13-17 yaş arasındaki kullanıcıların kaydı için veli veya vasi onayı gerekir. Hizmet 13 yaşından küçük çocuklara yönelik değildir ve onların kişisel verilerini bilerek toplamayız; 13 yaşından küçük biri adına hesap açıldığını öğrenirsek hesabı ve verilerini sileriz. Veliler bu konuda <a href="mailto:<?= Layout::legal('contact_email') ?>"><?= Layout::legal('contact_email') ?></a> adresine yazabilir.</p>
  <p>Çocuk da paylaşım yaptığını her zaman görür ve paylaşımı kapattığında ailesine bildirim gider. Uygulamayı çocuğun bilgisi dışında kullanmak bu politikaya ve kullanım koşullarına aykırıdır.</p>

  <h2>Bildirimler</h2>
  <p>Telefona bildirim göndermek için Google Firebase Cloud Messaging ve Apple Push Notification hizmetleri kullanılır. Bu hizmetlere yalnızca bildirim metni ve cihaz bildirim jetonu iletilir, konum geçmişiniz iletilmez. Bu aktarım için ayrıca onayınız istenir ve onayı geri alabilirsiniz.</p>

  <h2>Uygulama güncellemeleri</h2>
  <p>İzin verirsen küçük hata düzeltmeleri mağaza güncellemesini beklemeden uygulamaya gelir. Bu, "Küçük güncellemeleri otomatik al" seçeneğiyle ayrıca verdiğin, isteğe bağlı açık rızaya dayanır (yurt dışına aktarım); seçenek varsayılan olarak kapalıdır ve hesap açmak için gerekmez. Açarsan uygulama, açıldığında ve öne geldiğinde Shorebird (Code Town, Inc., ABD) hizmetine yeni bir düzeltme olup olmadığını sorar ve varsa indirir. Kapalıyken ya da giriş yapmadan önce Shorebird'e hiçbir şey gönderilmez; düzeltmeler mağaza güncellemesiyle gelir. Rızanı Ben &gt; Hesap ayarları bölümünden istediğin an geri alabilirsin; uygulama sormayı hemen bırakır. Bu sırada yalnızca uygulamanın kimliği ve sürümü, telefonun platformu (iOS ya da Android) ve işlemci türü, yüklü düzeltmenin numarası ve uygulamayı kurduğunda telefonunda üretilen rastgele bir kurulum kimliği gider; bir düzeltme kurulamazsa kısa bir hata açıklaması da gönderilir. Adın, e-posta adresin, hesabın, konumun, konum geçmişin, çember bilgilerin ve telefonun reklam ya da cihaz kimlikleri gönderilmez. Kurulum kimliği hesabınla eşleştirilmez, uygulamayı silip yeniden kurunca değişir. İstek sırasında IP adresin, hizmetin altyapı sağlayıcılarının (Google Cloud, Cloudflare) kayıtlarında görülebilir.</p>

  <h2>Site ziyaret istatistiği</h2>
  <p>Bu sitenin kaç kişi tarafından ziyaret edildiğini ve hangi sayfaların okunduğunu, sizi tanımadan sayarız:</p>
  <ul>
    <li>Çerez kullanmayız; bu yüzden çerez onay penceresi de göstermeyiz.</li>
    <li>IP adresini saklamayız. Aynı gün içindeki ziyaretleri ayırt etmek için IP adresi ve tarayıcı bilgisinden, her gün değişen bir anahtarla geri çevrilemez bir özet alırız. Anahtar gün bitince silinir; sonrasında özet hiçbir kişiye veya adrese bağlanamaz.</li>
    <li>Kaydettiğimiz yalnızca şunlardır: ziyaret günü ve saati, açılan sayfa, geldiğiniz sitenin alan adı, cihaz türü, tarayıcı ve işletim sistemi adı, ziyaretin bir arama motoru botu olup olmadığı.</li>
    <li>Tarayıcınız "Do Not Track" veya "Global Privacy Control" gönderiyorsa ziyaretiniz hiç kaydedilmez.</li>
    <li>Bu kayıtlar 400 gün tutulur, sonra otomatik silinir.</li>
  </ul>

  <h2>Verilerinizi yönetin</h2>
  <ul>
    <li><strong>Düzeltme:</strong> Ben &gt; Hesap ayarları bölümünden adını, e-posta adresini, şifreni ve fotoğrafını değiştirebilirsin.</li>
    <li><strong>İndirme:</strong> Ben &gt; Hesap ayarları &gt; Verilerimi indir</li>
    <li><strong>Silme:</strong> Ben &gt; Hesap ayarları &gt; Hesabımı sil. Hesabınız ve tüm verileriniz kalıcı olarak silinir. Ayrıntılar: <a href="/hesap-silme">hesap silme</a>.</li>
  </ul>

  <h2>Güvenlik</h2>
  <p>Tüm bağlantılar HTTPS ile şifrelenir. Şifreler tek yönlü özet olarak saklanır. Oturum jetonları sunucuda yalnızca özet olarak tutulur ve çıkış yaptığınızda geçersiz olur. Şifrenizi değiştirdiğinizde diğer cihazlardaki oturumlarınız kapanır. E-posta adresiniz yalnızca yeni adrese gönderilen kodla değişir ve eski adrese bilgi verilir.</p>

  <h2>İletişim</h2>
  <p><?= Layout::legal('controller_name') ?>, <a href="mailto:<?= Layout::legal('contact_email') ?>"><?= Layout::legal('contact_email') ?></a></p>
</article>
<?php Layout::foot();
