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
  <p class="tarih">Sürüm <?= AuthController::CONSENT_VERSION ?></p>

  <h2>1. Hizmet</h2>
  <p>Ailem Nerede?, kullanıcıların kendi istekleriyle oluşturdukları veya katıldıkları aile çemberlerinde konumlarını karşılıklı paylaşmalarını sağlar. Hizmet ücretsizdir; ileride isteğe bağlı ücretli özellikler eklenebilir.</p>

  <h2>2. Rıza ve şeffaflık</h2>
  <ul>
    <li>Uygulamayı yalnızca kendi telefonunuza, kendi hesabınızla kurabilirsiniz.</li>
    <li>Bir kişinin konumunu onun bilgisi ve rızası olmadan izlemek için uygulamayı kullanamazsınız. Bu kullanım hesabın kapatılmasına yol açar ve ilgili mevzuat kapsamında suç oluşturabilir.</li>
    <li>Hesap açmak için en az 13 yaşında olmalısınız. 13-17 yaş arasındakiler ancak veli veya vasi onayıyla kayıt olabilir.</li>
    <li>Hizmet 13 yaşından küçük çocuklara yönelik değildir; 13 yaşından küçük biri adına açıldığını öğrendiğimiz hesaplar silinir. Veliler bu konuda <a href="mailto:<?= Layout::legal('contact_email') ?>"><?= Layout::legal('contact_email') ?></a> adresine yazabilir.</li>
  </ul>

  <h2>3. Acil durumlar</h2>
  <p>SOS özelliği çember üyelerinizi bilgilendirmek içindir; acil durum servislerinin yerini tutmaz. Hayati tehlikede önce <strong>112</strong>'yi arayın. Konum bilgisi telefonun GPS doğruluğuna, internet bağlantısına ve pil durumuna bağlıdır; her zaman güncel veya kesin olmayabilir.</p>

  <h2>4. Hesap</h2>
  <p>Hesap bilgilerinizin güvenliğinden siz sorumlusunuz. Hesabınızı uygulamadan dilediğiniz an silebilirsiniz.</p>

  <h2>5. Sorumluluk</h2>
  <p>Hizmet "olduğu gibi" sunulur. Konum verisinin gecikmesi, eksik olması veya bildirimlerin ulaşmaması gibi teknik aksaklıklardan doğan zararlardan, kanunen izin verilen ölçüde sorumluluk kabul edilmez.</p>

  <h2>6. Değişiklikler</h2>
  <p>Bu koşullar güncellenebilir. Önemli değişiklikler uygulama içinden duyurulur.</p>

  <h2>7. Uygulanacak hukuk</h2>
  <p>Bu koşullara Türkiye Cumhuriyeti hukuku uygulanır.</p>
</article>
<?php Layout::foot();
