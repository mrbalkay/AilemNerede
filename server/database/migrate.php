<?php
declare(strict_types=1);

// Kullanım: php database/migrate.php
// migrations/ klasöründeki .sql dosyalarını sırayla ve yalnızca bir kez uygular.

// Yalnızca komut satırından çalışır; web isteğine 404
if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

require dirname(__DIR__) . '/src/bootstrap.php';

use AilemNerede\Core\Db;

$pdo = Db::pdo();
$pdo->exec('CREATE TABLE IF NOT EXISTS schema_migrations (
    version VARCHAR(100) NOT NULL PRIMARY KEY,
    applied_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4');

$applied = array_column(Db::all('SELECT version FROM schema_migrations'), 'version');
$files = glob(__DIR__ . '/migrations/*.php') ?: [];
sort($files);

$count = 0;
foreach ($files as $file) {
    $version = basename($file, '.php');
    if (in_array($version, $applied, true)) {
        continue;
    }
    echo "→ $version uygulanıyor...\n";
    $sql = (string) (require $file);
    // Yorum satırlarını at, satır sonundaki ';' ile böl
    $sql = preg_replace('/^\s*--.*$/m', '', $sql) ?? $sql;
    $statements = array_filter(array_map('trim', preg_split('/;\s*$/m', $sql) ?: []));
    foreach ($statements as $stmt) {
        $pdo->exec($stmt);
    }
    Db::run('INSERT INTO schema_migrations (version) VALUES (?)', [$version]);
    $count++;
}
echo $count === 0 ? "Veritabanı güncel.\n" : "$count migration uygulandı.\n";
