<?php
declare(strict_types=1);

// /en/terms — /kosullar sayfasının İngilizce çevirisi. Türkçe metin değişince burası da güncellenir.
// Yalnızca ön denetleyiciden (Site\Router) çağrılır; doğrudan istekte çıktı vermez.
defined('AN_SAYFA') || exit;

use AilemNerede\Controllers\AuthController;
use AilemNerede\Site\Layout;

Layout::head('Terms of use', 'Ailem Nerede? terms of use.');
?>
<article class="kap belge">
  <h1>Terms of use</h1>
  <p class="tarih">Version <?= AuthController::TEXT_VERSION ?></p>
  <p class="ceviri-notu">This is an English translation provided for convenience. In case of any discrepancy, the <a href="<?= Layout::e(Layout::switchUrl()) ?>" lang="tr" hreflang="tr">Turkish version</a> prevails.</p>

  <h2>1. The service</h2>
  <p>Ailem Nerede? lets users mutually share their locations in family circles that they create or join of their own free will. The core service is free of charge; optional paid plans add extra features.</p>

  <h2>2. Paid plans</h2>
  <ul>
    <li><strong>Pro</strong> is an auto-renewing subscription bought through the App Store or Google Play. Its price and period are as shown by the store on the purchase screen.</li>
    <li>One subscription covers all members of the circle it was bought for; if the person who bought it leaves the circle, the circle stops benefiting from Pro. The buyer can move the subscription to another of their circles with "Restore purchases".</li>
    <li>Payment is charged to your store account when you confirm the purchase. The subscription renews automatically for the same period and price unless cancelled at least 24 hours before the end of the current period. You can manage and cancel it in your store account settings; cancellation takes effect at the end of the current period.</li>
    <li>Refund requests are made to the store under Apple's or Google's rules.</li>
    <li><strong>Gold</strong> is not on sale yet. Its preview features are free and may change.</li>
    <li>Insurance suggestions are general information, not insurance advice. Quote requests are passed to a licensed insurance agency; quotes, policies and claims are between you and that agency and the insurer. Ailem Nerede? is not an insurer or an intermediary and does not issue policies.</li>
  </ul>

  <h2>3. Consent and transparency</h2>
  <ul>
    <li>You may install the app only on your own phone, with your own account.</li>
    <li>You may not use the app to track a person's location without their knowledge and consent. Such use leads to the account being closed and may constitute a criminal offence under the applicable legislation.</li>
    <li>You must be at least 13 years old to create an account. Persons aged 13 to 17 may register only with the approval of a parent or guardian.</li>
    <li>The service is not directed at children under 13; accounts that we learn were created for a child under 13 are deleted. Parents can contact us at <a href="mailto:<?= Layout::legal('contact_email') ?>"><?= Layout::legal('contact_email') ?></a>.</li>
  </ul>

  <h2>4. Emergencies</h2>
  <p>The SOS feature is intended to inform the members of your circles; it does not replace the emergency services. If life is in danger, call <strong>112</strong> first. Location information depends on the phone's GPS accuracy, internet connection and battery status; it may not always be up to date or precise.</p>

  <h2>5. Account</h2>
  <p>You are responsible for the security of your account credentials. You can delete your account from within the app at any time. Deleting your account does not cancel a store subscription; cancel it in your store account.</p>

  <h2>6. Liability</h2>
  <p>The service is provided "as is". To the extent permitted by law, no liability is accepted for damage arising from technical failures such as location data being delayed or incomplete, or notifications not being delivered.</p>

  <h2>7. Changes</h2>
  <p>These terms may be updated. Significant changes are announced within the app.</p>

  <h2>8. Governing law</h2>
  <p>These terms are governed by the laws of the Republic of Türkiye.</p>
</article>
<?php Layout::foot();
