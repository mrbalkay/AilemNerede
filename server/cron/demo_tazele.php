<?php
declare(strict_types=1);

// İnceleme demo verisini taze tutar (database/demo_seed.php ile kurulan Emma ve Leo).
// 15 dakikada bir çalıştırın (Hestia > Cron): */15 * * * * php /home/KULLANICI/web/ALANADI/public_html/cron/demo_tazele.php
// Emma ve Leo'ya bulundukları yerin yakınında (en çok 40 m sapma) yeni bir konum noktası ve yavaşça
// değişen pil yazar; böylece haritada eski görünmezler ve "Bugün" geçmişi hep doludur.
// Yer giriş/çıkış değerlendirmesi yapılmaz: hiçbir olay ya da bildirim üretilmez. Silme yapmaz
// (eski noktaları cron/temizlik.php saklama süresine göre siler). Demo hesapları yoksa sessizce çıkar.

// Yalnızca komut satırından çalışır; web isteğine 404
if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

require dirname(__DIR__) . '/src/bootstrap.php';

use AilemNerede\Core\Db;

// database/demo_seed.php ile aynı hesaplar ve pil formülü
const DEMO_UYELER = ['review.emma@ailemnerede.balkay.net' => 0, 'review.leo@ailemnerede.balkay.net' => 4];

function demoPil(int $ts, int $faz): array
{
    $a = 2 * M_PI * (($ts / 43200) + $faz / 10);
    return [(int) round(65 + 25 * sin($a)), cos($a) > 0];
}

$simdi = time();
foreach (DEMO_UYELER as $email => $faz) {
    $uid = Db::value('SELECT id FROM users WHERE email = ?', [$email]);
    if ($uid === null) {
        continue;
    }
    $uid = (int) $uid;
    // Bulunduğu yer (demo kurulumunun yazdığı place_presence); yoksa son konumu
    $merkez = Db::one(
        'SELECT p.lat, p.lng FROM place_presence pp JOIN places p ON p.id = pp.place_id
          WHERE pp.user_id = ? AND pp.inside = 1 ORDER BY pp.changed_at DESC LIMIT 1',
        [$uid]
    ) ?? Db::one('SELECT lat, lng FROM last_locations WHERE user_id = ?', [$uid]);
    if ($merkez === null) {
        continue;
    }
    // En çok 40 m: rastgele yön, 0-40 m uzaklık
    $aci = mt_rand(0, 359) * M_PI / 180;
    $m = mt_rand(0, 400) / 10;
    $lat = (float) $merkez['lat'] + $m * cos($aci) / 111195.0;
    $lng = (float) $merkez['lng'] + $m * sin($aci) / (111195.0 * cos(deg2rad((float) $merkez['lat'])));
    $acc = (float) mt_rand(8, 25);
    [$pil, $sarj] = demoPil($simdi, $faz);
    $kayit = gmdate('Y-m-d H:i:s', $simdi) . '.000';

    Db::transaction(static function () use ($uid, $lat, $lng, $acc, $pil, $sarj, $kayit): void {
        Db::run(
            'INSERT INTO locations (user_id, lat, lng, accuracy, speed, battery, charging, recorded_at) VALUES (?, ?, ?, ?, 0, ?, ?, ?)',
            [$uid, $lat, $lng, $acc, $pil, (int) $sarj, $kayit]
        );
        Db::run(
            'INSERT INTO last_locations (user_id, lat, lng, accuracy, speed, battery, charging, battery_low_notified, recorded_at)
             VALUES (?, ?, ?, ?, 0, ?, ?, 0, ?)
             ON DUPLICATE KEY UPDATE lat = VALUES(lat), lng = VALUES(lng), accuracy = VALUES(accuracy), speed = 0,
                heading = NULL, battery = VALUES(battery), charging = VALUES(charging), recorded_at = VALUES(recorded_at)',
            [$uid, $lat, $lng, $acc, $pil, (int) $sarj, $kayit]
        );
    });
    echo date('c') . " $email: konum yenilendi (pil %$pil)\n";
}
