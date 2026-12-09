<?php
declare(strict_types=1);

// Mağaza bayraklarını SSH'tan açar/kapatır; yönetim paneli > Özellikler ile aynı işi yapar ve aynı işlem
// günlüğüne yazar. Sitenin kullanıcısıyla çalıştırın; root iseniz: ailemnerede-guncelle --ozellik ...
//
//   php deploy/ozellik.php                       premium, gold_sale, crash_detection durumları
//   php deploy/ozellik.php premium ac|kapat      bayrağı açar ya da kapatır
//
// Yalnızca premium, gold_sale ve crash_detection değiştirilebilir. gold_sale, crash_detection açık değilken açılmaz.
// Çıkış kodu: 0 tamam, 1 kural ya da veritabanı hatası, 2 kullanım hatası.

// Yalnızca komut satırından çalışır; web isteğine 404
if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

// Root ile, başka bir kullanıcıya ait kod ağacında çalıştırılmaz: sitenin kullanıcısının yazabildiği kod
// (src/bootstrap.php, config/*.php) root olarak yüklenmesin. Root iseniz güncelleyiciyi kullanın.
if (function_exists('posix_geteuid') && posix_geteuid() === 0 && @fileowner(dirname(__DIR__)) !== 0) {
    fwrite(STDERR, "Root olarak çalıştırmayın: bu klasör başka bir kullanıcının ve kodu root yetkisiyle yüklenirdi. Root iseniz: ailemnerede-guncelle --ozellik ...\n");
    exit(2);
}

require dirname(__DIR__) . '/src/bootstrap.php';

use AilemNerede\Services\OzellikAnahtari;

$bayrak = $argv[1] ?? '';
$islem = $argv[2] ?? '';

if ($bayrak === '-h' || $bayrak === '--help') {
    foreach (array_slice(file(__FILE__) ?: [], 3, 8) as $s) {
        echo preg_replace('/^\/\/ ?/', '', $s);
    }
    exit(0);
}
// Kullanım hataları veritabanına bağlanmadan söylenir
if ($bayrak !== '' && !in_array($bayrak, OzellikAnahtari::IZINLI, true)) {
    fwrite(STDERR, "SSH'tan yalnızca şu bayraklar değiştirilebilir: " . implode(', ', OzellikAnahtari::IZINLI) . ". Diğerleri için yönetim paneli > Özellikler.\n");
    exit(2);
}
if ($bayrak !== '' && !in_array($islem, ['ac', 'kapat'], true)) {
    fwrite(STDERR, "Kullanım: ozellik $bayrak ac|kapat\n");
    exit(2);
}

try {
    if ($bayrak !== '') {
        $r = OzellikAnahtari::degistir($bayrak, $islem === 'ac');
        $ne = $islem === 'ac' ? 'açık' : 'kapalı';
        echo $r['degisti']
            ? "$bayrak " . ($islem === 'ac' ? 'açıldı' : 'kapatıldı') . " (yönetim paneli işlem günlüğüne yazıldı). Uygulamalar birkaç dakika içinde görür.\n"
            : "$bayrak zaten $ne; değişiklik yok.\n";
        if ($r['uyari'] !== null) {
            echo $r['uyari'] . "\n";
        }
        exit(0);
    }
    foreach (OzellikAnahtari::durumlar() as $k => $acik) {
        printf("%-16s %s\n", $k, $acik === null ? 'yok (migration?)' : ($acik ? 'açık' : 'kapalı'));
    }
    exit(0);
} catch (\InvalidArgumentException | \DomainException $e) {
    fwrite(STDERR, $e->getMessage() . "\n");
    exit(1);
} catch (\Throwable $e) {
    // Veritabanı ayrıntısı (şifre içerebilecek DSN vb.) gösterilmez
    fwrite(STDERR, 'Veritabanına ulaşılamadı ya da sorgu başarısız (' . get_class($e) . "). config/config.php'deki db ayarlarını denetleyin.\n");
    exit(1);
}
