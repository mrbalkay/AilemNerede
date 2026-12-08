<?php
declare(strict_types=1);

// /en/delete-account — /hesap-silme sayfasının İngilizce çevirisi.
// Yalnızca ön denetleyiciden (Site\Router) çağrılır; doğrudan istekte çıktı vermez.
defined('AN_SAYFA') || exit;

use AilemNerede\Site\Layout;

Layout::head('Delete account', 'How to delete your Ailem Nerede? account and all your data.');
?>
<article class="kap belge">
  <h1>Delete your account</h1>
  <p class="ceviri-notu">This is an English translation provided for convenience. In case of any discrepancy, the <a href="<?= Layout::e(Layout::switchUrl()) ?>" lang="tr" hreflang="tr">Turkish version</a> prevails.</p>
  <p>When you delete your account, all of the data below is deleted immediately and permanently. This cannot be undone.</p>
  <ul>
    <li>Name, e-mail, password hash and profile photo</li>
    <li>Location history, motion status, trip summaries, last location and battery information</li>
    <li>Circle memberships, SOS records and your events in the circle activity feed</li>
    <li>Device and notification records, sessions, consent records</li>
  </ul>
  <p>If you are the only admin of a circle, the admin role passes to the longest-standing member. If the circle has no other members, the circle and its defined places are deleted as well.</p>

  <h2>From the app</h2>
  <ol>
    <li>Open the Ailem Nerede? app.</li>
    <li>Go to the <strong>Me</strong> tab, then to <strong>Account settings</strong>.</li>
    <li>Tap <strong>Delete my account</strong> and confirm by entering your password.</li>
  </ol>

  <h2>From the web</h2>
  <p>If you do not have your phone with you, you can log in to the <a href="/app/">web app</a> and follow the same steps.</p>

  <h2>If you cannot log in</h2>
  <p>Send an e-mail with the subject "Account deletion request" to <a href="mailto:<?= Layout::legal('contact_email') ?>?subject=Account%20deletion%20request"><?= Layout::legal('contact_email') ?></a> from the e-mail address registered to your account. Your request will be fulfilled within 30 days at the latest.</p>
</article>
<?php Layout::foot();
