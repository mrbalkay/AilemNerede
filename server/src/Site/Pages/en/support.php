<?php
declare(strict_types=1);

// /en/support — /destek sayfasının İngilizcesi (App Store / Google Play "Support URL").
// Düğme ve ekran adları uygulamanın İngilizce arayüzündeki adlarla birebir aynı olmalı.
// Yalnızca ön denetleyiciden (Site\Router) çağrılır; doğrudan istekte çıktı vermez.
defined('AN_SAYFA') || exit;

use AilemNerede\Core\Config;
use AilemNerede\Site\Layout;

$days = (int) Config::get('retention.history_days', 30);
$mail = Layout::legal('contact_email');
Layout::head('Support', 'Ailem Nerede? support: how to contact us and answers to frequently asked questions.');
?>
<article class="kap belge destek">
  <h1>Support</h1>
  <p class="tarih">Stuck somewhere? Check the answers below or write to us.</p>

  <div class="kutu">
    <p><strong>Contact us</strong><br>
    E-mail: <a href="mailto:<?= $mail ?>?subject=Ailem%20Nerede%3F%20support"><?= $mail ?></a><br>
    We reply to e-mails within 2 business days. You can write in English or Turkish.</p>
    <p class="not">To help us help you faster, tell us your phone model, the app version (shown at the bottom of the Me tab) and when the problem started. Never send us your password.</p>
  </div>

  <h2>Frequently asked questions</h2>
  <ul class="icindekiler">
    <li><a href="#join">How do I join a circle with an invite code?</a></li>
    <li><a href="#stop">How do I stop sharing my location?</a></li>
    <li><a href="#always">Why is the "Always" location permission needed, and how do I turn it on?</a></li>
    <li><a href="#battery">My location does not update on Android (battery optimisation)</a></li>
    <li><a href="#sos">How does SOS work?</a></li>
    <li><a href="#password">I forgot my password</a></li>
    <li><a href="#data">How do I download my data?</a></li>
    <li><a href="#delete">How do I delete my account?</a></li>
    <li><a href="#who">Who can see my location?</a></li>
  </ul>

  <h3 id="join">How do I join a circle with an invite code?</h3>
  <p>A family member who is already in the circle sends you a 6-character invite code (e.g. <span class="kod-ornegi">K7M2QP</span>) or an invite link.</p>
  <ul>
    <li><strong>If you have just created your account:</strong> on the screen that opens after sign-up, type the code under <strong>Have an invite code?</strong> and tap <strong>Join circle</strong>.</li>
    <li><strong>If you are already in a circle:</strong> <strong>Me</strong> tab &gt; <strong>My circles</strong> &gt; <strong>Create a circle or join with a code</strong>.</li>
  </ul>
  <p>The code is valid for 7 days. If it has expired, ask the circle's admin for a new one. To invite someone yourself: <strong>Me</strong> &gt; <strong>My circles</strong> &gt; your circle &gt; <strong>Invite a member</strong> &gt; <strong>Share invite</strong>. Everyone installs the app on their own phone and joins with their own account; nobody can be added without knowing.</p>

  <h3 id="stop">How do I stop sharing my location?</h3>
  <p>Tap the <strong>Sharing</strong> label at the top of the <strong>Map</strong> tab, or the <strong>Location sharing</strong> row on the <strong>Me</strong> tab. The list that opens has a separate switch for each circle; turn off the switch for the circle you want. Turn the same switch back on to resume.</p>
  <p>Members of a circle you have turned sharing off for cannot see your last location or your history; they do see that you have turned sharing off. To leave a circle altogether: <strong>Me</strong> &gt; <strong>My circles</strong> &gt; the circle &gt; <strong>Leave circle</strong>.</p>

  <h3 id="always">Why is the "Always" location permission needed, and how do I turn it on?</h3>
  <p>The "Arrived at school" and "Left home" notifications and the live map depend on your location reaching your circle even while the app is closed. If the permission stays at "While Using the App", your location is shared only while the app is open, and arrival and departure notifications are delayed or never sent. You can see the current state in the <strong>Location permission</strong> row on the <strong>Me</strong> tab; the <strong>Change</strong> button next to it takes you to your phone's settings.</p>
  <ul>
    <li><strong>iPhone:</strong> Settings &gt; Privacy &amp; Security &gt; Location Services &gt; Ailem Nerede? &gt; <strong>Always</strong>. Keep <strong>Precise Location</strong> on in the same screen.</li>
    <li><strong>Android:</strong> Settings &gt; Apps &gt; Ailem Nerede? &gt; Permissions &gt; Location &gt; <strong>Allow all the time</strong>. Keep <strong>Use precise location</strong> on.</li>
  </ul>
  <p>Menu names may differ slightly depending on your phone's brand and version. While sharing is on, Android keeps the notification "Sharing your location with your circle" in the notification area; your sharing status is also always shown in the app.</p>

  <h3 id="battery">My location does not update on Android (battery optimisation)</h3>
  <p>Some Android phones stop apps that run in the background in order to save battery. During the location permission step the app asks to be exempted from battery optimisation; if you declined at that point, or if your location stops updating after the phone has been idle for a while:</p>
  <ul>
    <li>Go to Settings &gt; Apps &gt; Ailem Nerede? &gt; Battery and choose <strong>Unrestricted</strong> ("Don't optimise" on some phones).</li>
    <li>If the phone's general <strong>Battery saver</strong> mode is on, turn it off; it delays location updates.</li>
    <li>Brands such as Samsung, Xiaomi, Huawei and Oppo may also have a "sleeping apps", "autostart" or "background activity" setting; allow Ailem Nerede? there.</li>
    <li>Check that the phone's location service (GPS) and internet connection are on.</li>
  </ul>

  <h3 id="sos">How does SOS work?</h3>
  <p>Press and hold the red <strong>SOS</strong> button on the <strong>Map</strong> tab for 2 seconds. A 5-second countdown starts: tap <strong>Send now</strong> to send without waiting, or <strong>Cancel</strong> to call it off. Once sent, everyone in all of your circles gets an emergency alert with your location at that moment, even if your location sharing is turned off. When you are safe, tap <strong>I'm safe</strong> on the banner at the top of the map to close the SOS.</p>
  <p class="konum-sozu"><strong>SOS does not replace calling the emergency services.</strong> It does not alert the police, an ambulance or the fire brigade; it only informs the members of your circles. If life is in danger, call your local emergency number first (112 in Türkiye and the EU, 911 in the US and Canada, 999 in the UK). Delivery depends on an internet connection; members who have not turned on notifications while the app is closed see the alert when they open the app.</p>

  <h3 id="password">I forgot my password</h3>
  <p>On the log-in screen tap <strong>Forgot my password</strong>, enter your e-mail address and tap <strong>Send code</strong>. Enter the 6-digit code sent to your e-mail (valid for 30 minutes) and your new password (at least 8 characters), then tap <strong>Change password</strong>. If the e-mail does not arrive within a few minutes, check your spam folder; if it is still missing, write to us from the address registered to your account.</p>

  <h3 id="data">How do I download my data?</h3>
  <p><strong>Me</strong> tab &gt; <strong>Privacy</strong> &gt; <strong>Download my data</strong>. Your account details, consents and location history are prepared as a single JSON file that you can save or send to yourself.</p>

  <h3 id="delete">How do I delete my account?</h3>
  <p><strong>Me</strong> tab &gt; <strong>Privacy</strong> &gt; <strong>Delete my account</strong>; confirm by entering your password. Your account and all your data are deleted immediately and permanently, and this cannot be undone. The <a href="/en/delete-account">delete account</a> page explains what is deleted and what to do if you cannot log in.</p>

  <h3 id="who">Who can see my location?</h3>
  <p>Only the members of the circles you belong to and keep sharing turned on for. They see your last location, your battery status, the place you are at and the daily history of the last <?= $days ?> days. Nobody outside your circles can see your location; neither can our team, as our admin panel has no location view. Location history is deleted automatically after <?= $days ?> days; it is never used for advertising or sold. Details: <a href="/en/privacy">privacy policy</a>.</p>
</article>
<?php Layout::foot();
