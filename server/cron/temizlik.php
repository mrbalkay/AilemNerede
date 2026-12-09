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
use AilemNerede\Services\Events;
use AilemNerede\Services\Kaza;
use AilemNerede\Services\Plans;
use AilemNerede\Services\Visits;

$historyDays = Plans::freeHistoryDays();
// Pro çembere üye olanların geçmişi daha uzun saklanır; en uzun süreden eskisi herkes için silinir
$proDays = max(Plans::PRO_HISTORY_DAYS, $historyDays);
$proUsers = 'SELECT m.user_id FROM circle_members m WHERE m.circle_id IN (' . Plans::proCircleSql() . ')';
$eventsDays = (int) Config::get('retention.events_days', 90);
// Afet modu akış kayıtları ("🆘 {ad} yardım istiyor" gibi): sağlık verisi sayılabilir, 30 gün
$afetTurleri = array_values(array_filter(Events::TYPES, static fn (string $t): bool => str_starts_with($t, 'afet_')));
$afetYer = implode(', ', array_fill(0, count($afetTurleri), '?'));

$steps = [
    'konum geçmişi (en uzun süre)' => ['DELETE FROM locations WHERE recorded_at < UTC_TIMESTAMP() - INTERVAL ? DAY LIMIT 50000', [$proDays]],
    'konum geçmişi (Pro olmayanlar)' => ["DELETE FROM locations WHERE recorded_at < UTC_TIMESTAMP() - INTERVAL ? DAY AND user_id NOT IN ($proUsers) LIMIT 50000", [$historyDays]],
    'yolculuklar (en uzun süre)' => ['DELETE FROM trips WHERE started_at < UTC_TIMESTAMP() - INTERVAL ? DAY LIMIT 50000', [$proDays]],
    'yolculuklar (Pro olmayanlar)' => ["DELETE FROM trips WHERE started_at < UTC_TIMESTAMP() - INTERVAL ? DAY AND user_id NOT IN ($proUsers) LIMIT 50000", [$historyDays]],
    // Kaza algılama kayıtları (zaman, konum, tepe g, hız, tetik): 90 gün; sunucunun kaydı aldığı ana göre
    'kaza kayıtları (' . Kaza::SAKLAMA_GUN . ' gün)' => ['DELETE FROM crash_events WHERE created_at < UTC_TIMESTAMP() - INTERVAL ? DAY LIMIT 50000', [Kaza::SAKLAMA_GUN]],
    'sigorta talepleri (2 yıl)' => ['DELETE FROM insurance_requests WHERE created_at < UTC_TIMESTAMP() - INTERVAL 730 DAY LIMIT 50000', []],
    'süren yolculuk durumu (2 gün hareketsiz)' => ['DELETE FROM trip_progress WHERE updated_at < UTC_TIMESTAMP() - INTERVAL 2 DAY', []],
    'çember akışı' => ['DELETE FROM events WHERE created_at < UTC_TIMESTAMP() - INTERVAL ? DAY LIMIT 50000', [$eventsDays]],
    'kapanmış SOS' => ["DELETE FROM sos_alerts WHERE status <> 'active' AND created_at < UTC_TIMESTAMP() - INTERVAL ? DAY", [$eventsDays]],
    'eski aktif SOS (48 saat)' => ["UPDATE sos_alerts SET status = 'resolved', resolved_at = UTC_TIMESTAMP() WHERE status = 'active' AND created_at < UTC_TIMESTAMP() - INTERVAL 48 HOUR", []],
    // Afet modu: yanıtlar ("Yardım lazım", not, yanıt anındaki konum) sağlık verisi sayılabilir; kontrolle birlikte silinir (cascade)
    'afet kontrolleri ve yanıtları (30 gün)' => ['DELETE FROM disaster_checks WHERE created_at < UTC_TIMESTAMP() - INTERVAL 30 DAY LIMIT 50000', []],
    // Akıştaki afet olayları da (kimin yardım istediği ya da iyi olduğu) çember akışının genel süresini beklemez
    'afet modu akış kayıtları (30 gün)' => ["DELETE FROM events WHERE type IN ($afetYer) AND created_at < UTC_TIMESTAMP() - INTERVAL 30 DAY LIMIT 50000", $afetTurleri],
    'depremler (90 gün, kontrole bağlı olmayan)' => ['DELETE FROM earthquakes WHERE occurred_at < UTC_TIMESTAMP() - INTERVAL 90 DAY AND id NOT IN (SELECT earthquake_id FROM (SELECT DISTINCT earthquake_id FROM disaster_checks WHERE earthquake_id IS NOT NULL) x) LIMIT 50000', []],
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
