<?php
declare(strict_types=1);

// Yalnızca ön denetleyiciden (Site\Router) çağrılır; doğrudan istekte çıktı vermez.
defined('AN_SAYFA') || exit;

use AilemNerede\Core\Config;
use AilemNerede\Services\Features;
use AilemNerede\Services\Plans;
use AilemNerede\Site\Layout;

['ios' => $appStore, 'android' => $play] = Layout::magaza();
Layout::$appStoreId = Layout::appStoreNo($appStore);
$days = (int) Config::get('retention.history_days', 30);
$proDays = max(Plans::PRO_HISTORY_DAYS, $days);
$freePlaces = Plans::FREE_MAX_PLACES;
$proPlaces = Plans::PRO_MAX_PLACES;
try {
    $proSatista = (bool) (Features::all()['premium']['enabled'] ?? false);
} catch (\Throwable) {
    $proSatista = false;
}

$t = static fn (string $tr, string $en): string => Layout::t($tr, $en);

Layout::head('Ailem Nerede?', $t(
    'Ailen birbirinin nerede olduğunu görsün. Okula vardı, evden çıktı bildirimleri, SOS ve pil durumu. Gizli takip yok, veri Türkiye\'de.',
    'Let your family see where everyone is. Arrived-at-school and left-home alerts, SOS and battery status. No secret tracking; data is stored in Türkiye.'
));

