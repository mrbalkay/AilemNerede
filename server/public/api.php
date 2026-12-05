<?php
declare(strict_types=1);

// Ailem Nerede? API giriş noktası: https://ailemnerede.balkay.net/api/v1/...
require dirname(__DIR__) . '/src/bootstrap.php';

\AilemNerede\Core\App::run();
