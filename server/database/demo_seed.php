<?php
declare(strict_types=1);

// App Store / Play incelemesi için demo verisi: Alex (çember yöneticisi), Emma ve Leo,
// "Demo Family" çemberi, İstanbul'da Home / School / Work yerleri, konumlar, pil ve
// Emma ile Leo'nun son 24 saatlik konum geçmişi.
//
// Kullanım (public_html dizininden; şifre depoya ve kabuk geçmişine YAZILMAZ, yalnızca ortam değişkeniyle verilir):
//   read -rs AN_DEMO_PASSWORD; export AN_DEMO_PASSWORD; php database/demo_seed.php
//
// Mağaza incelemesine GÖNDERMEDEN ÖNCE çalıştırın, inceleme sürerken değil (docs/MAGAZA.md).
//
// Tekrar çalıştırılabilir: eksik olanı kurar, bozulanı onarır. İncelemeci Alex'i silip yeniden
// oluşturduysa yeni hesap çembere yönetici olarak yeniden bağlanır. Emma ve Leo'nun konum geçmişi
// her çalıştırmada "şimdi" biten 24 saat olarak yeniden üretilir; bildirim (push) gönderilmez.
// Akış (varış/ayrılış) olayları ise kimliğini korur: önceki çalıştırmadan 6 saat içinde yeniden
// çalıştırılırsa aynı olaylar tutulur (yalnızca zamanları yeni geçmişe kaydırılır), yeni olay
// kimliği oluşmaz; uygulama da yeni yerel bildirim göstermez. Daha uzun aradan sonra eski olaylar
// silinir ve yenileri zamana göre artan sırayla eklenir (yeni kimlikler, çember üyelerinde yeni
// olay olarak görünebilir). Yalnızca demo hesaplarının "Demo Family" çemberine dokunulur.

// Yalnızca komut satırından çalışır; web isteğine 404
if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

$sifre = (string) getenv('AN_DEMO_PASSWORD');
if (strlen($sifre) < 8) {
    fwrite(STDERR, "AN_DEMO_PASSWORD ortam değişkeni gerekli (en az 8 karakter). Örnek:\n  read -rs AN_DEMO_PASSWORD; export AN_DEMO_PASSWORD; php database/demo_seed.php\n");
    exit(1);
}

require dirname(__DIR__) . '/src/bootstrap.php';

use AilemNerede\Controllers\AuthController;
use AilemNerede\Core\Db;
use AilemNerede\Services\Accounts;
use AilemNerede\Services\Circles;

const DEMO_CEMBER = 'Demo Family';
const DEMO_KULLANICILAR = [
    'alex' => ['email' => 'review@ailemnerede.balkay.net', 'name' => 'Alex', 'color' => '#0E7C7B'],
    'emma' => ['email' => 'review.emma@ailemnerede.balkay.net', 'name' => 'Emma', 'color' => '#E84393'],
    'leo' => ['email' => 'review.leo@ailemnerede.balkay.net', 'name' => 'Leo', 'color' => '#F5A623'],
];
// İstanbul: Moda (ev), Kadıköy (okul), Levent (iş)
// Tekrar çalıştırmada mevcut akış olayının korunacağı en büyük zaman farkı (saniye)
const DEMO_OLAY_TOLERANS = 6 * 3600;
const DEMO_YERLER = [
    'Home' => ['icon' => 'home', 'lat' => 40.98450, 'lng' => 29.02700],
    'School' => ['icon' => 'school', 'lat' => 40.99100, 'lng' => 29.03650],
    'Work' => ['icon' => 'work', 'lat' => 41.07950, 'lng' => 29.01100],
];

/** Yavaşça değişen pil (cron/demo_tazele.php ile aynı formül): %40-90, yükselirken şarjda */
function demoPil(int $ts, int $faz): array
{
    $a = 2 * M_PI * (($ts / 43200) + $faz / 10);
    return [(int) round(65 + 25 * sin($a)), cos($a) > 0];
}

$yapilan = [];
$log = static function (string $s) use (&$yapilan): void {
    $yapilan[] = $s;
};