$indir = static function (string $ek = '') use ($appStore, $play, $t): void {
    ?>
    <div class="indir <?= $ek ?>">
      <?php if ($appStore !== ''): ?><a class="dugme" href="<?= Layout::e($appStore) ?>"><?= $t('App Store\'dan indir', 'Download on the App Store') ?></a><?php endif; ?>
      <?php if ($play !== ''): ?><a class="dugme" href="<?= Layout::e($play) ?>"><?= $t('Google Play\'den indir', 'Get it on Google Play') ?></a><?php endif; ?>
      <?php if ($appStore === '' && $play === ''): ?><span class="dugme" aria-disabled="true"><?= $t('Mağazalara çok yakında', 'Coming to the stores very soon') ?></span><?php endif; ?>
      <a class="dugme ikincil" href="/app/"><?= $t('Web\'den giriş yap', 'Sign in on the web') ?></a>
    </div>
    <?php
};
?>
<section class="kap kahraman">
  <div>
    <h1><?= $t('Okula vardı mı? Sormadan bil.', 'At school yet? Know without asking.') ?></h1>
    <p class="giris"><?= $t('Ailen birbirinin konumunu tek haritada görür. Çocuğun okula vardığında ya da evden çıktığında telefonuna bildirim gelir.', 'Your family sees each other\'s location on one map. You get a notification when your child arrives at school or leaves home.') ?></p>
    <?php $indir(); ?>
    <p class="not"><?= $t('Ücretsiz. Her aile üyesi uygulamayı kendi telefonuna kurar ve davet koduyla katılır.', 'Free. Each family member installs the app on their own phone and joins with an invite code.') ?></p>
  </div>

  <div class="harita" role="img" aria-label="<?= $t('Haritada evden okula giden bir yol; Can okula vardığında aileye bildirim gidiyor.', 'A route on a map from home to school; the family is notified when Can arrives at school.') ?>">
    <svg class="zemin" id="sahne" viewBox="0 0 500 500" aria-hidden="true">
      <!-- park ve su -->
      <path d="M0 0h190v120c-40 30-110 20-190 40z" fill="#CFE6D8"/>
      <path d="M380 330c40-10 80 0 120 20v150H330c0-60 10-150 50-170z" fill="#BFE0E8"/>
      <!-- yollar -->
      <g stroke="#fff" stroke-linecap="round" fill="none">
        <path d="M-10 300 C120 280 260 300 520 250" stroke-width="18"/>
        <path d="M230 -10 C240 120 250 300 220 520" stroke-width="14"/>
        <path d="M-10 440 C140 420 300 460 520 420" stroke-width="10"/>
        <path d="M330 -10 L360 520" stroke-width="10"/>
        <path d="M-10 200 L520 170" stroke-width="8"/>
        <path d="M80 -10 L110 520" stroke-width="8"/>
      </g>
      <!-- bloklar -->
      <g fill="#D6E6E2">
        <rect x="250" y="190" width="70" height="45" rx="6"/><rect x="380" y="190" width="90" height="45" rx="6"/>
        <rect x="120" y="320" width="90" height="90" rx="6"/><rect x="250" y="320" width="70" height="90" rx="6"/>
        <rect x="120" y="215" width="90" height="70" rx="6"/><rect x="380" y="20" width="100" height="135" rx="6"/>
      </g>
      <!-- yerler: Ev ve Okul -->
      <circle cx="118" cy="412" r="38" fill="#17A398" fill-opacity=".14" stroke="#17A398" stroke-opacity=".5"/>
      <circle cx="408" cy="128" r="44" fill="#F6C445" fill-opacity=".22" stroke="#E5AE1F" stroke-opacity=".7"/>
      <circle class="okul-halka" cx="408" cy="128" r="44" fill="none" stroke="#E5AE1F" stroke-width="3"/>
      <g font-family="Figtree, sans-serif" font-size="15" font-weight="700" fill="#0B4F4A">
        <text x="<?= $t('82', '68') ?>" y="470"><?= $t('Ev', 'Home') ?></text>
        <text x="<?= $t('380', '372') ?>" y="70"><?= $t('Okul', 'School') ?></text>
      </g>
      <!-- rota -->
      <path class="rota" d="M118 412 C 170 330, 250 330, 290 262 S 360 150, 408 128" fill="none" stroke="#0B4F4A" stroke-width="4"/>
      <!-- anne: evde -->
      <g transform="translate(150 395)">
        <circle r="21" fill="#fff"/><circle r="18" fill="#6C5CE7"/>
        <text y="6" text-anchor="middle" font-family="Figtree, sans-serif" font-size="16" font-weight="800" fill="#fff">A</text>
      </g>
      <!-- baba: işte -->
      <g transform="translate(300 380)">
        <circle r="21" fill="#fff"/><circle r="18" fill="#00A8E8"/>
        <text y="6" text-anchor="middle" font-family="Figtree, sans-serif" font-size="16" font-weight="800" fill="#fff">M</text>
      </g>
      <!-- Can: evden okula yürüyor -->
      <g id="can">
        <circle r="24" fill="#fff"/><circle r="21" fill="#F2724B"/>
        <text y="6" text-anchor="middle" font-family="Figtree, sans-serif" font-size="18" font-weight="800" fill="#fff">C</text>
        <animateMotion id="yuru" dur="4.2s" begin="0.4s" fill="freeze" calcMode="spline" keyTimes="0;1" keySplines=".45 .05 .35 1"
          path="M118 412 C 170 330, 250 330, 290 262 S 360 150, 408 128"/>
      </g>
    </svg>
    <div class="bildirim" aria-hidden="true">
      <span class="ikon"><svg width="22" height="22" viewBox="0 0 48 48"><path fill="#fff" d="M24 3C13.5 3 6 10.8 6 20.6 6 33.4 24 46 24 46s18-12.6 18-25.4C42 10.8 34.5 3 24 3z"/><circle cx="24" cy="20" r="6" fill="#F6C445"/></svg></span>
      <span><strong>📍 <?= $t('Okul', 'School') ?></strong><?= $t('Can vardı.', 'Can arrived.') ?></span>
      <time><?= $t('şimdi', 'now') ?></time>
    </div>
  </div>
</section>

