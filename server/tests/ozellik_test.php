<?php
declare(strict_types=1);

// Özellik bayrağını SSH'tan açma/kapama (deploy/ozellik.php, ailemnerede-guncelle --ozellik): php tests/ozellik_test.php
// Ortam değişkenleri (AN_DB_*) test veritabanını göstermeli. Bayrakların ilk durumu sonda geri yüklenir.

spl_autoload_register(static function (string $class): void {
    $prefix = 'AilemNerede\\';
    if (strncmp($class, $prefix, strlen($prefix)) === 0) {
        require dirname(__DIR__) . '/src/' . str_replace('\\', '/', substr($class, strlen($prefix))) . '.php';
    }
});

use AilemNerede\Core\Config;
use AilemNerede\Core\Db;
use AilemNerede\Services\Features;
use AilemNerede\Services\OzellikAnahtari;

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
            echo '    ' . substr(is_string($ctx) ? $ctx : var_export($ctx, true), 0, 800) . "\n";
        }
    }
}

function bayrak(string $k): array
{
    return Db::one('SELECT enabled, premium_only FROM feature_flags WHERE flag_key = ?', [$k]) ?? [];
}

function kural(callable $fn): ?string
{
    try {
        $fn();
        return null;
    } catch (\InvalidArgumentException | \DomainException $e) {
        return get_class($e) . ': ' . $e->getMessage();
    }
}

$ilk = [];
foreach (['premium', 'gold_sale', 'crash_detection', 'chat'] as $k) {
    $ilk[$k] = bayrak($k);
}
$sonAudit = (int) Db::value('SELECT COALESCE(MAX(id), 0) FROM admin_audit');
$yeniAudit = static fn (): array => Db::all('SELECT admin_id, action, target, details, ip FROM admin_audit WHERE id > ? ORDER BY id', [$sonAudit]);

try {
    Db::run("UPDATE feature_flags SET enabled = 0 WHERE flag_key IN ('premium', 'gold_sale', 'crash_detection')");
    Db::run("UPDATE feature_flags SET premium_only = 1 WHERE flag_key = 'crash_detection'");
    Features::reset();

    echo "İzin listesi\n";
    check('İzinli bayraklar', OzellikAnahtari::IZINLI === ['premium', 'gold_sale', 'crash_detection']);
    $e = kural(static fn () => OzellikAnahtari::degistir('chat', true));
    check('İzin listesinde olmayan bayrak reddedilir', $e !== null && str_starts_with($e, 'InvalidArgumentException') && str_contains($e, 'premium'), $e);
    check('Reddedilen bayrak değişmez', (int) bayrak('chat')['enabled'] === (int) $ilk['chat']['enabled']);

    echo "\nAçma / kapama\n";
    $r = OzellikAnahtari::degistir('premium', true);
    check('premium açılır', $r['degisti'] === true && (int) bayrak('premium')['enabled'] === 1, $r);
    check('Features önbelleği yenilenir', Features::all()['premium']['enabled'] === true);
    $a = $yeniAudit();
    check('Yönetim paneli günlüğüne feature.update yazılır', count($a) === 1 && $a[0]['action'] === 'feature.update' && $a[0]['target'] === 'premium' && $a[0]['admin_id'] === null && $a[0]['ip'] === 'SSH', $a);
    $det = json_decode((string) ($a[0]['details'] ?? ''), true);
    is_array($det) && ksort($det); // MySQL JSON sütunu anahtarları yeniden sıralar
    check('Günlük ayrıntısı panelle aynı alanlar + kaynak', $det === ['enabled' => true, 'kaynak' => 'ssh', 'premium_only' => (bool) $ilk['premium']['premium_only']], $det);

    $r = OzellikAnahtari::degistir('premium', true);
    check('Zaten açıksa değişiklik yok, günlüğe yazılmaz', $r['degisti'] === false && count($yeniAudit()) === 1, $r);

    echo "\nGold satışı kuralı\n";
    $e = kural(static fn () => OzellikAnahtari::degistir('gold_sale', true));
    check('crash_detection kapalıyken gold_sale açılmaz', $e !== null && str_starts_with($e, 'DomainException') && str_contains($e, 'crash_detection'), $e);
    check('gold_sale kapalı kalır', (int) bayrak('gold_sale')['enabled'] === 0);
    $r = OzellikAnahtari::degistir('crash_detection', true);
    check('crash_detection açılır, premium_only korunur', $r['degisti'] && (int) bayrak('crash_detection')['enabled'] === 1 && (int) bayrak('crash_detection')['premium_only'] === 1, $r);
    $r = OzellikAnahtari::degistir('gold_sale', true);
    check('crash_detection açıkken gold_sale açılır', $r['degisti'] && (int) bayrak('gold_sale')['enabled'] === 1, $r);
    $r = OzellikAnahtari::degistir('crash_detection', false);
    check('gold_sale açıkken crash_detection kapanınca uyarılır', $r['degisti'] && str_contains((string) $r['uyari'], 'Gold'), $r);
    OzellikAnahtari::degistir('gold_sale', false);
    OzellikAnahtari::degistir('premium', false);
    check('Kapatma da günlüğe yazılır', count($yeniAudit()) === 6, $yeniAudit());

    echo "\nDurum listesi\n";
    $d = OzellikAnahtari::durumlar();
    check('Durumlar izinli bayrakları verir', array_keys($d) === OzellikAnahtari::IZINLI && $d['premium'] === false, $d);

    echo "\nKomut satırı (deploy/ozellik.php)\n";
    $cli = dirname(__DIR__) . '/deploy/ozellik.php';
    $calistir = static function (string ...$arg) use ($cli): array {
        exec('php ' . escapeshellarg($cli) . ' ' . implode(' ', array_map('escapeshellarg', $arg)) . ' 2>&1', $o, $k);
        return [$k, implode("\n", $o)];
    };
    [$k, $o] = $calistir();
    check('Argümansız: durumları listeler', $k === 0 && str_contains($o, 'premium') && str_contains($o, 'kapalı'), $o);
    [$k, $o] = $calistir('premium', 'ac');
    check('premium ac: çıkış 0, açık', $k === 0 && str_contains($o, 'açıldı') && (int) bayrak('premium')['enabled'] === 1, $o);
    [$k, $o] = $calistir('premium', 'kapat');
    check('premium kapat: çıkış 0, kapalı', $k === 0 && (int) bayrak('premium')['enabled'] === 0, $o);
    [$k, $o] = $calistir('gold_sale', 'ac');
    check('gold_sale ac (kaza algılama kapalı): çıkış 1', $k === 1 && str_contains($o, 'crash_detection'), $o);
    [$k, $o] = $calistir('chat', 'ac');
    check('İzinsiz bayrak: çıkış 2', $k === 2, $o);
    [$k, $o] = $calistir('premium', 'belki');
    check('Yanlış işlem: çıkış 2', $k === 2 && str_contains($o, 'ac'), $o);
} finally {
    foreach ($ilk as $k => $v) {
        if ($v !== []) {
            Db::run('UPDATE feature_flags SET enabled = ?, premium_only = ? WHERE flag_key = ?', [$v['enabled'], $v['premium_only'], $k]);
        }
    }
    Db::run('DELETE FROM admin_audit WHERE id > ?', [$sonAudit]);
}

echo "\n$passed başarılı, $failures başarısız\n";
exit($failures > 0 ? 1 : 0);
