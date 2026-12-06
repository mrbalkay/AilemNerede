<?php
declare(strict_types=1);

namespace AilemNerede\Site;

use AilemNerede\Core\App;
use AilemNerede\Services\Visits;

/** Site yönlendiricisi: API, tanıtım ve yasal sayfalar, davet, uygulama bağlantıları, web uygulaması. */
final class Router
{
    private const PAGES = ['/kvkk' => 'kvkk', '/gizlilik' => 'gizlilik', '/kosullar' => 'kosullar', '/hesap-silme' => 'hesap-silme'];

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
        if ($path === '/' || $path === '/index.php') {
            self::page('index', '/');
            return;
        }
        $clean = rtrim($path, '/');
        if (isset(self::PAGES[$clean])) {
            self::page(self::PAGES[$clean], $clean);
            return;
        }
        if (preg_match('#^/davet/([A-Za-z0-9]{4,10})/?$#', $path, $m)) {
            $_GET['kod'] = $m[1];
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

    public static function notFound(): void
    {
        http_response_code(404);
        Layout::head('Sayfa bulunamadı', 'Aradığınız sayfa bulunamadı.');
        echo '<article class="kap belge"><h1>Sayfa bulunamadı</h1><p>Aradığın sayfa taşınmış veya hiç olmamış olabilir.</p><p><a class="dugme" href="/">Ana sayfaya dön</a></p></article>';
        Layout::foot();
    }
}