<div class="kap">
  <ul class="guven" aria-label="<?= $t('Kısaca', 'In short') ?>">
    <li>
      <svg viewBox="0 0 24 24" aria-hidden="true"><rect x="6" y="2.5" width="12" height="19" rx="2.5"/><path d="M10.5 18.5h3"/></svg>
      <span><b><?= $t('iPhone, Android ve web', 'iPhone, Android and web') ?></b><?= $t('Aynı hesap her yerde', 'One account everywhere') ?></span>
    </li>
    <li>
      <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3 4.5 6v5.5c0 4.6 3.1 8.4 7.5 9.5 4.4-1.1 7.5-4.9 7.5-9.5V6z"/><path d="m9 12 2.2 2.2L15.5 10"/></svg>
      <span><b><?= $t('Veriler Türkiye\'de', 'Data stays in Türkiye') ?></b><?= $t('Kendi sunucumuzda saklanır', 'Stored on our own server') ?></span>
    </li>
    <li>
      <svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/></svg>
      <span><b><?= $t("$days gün sonra silinir", "Deleted after $days days") ?></b><?= $t('Konum geçmişi kendiliğinden', 'Location history, automatically') ?></span>
    </li>
    <li>
      <svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="8.5"/><path d="m6 6 12 12"/></svg>
      <span><b><?= $t('Reklam yok', 'No ads') ?></b><?= $t('Konum verisi satılmaz', 'Location data is never sold') ?></span>
    </li>
  </ul>
</div>

<section class="bolum" id="ozellikler">
  <div class="kap">
    <h2><?= $t('Bir bakışta herkes nerede', 'Where everyone is, at a glance') ?></h2>
    <p class="aciklama"><?= $t('Aile güvenliği için gereken her şey tek uygulamada. Fazlası yok.', 'Everything a family needs for safety, in one app. Nothing more.') ?></p>
    <ul class="ozellikler">
      <li>
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 6l6-3 6 3 6-3v15l-6 3-6-3-6 3z"/><path d="M9 3v15M15 6v15"/></svg>
        <h3><?= $t('Canlı harita', 'Live map') ?></h3>
        <p><?= $t('Çemberindeki herkesin son konumu, ne zaman güncellendiği ve hareket edip etmediği.', 'The latest location of everyone in your circle, when it was updated and whether they are moving.') ?></p>
      </li>
      <li>
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 21s-7-5.6-7-11a7 7 0 0 1 14 0c0 5.4-7 11-7 11z"/><circle cx="12" cy="10" r="2.5"/></svg>
        <h3><?= $t('Okula vardı, evden çıktı', 'Arrived at school, left home') ?></h3>
        <p><?= $t('Ev, okul, kurs gibi yerleri tanımla. Biri vardığında veya ayrıldığında bildirim al.', 'Define places such as home, school or a class. Get notified when someone arrives or leaves.') ?></p>
      </li>
      <li class="sos-ozellik">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 7v6M12 16.5v.5"/></svg>
        <h3><?= $t('SOS butonu', 'SOS button') ?></h3>
        <p><?= $t('Basılı tutunca tüm çembere acil bildirim ve anlık konum gider.', 'Press and hold to send an emergency alert and your current location to the whole circle.') ?></p>
      </li>
      <li>
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="2" y="7" width="17" height="10" rx="2"/><path d="M22 11v2M6 10v4M9.5 10v4"/></svg>
        <h3><?= $t('Pil durumu', 'Battery status') ?></h3>
        <p><?= $t('Kimin telefonu kapanmak üzere, önceden gör. Pil %15\'in altına inince haber verir.', 'See in advance whose phone is about to die. You are told when a battery drops below 15%.') ?></p>
      </li>
      <li>
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg>
        <h3><?= $t('Günlük geçmiş', 'Daily history') ?></h3>
        <p><?= $t("Gün içinde nerelere gidildiğini harita üzerinde gör. Son $days gün saklanır.", "See on the map where everyone went during the day. The last $days days are kept.") ?></p>
      </li>
      <li>
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="9" cy="8" r="3.5"/><path d="M2.5 20c.8-3.6 3.4-5.5 6.5-5.5s5.7 1.9 6.5 5.5"/><path d="M16 4.5a3.5 3.5 0 0 1 0 7M18.5 14.8c1.6.8 2.6 2.5 3 5.2"/></svg>
        <h3><?= $t('Davet koduyla aile çemberi', 'Family circle with an invite code') ?></h3>
        <p><?= $t('Çemberi kur, 6 haneli kodu paylaş. Ailen, akrabalar, bakıcı: istediğin kadar çember.', 'Create the circle and share the 6-character code. Family, relatives, the babysitter: as many circles as you like.') ?></p>
      </li>
    </ul>
  </div>
