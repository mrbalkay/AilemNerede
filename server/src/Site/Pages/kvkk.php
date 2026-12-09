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
// Sitenin alan adı (config app.base_url); eski adres takma ad olarak çalışsa da metinde asıl adres geçer
$alan = (string) (parse_url((string) Config::get('app.base_url', 'https://ailemnerede.com.tr'), PHP_URL_HOST) ?: 'ailemnerede.com.tr');
$proDays = max(Plans::PRO_HISTORY_DAYS, $days);
$acente = Sigorta::agencyName();
$eventDays = (int) Config::get('retention.events_days', 90);
// Harita sağlayıcısı. Eski kurulumların config.php'sinde kalan önceki varsayılan (OpenStreetMap
// Vakfı) uygulamanın artık kullanmadığı bir sağlayıcıdır: yerine güncel varsayılan yazılır.
$haritaSaglayici = trim((string) Config::get('legal.map_provider'));
if ($haritaSaglayici === '' || $haritaSaglayici === 'OpenStreetMap Vakfı (Birleşik Krallık)') {
    $haritaSaglayici = 'OpenFreeMap (Hyperknot Software Kft., Macaristan)';
}
Layout::head('KVKK aydınlatma metni', 'Ailem Nerede? kişisel verilerin korunması kanunu kapsamında aydınlatma metni.');
?>
<article class="kap belge">
  <h1>KVKK aydınlatma metni</h1>
  <p class="tarih">Sürüm <?= AuthController::TEXT_VERSION ?></p>

  <p>Bu metin, 6698 sayılı Kişisel Verilerin Korunması Kanunu'nun ("KVKK") 10. maddesi uyarınca, Ailem Nerede? mobil uygulaması, web uygulaması ve <strong><?= htmlspecialchars($alan) ?></strong> sitesini kullanırken işlenen kişisel verileriniz hakkında sizi bilgilendirmek için hazırlanmıştır.</p>

  <h2>1. Veri sorumlusu</h2>
  <div class="kutu">
    <p><strong><?= Layout::legal('controller_name') ?></strong><br>
    <?= Layout::legal('controller_address') ?><br>
    E-posta: <a href="mailto:<?= Layout::legal('contact_email') ?>"><?= Layout::legal('contact_email') ?></a></p>
  </div>

  <h2>2. İşlenen kişisel veriler</h2>
  <table>
    <tr><th>Kategori</th><th>Veriler</th></tr>
    <tr><td>Kimlik ve iletişim</td><td>Ad (takma ad olabilir), e-posta adresi, yaş grubunuz (18 yaş ve üstü / 13-17 yaş) ve 13-17 yaş için en az 13 yaşında olduğunuza dair beyanınız</td></tr>
    <tr><td>Konum</td><td>Konum paylaşımı açıkken telefonunuzun GPS konumu, konumun doğruluğu, hız, yön, yükseklik ve kayıt zamanı; tanımladığınız yerler (ev, okul vb.) ve bu yerlere varış/ayrılış zamanları; ayrıca rıza verdiyseniz bu konumlardan otomatik çıkarılan yolculuk özetleri (başlangıç ve bitiş yeri ve zamanı, mesafe, en yüksek ve ortalama hız)</td></tr>
    <tr><td>Hareket durumu</td><td>Telefonunuzun işletim sisteminin hareket sensörlerinden çıkardığı ya da konumun hızından tahmin edilen durum etiketi (duruyor, yürüyor, koşuyor, bisiklette, araçta). Hareket sensörlerinin ham verisi telefondan çıkmaz, işlenmez</td></tr>
    <tr><td>Görsel</td><td>Eklemeyi seçerseniz profil fotoğrafınız (sunucuda küçültülür, içindeki konum ve cihaz bilgileri silinir)</td></tr>
    <tr><td>Cihaz</td><td>Pil seviyesi ve şarj durumu, cihaz platformu ve modeli, uygulama sürümü, uygulama kurulum kimliği, bildirim jetonu</td></tr>
    <tr><td>Güvenlik</td><td>SOS uyarıları ve isteğe bağlı SOS mesajı; "Ben iyiyim" bildirimleri ve, konum paylaşımınızın açık olduğu çemberlerde, bildirimi gönderdiğiniz andaki konumunuz</td></tr>
    <tr><td>Kaza algılama</td><td>Kaza algılamayı açtıysanız (Gold paket ya da beta erişimi ve ayrıca verdiğiniz izinle) ve telefonunuz sürüş sırasında bir kaza algılayıp siz "Yardım çağır" dediğinizde ya da sorulan "İyi misin?" sorusuna 30 saniye içinde yanıt vermediğinizde: algılama zamanı, o anki konumunuz, ölçülen en yüksek darbe (g), hızınız, tetik türü (yanıt yok / yardım istendi) ve sonradan bildirdiğiniz durum ("Aslında iyiyim"). Hareket sensörlerinin ham verisi telefondan çıkmaz, işlenmez; "İyiyim" dediğiniz algılamalar sunucuya gönderilmez</td></tr>
    <tr><td>Afet modu</td><td>Afet modunda verdiğiniz yanıt ("İyiyim" / "Yardım lazım"), isteğe bağlı kısa notunuz (sağlık bilgisi içerebilir), yanıtı gönderdiğiniz andaki konumunuz ve doğruluğu, yanıt zamanı ve size soru sorulup sorulmadığı; çemberinizin aile buluşma noktaları. SMS ile bildireceğiniz kişiler ve afet çantası listesi yalnızca telefonunuzda tutulur, bize iletilmez</td></tr>
    <tr><td>Abonelik</td><td>Pro satın aldıysanız: mağaza (App Store / Google Play), ürün, abonelik durumu, bitiş tarihi, otomatik yenileme durumu, mağazanın işlem numarası ve Google Play'de satın alma jetonu. Ödeme ve kart bilgileriniz mağazada kalır, bize iletilmez</td></tr>
    <tr><td>Sigorta teklif talebi</td><td>Teklif isterseniz: telefon numaranız, seçtiğiniz sigorta türü, yazdığınız not ve bunların acenteye iletilmesine verdiğiniz açık rıza kaydı; "Gold çıkınca haber ver" dediyseniz bu isteğiniz. Sigorta önerileri için sorulan soruların yanıtları telefonunuzda kalır, işlenmez</td></tr>
    <tr><td>Uygulama güncellemesi</td><td>Yalnızca küçük güncellemeleri otomatik almaya rıza verdiyseniz: uygulamayı kurduğunuzda telefonunuzda üretilen rastgele bir kurulum kimliği (hesabınızla eşleştirilmez), uygulama kimliği ve sürümü, platform ve işlemci türü, yüklü düzeltmenin numarası; düzeltme kurulamazsa kısa hata açıklaması</td></tr>
    <tr><td>Kullanım istatistiği</td><td>Uygulamayı hangi günlerde kullandığınız (konum içermez); siteyi ziyaret ettiğinizde IP adresi saklanmadan, günlük değişen anahtarla alınmış geri çevrilemez ziyaret özeti, açılan sayfa, cihaz türü, tarayıcı ve işletim sistemi adı</td></tr>
    <tr><td>İşlem güvenliği</td><td>Şifrenizin tek yönlü özeti (şifrenizin kendisi saklanmaz), oturum kayıtları, IP adresi, onay (rıza) kayıtları, şifre sıfırlama ve e-posta değiştirme kodlarının tek yönlü özeti</td></tr>
  </table>

  <h2>3. İşleme amaçları ve hukuki sebepler</h2>
  <ul>
    <li><strong>Hesabınızı oluşturmak ve hizmeti sunmak:</strong> sözleşmenin kurulması ve ifası (KVKK m.5/2-c).</li>
    <li><strong>Konumunuzu yalnızca kendi seçtiğiniz aile çemberi üyeleriyle paylaşmak, yer bildirimleri ve günlük geçmiş oluşturmak:</strong> açık rızanız (KVKK m.5/1). Paylaşımı uygulamadan dilediğiniz an kapatabilirsiniz.</li>
    <li><strong>Hareket durumunuzu (araçta, yürüyor vb.) konumunuzla birlikte çemberinize göstermek:</strong> konum paylaşımı için verdiğiniz açık rıza (KVKK m.5/1). Telefonun hareket algılamasını uygulamadan kapatabilirsiniz; durumunuzu tamamen gizlemek için konum paylaşımını kapatırsınız.</li>
    <li><strong>Araçtayken anlık hızınızı ve gidiş yönünüzü göstermek, yolculuklarınızın özetini (mesafe, süre, en yüksek hız) çemberinize bildirmek:</strong> bunun için ayrıca verdiğiniz, isteğe bağlı açık rızanız (KVKK m.5/1). Rıza vermezseniz hızınız, gidiş yönünüz ve yolculuk özetleriniz paylaşılmaz, yolculuk özetleriniz saklanmaz; "Araçta" durumunuz yine görünür. Rızanızı uygulamanın Ben &gt; Hesap ayarları bölümünden istediğiniz an geri alabilirsiniz, bu durumda saklanan yolculuk özetleriniz silinir.</li>
    <li><strong>Pro aboneliğinizi mağazaya sorarak doğrulamak ve çemberinize Pro özelliklerini (<?= $proDays ?> günlük geçmiş, sürüş raporu) sunmak:</strong> sözleşmenin kurulması ve ifası (KVKK m.5/2-c).</li>
    <li><strong>Sigorta teklif talebinizi <?= $acente !== '' ? Layout::e($acente) . ' acentesine' : 'iş birliği yaptığımız lisanslı sigorta acentesine' ?> iletmek:</strong> talep sırasında ayrıca verdiğiniz açık rıza (KVKK m.5/1). Talep göndermek isteğe bağlıdır; rıza vermezseniz talep gönderilmez.</li>
    <li><strong>Gold kullanıma açıldığında size haber vermek:</strong> bu isteğinizle verdiğiniz açık rıza (KVKK m.5/1); istediğiniz an vazgeçebilirsiniz.</li>
    <li><strong>Profil fotoğrafınızı çemberinizdekilere göstermek:</strong> fotoğrafı kendiniz eklemeniz ile verdiğiniz açık rıza (KVKK m.5/1). Fotoğrafı istediğiniz an kaldırabilirsiniz.</li>
    <li><strong>Afet modunda (deprem sonrası "İyi misin?") ailenizin durumunuzu öğrenmesini sağlamak, yanıtınızı ve isteğe bağlı notunuzu, konumunuzla birlikte çemberinize göstermek:</strong> afet sonrası aile iletişimi amacıyla hizmetin ifası (KVKK m.5/2-c) ve fiili imkânsızlık hâlinde hayatın veya beden bütünlüğünün korunması (KVKK m.5/2-b). "Yardım lazım" yanıtı ve not sağlık verisi sayılabileceğinden KVKK m.6/3 kapsamında yalnızca bu amaçla ve gerektiği kadar işlenir, 30 gün sonra silinir. Sorunun kime gideceği, AFAD Deprem Dairesi Başkanlığı'nın yayımladığı resmî deprem verisine ve yalnızca konum paylaşımı açık üyelerin son konumuna göre belirlenir. Yanıt vermek isteğe bağlıdır.</li>
    <li><strong>Telefonunuz bir kaza algıladığında, yardım istediğinizde ya da yanıt vermediğinizde çemberlerinizi uyarmak:</strong> ayrıca verdiğiniz, isteğe bağlı açık rızanız (KVKK m.5/1) ve gerektiğinde fiili imkânsızlık hâlinde hayatın veya beden bütünlüğünün korunması (KVKK m.5/2-b). Kaza algılama her kazayı algılamaz; 112'nin yerini tutmaz ve uygulama 112'yi kendiliğinden aramaz. Acil durumda 112'yi arayın. Rızanızı uygulamadan istediğiniz an geri alabilirsiniz; algılama durur ve kaza kayıtlarınız silinir.</li>
    <li><strong>SOS uyarısını çemberinize iletmek:</strong> açık rızanız ve gerektiğinde fiili imkânsızlık hâlinde hayatın korunması (KVKK m.5/2-b).</li>
    <li><strong>"Ben iyiyim" bildiriminizi çemberlerinize iletmek:</strong> hizmetin ifası (KVKK m.5/2-c). Konum yalnızca paylaşımınızın açık olduğu çemberlerde eklenir.</li>
    <li><strong>Küçük hata düzeltmelerini mağaza güncellemesini beklemeden almanızı sağlamak (Shorebird, yurt dışı aktarım):</strong> bunun için ayrıca verdiğiniz, isteğe bağlı açık rızanız (KVKK m.5/1 ve m.9). Rıza varsayılan olarak kapalıdır, hesap açmak için gerekmez; vermezseniz düzeltmeler mağaza güncellemesiyle gelir. Rızanızı Ben &gt; Hesap ayarları bölümünden istediğiniz an geri alabilirsiniz.</li>
    <li><strong>Hizmetin güvenliğini sağlamak, kötüye kullanımı önlemek:</strong> meşru menfaat (KVKK m.5/2-f).</li>
    <li><strong>Yasal yükümlülükleri yerine getirmek ve yetkili makamların taleplerini karşılamak:</strong> kanunlarda açıkça öngörülmesi ve hukuki yükümlülük (KVKK m.5/2-a, ç).</li>
  </ul>
  <p>Hesap açmak için en az 13 yaşında olmak gerekir. 13-17 yaş arasındaki kullanıcılar için kayıt sırasında veli veya vasinin onayı alınır. Hizmet 13 yaşından küçük çocuklara yönelik değildir ve onların kişisel verilerini bilerek işlemeyiz; 13 yaşından küçük biri adına hesap açıldığını öğrenirsek hesabı ve verilerini sileriz. Veliler bu konuda <a href="mailto:<?= Layout::legal('contact_email') ?>"><?= Layout::legal('contact_email') ?></a> adresine başvurabilir.</p>

  <h2>4. Verilerin kimlerle paylaşıldığı</h2>
  <ul>
    <li><strong>Çember üyeleri:</strong> Konumunuz, hareket durumunuz, pil durumunuz, bulunduğunuz yer, günlük geçmişiniz ve rıza verdiyseniz anlık hızınız, gidiş yönünüz ve biten yolculuklarınızın özeti (mesafe, süre, en yüksek hız) yalnızca üye olduğunuz ve paylaşımı açık tuttuğunuz çemberlerin üyeleriyle paylaşılır. Profil fotoğrafınızı ve adınızı aynı çemberdeki üyeler, konum paylaşımınız kapalıyken de görür.</li>
    <li><strong>Ekibimiz:</strong> Konumun ve konum geçmişin yalnızca senin ve çemberindekilerin içindir. Yönetim panelimizde konum görüntüleme yoktur; ekibimiz konumuna bakmaz, konum verini işlemez, satmaz, reklam için kullanmaz. Konum geçmişin <?= $days ?> gün (Pro pakette <?= $proDays ?> gün) sonra kendiliğinden silinir. Yönetim panelinde yalnızca hesap bilgileri (ad, e-posta, kayıt tarihi), rıza kayıtları, cihaz bilgileri ve çember üyelikleri görülebilir; bu erişim kayıt altına alınır.</li>
    <li><strong>Uygulama mağazaları (yurt dışı aktarım):</strong> Pro satın aldıysanız aboneliğinizin geçerliliğini doğrulamak için mağazanın işlem numarası ya da satın alma jetonu Apple Inc. (ABD) ya da Google LLC (ABD) sunucularına sorulur. Ödeme bu şirketlerce kendi koşullarıyla alınır. Bu aktarım, kurduğunuz abonelik sözleşmesinin ifası için zorunludur ve arızidir (KVKK m.9/6).</li>
    <li><strong>Sigorta acentesi:</strong> Teklif isterseniz adınız, e-posta adresiniz, telefon numaranız, seçtiğiniz sigorta türü ve notunuz açık rızanızla <?= $acente !== '' ? Layout::e($acente) . ' acentesine' : 'iş birliği yaptığımız lisanslı sigorta acentesine' ?> iletilir. Acente bu bilgileri teklif hazırlamak için kendi aydınlatma metni kapsamında, ayrı bir veri sorumlusu olarak işler. Konumunuz, konum geçmişiniz, hareket durumunuz ve yolculuklarınız acenteye ya da sigorta şirketlerine iletilmez.</li>
    <li><strong>Afet modu:</strong> Yanıtınız ve notunuz çemberinizdeki üyelere gösterilir; yanıt anındaki konumunuz ve depreme uzaklığınız yalnızca konum paylaşımınızın açık olduğu çemberlerde gösterilir. Bildirimlerde notunuz yer almaz. Deprem bilgisi AFAD Deprem Dairesi Başkanlığı'nın yayımladığı resmî veridir; AFAD'a sizin hakkınızda bilgi gönderilmez. Yanıtınız sunucuya ulaşamadığında açılan SMS, sizin "Gönder"e basmanızla kendi telefonunuzdan ve hattınızdan gider; SMS kişileriniz bize iletilmez.</li>
    <li><strong>Kaza uyarısı:</strong> Adınız, uyarı anındaki konumunuz ve tetik türü (SOS gibi, konum paylaşımınız kapalı olsa da) bütün çemberlerinizin üyelerine gösterilir. Kaza verileriniz sigorta şirketlerine ya da acentelere verilmez, satılmaz.</li>
    <li><strong>Barındırma:</strong> Tüm veriler Türkiye'deki kendi sunucumuzda saklanır.</li>
    <li><strong>Bildirim hizmeti (yurt dışı aktarım):</strong> Telefonunuza bildirim gönderebilmek için bildirim başlığı ve metni (ör. "📍 Okul, Can vardı.") ile cihazınızın bildirim jetonu Google LLC'nin Firebase Cloud Messaging hizmeti üzerinden (ABD) ve iPhone'larda Apple Push Notification hizmeti üzerinden iletilir. Bu aktarım yalnızca ayrıca verdiğiniz açık rızaya dayanır (KVKK m.9). Rıza vermezseniz bildirimleri yalnızca uygulama açıkken görürsünüz; rızanızı ayarlardan istediğiniz an geri alabilirsiniz.</li>
    <li><strong>Uygulama güncellemeleri (yurt dışı aktarım):</strong> Bu aktarım yalnızca ayrıca verdiğiniz açık rızaya dayanır (KVKK m.9 ve m.5/1): uygulamada kayıt sırasında ya da Ben &gt; Hesap ayarları bölümünde "Küçük güncellemeleri otomatik al" seçeneğini açarsanız, uygulama açıldığında ve öne geldiğinde Shorebird (Code Town, Inc., ABD) hizmetine yeni düzeltme olup olmadığını sorar. Seçenek varsayılan olarak kapalıdır; rıza vermezseniz ya da giriş yapmadıysanız Shorebird'e hiçbir şey iletilmez ve düzeltmeler mağaza güncellemesiyle gelir. Bu sırada yalnızca rastgele bir kurulum kimliği, uygulama kimliği ve sürümü, platform ve işlemci türü, yüklü düzeltmenin numarası ve kurulamayan düzeltmeler için kısa hata açıklaması iletilir; sunucular Google Cloud ve Cloudflare üzerindedir ve istek sırasında IP adresiniz bu sağlayıcıların kayıtlarında görülebilir. Adınız, e-posta adresiniz, hesabınız, konumunuz, konum geçmişiniz ve cihaz ya da reklam kimlikleriniz iletilmez. Rızanızı Ben &gt; Hesap ayarları bölümünden istediğiniz an geri alabilirsiniz; uygulama Shorebird'e sormayı hemen bırakır.</li>
    <li><strong>Harita görüntüleri:</strong> Harita verileri, yazı tipleri ve simgeleri <?= Layout::e($haritaSaglayici) ?> sunucularından yüklenir. Web sürümünde ayrıca harita kütüphanesi unpkg.com'dan indirilir. Uydu ya da hibrit görünümü seçerseniz uydu görüntüleri Esri Inc. (ABD) sunucularından yüklenir. Bu sırada IP adresiniz ve ekranda görüntülenen harita bölgesi bu sağlayıcılara iletilir; hesabınız, konum kayıtlarınız ve konum geçmişiniz iletilmez. Adres bulmak için konumunuz hiçbir dış servise gönderilmez.</li>
    <li>Konum verileriniz ve diğer kişisel verileriniz hiçbir koşulda satılmaz, kiralanmaz, reklam amacıyla kullanılmaz ve üçüncü kişilere pazarlama amacıyla aktarılmaz.</li>
  </ul>

  <h2>5. Toplama yöntemi</h2>
  <p>Veriler, uygulamaya ve siteye girdiğiniz bilgiler ile telefonunuzun konum, hareket algılama ve pil servislerinden, verdiğiniz izinler dahilinde otomatik yollarla toplanır. Konum, uygulama kapalıyken de toplanabilir. Bu sırada Android telefonlarda sürekli bir bildirim görünür; iPhone'da konum izni "Uygulamayı Kullanırken" ise ekranın üstünde konum göstergesi görünür, "Her zaman" izninde bu gösterge gösterilmez. Paylaşım durumunuz uygulamada her zaman yazar.</p>

  <h2>6. Saklama süreleri</h2>
  <ul>
    <li>Konum geçmişi, hareket durumu ve yolculuk özetleri: <?= $days ?> gün; Pro paketteki bir çemberin üyesiyseniz <?= $proDays ?> gün</li>
    <li>Abonelik kayıtları: hesabınızı silene kadar</li>
    <li>Sigorta teklif talepleri: 2 yıl (acenteye iletilen bilgiler acentenin saklama süresine tabidir)</li>
    <li>"Gold çıkınca haber ver" isteği: vazgeçene ya da hesabınızı silene kadar</li>
    <li>Profil fotoğrafı: siz kaldırana ya da hesabınızı silene kadar</li>
    <li>Şifre sıfırlama ve e-posta değiştirme kodları: süresi dolduktan 1 gün sonra</li>
    <li>Çember akışı (varış/ayrılış, sürüş özeti bildirimleri, SOS ve "Ben iyiyim" kayıtları): <?= $eventDays ?> gün</li>
    <li>Afet modu yanıtları, notlar, yanıt anındaki konum ve çember akışındaki afet modu kayıtları ("İyi misin?", "yardım istiyor", "iyi olduğunu bildirdi" gibi): 30 gün</li>
    <li>Kaza algılama kayıtları (zaman, konum, en yüksek darbe, hız, tetik türü): 90 gün; çember akışındaki kaza uyarıları çember akışıyla aynı süre</li>
    <li>Aile buluşma noktaları: siz ya da çemberinizden biri silene ya da çember silinene kadar</li>
    <li>Uygulama kullanım günleri ve site ziyaret istatistikleri: 400 gün</li>
    <li>Hesap bilgileri: hesabınızı silene kadar</li>
  </ul>
  <p>Hesabınızı sildiğinizde tüm kişisel verileriniz derhal ve kalıcı olarak silinir.</p>

  <h2>7. Haklarınız (KVKK m.11)</h2>
  <p>Kişisel verilerinizin işlenip işlenmediğini öğrenme, işlenmişse bilgi talep etme, işleme amacını ve amacına uygun kullanılıp kullanılmadığını öğrenme, aktarıldığı üçüncü kişileri bilme, eksik veya yanlış işlenmişse düzeltilmesini, silinmesini veya yok edilmesini isteme, bu işlemlerin aktarıldığı üçüncü kişilere bildirilmesini isteme, münhasıran otomatik sistemlerle analiz edilmesi sonucu aleyhinize bir sonuç çıkmasına itiraz etme ve kanuna aykırı işleme sebebiyle zarara uğramanız hâlinde zararın giderilmesini talep etme haklarına sahipsiniz.</p>
  <p>Uygulamada <strong>Ben &gt; Hesap ayarları</strong> bölümünden bilgilerinizi düzeltebilir, verilerinizi indirebilir, rızalarınızı geri alabilir ve hesabınızı silebilirsiniz; konum paylaşımını Ben sekmesinden kapatabilirsiniz. Diğer talepleriniz için <a href="mailto:<?= Layout::legal('contact_email') ?>"><?= Layout::legal('contact_email') ?></a> adresine yazabilirsiniz. Başvurular en geç 30 gün içinde ücretsiz olarak yanıtlanır.</p>
</article>
<?php Layout::foot();
