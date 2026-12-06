<?php
declare(strict_types=1);

// Ailem Nerede? kurulum sihirbazı.
// 1) SSH ile site klasöründe: php setup.php anahtar
// 2) Tarayıcıda https://ALANADI/setup.php adresini açıp anahtarı girin.
// Kurulum bitince kilitlenir; bu dosyayı silebilirsiniz.

define('AN_WEB', __DIR__);
require __DIR__ . (is_dir(__DIR__ . '/src') ? '' : '/..') . '/src/bootstrap.php';

if (PHP_SAPI === 'cli') {
    exit(\AilemNerede\Setup\Wizard::cli($argv));
}
\AilemNerede\Setup\Wizard::web();
