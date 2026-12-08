<?php
declare(strict_types=1);

// /davet/K7M2QP — davet bağlantısı. Kodu gösterir ve telefona göre mağazaya yönlendirir:
// iPhone/iPad → App Store, Android → Google Play (adres ayarda varsa). Bilgisayarda mağaza
// düğmeleri ve web'den katılma seçeneği gösterilir.
// Çember adı gibi bilgiler kasıtlı olarak gösterilmez (kodu bulan herkes görebilir).

// Yalnızca ön denetleyiciden (Site\Router) çağrılır; doğrudan istekte çıktı vermez.
defined('AN_SAYFA') || exit;

use AilemNerede\Site\Layout;

$code = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', (string) ($_GET['kod'] ?? '')) ?? '');
$code = substr($code, 0, 8);
['ios' => $appStore, 'android' => $play] = Layout::magaza();
$cihaz = Layout::cihaz((string) ($_SERVER['HTTP_USER_AGENT'] ?? ''));
$hedef = match ($cihaz) {
    'ios' => $appStore,
    'android' => $play,
    default => '',
};
$web = '/app/#/katil/' . $code;
Layout::$appStoreId = Layout::appStoreNo($appStore);

header('X-Robots-Tag: noindex');
header('Vary: User-Agent, Accept-Language');
Layout::head(Layout::t('Çembere davet', 'Circle invitation'), Layout::t('Ailem Nerede? aile çemberine davet edildiniz.', 'You have been invited to a family circle on Ailem Nerede?.'));
?>
<section class="kap davet">
  <div>
    <h1><?= Layout::t('Aile çemberine davet edildin', 'You have been invited to a family circle') ?></h1>
    <p><?= Layout::t('Ailem Nerede? uygulamasını indir, "Koda katıl" adımında bu kodu gir:', 'Download the Ailem Nerede? app and enter this code on the invite code step:') ?></p>
    <div class="kod" aria-label="<?= Layout::t('Davet kodu', 'Invite code') ?>"><?= Layout::e($code !== '' ? $code : '------') ?></div>

<?php if ($hedef !== ''): ?>
    <div class="indir davet-indir">
      <a class="dugme buyuk" id="magaza" href="<?= Layout::e($hedef) ?>"><?= $cihaz === 'ios'
          ? Layout::t('App Store\'dan indir', 'Download on the App Store')
          : Layout::t('Google Play\'den indir', 'Get it on Google Play') ?></a>
    </div>
    <p class="not" id="yonlendirme"><?= $cihaz === 'ios'
        ? Layout::t('App Store birazdan açılıyor. Kodu not almayı unutma; davet mesajında da yazıyor.', 'The App Store opens in a moment. Note the code; it is also in the invitation message.')
        : Layout::t('Google Play birazdan açılıyor. Kodu not almayı unutma; davet mesajında da yazıyor.', 'Google Play opens in a moment. Note the code; it is also in the invitation message.') ?></p>
<?php elseif ($cihaz === 'android'): ?>
    <p class="davet-uyari"><?= Layout::t('Android uygulaması çok yakında Google Play\'de. O zamana kadar web\'den katılabilirsin.', 'The Android app is coming to Google Play very soon. Until then you can join on the web.') ?></p>
    <div class="indir davet-indir">
      <a class="dugme buyuk" href="<?= Layout::e($web) ?>"><?= Layout::t("Web'den katıl", 'Join on the web') ?></a>
    </div>
<?php else: ?>
    <div class="indir davet-indir" id="dugmeler" data-ios="<?= Layout::e($appStore) ?>">
      <?php if ($appStore !== ''): ?><a class="dugme" href="<?= Layout::e($appStore) ?>"><?= Layout::t('App Store\'dan indir', 'Download on the App Store') ?></a><?php endif; ?>
      <?php if ($play !== ''): ?><a class="dugme" href="<?= Layout::e($play) ?>"><?= Layout::t('Google Play\'den indir', 'Get it on Google Play') ?></a><?php endif; ?>
      <a class="dugme ikincil" href="<?= Layout::e($web) ?>"><?= Layout::t("Web'den katıl", 'Join on the web') ?></a>
    </div>
<?php endif; ?>

    <p class="not"><?= Layout::t('Kod 7 gün geçerlidir. Süresi dolduysa daveti gönderen kişiden yenisini iste.', 'The code is valid for 7 days. If it has expired, ask the person who invited you for a new one.') ?></p>
<?php if ($cihaz === 'ios' || ($cihaz === 'android' && $hedef !== '')): ?>
    <p class="davet-web"><a href="<?= Layout::e($web) ?>"><?= Layout::t('Uygulamayı indirmeden tarayıcıdan katıl', 'Join in the browser without the app') ?></a></p>
<?php endif; ?>
  </div>
</section>
<script>
(function () {
  // Telefonda mağazaya bir kez yönlendirilir; geri dönüldüğünde sayfa kodu göstermeye devam eder.
  var hedef = <?= json_encode($hedef, JSON_UNESCAPED_SLASHES | JSON_HEX_TAG | JSON_HEX_AMP) ?>;
  // iPadOS Safari kendini Mac olarak tanıtır: dokunmatik "Mac" iPad'dir.
  var d = document.getElementById('dugmeler');
  if (!hedef && d && d.dataset.ios && navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1) {
    hedef = d.dataset.ios;
  }
  if (!hedef) return;
  var anahtar = 'davet-yonlendi:' + location.pathname;
  try { if (sessionStorage.getItem(anahtar)) return; sessionStorage.setItem(anahtar, '1'); } catch (e) {}
  setTimeout(function () { location.href = hedef; }, 1800);
})();
</script>
<?php Layout::foot();