</section>

<section class="bolum gun">
  <div class="kap gun-izgara">
    <div class="gun-metin">
      <h2><?= $t('Gün boyu, aramadan haberin olur', 'All day long, you know without calling') ?></h2>
      <p class="aciklama"><?= $t('Evi, okulu, kursu bir kez yer olarak ekle. Sonrası kendiliğinden gelir: kim vardı, kim çıktı, kimin pili azaldı. Kimse kimseye "neredesin?" diye yazmak zorunda kalmaz.', 'Add home, school and the class as places once. The rest arrives on its own: who arrived, who left, whose battery is low. Nobody has to text "where are you?" again.') ?></p>
      <p class="gun-not"><?= $t('Bildirimler yalnızca çemberindeki kişilere gider. Yerleri ve bildirimleri her üye kendisi açıp kapatabilir.', 'Notifications only go to the people in your circle. Each member can turn places and notifications on or off.') ?></p>
    </div>
    <figure class="akis">
      <figcaption>
        <strong><?= $t('Akış', 'Feed') ?></strong>
        <span><?= $t('Bugün · Ailem', 'Today · My Family') ?></span>
      </figcaption>
      <ol>
        <li class="u-can"><time>07:52</time><i aria-hidden="true">C</i><p><?= $t('<b>Can</b> evden çıktı', '<b>Can</b> left home') ?></p></li>
        <li class="u-can varis"><time>08:14</time><i aria-hidden="true">C</i><p><?= $t('<b>Can</b> okula vardı', '<b>Can</b> arrived at school') ?></p></li>
        <li class="u-ayse pil"><time>12:40</time><i aria-hidden="true">A</i><p><?= $t('<b>Ayşe</b>\'nin pili %15', '<b>Ayşe</b>\'s battery is at 15%') ?></p></li>
        <li class="u-can varis"><time>15:50</time><i aria-hidden="true">C</i><p><?= $t('<b>Can</b> kursa vardı', '<b>Can</b> arrived at class') ?></p></li>
        <li class="u-mert"><time>18:20</time><i aria-hidden="true">M</i><p><?= $t('<b>Mert</b> işten çıktı', '<b>Mert</b> left work') ?></p></li>
        <li class="u-can varis"><time>19:05</time><i aria-hidden="true">C</i><p><?= $t('<b>Can</b> eve vardı', '<b>Can</b> arrived home') ?></p></li>
      </ol>
    </figure>
  </div>
</section>

