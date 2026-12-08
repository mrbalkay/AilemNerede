<?php
declare(strict_types=1);

namespace AilemNerede\Site;

use AilemNerede\Core\App;
use AilemNerede\Core\Config;
use AilemNerede\Services\Visits;

/** Site yönlendiricisi: API, tanıtım ve yasal sayfalar, davet, uygulama bağlantıları, web uygulaması. */
final class Router
{
    /** Türkçe adres => [sayfa dosyası, İngilizce adres, İngilizce sayfa dosyası] */
    private const PAGES = [
        '/' => ['index', '/en', 'index'],
        '/gizlilik' => ['gizlilik', '/en/privacy', 'en/privacy'],
        '/kvkk' => ['kvkk', '/en/privacy-notice', 'en/privacy-notice'],
        '/kosullar' => ['kosullar', '/en/terms', 'en/terms'],
        '/hesap-silme' => ['hesap-silme', '/en/delete-account', 'en/delete-account'],
        '/destek' => ['destek', '/en/support', 'en/support'],
    ];

    /** Sitenin eski adresleri: tanıtım ve yasal sayfaları asıl adrese (app.base_url) yönlendirilir */
    public const ESKI_ALANLAR = ['ailemnerede.balkay.net'];

    /**
     * Site sayfası eski bir adresten ya da "www." ile istendiyse asıl adresteki karşılığı; gerekmiyorsa null.
     * Yalnızca GET/HEAD ve tanıtım, yasal, davet sayfaları: API, web uygulaması (/app), yönetim paneli ve
     * .well-known dosyaları her adreste çalışmaya devam eder (eski uygulama sürümleri eski adresi kullanır).
     * @param array<int,string> $eskiler
     */
    public static function asilAdres(string $method, string $host, string $clean, string $uri, string $base, array $eskiler): ?string
    {
        if ($method !== 'GET' && $method !== 'HEAD') {
            return null;
        }
        $asilHost = strtolower((string) parse_url($base, PHP_URL_HOST));
        $host = strtolower(explode(':', trim($host))[0]);
        if ($asilHost === '' || $host === '' || $host === $asilHost) {
            return null;
        }
        $eskiler = array_map(static fn ($h): string => strtolower(trim((string) $h)), $eskiler);
        if ($host !== 'www.' . $asilHost && !in_array($host, $eskiler, true)) {
            return null;
        }
        $sayfa = isset(self::PAGES[$clean]) || in_array($clean, array_column(self::PAGES, 1), true)
            || preg_match('#^/davet/[A-Za-z0-9]{4,10}$#', $clean) === 1;
        if (!$sayfa) {
            return null;
        }
        $sorgu = parse_url($uri, PHP_URL_QUERY);
        return rtrim($base, '/') . $clean . (is_string($sorgu) && $sorgu !== '' ? '?' . $sorgu : '');
    }

    public static function dispatch(string $method, string $uri): void
    {
        $path = rawurldecode(parse_url($uri, PHP_URL_PATH) ?: '/');

        if (str_starts_with($path, '/api/')) {
            App::run();
            return;
        }
        if ($path === '/yonetim' || str_starts_with($path, '/yonetim/')) {
            \AilemNerede\Admin\Panel::dispatch($method, $path);
            return;
        }
        if ($path === '/z') {
            if ($method === 'POST') {
                Visits::beacon();
            } else {
                http_response_code(405);
            }
            return;
        }
        $clean = $path === '/index.php' ? '/' : (rtrim($path, '/') ?: '/');
        $asil = self::asilAdres(
            $method,
            (string) ($_SERVER['HTTP_HOST'] ?? ''),
            $clean,
            $uri,
            (string) Config::get('app.base_url', ''),
            (array) Config::get('app.redirect_hosts', self::ESKI_ALANLAR)
        );
        if ($asil !== null) {
            header('Location: ' . $asil, true, 301);
            return;
        }
        if (isset(self::PAGES[$clean])) {
            [$page, $enPath] = self::PAGES[$clean];
            // Uygulamadan veya mağazadan gelen, tarayıcı dili Türkçe olmayan ziyaretçi İngilizce
            // sayfaya gider. Site içinde gezinirken (Referer bu site) ve "?dil=tr" ile dil değişmez.
            if (($method === 'GET' || $method === 'HEAD') && self::wantsEnglish() && !self::fromThisSite()) {
                header('Vary: Accept-Language');
                header('Cache-Control: no-store');
                header('Location: ' . $enPath, true, 302);
                return;
            }
            Layout::$alt = ['tr' => $clean, 'en' => $enPath];
            header('Vary: Accept-Language');
            self::page($page, $clean);
            return;
        }
        foreach (self::PAGES as $trPath => [, $enPath, $enPage]) {
            if ($clean === $enPath) {
                Layout::$lang = 'en';
                Layout::$alt = ['tr' => $trPath, 'en' => $enPath];
                self::page($enPage, $enPath);
                return;
            }
        }
        if (preg_match('#^/davet/([A-Za-z0-9]{4,10})/?$#', $path, $m)) {
            $_GET['kod'] = $m[1];
            // Tek adres, iki dil: tarayıcı dili Türkçe değilse İngilizce gösterilir
            Layout::$lang = self::wantsEnglish() ? 'en' : 'tr';
            Layout::$alt = ['tr' => '/davet/' . $m[1], 'en' => '/davet/' . $m[1]];
            header('Vary: Accept-Language');
            // Davet kodu kişiye özeldir; yol kodsuz kaydedilir
            self::page('davet', '/davet');
            return;
        }
        if (preg_match('#^/\.well-known/(assetlinks\.json|apple-app-site-association)$#', $path, $m)) {
            $_GET['f'] = $m[1];
            self::page('well-known');
            return;
        }
        if ($path === '/app' || str_starts_with($path, '/app/')) {
            self::appShell();
            return;
        }
        self::notFound();
    }

