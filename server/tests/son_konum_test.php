<?php
declare(strict_types=1);

// Haritadaki son konumun seçimi (veritabanı gerekmez): php tests/son_konum_test.php

spl_autoload_register(static function (string $class): void {
    $prefix = 'AilemNerede\\';
    if (strncmp($class, $prefix, strlen($prefix)) === 0) {
        require dirname(__DIR__) . '/src/' . str_replace('\\', '/', substr($class, strlen($prefix))) . '.php';
    }
});

use AilemNerede\Services\SonKonum;

$passed = 0;
$failures = 0;
function check(string $label, bool $ok): void
{
    global $passed, $failures;
    if ($ok) {
        $passed++;
        echo "  ✓ $label\n";
    } else {
        $failures++;
        echo "  ✗ $label\n";
    }
}

const T = 1_800_000_000;
$n = static fn (?float $acc, int $ts): array => ['accuracy' => $acc, 'ts' => $ts];

check('Önceki yoksa güncellenir', SonKonum::guncellensinMi(null, $n(500.0, T)));
check('Daha eski nokta güncellemez', !SonKonum::guncellensinMi($n(10.0, T), $n(5.0, T - 1)));
check('Aynı zamanlı nokta güncellemez', !SonKonum::guncellensinMi($n(10.0, T), $n(5.0, T)));
check('İyi nokta iyi noktanın yerine geçer', SonKonum::guncellensinMi($n(10.0, T), $n(15.0, T + 60)));
check('Baz istasyonu noktası 1 dk önceki GPS noktasını bozmaz', !SonKonum::guncellensinMi($n(15.0, T), $n(1200.0, T + 60)));
check('Kötü nokta 5 dk sonra tek kaynak olunca geçer', SonKonum::guncellensinMi($n(15.0, T), $n(1200.0, T + 301)));
check('100 m altındaki nokta her zaman geçer', SonKonum::guncellensinMi($n(30.0, T), $n(80.0, T + 60)));
check('Öncekinin 3 katından iyi nokta geçer', SonKonum::guncellensinMi($n(15.0, T), $n(40.0, T + 60)));
check('100 m üstü ve öncekinin 3 katından kötü nokta geçmez', !SonKonum::guncellensinMi($n(30.0, T), $n(120.0, T + 60)));
check('Doğruluğu bilinmeyen nokta geçer', SonKonum::guncellensinMi($n(15.0, T), $n(null, T + 60)));
check('Öncekinin doğruluğu bilinmiyorsa geçer', SonKonum::guncellensinMi($n(null, T), $n(900.0, T + 60)));
check('Hareket durumları', SonKonum::AKTIVITELER === ['still', 'walking', 'running', 'cycling', 'driving', 'unknown']);

echo "\n$passed başarılı, $failures başarısız\n";
exit($failures > 0 ? 1 : 0);
