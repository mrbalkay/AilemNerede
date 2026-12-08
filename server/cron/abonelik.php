<?php
declare(strict_types=1);

// Saatlik çalıştırın (Hestia > Cron): 7 * * * * php /home/KULLANICI/web/ALANADI/public_html/cron/abonelik.php
// Mağaza bildirimleri (webhook) kaçarsa diye abonelikleri App Store ve Google Play'e yeniden sorar:
// süresi 1 gün içinde dolacak ya da dolmuş görünen etkin abonelikler ve 24 saattir sorulmayanlar.

// Yalnızca komut satırından çalışır; web isteğine 404
if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

require dirname(__DIR__) . '/src/bootstrap.php';

use AilemNerede\Core\Db;
use AilemNerede\Services\Abonelik;

$subs = Db::all(
    "SELECT * FROM subscriptions
      WHERE status IN ('active','grace','pending_verification')
        AND (expires_at IS NULL OR expires_at < UTC_TIMESTAMP() + INTERVAL 1 DAY
             OR last_checked_at IS NULL OR last_checked_at < UTC_TIMESTAMP() - INTERVAL 1 DAY)
      ORDER BY last_checked_at IS NOT NULL, last_checked_at
      LIMIT 500"
);
$sayac = ['güncellendi' => 0, 'ulaşılamadı' => 0];
foreach ($subs as $s) {
    if ($s['original_transaction_id'] === null) {
        // Eski (doğrulama öncesi) kayıt: mağazaya sorulamaz
        Db::run("UPDATE subscriptions SET status = 'expired', last_checked_at = UTC_TIMESTAMP() WHERE id = ?", [$s['id']]);
        continue;
    }
    Abonelik::refresh($s) !== null ? $sayac['güncellendi']++ : $sayac['ulaşılamadı']++;
}
foreach ($sayac as $k => $n) {
    echo date('c') . " $k: $n abonelik\n";
}
Db::run("REPLACE INTO system_state (k, v, updated_at) VALUES ('cron.abonelik', 'tamam', UTC_TIMESTAMP())");
