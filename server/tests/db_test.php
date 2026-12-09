<?php
declare(strict_types=1);

// Veritabanı bağlantısının kopmaya dayanıklılığı: php tests/db_test.php
// Ortam değişkenleri (AN_DB_*) test veritabanını göstermeli.
// Canlıdaki "2006 MySQL server has gone away" hatası: cron turlar arasında beklerken
// sunucu boşta kalan bağlantıyı kapatıyordu.

spl_autoload_register(static function (string $class): void {
    $prefix = 'AilemNerede\\';
    if (strncmp($class, $prefix, strlen($prefix)) === 0) {
        require dirname(__DIR__) . '/src/' . str_replace('\\', '/', substr($class, strlen($prefix))) . '.php';
    }
});

use AilemNerede\Core\Config;
use AilemNerede\Core\Db;

Config::load(dirname(__DIR__) . '/config');

$passed = 0;
$failures = 0;
function check(string $label, bool $ok, mixed $ctx = null): void
{
    global $passed, $failures;
    if ($ok) {
        $passed++;
        echo "  ✓ $label\n";
    } else {
        $failures++;
        echo "  ✗ $label\n";
        if ($ctx !== null) {
            echo '    ' . substr((string) $ctx, 0, 600) . "\n";
        }
    }
}

/** Sunucunun boşta kalan bağlantıyı kapatmasını taklit eder. */
function baglantiyiKopar(): void
{
    Db::run('SET SESSION wait_timeout = 1');
    sleep(3);
}

echo "Kopan bağlantı\n";
check('ilk sorgu çalışır', (int) Db::value('SELECT 1') === 1);

baglantiyiKopar();
try {
    $v = Db::value('SELECT 2');
    check('kopmadan sonra sorgu yeniden bağlanıp çalışır', (int) $v === 2);
} catch (\Throwable $e) {
    check('kopmadan sonra sorgu yeniden bağlanıp çalışır', false, $e->getMessage());
}
check('saat dilimi yeni bağlantıda da UTC', Db::value('SELECT @@session.time_zone') === '+00:00');

baglantiyiKopar();
try {
    Db::run("REPLACE INTO system_state (k, v, updated_at) VALUES ('test.db', 'x', UTC_TIMESTAMP())");
    check('kopmadan sonra yazma çalışır', Db::value("SELECT v FROM system_state WHERE k = 'test.db'") === 'x');
} catch (\Throwable $e) {
    check('kopmadan sonra yazma çalışır', false, $e->getMessage());
}
Db::run("DELETE FROM system_state WHERE k = 'test.db'");

echo "İşlem (transaction) içinde kopma\n";
// İşlem içinde sessizce yeniden bağlanmak yarım işlemi kaybettirir: hata yukarı çıkmalı.
$yakalandi = false;
try {
    Db::transaction(static function (): void {
        Db::run('SET SESSION wait_timeout = 1');
        sleep(3);
        Db::run('SELECT 3');
    });
} catch (\Throwable $e) {
    $yakalandi = true;
}
check('işlem içindeki kopma hata olarak bildirilir', $yakalandi);
try {
    check('işlemden sonra bağlantı yine kullanılabilir', (int) Db::value('SELECT 4') === 4);
} catch (\Throwable $e) {
    check('işlemden sonra bağlantı yine kullanılabilir', false, $e->getMessage());
}

echo "Kopuk bağlantıda işlem başlatma\n";
baglantiyiKopar();
try {
    $v = Db::transaction(static fn () => (int) Db::value('SELECT 5'));
    check('kopmadan sonra işlem başlar ve tamamlanır', $v === 5);
} catch (\Throwable $e) {
    check('kopmadan sonra işlem başlar ve tamamlanır', false, $e->getMessage());
}

echo "Sözdizimi hatası yeniden denenmez\n";
try {
    Db::run('SELEC 1');
    check('geçersiz SQL hata verir', false);
} catch (\PDOException $e) {
    check('geçersiz SQL hata verir', true);
}

echo "\n$passed başarılı, $failures başarısız\n";
exit($failures === 0 ? 0 : 1);
