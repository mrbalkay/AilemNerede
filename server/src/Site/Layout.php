<?php
declare(strict_types=1);

namespace AilemNerede\Site;

use AilemNerede\Controllers\AppController;
use AilemNerede\Core\Config;

/** Tanıtım sitesi ve yasal sayfalar için ortak üst/alt bölüm. */
final class Layout
{
    /** Bu sayfa görüntülemesinin sayım kimliği (Visits::record); null ise sayım betiği eklenmez */
    public static ?string $viewId = null;

    /** Doluysa sayfaya iOS Safari akıllı uygulama şeridi eklenir (App Store uygulama no) */
    public static string $appStoreId = '';

    /**
     * Mağaza sayfaları. iOS: ayardaki adres, yoksa App Store'daki sayfa (iTunes Lookup, önbellekli).
     * Android: yalnızca ayardaki adres (uygulama Play'de yayımlanınca girilir).
     * @return array{ios:string, android:string}
     */
    public static function magaza(): array
    {
        $ios = trim((string) Config::get('mobile.app_store_url', ''));
        if ($ios === '') {
            $ios = AppController::appStore()['url'] ?? '';
        }
        return ['ios' => $ios, 'android' => trim((string) Config::get('mobile.play_store_url', ''))];
    }

    /** Tarayıcı kimliğinden cihaz: 'ios', 'android' ya da 'diger' (masaüstü iPad'i istemci tarafı ayırır) */
    public static function cihaz(string $userAgent): string
    {
        if (preg_match('/iPhone|iPad|iPod/i', $userAgent) === 1) {
            return 'ios';
        }
        return stripos($userAgent, 'Android') !== false ? 'android' : 'diger';
    }

    /** App Store adresindeki uygulama numarası: .../id6843667859 → 6843667859 */
    public static function appStoreNo(string $url): string
    {
        return preg_match('#^https://apps\.apple\.com/.*/id(\d+)#', $url, $m) === 1 ? $m[1] : '';
    }

