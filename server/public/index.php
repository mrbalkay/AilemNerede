<?php
declare(strict_types=1);

// Ailem Nerede? ön denetleyici: tüm dinamik istekler buradan geçer.
// nginx (Hestia varsayılanı): try_files $uri $uri/ /index.php?$args
// Apache: public/.htaccess · Geliştirme: php -S ... public/index.php

// PHP yerleşik sunucusu: var olan dosyayı doğrudan sun (nginx try_files ile aynı davranış)
if (PHP_SAPI === 'cli-server') {
    $yol = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH) ?: '/';
    if ($yol !== '/' && $yol !== '/index.php' && is_file(__DIR__ . $yol)) {
        return false;
    }
}

// PHP 8.1 öncesinde kod derlenmez; boş 500 yerine nedeni söyle
if (PHP_VERSION_ID < 80100) {
    http_response_code(500);
    header('Content-Type: text/plain; charset=utf-8');
    echo 'Ailem Nerede? PHP 8.1 veya üstünü gerektirir; bu sitede PHP ' . PHP_VERSION . " çalışıyor.\nHestia > Web > alan adı > Düzenle > PHP sürümünü 8.1+ seçin.\n";
    exit(1);
}

define('AN_WEB', __DIR__);
// Düz yerleşimde (public_html) src bu klasörde, depo yerleşiminde bir üstte
require __DIR__ . (is_dir(__DIR__ . '/src') ? '' : '/..') . '/src/bootstrap.php';

\AilemNerede\Site\Router::dispatch($_SERVER['REQUEST_METHOD'] ?? 'GET', $_SERVER['REQUEST_URI'] ?? '/');
