<?php
declare(strict_types=1);

namespace AilemNerede\Site;

use AilemNerede\Core\Config;

/** Tanıtım sitesi ve yasal sayfalar için ortak üst/alt bölüm. */
final class Layout
{
    /** Bu sayfa görüntülemesinin sayım kimliği (Visits::record); null ise sayım betiği eklenmez */
    public static ?string $viewId = null;

    public static function e(?string $s): string
    {
        return htmlspecialchars((string) $s, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
    }

    public static function legal(string $key): string
    {
        return self::e((string) Config::get('legal.' . $key));
    }

    public static function head(string $title, string $description, string $bodyClass = ''): void
    {
        header('Content-Type: text/html; charset=utf-8');
        header('X-Content-Type-Options: nosniff');
        header('Referrer-Policy: strict-origin-when-cross-origin');
        $base = rtrim((string) Config::get('app.base_url'), '/');
        $full = $title === 'Ailem Nerede?' ? $title : "$title · Ailem Nerede?";
        ?>
<!DOCTYPE html>
<html lang="tr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title><?= self::e($full) ?></title>
<meta name="description" content="<?= self::e($description) ?>">
<meta name="theme-color" content="#0B4F4A">
<meta property="og:title" content="<?= self::e($full) ?>">
<meta property="og:description" content="<?= self::e($description) ?>">
<meta property="og:type" content="website">
<meta property="og:url" content="<?= self::e($base . strtok($_SERVER['REQUEST_URI'] ?? '/', '?')) ?>">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="preload" href="/assets/fonts/bricolage-grotesque-latin-standard-normal.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="/assets/site.css?v=2">
</head>
<body class="<?= self::e($bodyClass) ?>">
<header class="kap ust">
  <a class="marka" href="/" aria-label="Ailem Nerede? ana sayfa">
    <svg viewBox="0 0 48 48" aria-hidden="true"><path fill="#0B4F4A" d="M24 3C13.5 3 6 10.8 6 20.6 6 33.4 24 46 24 46s18-12.6 18-25.4C42 10.8 34.5 3 24 3z"/><path fill="#fff" d="M24 12.5 14.5 21h2.7v9.5h13.6V21h2.7z"/><circle cx="24" cy="24.6" r="2.6" fill="#F6C445"/></svg>
    <span>Ailem Nerede?</span>
  </a>
  <nav aria-label="Üst menü">
    <a class="gizle-mobil" href="/#ozellikler">Özellikler</a>
    <a class="gizle-mobil" href="/#gizlilik">Gizlilik</a>
    <a class="dugme kucuk" href="/app/">Web'de aç</a>
  </nav>
</header>
<main>
<?php
    }

    public static function foot(): void
    {
        ?>
</main>
<footer class="alt">
  <div class="kap">
    <div>© <?= date('Y') ?> Ailem Nerede?</div>
    <nav aria-label="Alt menü">
      <a href="/gizlilik">Gizlilik politikası</a>
      <a href="/kvkk">KVKK aydınlatma metni</a>
      <a href="/kosullar">Kullanım koşulları</a>
      <a href="/hesap-silme">Hesap silme</a>
      <a href="mailto:<?= self::legal('contact_email') ?>">İletişim</a>
    </nav>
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