    public static function e(?string $s): string
    {
        return htmlspecialchars((string) $s, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
    }

    public static function legal(string $key): string
    {
        return self::e((string) Config::get('legal.' . $key));
    }

    /** Sayfanın dili: 'tr' veya 'en'. Site\Router belirler. */
    public static string $lang = 'tr';

    /**
     * Sayfanın iki dildeki adresi: ['tr' => '/gizlilik', 'en' => '/en/privacy'].
     * null ise sayfanın öteki dilde karşılığı yoktur (dil bağlantısı ve hreflang yazılmaz).
     * @var ?array{tr:string, en:string}
     */
    public static ?array $alt = null;

    public static function en(): bool
    {
        return self::$lang === 'en';
    }

    /** Sayfa diline göre metin (HTML kaçışı çağırana aittir). */
    public static function t(string $tr, string $en): string
    {
        return self::$lang === 'en' ? $en : $tr;
    }

    /** Sayfa diline göre site içi adres: u('/gizlilik', '/en/privacy') */
    public static function u(string $tr, string $en): string
    {
        return self::t($tr, $en);
    }

    public static function head(string $title, string $description, string $bodyClass = ''): void
    {
        header('Content-Type: text/html; charset=utf-8');
        header('Content-Language: ' . self::$lang);
        header('X-Content-Type-Options: nosniff');
        header('Referrer-Policy: strict-origin-when-cross-origin');
        $base = rtrim((string) Config::get('app.base_url'), '/');
        $full = $title === 'Ailem Nerede?' ? $title : "$title · Ailem Nerede?";
        $home = self::u('/', '/en');
        $other = self::en() ? 'tr' : 'en';
        ?>
<!DOCTYPE html>
<html lang="<?= self::$lang ?>">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title><?= self::e($full) ?></title>
<meta name="description" content="<?= self::e($description) ?>">
<meta name="theme-color" content="#073B37">
<meta property="og:title" content="<?= self::e($full) ?>">
<meta property="og:description" content="<?= self::e($description) ?>">
<meta property="og:type" content="website">
<meta property="og:locale" content="<?= self::t('tr_TR', 'en_US') ?>">
<meta property="og:url" content="<?= self::e($base . strtok($_SERVER['REQUEST_URI'] ?? '/', '?')) ?>">
<?php if (self::$alt !== null && self::$alt['tr'] !== self::$alt['en']): ?>
<link rel="alternate" hreflang="tr" href="<?= self::e($base . self::$alt['tr']) ?>">
<link rel="alternate" hreflang="en" href="<?= self::e($base . self::$alt['en']) ?>">
<link rel="alternate" hreflang="x-default" href="<?= self::e($base . self::$alt['en']) ?>">
<?php endif; ?>
<?php if (self::$appStoreId !== ''): ?>
<meta name="apple-itunes-app" content="app-id=<?= self::e(self::$appStoreId) ?>">
<?php endif; ?>
<link rel="icon" href="/favicon.svg?v=2" type="image/svg+xml">
<link rel="preload" href="/assets/fonts/bricolage-grotesque-latin-standard-normal.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="/assets/site.css?v=5">
</head>
<body class="<?= self::e($bodyClass) ?>">
<header class="kap ust">
  <a class="marka" href="<?= $home ?>" aria-label="<?= self::t('Ailem Nerede? ana sayfa', 'Ailem Nerede? home') ?>">
    <svg viewBox="0 0 48 48" aria-hidden="true"><path fill="#073B37" d="M24 3C13.5 3 6 10.8 6 20.6 6 33.4 24 46 24 46s18-12.6 18-25.4C42 10.8 34.5 3 24 3z"/><path fill="#fff" d="M24 11.2c.55 0 1.1.18 1.55.56l7.07 5.95c.56.5.88 1.18.88 1.92V27.8a2.17 2.17 0 0 1-2.17 2.17H16.67a2.17 2.17 0 0 1-2.17-2.17v-8.17c0-.74.32-1.43.88-1.92l7.07-5.95c.45-.38 1-.56 1.55-.56z"/><circle cx="24" cy="22.1" r="3.45" fill="#F6B93B"/></svg>
    <span>Ailem Nerede?</span>
  </a>
  <nav aria-label="<?= self::t('Üst menü', 'Main menu') ?>">
    <a class="gizle-mobil" href="<?= $home ?>#ozellikler"><?= self::t('Özellikler', 'Features') ?></a>
    <a class="gizle-mobil" href="<?= $home ?>#paketler"><?= self::t('Paketler', 'Plans') ?></a>
    <a class="gizle-mobil" href="<?= $home ?>#gizlilik"><?= self::t('Gizlilik', 'Privacy') ?></a>
    <a class="gizle-mobil" href="<?= self::u('/destek', '/en/support') ?>"><?= self::t('Destek', 'Support') ?></a>
<?php if (self::$alt !== null): ?>
    <a class="dil" href="<?= self::e(self::switchUrl()) ?>" lang="<?= $other ?>" hreflang="<?= $other ?>" aria-label="<?= self::t('English', 'Türkçe') ?>"><?= self::t('EN', 'TR') ?></a>
<?php endif; ?>
    <a class="dugme kucuk" href="/app/"><?= self::t("Web'de aç", 'Web app') ?></a>
  </nav>
</header>
<main>
<?php
    }

    /**
     * Öteki dildeki karşılık sayfanın adresi. Türkçeye dönüş "?dil=tr" taşır: tarayıcı dili
     * Türkçe olmayan ziyaretçi yeniden İngilizceye yönlendirilmesin (bkz. Router::wantsEnglish).
     * Sayfanın karşılığı yoksa (404) öteki dilin ana sayfası.
     */
    public static function switchUrl(): string
    {
        if (self::$alt === null) {
            return self::en() ? '/' : '/en';
        }
        if (self::$alt['tr'] === self::$alt['en']) {
            // Tek adresli sayfa (davet): dil sorgu parametresiyle seçilir
            return self::$alt['tr'] . '?dil=' . (self::en() ? 'tr' : 'en');
        }
        return self::en() ? self::$alt['tr'] . '?dil=tr' : self::$alt['en'];
    }

    public static function foot(): void
    {
        $other = self::en() ? 'tr' : 'en';
        ?>
</main>
<footer class="alt">
  <div class="kap alt-izgara">
    <div class="alt-marka">
      <a class="marka" href="<?= self::u('/', '/en') ?>">
        <svg viewBox="0 0 48 48" aria-hidden="true"><path fill="#073B37" d="M24 3C13.5 3 6 10.8 6 20.6 6 33.4 24 46 24 46s18-12.6 18-25.4C42 10.8 34.5 3 24 3z"/><path fill="#fff" d="M24 11.2c.55 0 1.1.18 1.55.56l7.07 5.95c.56.5.88 1.18.88 1.92V27.8a2.17 2.17 0 0 1-2.17 2.17H16.67a2.17 2.17 0 0 1-2.17-2.17v-8.17c0-.74.32-1.43.88-1.92l7.07-5.95c.45-.38 1-.56 1.55-.56z"/><circle cx="24" cy="22.1" r="3.45" fill="#F6B93B"/></svg>
        <span>Ailem Nerede?</span>
      </a>
      <p><?= self::t('Ailenin birbirini tek haritada gördüğü, gizli takibe yer vermeyen konum paylaşma uygulaması. Veriler Türkiye\'de saklanır.', 'A location sharing app where your family sees each other on one map, with no room for secret tracking. Data is stored in Türkiye.') ?></p>
    </div>
    <nav aria-label="<?= self::t('Ürün', 'Product') ?>">
      <h2><?= self::t('Ürün', 'Product') ?></h2>
      <a href="<?= self::u('/', '/en') ?>#ozellikler"><?= self::t('Özellikler', 'Features') ?></a>
      <a href="<?= self::u('/', '/en') ?>#paketler"><?= self::t('Paketler', 'Plans') ?></a>
      <a href="/app/"><?= self::t("Web'de aç", 'Web app') ?></a>
    </nav>
    <nav aria-label="<?= self::t('Yardım', 'Help') ?>">
      <h2><?= self::t('Yardım', 'Help') ?></h2>
      <a href="<?= self::u('/destek', '/en/support') ?>"><?= self::t('Destek', 'Support') ?></a>
      <a href="<?= self::u('/hesap-silme', '/en/delete-account') ?>"><?= self::t('Hesap silme', 'Delete account') ?></a>
      <a href="mailto:<?= self::legal('contact_email') ?>"><?= self::t('İletişim', 'Contact') ?></a>
    </nav>
    <nav aria-label="<?= self::t('Yasal', 'Legal') ?>">
      <h2><?= self::t('Yasal', 'Legal') ?></h2>
      <a href="<?= self::u('/gizlilik', '/en/privacy') ?>"><?= self::t('Gizlilik politikası', 'Privacy policy') ?></a>
      <a href="<?= self::u('/kvkk', '/en/privacy-notice') ?>"><?= self::t('KVKK aydınlatma metni', 'Privacy notice (KVKK)') ?></a>
      <a href="<?= self::u('/kosullar', '/en/terms') ?>"><?= self::t('Kullanım koşulları', 'Terms of use') ?></a>
    </nav>
  </div>
  <div class="kap alt-son">
    <span>© <?= date('Y') ?> Ailem Nerede?</span>
<?php if (self::$alt !== null): ?>
    <a href="<?= self::e(self::switchUrl()) ?>" lang="<?= $other ?>" hreflang="<?= $other ?>"><?= self::t('English', 'Türkçe') ?></a>
<?php endif; ?>
  </div>
</footer>
<?php if (self::$viewId !== null): ?>
<script src="/assets/z.js?v=2" data-v="<?= self::e(self::$viewId) ?>" defer></script>
<?php endif; ?>
</body>
</html>
<?php
    }
}
