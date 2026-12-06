<?php
declare(strict_types=1);

// Ailem Nerede? kurulum sihirbazı.
// 1) SSH ile site klasöründe: php setup.php anahtar
// 2) Tarayıcıda https://ALANADI/setup.php adresini açıp anahtarı girin.
// Kurulum bitince kilitlenir; bu dosyayı silebilirsiniz.

// PHP 8.1 öncesinde kod derlenmez; boş 500 yerine nedeni söyle
if (PHP_VERSION_ID < 80100) {
    http_response_code(500);
    header('Content-Type: text/plain; charset=utf-8');
    echo 'Ailem Nerede? PHP 8.1 veya üstünü gerektirir; bu sitede PHP ' . PHP_VERSION . " çalışıyor.\nHestia > Web > alan adı > Düzenle > PHP sürümünü 8.1+ seçin.\n";
    exit(1);
}

define('AN_WEB', __DIR__);
require __DIR__ . (is_dir(__DIR__ . '/src') ? '' : '/..') . '/src/bootstrap.php';

if (PHP_SAPI === 'cli') {
    exit(\AilemNerede\Setup\Wizard::cli($argv));
}
\AilemNerede\Setup\Wizard::web();
