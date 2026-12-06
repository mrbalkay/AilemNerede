<?php
declare(strict_types=1);

// Yalnızca ön denetleyiciden (Site\Router) çağrılır; doğrudan istekte çıktı vermez.
defined('AN_SAYFA') || exit;

use AilemNerede\Core\Config;
use AilemNerede\Site\Layout;

$play = (string) Config::get('mobile.play_store_url');
$appStore = (string) Config::get('mobile.app_store_url');
$days = (int) Config::get('retention.history_days', 30);

Layout::head('Ailem Nerede?', 'Ailen birbirinin nerede olduğunu görsün. Okula vardı, evden çıktı bildirimleri, SOS ve pil durumu. Gizli takip yok, veri Türkiye\'de.');
?>
<section class="kap kahraman">
  <div>
    <h1>Okula vardı mı? Sormadan bil.</h1>
    <p class="giris">Ailen birbirinin konumunu tek haritada görür. Çocuğun okula vardığında ya da evden çıktığında telefonuna bildirim gelir.</p>
    <div class="indir">
      <?php if ($appStore !== ''): ?><a class="dugme" href="<?= Layout::e($appStore) ?>">App Store'dan indir</a><?php endif; ?>
      <?php if ($play !== ''): ?><a class="dugme" href="<?= Layout::e($play) ?>">Google Play'den indir</a><?php endif; ?>
      <?php if ($appStore === '' && $play === ''): ?><span class="dugme" aria-disabled="true">Mağazalara çok yakında</span><?php endif; ?>
      <a class="dugme ikincil" href="/app/">Web'den giriş yap</a>
    </div>
    <p class="not">Ücretsiz. Her aile üyesi uygulamayı kendi telefonuna kurar ve davet koduyla katılır.</p>
  </div>

  <div class="harita" role="img" aria-label="Haritada evden okula giden bir yol; Can okula vardığında aileye bildirim gidiyor.">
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
        <text x="82" y="470">Ev</text>
        <text x="380" y="70">Okul</text>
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
      <span><strong>📍 Okul</strong>Can vardı.</span>
      <time>şimdi</time>
    </div>
  </div>
</section>

<section class="bolum" id="ozellikler">
  <div class="kap">
    <h2>Bir bakışta herkes nerede</h2>
    <p class="aciklama">İlk sürümde aile güvenliği için gereken her şey var. Fazlası yok.</p>
    <ul class="ozellikler">
      <li>
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 6l6-3 6 3 6-3v15l-6 3-6-3-6 3z"/><path d="M9 3v15M15 6v15"/></svg>
        <h3>Canlı harita</h3>
        <p>Çemberindeki herkesin son konumu, ne zaman güncellendiği ve hareket edip etmediği.</p>
      </li>
      <li>
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 21s-7-5.6-7-11a7 7 0 0 1 14 0c0 5.4-7 11-7 11z"/><circle cx="12" cy="10" r="2.5"/></svg>
        <h3>Okula vardı, evden çıktı</h3>
        <p>Ev, okul, kurs gibi yerleri tanımla. Biri vardığında veya ayrıldığında bildirim al.</p>
      </li>
      <li class="sos-ozellik">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 7v6M12 16.5v.5"/></svg>
        <h3>SOS butonu</h3>
        <p>Basılı tutunca tüm çembere acil bildirim ve anlık konum gider.</p>
      </li>
      <li>
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="2" y="7" width="17" height="10" rx="2"/><path d="M22 11v2M6 10v4M9.5 10v4"/></svg>
        <h3>Pil durumu</h3>
        <p>Kimin telefonu kapanmak üzere, önceden gör. Pil %15'in altına inince haber verir.</p>
      </li>
      <li>
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg>
        <h3>Günlük geçmiş</h3>
        <p>Gün içinde nerelere gidildiğini harita üzerinde gör. Son <?= $days ?> gün saklanır.</p>
      </li>
      <li>
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="9" cy="8" r="3.5"/><path d="M2.5 20c.8-3.6 3.4-5.5 6.5-5.5s5.7 1.9 6.5 5.5"/><path d="M16 4.5a3.5 3.5 0 0 1 0 7M18.5 14.8c1.6.8 2.6 2.5 3 5.2"/></svg>
        <h3>Davet koduyla aile çemberi</h3>
        <p>Çemberi kur, 6 haneli kodu paylaş. Ailen, akrabalar, bakıcı: istediğin kadar çember.</p>
      </li>
    </ul>
  </div>
</section>

<section class="bolum seffaf" id="gizlilik">
  <div class="kap">
    <h2>Gizli takip yok. Hiçbir zaman.</h2>
    <p class="aciklama">Ailem Nerede? bir takip aracı değil, ailece paylaşma aracı. Bu yüzden kurallarımız net.</p>
    <ul class="sozler">
      <li><strong>Herkes kendi kurar</strong>Uygulama kimsenin telefonuna habersizce yüklenemez. Her üye kendi hesabıyla, davet koduyla katılır.</li>
      <li><strong>Paylaştığını hep görür</strong>Paylaşım durumu uygulamada her zaman yazar. Android telefonlarda paylaşım sürerken sürekli bir bildirim de durur.</li>
      <li><strong>İstediği an kapatır</strong>Paylaşımı tek dokunuşla durdurabilir. Durdurduğunda çember de bunu görür.</li>
    </ul>
    <p class="konum-sozu">Konumun ve konum geçmişin yalnızca senin ve çemberindekilerin içindir. Yönetim panelimizde konum görüntüleme yoktur; ekibimiz konumuna bakmaz, konum verini işlemez, satmaz, reklam için kullanmaz. Konum geçmişin <?= $days ?> gün sonra kendiliğinden silinir.</p>
    <p class="veri">
      <span><b>Türkiye'de</b> kendi sunucumuzda saklanır</span>
      <span>Konum geçmişi <b><?= $days ?> gün</b> sonra silinir</span>
      <span>Reklam yok, veri satışı yok</span>
      <span><a href="/kvkk">KVKK aydınlatma metni</a></span>
    </p>
  </div>
</section>

<section class="bolum">
  <div class="kap">
    <h2>Üç adımda başla</h2>
    <p class="aciklama">Kurulum birkaç dakika sürer.</p>
    <ol class="adimlar">
      <li><h3>Uygulamayı indir</h3><p>Hesabını aç, konum izinlerini neden istediğimizi oku ve onayla.</p></li>
      <li><h3>Çemberini kur</h3><p>"Ailem" gibi bir ad ver. Evini ve çocuğunun okulunu yer olarak ekle.</p></li>
      <li><h3>Kodu paylaş</h3><p>Aile üyeleri kendi telefonlarında <span class="kod-ornegi">K7M2QP</span> gibi kodu girerek katılır.</p></li>
    </ol>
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