    /** @param ?string $visitPath sayılacak yol (null: sayılmaz) */
    private static function page(string $name, ?string $visitPath = null): void
    {
        if (!defined('AN_SAYFA')) {
            define('AN_SAYFA', true);
        }
        if ($visitPath !== null && ($_SERVER['REQUEST_METHOD'] ?? 'GET') === 'GET') {
            Layout::$viewId = Visits::record($visitPath);
        }
        require __DIR__ . '/Pages/' . $name . '.php';
    }

    /** Flutter web uygulamasının derin bağlantıları: /app/... → app/index.html */
    private static function appShell(): void
    {
        $file = (defined('AN_WEB') ? AN_WEB : AN_KOK . '/public') . '/app/index.html';
        if (!is_file($file)) {
            self::notFound();
            return;
        }
        header('Content-Type: text/html; charset=utf-8');
        header('Cache-Control: no-cache');
        readfile($file);
    }

    /**
     * Ziyaretçi İngilizce mi görmeli? "?dil=tr|en" açık seçimdir; yoksa tarayıcının
     * Accept-Language başlığı "tr" ile başlamıyorsa İngilizce. Başlık yoksa (botlar, curl) Türkçe.
     */
    public static function wantsEnglish(): bool
    {
        $dil = $_GET['dil'] ?? null;
        if ($dil === 'tr' || $dil === 'en') {
            return $dil === 'en';
        }
        $al = strtolower(trim((string) ($_SERVER['HTTP_ACCEPT_LANGUAGE'] ?? '')));
        return preg_match('/^[a-z]/', $al) === 1 && !str_starts_with($al, 'tr');
    }

    /** İstek bu sitedeki bir bağlantıdan mı geliyor (Referer aynı alan adı) */
    private static function fromThisSite(): bool
    {
        $host = parse_url((string) ($_SERVER['HTTP_REFERER'] ?? ''), PHP_URL_HOST);
        return is_string($host) && $host !== ''
            && strtolower($host) === strtolower(explode(':', (string) ($_SERVER['HTTP_HOST'] ?? ''))[0]);
    }

    public static function notFound(): void
    {
        http_response_code(404);
        $path = (string) parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH);
        Layout::$alt = null;
        if ($path === '/en' || str_starts_with($path, '/en/') || self::wantsEnglish()) {
            Layout::$lang = 'en';
            Layout::head('Page not found', 'The page you are looking for could not be found.');
            echo '<article class="kap belge"><h1>Page not found</h1><p>The page you are looking for may have moved or never existed.</p><p><a class="dugme" href="/en">Back to the home page</a></p></article>';
            Layout::foot();
            return;
        }
        Layout::$lang = 'tr';
        Layout::head('Sayfa bulunamadı', 'Aradığınız sayfa bulunamadı.');
        echo '<article class="kap belge"><h1>Sayfa bulunamadı</h1><p>Aradığın sayfa taşınmış veya hiç olmamış olabilir.</p><p><a class="dugme" href="/">Ana sayfaya dön</a></p></article>';
        Layout::foot();
    }
}
