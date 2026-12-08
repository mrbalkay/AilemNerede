<?php
declare(strict_types=1);

// Site yardımcıları: davet bağlantısının cihaza göre mağaza seçimi (veritabanı gerekmez): php tests/site_test.php

spl_autoload_register(static function (string $class): void {
    $prefix = 'AilemNerede\\';
    if (strncmp($class, $prefix, strlen($prefix)) === 0) {
        require dirname(__DIR__) . '/src/' . str_replace('\\', '/', substr($class, strlen($prefix))) . '.php';
    }
});

use AilemNerede\Site\Layout;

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

echo "Cihaz algılama (davet yönlendirmesi)\n";
check('iPhone → ios', Layout::cihaz('Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1') === 'ios');
check('iPad (eski kimlik) → ios', Layout::cihaz('Mozilla/5.0 (iPad; CPU OS 16_0 like Mac OS X) AppleWebKit/605.1.15') === 'ios');
check('Android Chrome → android', Layout::cihaz('Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 Chrome/130.0 Mobile Safari/537.36') === 'android');
check('WhatsApp içi Android tarayıcı → android', Layout::cihaz('Mozilla/5.0 (Linux; Android 13; SM-A546E; wv) AppleWebKit/537.36 Version/4.0 Chrome/129.0 Mobile Safari/537.36') === 'android');
check('Windows → diger', Layout::cihaz('Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/130.0 Safari/537.36') === 'diger');
check('masaüstü Mac (iPadOS da böyle görünür) → diger', Layout::cihaz('Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Version/18.0 Safari/605.1.15') === 'diger');
check('boş kimlik → diger', Layout::cihaz('') === 'diger');

echo "App Store uygulama numarası (akıllı uygulama şeridi)\n";
check('adresten numara', Layout::appStoreNo('https://apps.apple.com/tr/app/ailem-nerede-family-locator/id6843667859') === '6843667859');
check('boş adres → boş', Layout::appStoreNo('') === '');
check('başka site → boş', Layout::appStoreNo('https://example.com/app/id123') === '');

echo "\n$passed geçti, $failures başarısız\n";
exit($failures === 0 ? 0 : 1);