Db::transaction(static function () use ($sifre, $log): void {
    // 1) Kullanıcılar
    $ids = [];
    foreach (DEMO_KULLANICILAR as $k => $u) {
        $row = Db::one('SELECT id, password_hash, suspended_at FROM users WHERE email = ?', [$u['email']]);
        if ($row === null) {
            $hash = password_hash($k === 'alex' ? $sifre : bin2hex(random_bytes(32)), PASSWORD_DEFAULT);
            $ids[$k] = Db::insert('users', [
                'email' => $u['email'],
                'password_hash' => $hash,
                'name' => $u['name'],
                'avatar_color' => $u['color'],
                'age_group' => 'adult',
            ]);
            $log("{$u['name']} oluşturuldu ({$u['email']})");
        } else {
            $ids[$k] = (int) $row['id'];
            Db::run('UPDATE users SET name = ?, suspended_at = NULL WHERE id = ?', [$u['name'], $ids[$k]]);
            if ($k === 'alex' && !password_verify($sifre, (string) $row['password_hash'])) {
                Db::run('UPDATE users SET password_hash = ? WHERE id = ?', [password_hash($sifre, PASSWORD_DEFAULT), $ids[$k]]);
                $log('Alex şifresi AN_DEMO_PASSWORD ile güncellendi');
            }
            if ($row['suspended_at'] !== null) {
                $log("{$u['name']} askıdan çıkarıldı");
            }
        }
        // Sütun yoksa (migration eksik) hata vermez
        Accounts::setLang($ids[$k], 'en');

        // Kayıttaki zorunlu rızalar; yolculuk özeti açıkça "hayır" (engelleyen soru penceresi çıkmasın),
        // yurt dışı bildirim aktarımı verilmez. Daha önce karar verilmişse dokunulmaz.
        foreach (['kvkk_notice' => 1, 'location' => 1, 'trip_summary' => 0, 'push_abroad' => 0] as $tip => $deger) {
            if (AuthController::consentState($ids[$k], $tip) === null) {
                Db::insert('consents', [
                    'user_id' => $ids[$k],
                    'type' => $tip,
                    'version' => AuthController::CONSENT_VERSION,
                    'granted' => $deger,
                    'ip' => null,
                ]);
            }
        }
    }

    // 2) Çember: demo kullanıcılarından birinin üye olduğu "Demo Family" (Alex silinmiş olsa da Emma/Leo üzerinden bulunur)
    $cid = Db::value(
        'SELECT c.id FROM circles c JOIN circle_members cm ON cm.circle_id = c.id
          WHERE c.name = ? AND cm.user_id IN (?, ?, ?)
          GROUP BY c.id ORDER BY COUNT(*) DESC, c.id LIMIT 1',
        [DEMO_CEMBER, $ids['alex'], $ids['emma'], $ids['leo']]
    );
    if ($cid === null) {
        $cid = Db::insert('circles', ['name' => DEMO_CEMBER, 'created_by' => $ids['alex']]);
        Circles::newInvite($cid);
        $log('"' . DEMO_CEMBER . '" çemberi oluşturuldu');
    }
    $cid = (int) $cid;
    foreach (['alex' => 'admin', 'emma' => 'member', 'leo' => 'member'] as $k => $rol) {
        $var = Db::value('SELECT role FROM circle_members WHERE circle_id = ? AND user_id = ?', [$cid, $ids[$k]]);
        Db::run(
            'INSERT INTO circle_members (circle_id, user_id, role, sharing_enabled) VALUES (?, ?, ?, 1)
             ON DUPLICATE KEY UPDATE role = VALUES(role), sharing_enabled = 1',
            [$cid, $ids[$k], $rol]
        );
        if ($var === null) {
            $log(DEMO_KULLANICILAR[$k]['name'] . " çembere eklendi ($rol)");
        }
    }

    // 3) Yerler
    $yer = [];
    foreach (DEMO_YERLER as $ad => $p) {
        $pid = Db::value('SELECT id FROM places WHERE circle_id = ? AND name = ? ORDER BY id LIMIT 1', [$cid, $ad]);
        if ($pid === null) {
            $pid = Db::insert('places', [
                'circle_id' => $cid, 'name' => $ad, 'icon' => $p['icon'],
                'lat' => $p['lat'], 'lng' => $p['lng'], 'radius_m' => 150, 'created_by' => $ids['alex'],
            ]);
            $log("$ad yeri eklendi");
        } else {
            Db::run('UPDATE places SET icon = ?, lat = ?, lng = ?, radius_m = 150 WHERE id = ?', [$p['icon'], $p['lat'], $p['lng'], $pid]);
        }
        $yer[$ad] = ['id' => (int) $pid] + $p;
    }

    // 4) Emma ve Leo: son 24 saatin geçmişi (10 dakikada bir), şimdi biten.
    //    Emma: evde, 7 saat önce okula gider. Leo: evde, işe gider, 2 saat önce eve döner.
    $simdi = time();
    $planlar = [
        'emma' => [[-86400, 'Home'], [-25200, 'Home'], [-23400, 'School'], [0, 'School']],
        'leo' => [[-86400, 'Home'], [-36000, 'Home'], [-34200, 'Work'], [-7200, 'Work'], [-5400, 'Home'], [0, 'Home']],
    ];
    $faz = ['emma' => 0, 'leo' => 4];
    $planOlaylar = [];
    foreach ($planlar as $k => $plan) {
        $uid = $ids[$k];
        Db::run('DELETE FROM locations WHERE user_id = ?', [$uid]);
        Db::run('DELETE FROM trip_progress WHERE user_id = ?', [$uid]);
        $satirlar = [];
        $params = [];
        $son = null;
        for ($t = -86400; $t <= 0; $t += 600) {
            // Plan parçasını bul ve iki yer arasında doğrusal ilerle
            $i = 0;
            while ($i < count($plan) - 2 && $plan[$i + 1][0] < $t) {
                $i++;
            }
            [$t0, $a] = $plan[$i];
            [$t1, $b] = $plan[$i + 1];
            $f = $t1 > $t0 ? max(0.0, min(1.0, ($t - $t0) / ($t1 - $t0))) : 1.0;
            $hareket = $a !== $b && $f > 0 && $f < 1;
            // Durağanken birkaç metrelik doğal sapma
            $sapma = $hareket ? 0.0 : 0.00012;
            $lat = $yer[$a]['lat'] + ($yer[$b]['lat'] - $yer[$a]['lat']) * $f + (mt_rand(-100, 100) / 100) * $sapma;
            $lng = $yer[$a]['lng'] + ($yer[$b]['lng'] - $yer[$a]['lng']) * $f + (mt_rand(-100, 100) / 100) * $sapma;
            $ts = $simdi + $t;
            [$pil, $sarj] = demoPil($ts, $faz[$k]);
            $kayit = gmdate('Y-m-d H:i:s', $ts) . '.000';
            $acc = $hareket ? 15.0 : (float) mt_rand(8, 25);
            $hiz = $hareket ? 8.0 : 0.0;
            $satirlar[] = '(?, ?, ?, ?, ?, ?, ?, ?)';
            array_push($params, $uid, $lat, $lng, $acc, $hiz, $pil, (int) $sarj, $kayit);
            $son = [$lat, $lng, $acc, $pil, (int) $sarj, $kayit, $b];
        }
        Db::run(
            'INSERT INTO locations (user_id, lat, lng, accuracy, speed, battery, charging, recorded_at) VALUES ' . implode(', ', $satirlar),
            $params
        );
        Db::run(
            'INSERT INTO last_locations (user_id, lat, lng, accuracy, speed, heading, battery, charging, battery_low_notified, recorded_at)
             VALUES (?, ?, ?, ?, 0, NULL, ?, ?, 0, ?)
             ON DUPLICATE KEY UPDATE lat = VALUES(lat), lng = VALUES(lng), accuracy = VALUES(accuracy), speed = 0,
                heading = NULL, battery = VALUES(battery), charging = VALUES(charging), battery_low_notified = 0,
                recorded_at = VALUES(recorded_at)',
            [$uid, $son[0], $son[1], $son[2], $son[3], $son[4], $son[5]]
        );
        // Şu an bulunduğu yer (haritada "School" / "Home"); geçiş bildirimi üretmeden doğrudan yazılır
        foreach ($yer as $ad => $p) {
            Db::run(
                'INSERT INTO place_presence (place_id, user_id, inside, changed_at) VALUES (?, ?, ?, UTC_TIMESTAMP())
                 ON DUPLICATE KEY UPDATE inside = VALUES(inside)',
                [$p['id'], $uid, $ad === $son[6] ? 1 : 0]
            );
        }
        // Akış (Activity) için planlanan varış/ayrılış olayları; aşağıda (5) tüm kullanıcılar için birlikte yazılır
        for ($i = 1; $i < count($plan); $i++) {
            [$tOnce, $once] = $plan[$i - 1];
            [$tSonra, $sonra] = $plan[$i];
            if ($once === $sonra) {
                continue;
            }
            foreach ([['leave', $once, $tOnce], ['arrive', $sonra, $tSonra]] as [$tip, $ad, $t]) {
                $planOlaylar[] = ['uid' => $uid, 'name' => DEMO_KULLANICILAR[$k]['name'], 'tip' => $tip, 'ad' => $ad, 'ts' => $simdi + $t];
            }
        }
        $log(DEMO_KULLANICILAR[$k]['name'] . ': ' . count($satirlar) . " konum noktası (son 24 saat), şu an {$son[6]}, pil %{$son[3]}");
    }

    // 5) Akış olayları: tekrar çalıştırmada yeni olay kimliği üretmez (uygulama son kimlikten sonraki olayları
    //    yerel bildirim olarak gösterir). Planlanan her olay için aynı kullanıcı, tür ve yerde, planlanan
    //    zamana DEMO_OLAY_TOLERANS içinde mevcut bir olay aranır: bulunursa kimliği korunur, yalnızca zamanı
    //    yeni geçmişe kaydırılır. Bulunamayanlar zamana göre artan sırada eklenir (akış id DESC sıralı, kronolojik
    //    kalır); eşleşmeyen eski demo varış/ayrılış olayları silinir. Events::emit kullanılmaz: bildirim yok.
    usort($planOlaylar, static fn (array $a, array $b): int => [$a['ts'], $a['uid']] <=> [$b['ts'], $b['uid']]);
    $korunan = [];
    $eksik = [];
    foreach ($planOlaylar as $o) {
        $an = gmdate('Y-m-d H:i:s', $o['ts']);
        $haric = $korunan === [] ? '' : ' AND id NOT IN (' . implode(', ', array_fill(0, count($korunan), '?')) . ')';
        $id = Db::value(
            "SELECT id FROM events WHERE circle_id = ? AND actor_id = ? AND type = ? AND place_id = ?
                AND created_at BETWEEN ? AND ?$haric
              ORDER BY ABS(TIMESTAMPDIFF(SECOND, created_at, ?)), id LIMIT 1",
            array_merge(
                [$cid, $o['uid'], $o['tip'], $yer[$o['ad']]['id'], gmdate('Y-m-d H:i:s', $o['ts'] - DEMO_OLAY_TOLERANS), gmdate('Y-m-d H:i:s', $o['ts'] + DEMO_OLAY_TOLERANS)],
                $korunan,
                [$an]
            )
        );
        $veri = json_encode(['name' => $o['name'], 'place_name' => $o['ad'], 'at' => Circles::iso($an)]);
        if ($id !== null) {
            $korunan[] = (int) $id;
            Db::run('UPDATE events SET created_at = ?, data = ? WHERE id = ?', [$an, $veri, $id]);
        } else {
            $eksik[] = ['circle_id' => $cid, 'actor_id' => $o['uid'], 'type' => $o['tip'], 'place_id' => $yer[$o['ad']]['id'], 'data' => $veri, 'created_at' => $an];
        }
    }
    $tutulacak = $korunan;
    foreach ($eksik as $e) {
        $tutulacak[] = Db::insert('events', $e);
    }
    $uids = array_values(array_unique(array_column($planOlaylar, 'uid')));
    $silinen = Db::run(
        "DELETE FROM events WHERE circle_id = ? AND type IN ('arrive', 'leave')
            AND actor_id IN (" . implode(', ', array_fill(0, count($uids), '?')) . ')
            AND id NOT IN (' . implode(', ', array_fill(0, count($tutulacak), '?')) . ')',
        array_merge([$cid], $uids, $tutulacak)
    )->rowCount();
    $log('Akış: ' . count($korunan) . ' olay korundu, ' . count($eksik) . ' olay eklendi, ' . $silinen . ' eski olay silindi');

    // 6) Alex: hiç konumu yoksa işte başlar (gerçek cihaz konum gönderince yerini o alır)
    if (Db::value('SELECT 1 FROM last_locations WHERE user_id = ?', [$ids['alex']]) === null) {
        $kayit = gmdate('Y-m-d H:i:s') . '.000';
        $w = $yer['Work'];
        Db::run(
            'INSERT INTO locations (user_id, lat, lng, accuracy, battery, charging, recorded_at) VALUES (?, ?, ?, 12, 82, 0, ?)',
            [$ids['alex'], $w['lat'], $w['lng'], $kayit]
        );
        Db::run(
            'INSERT INTO last_locations (user_id, lat, lng, accuracy, battery, charging, recorded_at) VALUES (?, ?, ?, 12, 82, 0, ?)',
            [$ids['alex'], $w['lat'], $w['lng'], $kayit]
        );
        $log('Alex için başlangıç konumu (Work) yazıldı');
    }
    $log("Çember #$cid: Alex (yönetici), Emma, Leo; yerler: " . implode(', ', array_keys($yer)));
});

foreach ($yapilan as $s) {
    echo "→ $s\n";
}
echo "Demo verisi hazır.\n";
