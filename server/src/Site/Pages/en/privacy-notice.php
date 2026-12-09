<?php
declare(strict_types=1);

// /en/privacy-notice — /kvkk (KVKK aydınlatma metni) sayfasının İngilizce çevirisi.
// Türkçe metin değişince burası da güncellenir; bağlayıcı olan Türkçe metindir.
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
// Harita sağlayıcısı: kvkk.php ile aynı kural. Ayar dosyasındaki değer olduğu gibi yazılır;
// yalnızca bilinen varsayılanların İngilizce karşılığı vardır.
$mapProvider = trim((string) Config::get('legal.map_provider'));
if ($mapProvider === '' || $mapProvider === 'OpenStreetMap Vakfı (Birleşik Krallık)' || $mapProvider === 'OpenFreeMap (Hyperknot Software Kft., Macaristan)') {
    $mapProvider = 'OpenFreeMap (Hyperknot Software Kft., Hungary)';
}
Layout::head('Privacy notice (KVKK)', 'Ailem Nerede? privacy notice under the Turkish Personal Data Protection Law (KVKK).');
?>
<article class="kap belge">
  <h1>Privacy notice (KVKK)</h1>
  <p class="tarih">Version <?= AuthController::TEXT_VERSION ?></p>
  <p class="ceviri-notu">This is an English translation provided for convenience. In case of any discrepancy, the <a href="<?= Layout::e(Layout::switchUrl()) ?>" lang="tr" hreflang="tr">Turkish version</a> prevails.</p>

  <p>This notice has been prepared pursuant to Article 10 of the Turkish Personal Data Protection Law No. 6698 ("KVKK") to inform you about your personal data that is processed when you use the Ailem Nerede? mobile app, the web app and the website <strong><?= htmlspecialchars($alan) ?></strong>.</p>

  <h2>1. Data controller</h2>
  <div class="kutu">
    <p><strong><?= Layout::legal('controller_name') ?></strong><br>
    <?= Layout::legal('controller_address') ?><br>
    E-mail: <a href="mailto:<?= Layout::legal('contact_email') ?>"><?= Layout::legal('contact_email') ?></a></p>
  </div>

  <h2>2. Personal data processed</h2>
  <table>
    <tr><th>Category</th><th>Data</th></tr>
    <tr><td>Identity and contact</td><td>Name (may be a nickname), e-mail address, your age group (18 or over / 13 to 17) and, for ages 13 to 17, your statement that you are at least 13</td></tr>
    <tr><td>Location</td><td>While location sharing is on: your phone's GPS location, the accuracy of the location, speed, heading, altitude and the time of recording; the places you define (home, school, etc.) and the times of arrival at and departure from these places; in addition, if you have given consent, trip summaries derived automatically from these locations (start and end place and time, distance, top and average speed)</td></tr>
    <tr><td>Motion status</td><td>A status label (still, walking, running, cycling, driving) derived by your phone's operating system from its motion sensors, or estimated from the speed of your location. Raw motion sensor data never leaves the phone and is not processed</td></tr>
    <tr><td>Image</td><td>Your profile photo, if you choose to add one (resized on the server; the location and device information inside it is removed)</td></tr>
    <tr><td>Device</td><td>Battery level and charging status, device platform and model, app version, app installation ID, notification token</td></tr>
    <tr><td>Safety</td><td>SOS alerts and the optional SOS message; "I'm OK" messages and, in circles where your location sharing is on, your location at the moment you send one</td></tr>
    <tr><td>Crash detection</td><td>If you turned on crash detection (Gold or beta access, with your separate permission) and your phone detects a crash while driving and you tap "Call for help" or do not answer the "Are you OK?" question within 30 seconds: the time of detection, your location at that moment, the measured peak impact (g), your speed, the trigger type (no response / help requested) and any later status you report ("Actually I'm OK"). Raw motion sensor data never leaves your phone and is not processed; detections you answer with "I'm OK" are not sent to the server</td></tr>
    <tr><td>Disaster mode</td><td>Your reply in disaster mode ("I'm OK" / "I need help"), your optional short note (which may contain health information), your location and its accuracy at the moment you send the reply, the time of the reply and whether you were asked; your circle's family meeting points. The people you would notify by SMS and your emergency kit list are kept only on your phone and are not passed to us</td></tr>
    <tr><td>Subscription</td><td>If you buy Pro: the store (App Store / Google Play), product, subscription status, expiry date, auto-renewal status, the store's transaction number and, on Google Play, the purchase token. Your payment and card details stay with the store and are not passed to us</td></tr>
    <tr><td>Insurance quote request</td><td>If you request a quote: your phone number, the insurance type you choose, your note and the record of your explicit consent to passing these to the agency; if you tapped "Notify me when Gold launches", that request. Your answers to the insurance suggestion questions stay on your phone and are not processed</td></tr>
    <tr><td>App updates</td><td>Only if you have agreed to get small updates automatically: a random install ID created on your phone when you installed the app (not matched to your account), app identifier and version, platform and processor type, the number of the installed fix; if a fix cannot be installed, a short error description</td></tr>
    <tr><td>Usage statistics</td><td>The days on which you use the app (does not include location); when you visit the website: an irreversible visit hash computed with a key that changes daily, without the IP address being stored, the page opened, device type, browser and operating system name</td></tr>
    <tr><td>Transaction security</td><td>A one-way hash of your password (the password itself is not stored), session records, IP address, consent records, one-way hashes of password reset and email change codes</td></tr>
  </table>

  <h2>3. Purposes of processing and legal grounds</h2>
  <ul>
    <li><strong>Creating your account and providing the service:</strong> establishment and performance of a contract (KVKK Art. 5/2-c).</li>
    <li><strong>Sharing your location only with the members of the family circles you choose yourself, and creating place notifications and the daily history:</strong> your explicit consent (KVKK Art. 5/1). You can turn sharing off in the app at any time.</li>
    <li><strong>Showing your motion status (driving, walking, etc.) to your circle together with your location:</strong> the explicit consent you give for location sharing (KVKK Art. 5/1). You can turn off the phone's motion detection in the app; to hide your status completely you turn location sharing off.</li>
    <li><strong>Showing your live speed and heading while you are in a vehicle, and notifying your circle of the summary of your trips (distance, duration, top speed):</strong> your separate, optional explicit consent given for this purpose (KVKK Art. 5/1). If you do not give consent, your speed, heading and trip summaries are not shared and your trip summaries are not stored; your "Driving" status is still visible. You can withdraw your consent at any time under Me &gt; Account settings in the app, in which case your stored trip summaries are deleted.</li>
    <li><strong>Verifying your Pro subscription with the store and providing Pro features (<?= $proDays ?> days of history, driving report) to your circle:</strong> the establishment and performance of a contract (KVKK Art. 5/2-c).</li>
    <li><strong>Passing your insurance quote request to <?= $acente !== '' ? Layout::e($acente) : 'the licensed insurance agency we work with' ?>:</strong> the separate explicit consent you give with the request (KVKK Art. 5/1). Sending a request is optional; without consent no request is sent.</li>
    <li><strong>Letting you know when Gold launches:</strong> the explicit consent you give with this request (KVKK Art. 5/1); you can undo it at any time.</li>
    <li><strong>Showing your profile photo to the people in your circle:</strong> the explicit consent you give by adding the photo yourself (KVKK Art. 5/1). You can remove the photo at any time.</li>
    <li><strong>In disaster mode (the "Are you OK?" question after an earthquake), letting your family know how you are and showing your reply and optional note together with your location to your circle:</strong> performance of the service for family communication after a disaster (KVKK Art. 5/2-c) and protection of life or physical integrity in cases of actual impossibility (KVKK Art. 5/2-b). Because an "I need help" reply and the note may count as health data, they are processed under KVKK Art. 6/3 only for this purpose and only as far as necessary, and are deleted after 30 days. Who is asked is determined from the official earthquake data published by AFAD (Earthquake Department) and the last location of members who keep location sharing on. Replying is optional.</li>
    <li><strong>Alerting your circles when your phone detects a crash and you ask for help or do not respond:</strong> your separate, optional explicit consent (KVKK Art. 5/1) and, where necessary, protection of life or physical integrity in cases of actual impossibility (KVKK Art. 5/2-b). Crash detection does not detect every crash; it does not replace 112 and the app never calls 112 on its own. In an emergency, call 112. You can withdraw your consent in the app at any time; detection stops and your crash records are deleted.</li>
    <li><strong>Delivering the SOS alert to your circle:</strong> your explicit consent and, where necessary, protection of life in cases of actual impossibility (KVKK Art. 5/2-b).</li>
    <li><strong>Delivering your "I'm OK" message to your circles:</strong> performance of the service (KVKK Art. 5/2-c). Your location is added only in circles where your sharing is on.</li>
    <li><strong>Letting you get small bug fixes without waiting for a store update (Shorebird, transfer abroad):</strong> your separate, optional explicit consent (KVKK Art. 5/1 and Art. 9). This consent is off by default and is not needed to create an account; without it, fixes arrive with store updates. You can withdraw your consent at any time under Me &gt; Account settings.</li>
    <li><strong>Ensuring the security of the service and preventing misuse:</strong> legitimate interest (KVKK Art. 5/2-f).</li>
    <li><strong>Fulfilling legal obligations and meeting the requests of competent authorities:</strong> being expressly provided for by law, and legal obligation (KVKK Art. 5/2-a, ç).</li>
  </ul>
  <p>You must be at least 13 years old to create an account. For users aged 13 to 17, the approval of a parent or guardian is obtained during registration. The service is not directed at children under 13 and we do not knowingly process their personal data; if we learn that an account was created for a child under 13, we delete the account and its data. Parents can contact us at <a href="mailto:<?= Layout::legal('contact_email') ?>"><?= Layout::legal('contact_email') ?></a>.</p>

  <h2>4. With whom the data is shared</h2>
  <ul>
    <li><strong>Circle members:</strong> Your location, motion status, battery status, the place you are at, your daily history and, if you have given consent, your live speed, heading and the summary of your completed trips (distance, duration, top speed) are shared only with the members of the circles of which you are a member and in which you keep sharing turned on. Members of the same circle see your profile photo and name even while your location sharing is off.</li>
    <li><strong>Our team:</strong> Your location and location history are only for you and the people in your circles. Our admin panel has no location view; our team does not look at your location, does not process your location data, does not sell it and does not use it for advertising. Your location history is deleted automatically after <?= $days ?> days (<?= $proDays ?> days with Pro). In the admin panel only account information (name, e-mail, registration date), consent records, device information and circle memberships can be viewed; this access is logged.</li>
    <li><strong>App stores (transfer abroad):</strong> If you buy Pro, the store's transaction number or purchase token is checked with the servers of Apple Inc. (USA) or Google LLC (USA) to verify that your subscription is valid. Payment is taken by these companies under their own terms. This transfer is necessary for performing the subscription contract you enter into and is occasional (KVKK Art. 9/6).</li>
    <li><strong>Insurance agency:</strong> If you request a quote, your name, email address, phone number, chosen insurance type and note are passed with your explicit consent to <?= $acente !== '' ? Layout::e($acente) : 'the licensed insurance agency we work with' ?>. The agency processes them as a separate data controller under its own privacy notice to prepare a quote. Your location, location history, motion status and trips are not passed to the agency or to insurance companies.</li>
    <li><strong>Crash alert:</strong> Your name, your location at the time of the alert and the trigger type are shown to the members of all your circles (like SOS, even if your location sharing is off). Your crash data is never given to insurance companies or agencies and is never sold.</li>
    <li><strong>Disaster mode:</strong> Your reply and note are shown to the members of your circle; your location at the time of the reply and your distance from the earthquake are shown only in circles where your location sharing is on. Your note is never included in notifications. Earthquake information is official data published by AFAD (Earthquake Department); nothing about you is sent to AFAD. The SMS offered when your reply cannot reach the server is sent from your own phone and line when you tap "Send"; your SMS contacts are not passed to us.</li>
    <li><strong>Hosting:</strong> All data is stored on our own server in Türkiye.</li>
    <li><strong>Notification service (transfer abroad):</strong> In order to send notifications to your phone, the notification title and text (e.g. "📍 School, Can arrived.") and your device's notification token are transmitted via Google LLC's Firebase Cloud Messaging service (USA) and, on iPhones, via the Apple Push Notification service. This transfer is based solely on the explicit consent you give separately (KVKK Art. 9). If you do not give consent, you see notifications only while the app is open; you can withdraw your consent in the settings at any time.</li>
    <li><strong>App updates (transfer abroad):</strong> This transfer is based solely on the explicit consent you give separately (KVKK Art. 9 and Art. 5/1): if you turn on "Get small updates automatically" when you sign up or under Me &gt; Account settings, the app asks the Shorebird service (Code Town, Inc., United States) whether a new fix is available when it opens and when it comes to the foreground. The option is off by default; if you do not give consent, or before you sign in, nothing is transmitted to Shorebird and fixes arrive with store updates. Only a random install ID, the app identifier and version, platform and processor type, the number of the installed fix and, for fixes that cannot be installed, a short error description are transmitted; the servers run on Google Cloud and Cloudflare, and your IP address may appear in these providers' logs during the request. Your name, email address, account, your location, location history and device or advertising identifiers are not transmitted. You can withdraw your consent at any time under Me &gt; Account settings; the app stops asking Shorebird immediately.</li>
    <li><strong>Map images:</strong> Map data, fonts and icons are loaded from the servers of <?= Layout::e($mapProvider) ?>. In the web version, the map library is additionally downloaded from unpkg.com. If you choose the satellite or hybrid view, satellite images are loaded from the servers of Esri Inc. (USA). In the process, your IP address and the map area displayed on the screen are transmitted to these providers; your account, your location records and your location history are not. Your location is never sent to any external service to look up addresses.</li>
    <li>Your location data and other personal data are under no circumstances sold, rented, used for advertising or transferred to third parties for marketing purposes.</li>
  </ul>

  <h2>5. Method of collection</h2>
  <p>Data is collected from the information you enter in the app and on the website, and by automatic means from your phone's location, motion detection and battery services, within the permissions you grant. Location may also be collected while the app is closed. While this happens, a persistent notification is shown on Android phones; on iPhone, if the location permission is "While Using the App", the location indicator is shown at the top of the screen, and with the "Always" permission this indicator is not shown. Your sharing status is always shown in the app.</p>

  <h2>6. Retention periods</h2>
  <ul>
    <li>Location history, motion status and trip summaries: <?= $days ?> days; <?= $proDays ?> days if you are a member of a circle with Pro</li>
    <li>Subscription records: until you delete your account</li>
    <li>Insurance quote requests: 2 years (details passed to the agency are subject to the agency's retention period)</li>
    <li>"Notify me when Gold launches" request: until you undo it or delete your account</li>
    <li>Profile photo: until you remove it or delete your account</li>
    <li>Password reset and email change codes: 1 day after they expire</li>
    <li>Circle activity feed (arrival/departure and trip summary notifications, SOS and "I'm OK" records): <?= $eventDays ?> days</li>
    <li>Disaster mode replies, notes, location at the time of the reply and disaster mode entries in the circle activity feed (such as "Are you OK?", "needs help", "is OK"): 30 days</li>
    <li>Crash detection records (time, location, peak impact, speed, trigger type): 90 days; crash alerts in the circle activity feed follow the feed's retention period</li>
    <li>Family meeting points: until you or someone in your circle deletes them, or the circle is deleted</li>
    <li>App usage days and website visit statistics: 400 days</li>
    <li>Account information: until you delete your account</li>
  </ul>
  <p>When you delete your account, all your personal data is deleted immediately and permanently.</p>

  <h2>7. Your rights (KVKK Art. 11)</h2>
  <p>You have the right to learn whether your personal data is processed; to request information if it has been processed; to learn the purpose of the processing and whether the data is used in accordance with that purpose; to know the third parties to whom it is transferred; to request its rectification if it has been processed incompletely or inaccurately, and its erasure or destruction; to request that these operations be notified to the third parties to whom it has been transferred; to object to a result arising to your detriment from analysis exclusively by automated systems; and to claim compensation for damage if you suffer damage due to unlawful processing.</p>
  <p>In the app, under <strong>Me &gt; Account settings</strong>, you can correct your details, download your data, withdraw your consents and delete your account; you can turn location sharing off from the Me tab. For your other requests you can write to <a href="mailto:<?= Layout::legal('contact_email') ?>"><?= Layout::legal('contact_email') ?></a>. Applications are answered free of charge within 30 days at the latest.</p>
</article>
<?php Layout::foot();
