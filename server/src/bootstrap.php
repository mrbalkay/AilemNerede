<?php
declare(strict_types=1);

// Kod kökü: depo yerleşiminde server/, düz yerleşimde public_html/
if (!defined('AN_KOK')) {
    define('AN_KOK', dirname(__DIR__));
}

spl_autoload_register(static function (string $class): void {
    $prefix = 'AilemNerede\\';
    if (strncmp($class, $prefix, strlen($prefix)) !== 0) {
        return;
    }
    $path = __DIR__ . '/' . str_replace('\\', '/', substr($class, strlen($prefix))) . '.php';
    if (is_file($path)) {
        require $path;
    }
});

\AilemNerede\Core\Config::load(dirname(__DIR__) . '/config');
date_default_timezone_set('UTC');
