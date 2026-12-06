<?php
declare(strict_types=1);

// Kullanım: php database/migrate.php
// migrations/ klasöründeki dosyaları sırayla ve yalnızca bir kez uygular.

// Yalnızca komut satırından çalışır; web isteğine 404
if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

require dirname(__DIR__) . '/src/bootstrap.php';

use AilemNerede\Services\Migrator;

$done = Migrator::apply();
foreach ($done as $v) {
    echo "→ $v uygulandı\n";
}
echo $done === [] ? "Veritabanı güncel.\n" : count($done) . " migration uygulandı.\n";
