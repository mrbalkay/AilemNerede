<?php
declare(strict_types=1);

// Yalnızca ön denetleyiciden (Site\Router) çağrılır; doğrudan istekte çıktı vermez.
defined('AN_SAYFA') || exit;

use AilemNerede\Controllers\AuthController;
use AilemNerede\Site\Layout;

Layout::head('Kullanım koşulları', 'Ailem Nerede? kullanım koşulları.');
?>
<article class="kap belge">
  <h1>Kullanım koşulları</h1>
  <p class="tarih">Sürüm <?= AuthController::TEXT_VERSION ?></p>

  <h2>1. Hizmet</h2>
  <p>Ailem Nerede?, kullanıcıların kendi istekleriyle oluşturdukları veya katıldıkları aile çemberlerinde konumlarını karşılıklı paylaşmalarını sağlar. Temel hizmet ücretsizdir; isteğe bağlı ücretli paketler ek özellik getirir.</p>

  <h2>2. Ücretli paketler</h2>
  <ul>
    <li><strong>Pro</strong>, App Store ya da Google Play üzerinden alınan, otomatik yenilenen bir aboneliktir. Fiyatı ve süresi satın alma ekranında mağazanın gösterdiği gibidir.</li>
    <li>Bir abonelik, satın alındığı çemberin tüm üyelerini kapsar; satın alan kişi çemberden ayrılırsa çember Pro'dan yararlanmayı bırakır. Satın alan kişi aboneliği "Satın alımları geri yükle" ile başka bir çemberine taşıyabilir.</li>
    <li>Ödeme, satın alma onayıyla mağaza hesabınızdan alınır. Abonelik, dönem bitiminden en az 24 saat önce iptal edilmezse aynı süre ve fiyatla kendiliğinden yenilenir. Aboneliği mağaza hesabınızın ayarlarından yönetebilir ve iptal edebilirsiniz; iptal, içinde bulunulan dönemin sonunda geçerli olur.</li>
    <li>İade talepleri mağazanın (Apple ya da Google) kurallarına göre mağazaya yapılır.</li>
    <li><strong>Gold</strong> henüz satışta değildir. Ön gösterimdeki özellikleri ücretsizdir ve değişebilir.</li>
    <li>Sigorta önerileri genel bilgilendirmedir, sigorta tavsiyesi değildir. Teklif talepleri lisanslı bir sigorta acentesine iletilir; teklif, poliçe ve hasar süreçleri o acente ve sigorta şirketiyle aranızdadır. Ailem Nerede? sigorta şirketi ya da aracı değildir ve poliçe düzenlemez.</li>
  </ul>

  <h2>3. Rıza ve şeffaflık</h2>
  <ul>
    <li>Uygulamayı yalnızca kendi telefonunuza, kendi hesabınızla kurabilirsiniz.</li>
    <li>Bir kişinin konumunu onun bilgisi ve rızası olmadan izlemek için uygulamayı kullanamazsınız. Bu kullanım hesabın kapatılmasına yol açar ve ilgili mevzuat kapsamında suç oluşturabilir.</li>
    <li>Hesap açmak için en az 13 yaşında olmalısınız. 13-17 yaş arasındakiler ancak veli veya vasi onayıyla kayıt olabilir.</li>
    <li>Hizmet 13 yaşından küçük çocuklara yönelik değildir; 13 yaşından küçük biri adına açıldığını öğrendiğimiz hesaplar silinir. Veliler bu konuda <a href="mailto:<?= Layout::legal('contact_email') ?>"><?= Layout::legal('contact_email') ?></a> adresine yazabilir.</li>
  </ul>

  <h2>4. Acil durumlar</h2>
  <p>SOS özelliği çember üyelerinizi bilgilendirmek içindir; acil durum servislerinin yerini tutmaz. Hayati tehlikede önce <strong>112</strong>'yi arayın. Konum bilgisi telefonun GPS doğruluğuna, internet bağlantısına ve pil durumuna bağlıdır; her zaman güncel veya kesin olmayabilir.</p>

  <h2>5. Hesap</h2>
  <p>Hesap bilgilerinizin güvenliğinden siz sorumlusunuz. Hesabınızı uygulamadan dilediğiniz an silebilirsiniz. Hesabı silmek mağaza aboneliğini iptal etmez; aboneliği mağaza hesabınızdan iptal etmelisiniz.</p>

  <h2>6. Sorumluluk</h2>
  <p>Hizmet "olduğu gibi" sunulur. Konum verisinin gecikmesi, eksik olması veya bildirimlerin ulaşmaması gibi teknik aksaklıklardan doğan zararlardan, kanunen izin verilen ölçüde sorumluluk kabul edilmez.</p>

  <h2>7. Değişiklikler</h2>
  <p>Bu koşullar güncellenebilir. Önemli değişiklikler uygulama içinden duyurulur.</p>

  <h2>8. Uygulanacak hukuk</h2>
  <p>Bu koşullara Türkiye Cumhuriyeti hukuku uygulanır.</p>
</article>
<?php Layout::foot();
