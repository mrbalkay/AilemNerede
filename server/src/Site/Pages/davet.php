<?php
declare(strict_types=1);

// /davet/K7M2QP — davet bağlantısı. Kodu gösterir ve uygulamayı indirmeye yönlendirir.
// Çember adı gibi bilgiler kasıtlı olarak gösterilmez (kodu bulan herkes görebilir).

// Yalnızca ön denetleyiciden (Site\Router) çağrılır; doğrudan istekte çıktı vermez.
defined('AN_SAYFA') || exit;

use AilemNerede\Core\Config;
use AilemNerede\Site\Layout;

$code = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', (string) ($_GET['kod'] ?? '')) ?? '');
$code = substr($code, 0, 8);
$play = (string) Config::get('mobile.play_store_url');
$appStore = (string) Config::get('mobile.app_store_url');

header('X-Robots-Tag: noindex');
Layout::head('Çembere davet', 'Ailem Nerede? aile çemberine davet edildiniz.');
?>
<section class="kap davet">
  <div>
    <h1>Aile çemberine davet edildin</h1>
    <p>Ailem Nerede? uygulamasında "Koda katıl" adımında bu kodu gir:</p>
    <div class="kod" aria-label="Davet kodu"><?= Layout::e($code !== '' ? $code : '------') ?></div>
    <div class="indir" style="justify-content:center">
      <?php if ($appStore !== ''): ?><a class="dugme" href="<?= Layout::e($appStore) ?>">App Store</a><?php endif; ?>
      <?php if ($play !== ''): ?><a class="dugme" href="<?= Layout::e($play) ?>">Google Play</a><?php endif; ?>
      <a class="dugme ikincil" href="/app/#/katil/<?= Layout::e($code) ?>">Web'den katıl</a>
    </div>
    <p class="not">Kod 7 gün geçerlidir. Süresi dolduysa daveti gönderen kişiden yenisini iste.</p>
  </div>
</section>
<?php Layout::foot();
