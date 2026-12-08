<?php
declare(strict_types=1);

// Günlük çalıştırın (Hestia > Cron): 15 3 * * * php /home/KULLANICI/web/ALANADI/public_html/cron/temizlik.php
// KVKK "ölçülülük" ve "gerektiği kadar saklama" ilkeleri gereği eski verileri siler.

// Yalnızca komut satırından çalışır; web isteğine 404
if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

require dirname(__DIR__) . '/src/bootstrap.php';

use AilemNerede\Core\Config;
use AilemNerede\Core\Db;
use AilemNerede\Services\Visits;

$historyDays = (int) Config::get('retention.history_days', 30);
$eventsDays = (int) Config::get('retention.events_days', 90);

$steps = [
    'konum geçmişi' => ['DELETE FROM locations WHERE recorded_at < UTC_TIMESTAMP() - INTERVAL ? DAY LIMIT 50000', [$historyDays]],
    'yolculuklar (konum geçmişiyle aynı süre)' => ['DELETE FROM trips WHERE started_at < UTC_TIMESTAMP() - INTERVAL ? DAY LIMIT 50000', [$historyDays]],
    'süren yolculuk durumu (2 gün hareketsiz)' => ['DELETE FROM trip_progress WHERE updated_at < UTC_TIMESTAMP() - INTERVAL 2 DAY', []],
    'çember akışı' => ['DELETE FROM events WHERE created_at < UTC_TIMESTAMP() - INTERVAL ? DAY LIMIT 50000', [$eventsDays]],
    'kapanmış SOS' => ["DELETE FROM sos_alerts WHERE status <> 'active' AND created_at < UTC_TIMESTAMP() - INTERVAL ? DAY", [$eventsDays]],
    'eski aktif SOS (48 saat)' => ["UPDATE sos_alerts SET status = 'resolved', resolved_at = UTC_TIMESTAMP() WHERE status = 'active' AND created_at < UTC_TIMESTAMP() - INTERVAL 48 HOUR", []],
    'süresi dolmuş oturumlar' => ['DELETE FROM sessions WHERE expires_at < UTC_TIMESTAMP()', []],
    'süresi dolmuş yönetici oturumları' => ['DELETE FROM admin_sessions WHERE expires_at < UTC_TIMESTAMP()', []],
    'yönetim işlem günlüğü (730 gün)' => ['DELETE FROM admin_audit WHERE created_at < UTC_TIMESTAMP() - INTERVAL 730 DAY LIMIT 50000', []],
    'şifre sıfırlama kodları' => ['DELETE FROM password_resets WHERE expires_at < UTC_TIMESTAMP() - INTERVAL 1 DAY', []],
    'e-posta değiştirme kodları' => ['DELETE FROM email_changes WHERE expires_at < UTC_TIMESTAMP() - INTERVAL 1 DAY', []],
    'hız sınırı kayıtları' => ['DELETE FROM rate_limits WHERE window_start < UNIX_TIMESTAMP() - 172800', []],
    'ziyaret tuzları (bugünden eski)' => ['DELETE FROM visit_salts WHERE day < ?', [Visits::today()]],
    'site ziyaretleri (400 gün)' => ['DELETE FROM visits WHERE day < UTC_DATE() - INTERVAL 400 DAY LIMIT 50000', []],
    'günlük aktiflik (400 gün)' => ['DELETE FROM user_activity_days WHERE day < UTC_DATE() - INTERVAL 400 DAY LIMIT 50000', []],
    'süresi dolmuş davet kodları' => ['UPDATE circles SET invite_code = NULL WHERE invite_expires_at < UTC_TIMESTAMP() - INTERVAL 30 DAY', []],
];

foreach ($steps as $label => [$sql, $params]) {
    $total = 0;
    do {
        $n = Db::run($sql, $params)->rowCount();
        $total += $n;
    } while (str_contains($sql, 'LIMIT 50000') && $n === 50000);
    echo date('c') . " $label: $total kayıt\n";
}

// Yönetim panelindeki "temizlik görevi çalışmıyor" uyarısı için
Db::run("REPLACE INTO system_state (k, v, updated_at) VALUES ('cron.temizlik', 'tamam', UTC_TIMESTAMP())");
