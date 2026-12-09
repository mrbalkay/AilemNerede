<?php
declare(strict_types=1);

// /en/privacy — /gizlilik sayfasının İngilizce çevirisi. Türkçe metin değişince burası da güncellenir.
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
Layout::head('Privacy policy', 'What data Ailem Nerede? collects, why, and how it is protected.');
?>
<article class="kap belge">
  <h1>Privacy policy</h1>
  <p class="tarih">Version <?= AuthController::TEXT_VERSION ?></p>
  <p class="ceviri-notu">This is an English translation provided for convenience. In case of any discrepancy, the <a href="<?= Layout::e(Layout::switchUrl()) ?>" lang="tr" hreflang="tr">Turkish version</a> prevails.</p>

  <p>Ailem Nerede? is an app made for family members to share their location with each other mutually and knowingly. This policy explains in plain language how we use your data. The legal details are in the <a href="/en/privacy-notice">privacy notice (KVKK)</a>.</p>

  <h2>In short</h2>
  <ul>
    <li>Your location is seen only by the members of the circles you have joined.</li>
    <li>While you are sharing your location you can always see that you are, and you can stop with a single tap.</li>
    <li>The app cannot be used to secretly track someone else's phone. Each member installs the app themselves and chooses to join themselves.</li>
    <li>Your data is kept on our server in Türkiye. Location history is deleted automatically after <?= $days ?> days (<?= $proDays ?> days in circles with Pro).</li>
    <li>We do not show ads. Under no circumstances do we sell or rent your location data or any of your other data, or give it to anyone for advertising or marketing.</li>
  </ul>
  <p class="konum-sozu">Your location and location history are only for you and the people in your circles. Our admin panel has no location view; our team does not look at your location, does not process your location data, does not sell it, does not use it for advertising and does not give it to insurers or insurance agencies. Your location history is deleted automatically after <?= $days ?> days (<?= $proDays ?> days with Pro).</p>

  <h2>Background location</h2>
  <p>So that the "Arrived at school" and "Left home" notifications and the live map can work, the app collects your location and sends it to your circle even when it is closed or not in use. While it does so:</p>
  <ul>
    <li>On Android, the notification "Sharing your location with your circle" is always visible in the notification area.</li>
    <li>On iPhone, if the location permission is "While Using the App", the location indicator is shown at the top of the screen. With the "Always" permission this indicator is not shown; you can see the app's location permission and that it has recently used your location under Location Services in iPhone Settings.</li>
    <li>The app's main screen shows which circles you are sharing with.</li>
  </ul>
  <p>If you turn location sharing off in the app or withdraw the location permission in your phone's settings, your location is not collected. When you turn sharing off, circle members see that you have done so, but cannot see your last location.</p>

  <h2>Motion status</h2>
  <p>People in your circle see on the map whether you are "Driving", "Walking", "Running" or "Cycling". For this:</p>
  <ul>
    <li>If "Motion detection" is on, your phone's own motion detection is used (the "Physical activity" permission on Android, "Motion &amp; Fitness" on iPhone). Raw motion sensor data never leaves the phone; only the status label (e.g. "driving") is sent to the server together with the location point.</li>
    <li>If motion detection is off, your status is estimated from the speed of your location.</li>
    <li>The status label is deleted after the same period as location history (<?= $days ?> days). If you want to hide your status completely, you can turn location sharing off.</li>
  </ul>

  <h2>Speed and trip summaries</h2>
  <p>If you additionally allow it, your live speed and heading while you are in a vehicle, and your trip summary when you arrive (distance, duration, top speed), are shown to your circle. If you don't allow it, these are not shared and your trip summaries are not stored; your "Driving" status is still visible. You can withdraw this permission at any time under Me &gt; Account settings; your stored summaries are then deleted.</p>

  <h2>Pro subscription</h2>
  <p>You buy Pro through the App Store or Google Play. Your payment and card details stay with the store; we cannot see them. We ask the store whether your subscription is valid and keep only the store, the product, the subscription status, the expiry date, the auto-renewal status, the store's transaction number and, on Google Play, the store's purchase token. One subscription covers the whole circle: the people in your circle see that the circle has Pro, not your payment details. In a Pro circle, members' location history and trip summaries are kept for <?= $proDays ?> days. The driving report only shows trips of members who allow trip summary sharing.</p>

  <h2>Gold preview: insurance</h2>
  <p>Gold is not on sale yet; some of its features can be tried for free as a preview.</p>
  <ul>
    <li><strong>Insurance suggestions:</strong> the five questions and your answers stay on your phone only; they are not sent to us or to an agency.</li>
    <li><strong>Quote request:</strong> if you request a quote, your name, email address, the phone number you enter, the insurance type you choose and your note are emailed to <?= $acente !== '' ? Layout::e($acente) : 'the licensed insurance agency we work with' ?> with the explicit consent you give for this. We keep your request for 2 years; for the details the agency holds, contact the agency.</li>
    <li>Your location, location history, motion status and trips are not sent to the agency or to any insurance company. Sharing driving information with an insurer would only ever be possible in the future if you give separate, explicit permission.</li>
    <li>If you tap "Notify me when Gold launches", we only keep the fact that you asked; you can undo it at any time.</li>
  </ul>

  <h2>Crash detection</h2>
  <p>Crash detection is part of Gold (for now it can also be tried with beta access) and only works if you give separate permission. It does not detect every crash and does not replace 112. In an emergency, call 112.</p>
  <ul>
    <li>It only runs while you are in a vehicle: if the phone's motion sensor sees a severe impact followed by the vehicle stopping, you are asked "Are you OK?".</li>
    <li>If you answer "I'm OK", nothing is sent to the server. If you tap "Call for help" or do not answer within 30 seconds, an emergency notification goes to all your circles with your location at that moment, even if your location sharing is off (like SOS).</li>
    <li>Only the time of detection, your location, the measured peak impact (g), your speed and the trigger type (no response / help requested) are sent to the server. Raw motion sensor data never leaves your phone.</li>
    <li>Your crash records are deleted automatically after 90 days and are included in your data download. Your crash data is never given to insurance companies or agencies and is never sold.</li>
    <li>The app never calls 112 on its own; you tap the "Call 112" button yourself. You can withdraw your permission at any time; detection stops and your crash records are deleted.</li>
  </ul>

  <h2>Profile photo</h2>
  <p>Adding a profile photo is optional. The photo is resized and re-saved on our server; in the process the location and device information inside the photo (EXIF) is removed. Only people in the same circle as you can see your photo; it has no public address. You can remove the photo at any time; if you delete your account, the photo is deleted too.</p>

  <h2>Map and satellite imagery</h2>
  <p>Map images are loaded from OpenFreeMap and satellite images (if you choose the Satellite or Hybrid view) from Esri. These providers see your phone's IP address and the map area you are looking at on screen. Your account, your location records and your location history are not sent to them. Addresses are not looked up with an external service either: stops in your history are named only after the places you have defined.</p>

  <h2>SOS</h2>
  <p>When you press the SOS button, your location at that moment is sent to all your circles as an emergency alert, even if your sharing is turned off. This is an exception because you start it yourself.</p>

  <h2>"I'm OK" message</h2>
  <p>When you press the "I'm OK" button in the simple view, an "I'm OK" message is sent to all your circles. Your location at that moment is added only for circles where your location sharing is on; circles where it is off get the message without a location. The entry is kept as long as other entries in the circle activity feed. The simple view setting is stored only on your phone.</p>

  <h2>Disaster mode</h2>
  <p>Disaster mode lets a family see how everyone is doing on one screen after an earthquake. It is not an early warning system: it works only from the official data on earthquakes that have already happened, as published by AFAD (Türkiye's Disaster and Emergency Management Authority, Earthquake Department). In an emergency, call 112.</p>
  <ul>
    <li>After an earthquake published by AFAD, members whose last location is within the affected area are asked "Are you OK?". Only the last location of members who share their location with that circle is used for this. Someone in the circle can also start the question manually; then everyone in the circle is asked.</li>
    <li>If you reply, your reply ("I'm OK" or "I need help"), your optional short note and, if your phone has one when you send the reply, your location at that moment are stored and shown to your circle. If your location sharing is off, your location at the time of the reply is not shown either. Your note is never included in notifications; they only show your name and status.</li>
    <li>"I need help" and the note may contain health information. That is why disaster mode records (including those in the circle activity feed) and replies are deleted automatically after 30 days.</li>
    <li>Earthquake information (magnitude, place, time) is official data published by AFAD. Only our server fetches earthquake data from AFAD; nothing about you is sent to AFAD.</li>
    <li>If your reply cannot reach the server, the app opens a ready-made message so you can send your status by SMS. You send it yourself, from your own phone and line, by tapping "Send"; SMS needs a mobile network and may be charged. The people you choose for SMS are stored only on your phone and are not sent to us.</li>
    <li>Your emergency kit list and expiry dates are stored only on your phone.</li>
    <li>Family meeting points are shared with your circle. Nearby assembly areas are shown from municipalities' official open data, with the source named.</li>
  </ul>

  <h2>Children</h2>
  <p>You must be at least 13 years old to create an account. Registration of users aged 13 to 17 requires the approval of a parent or guardian. The service is not directed at children under 13 and we do not knowingly collect their personal data; if we learn that an account was created for a child under 13, we delete the account and its data. Parents can contact us at <a href="mailto:<?= Layout::legal('contact_email') ?>"><?= Layout::legal('contact_email') ?></a>.</p>
  <p>The child also always sees that they are sharing, and when the child turns sharing off the family is notified. Using the app without the child's knowledge is contrary to this policy and to the terms of use.</p>

  <h2>Notifications</h2>
  <p>Google Firebase Cloud Messaging and the Apple Push Notification service are used to send notifications to the phone. Only the notification text and the device's notification token are passed to these services; your location history is not. Your consent is requested separately for this transfer and you can withdraw it.</p>

  <h2>App updates</h2>
  <p>If you allow it, small bug fixes reach the app without waiting for a store update. This is based on the separate, optional explicit consent you give with the "Get small updates automatically" option (transfer abroad); the option is off by default and is not needed to create an account. If you turn it on, the app asks the Shorebird service (Code Town, Inc., United States) whether a new fix is available when it opens and when it comes to the foreground, and downloads it if there is one. While it is off, or before you sign in, nothing is sent to Shorebird; fixes arrive with store updates. You can withdraw your consent at any time under Me &gt; Account settings; the app stops asking immediately. Only the app's identifier and version, your phone's platform (iOS or Android) and processor type, the number of the installed fix and a random install ID created on your phone when you installed the app are sent; if a fix cannot be installed, a short error description is sent as well. Your name, email address, account, your location, location history, circle information and your phone's advertising or device identifiers are not sent. The install ID is not matched to your account and changes if you delete and reinstall the app. Your IP address may appear in the logs of the service's infrastructure providers (Google Cloud, Cloudflare) during the request.</p>

  <h2>Website visit statistics</h2>
  <p>We count how many people visit this website and which pages are read, without identifying you:</p>
  <ul>
    <li>We do not use cookies; that is why we do not show a cookie consent banner either.</li>
    <li>We do not store the IP address. To tell apart visits made on the same day, we compute an irreversible hash from the IP address and browser information using a key that changes every day. The key is deleted when the day ends; after that the hash cannot be linked to any person or address.</li>
    <li>All we record is: the day and time of the visit, the page opened, the domain name of the site you came from, device type, browser and operating system name, and whether the visit came from a search engine bot.</li>
    <li>If your browser sends "Do Not Track" or "Global Privacy Control", your visit is not recorded at all.</li>
    <li>These records are kept for 400 days and then deleted automatically.</li>
  </ul>

  <h2>Manage your data</h2>
  <ul>
    <li><strong>Correct:</strong> Under Me &gt; Account settings you can change your name, email address, password and photo.</li>
    <li><strong>Download:</strong> Me &gt; Account settings &gt; Download my data</li>
    <li><strong>Delete:</strong> Me &gt; Account settings &gt; Delete my account. Your account and all your data are permanently deleted. Details: <a href="/en/delete-account">delete account</a>.</li>
  </ul>

  <h2>Security</h2>
  <p>All connections are encrypted with HTTPS. Passwords are stored as one-way hashes. Session tokens are kept on the server only as hashes and become invalid when you log out. When you change your password, your sessions on other devices are signed out. Your email address only changes with a code sent to the new address, and the old address is notified.</p>

  <h2>Contact</h2>
  <p><?= Layout::legal('controller_name') ?>, <a href="mailto:<?= Layout::legal('contact_email') ?>"><?= Layout::legal('contact_email') ?></a></p>
</article>
<?php Layout::foot();
