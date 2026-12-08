<?php
declare(strict_types=1);

// Yalnızca ön denetleyiciden (Site\Router) çağrılır; doğrudan istekte çıktı vermez.
defined('AN_SAYFA') || exit;

use AilemNerede\Site\Layout;

Layout::head('Hesap silme', 'Ailem Nerede? hesabınızı ve tüm verilerinizi nasıl silersiniz.');
?>
<article class="kap belge">
  <h1>Hesabınızı silin</h1>
  <p>Hesabınızı sildiğinizde aşağıdaki verilerin tamamı derhal ve kalıcı olarak silinir. Bu işlem geri alınamaz.</p>
  <ul>
    <li>Ad, e-posta, şifre özeti ve profil fotoğrafı</li>
    <li>Konum geçmişi, hareket durumu, yolculuk özetleri, son konum ve pil bilgisi</li>
    <li>Çember üyelikleri, SOS kayıtları ve çember akışındaki olaylarınız</li>
    <li>Cihaz ve bildirim kayıtları, oturumlar, rıza kayıtları</li>
  </ul>
  <p>Bir çemberin tek yöneticisiyseniz yöneticilik en eski üyeye geçer. Çemberde başka üye yoksa çember ve tanımlı yerleri de silinir.</p>

  <h2>Uygulamadan</h2>
  <ol>
    <li>Ailem Nerede? uygulamasını açın.</li>
    <li><strong>Ben</strong> sekmesine, ardından <strong>Hesap ayarları</strong>'na gidin.</li>
    <li><strong>Hesabımı sil</strong>'e dokunun ve şifrenizi girerek onaylayın.</li>
  </ol>

  <h2>Web'den</h2>
  <p>Telefonunuz yanınızda değilse <a href="/app/">web uygulamasına</a> giriş yapıp aynı adımları izleyebilirsiniz.</p>

  <h2>Giriş yapamıyorsanız</h2>
  <p>Hesabınıza kayıtlı e-posta adresinden <a href="mailto:<?= Layout::legal('contact_email') ?>?subject=Hesap%20silme%20talebi"><?= Layout::legal('contact_email') ?></a> adresine "Hesap silme talebi" konulu bir e-posta gönderin. Talebiniz en geç 30 gün içinde yerine getirilir.</p>
</article>
<?php Layout::foot();