<section class="bolum seffaf" id="gizlilik">
  <div class="kap">
    <div class="seffaf-ust">
      <div>
        <h2><?= $t('Gizli takip yok. Hiçbir zaman.', 'No secret tracking. Ever.') ?></h2>
        <p class="aciklama"><?= $t('Ailem Nerede? bir takip aracı değil, ailece paylaşma aracı. Bu yüzden kurallarımız net.', 'Ailem Nerede? is not a tracking tool; it is a tool for sharing as a family. That is why our rules are clear.') ?></p>
      </div>
      <p class="konum-sozu"><?= $t(
        "Konumun ve konum geçmişin yalnızca senin ve çemberindekilerin içindir. Yönetim panelimizde konum görüntüleme yoktur; ekibimiz konumuna bakmaz, konum verini işlemez, satmaz, reklam için kullanmaz. Konum geçmişin $days gün sonra kendiliğinden silinir.",
        "Your location and location history are only for you and the people in your circles. Our admin panel has no location view; our team does not look at your location, does not process your location data, does not sell it and does not use it for advertising. Your location history is deleted automatically after $days days."
      ) ?></p>
    </div>
    <ul class="sozler">
      <li><?= $t('<strong>Herkes kendi kurar</strong>Uygulama kimsenin telefonuna habersizce yüklenemez. Her üye kendi hesabıyla, davet koduyla katılır.', '<strong>Everyone installs it themselves</strong>The app cannot be installed on anyone\'s phone without their knowledge. Each member joins with their own account and an invite code.') ?></li>
      <li><?= $t('<strong>Paylaştığını hep görür</strong>Paylaşım durumu uygulamada her zaman yazar. Android telefonlarda paylaşım sürerken sürekli bir bildirim de durur.', '<strong>Everyone always sees that they are sharing</strong>The sharing status is always shown in the app. On Android phones a persistent notification also stays visible while sharing is on.') ?></li>
      <li><?= $t('<strong>İstediği an kapatır</strong>Paylaşımı tek dokunuşla durdurabilir. Durdurduğunda çember de bunu görür.', '<strong>Everyone can turn it off at any time</strong>Sharing can be stopped with a single tap. When it is stopped, the circle sees that too.') ?></li>
    </ul>
    <p class="seffaf-bag">
      <a href="<?= Layout::u('/kvkk', '/en/privacy-notice') ?>"><?= $t('KVKK aydınlatma metni', 'Privacy notice (KVKK)') ?></a>
      <a href="<?= Layout::u('/gizlilik', '/en/privacy') ?>"><?= $t('Gizlilik politikası', 'Privacy policy') ?></a>
    </p>
  </div>
</section>

<section class="bolum" id="paketler">
  <div class="kap">
    <h2><?= $t('Ücretsiz başla, gerektiğinde büyüt', 'Start free, upgrade when you need to') ?></h2>
    <p class="aciklama"><?= $t('Bugün kullandığın her şey ücretsiz kalır. Paketler ek özellik getirir ve tek abonelik bütün çemberi kapsar.', 'Everything you use today stays free. Plans add extra features, and one subscription covers your whole circle.') ?></p>
    <div class="paketler">
      <article class="paket">
        <h3><?= $t('Ücretsiz', 'Free') ?></h3>
        <p class="paket-ozet"><?= $t('Ailenin güvenliği için gereken her şey.', 'Everything your family needs to stay safe.') ?></p>
        <ul>
          <li><?= $t('Canlı harita ve pil durumu', 'Live map and battery status') ?></li>
          <li><?= $t("Yer bildirimleri, çember başına $freePlaces yer", "Place alerts, $freePlaces places per circle") ?></li>
          <li><?= $t("$days günlük konum geçmişi", "$days days of location history") ?></li>
          <li><?= $t('SOS düğmesi', 'SOS button') ?></li>
          <li><?= $t('İstediğin kadar çember', 'As many circles as you like') ?></li>
        </ul>
        <p class="paket-alt"><?= $t('Hesap açınca hemen başlar.', 'Starts as soon as you sign up.') ?></p>
      </article>
      <article class="paket pro">
        <h3>Pro<?php if (!$proSatista): ?> <span class="rozet"><?= $t('Yakında', 'Soon') ?></span><?php endif; ?></h3>
        <p class="paket-ozet"><?= $t('Daha uzun geçmiş, daha çok yer ve sürüş raporu.', 'Longer history, more places and a driving report.') ?></p>
        <ul>
          <li><?= $t('Ücretsiz paketteki her şey', 'Everything in Free') ?></li>
          <li><?= $t("$proDays günlük konum geçmişi", "$proDays days of location history") ?></li>
          <li><?= $t("Çember başına $proPlaces yer", "$proPlaces places per circle") ?></li>
          <li><?= $t('Sürüş raporu: yolculuklar, toplam km ve en yüksek hız', 'Driving report: trips, total distance and top speed') ?></li>
          <li><?= $t('Tek abonelik bütün çemberi kapsar', 'One subscription covers the whole circle') ?></li>
        </ul>
        <p class="paket-alt"><?= $proSatista
            ? $t('Uygulamadaki Paketler ekranından, aylık ya da yıllık alınır.', 'Buy it monthly or yearly from the Plans screen in the app.')
            : $t('Uygulamanın Paketler ekranına çok yakında geliyor.', 'Coming to the Plans screen in the app very soon.') ?></p>
      </article>
      <article class="paket">
        <h3>Gold <span class="rozet"><?= $t('Yakında', 'Soon') ?></span></h3>
        <p class="paket-ozet"><?= $t('Pro\'daki her şey, artı ailene özel sigorta ve güvenlik hizmetleri.', 'Everything in Pro, plus insurance and safety services for your family.') ?></p>
        <ul>
          <li><?= $t('Pro paketteki her şey', 'Everything in Pro') ?></li>
          <li><?= $t('Sana özel sigorta önerileri', 'Insurance suggestions for you') ?></li>
          <li><?= $t('Tek dokunuşla sigorta teklifi iste', 'Request an insurance quote in one tap') ?></li>
          <li><?= $t('Güvenli sürüşe sigorta indirimi', 'Insurance discount for safe driving') ?></li>
        </ul>
        <p class="paket-alt"><?= $t('Sigortacıyla yalnızca senin açık rızanla, senin seçtiğin bilgi paylaşılır.', 'Only the information you choose is shared with the insurer, and only with your explicit consent.') ?></p>
      </article>
    </div>
    <p class="paket-dipnot"><?= $t('Fiyatlar uygulamada, mağazanın para biriminde gösterilir. Abonelik App Store ya da Google Play hesabından yönetilir ve istenildiği an iptal edilir.', 'Prices are shown in the app, in your store\'s currency. Subscriptions are managed in your App Store or Google Play account and can be cancelled at any time.') ?></p>
  </div>
