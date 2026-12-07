<?php
declare(strict_types=1);

// Yalnızca ön denetleyiciden (Site\Router) çağrılır; doğrudan istekte çıktı vermez.
defined('AN_SAYFA') || exit;

use AilemNerede\Controllers\AuthController;
use AilemNerede\Core\Config;
use AilemNerede\Site\Layout;

$days = (int) Config::get('retention.history_days', 30);
Layout::head('Gizlilik politikası', 'Ailem Nerede? hangi verileri neden topladığını ve nasıl koruduğunu anlatır.');
?>
<article class="kap belge">
  <h1>Gizlilik politikası</h1>
  <p class="tarih">Sürüm <?= AuthController::CONSENT_VERSION ?></p>

  <p>Ailem Nerede?, aile üyelerinin birbirinin konumunu karşılıklı ve bilerek paylaşması için yapılmış bir uygulamadır. Bu politika, verilerinizi nasıl kullandığımızı sade bir dille anlatır. Yasal ayrıntılar <a href="/kvkk">KVKK aydınlatma metninde</a> yer alır.</p>

  <h2>Kısaca</h2>
  <ul>
    <li>Konumunuzu yalnızca katıldığınız çemberlerin üyeleri görür.</li>
    <li>Konum paylaşırken bunu her zaman görürsünüz ve tek dokunuşla durdurabilirsiniz.</li>
    <li>Uygulama başka birinin telefonunu gizlice izlemek için kullanılamaz. Her üye uygulamayı kendisi kurar ve katılmayı kendisi seçer.</li>
    <li>Verileriniz Türkiye'deki sunucumuzda tutulur. Konum geçmişi <?= $days ?> gün sonra otomatik silinir.</li>
    <li>Reklam göstermeyiz, verilerinizi satmayız.</li>
  </ul>
  <p class="konum-sozu">Konumun ve konum geçmişin yalnızca senin ve çemberindekilerin içindir. Yönetim panelimizde konum görüntüleme yoktur; ekibimiz konumuna bakmaz, konum verini işlemez, satmaz, reklam için kullanmaz. Konum geçmişin <?= $days ?> gün sonra kendiliğinden silinir.</p>

  <h2>Arka planda konum</h2>
  <p>"Okula vardı", "Evden çıktı" bildirimleri ve canlı haritanın çalışabilmesi için uygulama, kapalıyken veya kullanılmıyorken de konumunuzu toplar ve çemberinize iletir. Bu sırada:</p>
  <ul>
    <li>Android'de bildirim alanında "Konumun çemberinle paylaşılıyor" bildirimi sürekli görünür.</li>
    <li>iPhone'da konum izni "Uygulamayı Kullanırken" ise ekranın üstünde konum göstergesi görünür. "Her zaman" izninde bu gösterge gösterilmez; uygulamanın konum iznini ve konumu yakın zamanda kullandığını iPhone Ayarları'ndaki Konum Servisleri bölümünde görebilirsiniz.</li>
    <li>Uygulamanın ana ekranında hangi çemberlerle paylaşım yaptığınız yazar.</li>
  </ul>
  <p>Konum paylaşımını uygulamadan kapatırsanız veya telefon ayarlarından konum iznini geri alırsanız konum toplanmaz. Paylaşımı kapattığınızda çember üyeleri bunu görür, ancak son konumunuzu göremez.</p>

  <h2>SOS</h2>
  <p>SOS butonuna bastığınızda, paylaşımınız kapalı olsa bile o anki konumunuz tüm çemberlerinize acil bildirim olarak gönderilir. Bunu kendiniz başlattığınız için bu bir istisnadır.</p>

  <h2>Çocuklar</h2>
  <p>Hesap açmak için en az 13 yaşında olmak gerekir. 13-17 yaş arasındaki kullanıcıların kaydı için veli veya vasi onayı gerekir. Hizmet 13 yaşından küçük çocuklara yönelik değildir ve onların kişisel verilerini bilerek toplamayız; 13 yaşından küçük biri adına hesap açıldığını öğrenirsek hesabı ve verilerini sileriz. Veliler bu konuda <a href="mailto:<?= Layout::legal('contact_email') ?>"><?= Layout::legal('contact_email') ?></a> adresine yazabilir.</p>
  <p>Çocuk da paylaşım yaptığını her zaman görür ve paylaşımı kapattığında ailesine bildirim gider. Uygulamayı çocuğun bilgisi dışında kullanmak bu politikaya ve kullanım koşullarına aykırıdır.</p>

  <h2>Bildirimler</h2>
  <p>Telefona bildirim göndermek için Google Firebase Cloud Messaging ve Apple Push Notification hizmetleri kullanılır. Bu hizmetlere yalnızca bildirim metni ve cihaz bildirim jetonu iletilir, konum geçmişiniz iletilmez. Bu aktarım için ayrıca onayınız istenir ve onayı geri alabilirsiniz.</p>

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
    <li><strong>İndirme:</strong> Ben &gt; Gizlilik &gt; Verilerimi indir</li>
    <li><strong>Silme:</strong> Ben &gt; Gizlilik &gt; Hesabımı sil. Hesabınız ve tüm verileriniz kalıcı olarak silinir. Ayrıntılar: <a href="/hesap-silme">hesap silme</a>.</li>
  </ul>

  <h2>Güvenlik</h2>
  <p>Tüm bağlantılar HTTPS ile şifrelenir. Şifreler tek yönlü özet olarak saklanır. Oturum jetonları sunucuda yalnızca özet olarak tutulur ve çıkış yaptığınızda geçersiz olur.</p>

  <h2>İletişim</h2>
  <p><?= Layout::legal('controller_name') ?>, <a href="mailto:<?= Layout::legal('contact_email') ?>"><?= Layout::legal('contact_email') ?></a></p>
</article>
<?php Layout::foot();