</section>

<section class="bolum basla">
  <div class="kap">
    <h2><?= $t('Üç adımda başla', 'Get started in three steps') ?></h2>
    <p class="aciklama"><?= $t('Kurulum birkaç dakika sürer.', 'Setup takes a few minutes.') ?></p>
    <ol class="adimlar">
      <li><h3><?= $t('Uygulamayı indir', 'Download the app') ?></h3><p><?= $t('Hesabını aç, konum izinlerini neden istediğimizi oku ve onayla.', 'Create your account, read why we ask for location permissions and confirm.') ?></p></li>
      <li><h3><?= $t('Çemberini kur', 'Create your circle') ?></h3><p><?= $t('"Ailem" gibi bir ad ver. Evini ve çocuğunun okulunu yer olarak ekle.', 'Give it a name such as "My Family". Add your home and your child\'s school as places.') ?></p></li>
      <li><h3><?= $t('Kodu paylaş', 'Share the code') ?></h3><p><?= $t('Aile üyeleri kendi telefonlarında <span class="kod-ornegi">K7M2QP</span> gibi kodu girerek katılır.', 'Family members join on their own phones by entering a code like <span class="kod-ornegi">K7M2QP</span>.') ?></p></li>
    </ol>

    <div class="kapanis">
      <div>
        <h2><?= $t('Aileni bugün tek haritada topla.', 'Bring your family onto one map today.') ?></h2>
        <p><?= $t('Ücretsiz indir, çemberini kur, kodu paylaş.', 'Download for free, create your circle, share the code.') ?></p>
      </div>
      <?php $indir('acik'); ?>
    </div>
  </div>
</section>

<script>
  // Hareket azaltma tercihinde sahneyi doğrudan son kareye al
  if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
    var s = document.getElementById('sahne');
    if (s && s.pauseAnimations) { s.setCurrentTime(10); s.pauseAnimations(); }
  }
</script>
<?php Layout::foot();
