<?php
declare(strict_types=1);

// İnceleme demo verisi testi: database/demo_seed.php (iki kez, tekrar çalıştırılabilirlik) ve
// cron/demo_tazele.php. Demo dışı kullanıcı ve aynı adlı ("Demo Family") demo dışı çembere dokunulmadığını da denetler.
//   AN_DB_HOST=127.0.0.1 AN_DB_USER=an AN_DB_PASS=an php tests/demo_test.php
// AN_DEMO_TEST_DB verilmezse geçici ailemnerede_demo_test veritabanını kurar ve sonunda siler
// (kullanıcının CREATE/DROP DATABASE yetkisi gerekir).
// AN_DEMO_TEST_DB verilirse VAR OLAN o veritabanını kullanır: CREATE/DROP DATABASE yapmaz, migration'ları
// uygular ve tablolarının içeriğini boşaltır (schema_migrations ve feature_flags hariç). Yanlışlıkla gerçek veritabanı
// boşaltılmasın diye adında "test" geçmelidir.
//   AN_DEMO_TEST_DB=ailemnerede_test AN_DB_HOST=127.0.0.1 AN_DB_USER=an AN_DB_PASS=an php tests/demo_test.php

$ROOT = dirname(__DIR__);
$varOlan = (string) getenv('AN_DEMO_TEST_DB') !== '';
$DB = $varOlan ? (string) getenv('AN_DEMO_TEST_DB') : 'ailemnerede_demo_test';
$host = getenv('AN_DB_HOST') ?: '127.0.0.1';
$port = (int) (getenv('AN_DB_PORT') ?: 3306);
$user = getenv('AN_DB_USER') ?: 'an';
$pass = getenv('AN_DB_PASS') ?: 'an';
if ($varOlan && !str_contains($DB, 'test')) {
    fwrite(STDERR, "AN_DEMO_TEST_DB adında \"test\" geçmeli (tabloları boşaltılır): $DB\n");
    exit(2);
}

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
        echo "  ✗ $label\n    " . json_encode($ctx, JSON_UNESCAPED_UNICODE) . "\n";
    }
}

if ($varOlan) {
    $admin = null;
} else {
    $admin = new PDO("mysql:host=$host;port=$port;charset=utf8mb4", $user, $pass, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
    $admin->exec("DROP DATABASE IF EXISTS `$DB`");
    $admin->exec("CREATE DATABASE `$DB` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci");
}

putenv("AN_DB_NAME=$DB");
putenv("AN_DB_HOST=$host");
putenv("AN_DB_PORT=$port");
putenv("AN_DB_USER=$user");
putenv("AN_DB_PASS=$pass");
putenv('AN_DEMO_PASSWORD');
require "$ROOT/src/bootstrap.php";

use AilemNerede\Core\Db;
use AilemNerede\Services\Accounts;

/** @return array{0:int,1:string} çıkış kodu, çıktı */
function calistir(string $betik, array $env = []): array
{
    global $ROOT;
    $onek = '';
    foreach ($env as $k => $v) {
        $onek .= $k . '=' . escapeshellarg($v) . ' ';
    }
    exec('cd ' . escapeshellarg($ROOT) . ' && ' . $onek . 'php ' . escapeshellarg($betik) . ' 2>&1', $out, $kod);
    return [$kod, implode("\n", $out)];
}

try {
    [$kod, $out] = calistir('database/migrate.php');
    check('migration', $kod === 0, $out);
    if ($varOlan) {
        // Var olan test veritabanı: yalnızca tablo içerikleri boşaltılır
        Db::pdo()->exec('SET FOREIGN_KEY_CHECKS = 0');
        foreach (Db::all('SELECT table_name AS t FROM information_schema.tables WHERE table_schema = DATABASE() AND table_type = \'BASE TABLE\'') as $r) {
            if (!in_array($r['t'], ['schema_migrations', 'feature_flags'], true)) {
                Db::pdo()->exec('TRUNCATE TABLE `' . $r['t'] . '`');
            }
        }
        Db::pdo()->exec('SET FOREIGN_KEY_CHECKS = 1');
    }

    // Demo dışı veri: gerçek bir kullanıcı ve onun da "Demo Family" adlı çemberi. Kurulum ve tazeleme bunlara dokunmamalı.
    $yabanciId = Db::insert('users', ['email' => 'gercek@example.com', 'password_hash' => password_hash('gercek-sifre-1', PASSWORD_DEFAULT), 'name' => 'Gerçek', 'avatar_color' => '#27AE60', 'age_group' => 'adult']);
    $yabanciC = Db::insert('circles', ['name' => 'Demo Family', 'created_by' => $yabanciId]);
    Db::insert('circle_members', ['circle_id' => $yabanciC, 'user_id' => $yabanciId, 'role' => 'admin', 'sharing_enabled' => 1]);
    $yabanciYer = Db::insert('places', ['circle_id' => $yabanciC, 'name' => 'Home', 'icon' => 'home', 'lat' => 39.9, 'lng' => 32.85, 'radius_m' => 100, 'created_by' => $yabanciId]);
    $ykayit = gmdate('Y-m-d H:i:s', time() - 3600) . '.000';
    Db::run('INSERT INTO locations (user_id, lat, lng, accuracy, battery, charging, recorded_at) VALUES (?, 39.9, 32.85, 10, 50, 0, ?), (?, 39.91, 32.86, 10, 49, 0, ?)', [$yabanciId, $ykayit, $yabanciId, $ykayit]);
    Db::run('INSERT INTO last_locations (user_id, lat, lng, accuracy, battery, charging, recorded_at) VALUES (?, 39.91, 32.86, 10, 49, 0, ?)', [$yabanciId, $ykayit]);
    Db::insert('trips', ['user_id' => $yabanciId, 'started_at' => gmdate('Y-m-d H:i:s', time() - 86400 * 3), 'ended_at' => gmdate('Y-m-d H:i:s', time() - 86400 * 3 + 900), 'distance_m' => 4200]);
    Db::insert('subscriptions', ['user_id' => $yabanciId, 'circle_id' => $yabanciC, 'platform' => 'apple', 'product_id' => 'ailemnerede_pro_aylik',
        'original_transaction_id' => 'yabanci-sandbox', 'status' => 'active', 'environment' => 'sandbox', 'expires_at' => gmdate('Y-m-d H:i:s', time() + 3600)]);
    foreach (['arrive', 'leave'] as $tip) {
        Db::insert('events', ['circle_id' => $yabanciC, 'actor_id' => $yabanciId, 'type' => $tip, 'place_id' => $yabanciYer, 'data' => '{"name":"Gerçek","place_name":"Home"}', 'created_at' => gmdate('Y-m-d H:i:s', time() - 1800)]);
    }
    $yabanciDurum = static fn () => [
        'user' => Db::one('SELECT email, name, password_hash, suspended_at, age_group FROM users WHERE id = ?', [$yabanciId]),
        'circle' => Db::one('SELECT name, created_by FROM circles WHERE id = ?', [$yabanciC]),
        'members' => Db::all('SELECT user_id, role, sharing_enabled FROM circle_members WHERE circle_id = ? ORDER BY user_id', [$yabanciC]),
        'places' => Db::all('SELECT id, name, lat, lng, radius_m FROM places WHERE circle_id = ? ORDER BY id', [$yabanciC]),
        'locations' => Db::all('SELECT id, lat, lng, recorded_at FROM locations WHERE user_id = ? ORDER BY id', [$yabanciId]),
        'last' => Db::one('SELECT lat, lng, battery, recorded_at FROM last_locations WHERE user_id = ?', [$yabanciId]),
        'events' => Db::all('SELECT id, type, place_id, data, created_at FROM events WHERE circle_id = ? ORDER BY id', [$yabanciC]),
        'consents' => (int) Db::value('SELECT COUNT(*) FROM consents WHERE user_id = ?', [$yabanciId]),
        'trips' => Db::all('SELECT id, started_at, distance_m FROM trips WHERE user_id = ? ORDER BY id', [$yabanciId]),
        'subscriptions' => Db::all('SELECT id, status, environment FROM subscriptions WHERE user_id = ? ORDER BY id', [$yabanciId]),
    ];
    $yabanciIlk = $yabanciDurum();

    echo "Demo hesapları yokken\n";
    [$kod, $out] = calistir('cron/demo_tazele.php');
    check('demo_tazele sessizce çıkar', $kod === 0 && trim($out) === '', $out);
    [$kod, $out] = calistir('database/demo_seed.php');
    check('şifresiz kurulum reddedilir', $kod === 1 && str_contains($out, 'AN_DEMO_PASSWORD') && Db::value('SELECT COUNT(*) FROM users') === 1, $out);

    $sifre = 'demo-test-' . bin2hex(random_bytes(6));
    $env = ['AN_DEMO_PASSWORD' => $sifre];

    echo "Kurulum (iki kez)\n";
    [$kod, $out1] = calistir('database/demo_seed.php', $env);
    check('ilk kurulum', $kod === 0 && str_contains($out1, 'Demo verisi hazır.'), $out1);
    $sayilar = static fn () => [
        'users' => (int) Db::value('SELECT COUNT(*) FROM users'),
        'circles' => (int) Db::value('SELECT COUNT(*) FROM circles'),
        'members' => (int) Db::value('SELECT COUNT(*) FROM circle_members'),
        'places' => (int) Db::value('SELECT COUNT(*) FROM places'),
        'consents' => (int) Db::value('SELECT COUNT(*) FROM consents'),
        'events' => (int) Db::value('SELECT COUNT(*) FROM events'),
        'locations' => (int) Db::value('SELECT COUNT(*) FROM locations'),
        'trips' => (int) Db::value('SELECT COUNT(*) FROM trips'),
    ];
    $ilk = $sayilar();
    $demoOlaylar = static fn () => Db::all("SELECT id, actor_id, type, place_id, created_at FROM events WHERE circle_id <> ? AND type IN ('arrive','leave') ORDER BY id", [$yabanciC]);
    $olaylar1 = $demoOlaylar();
    sleep(2);
    [$kod, $out2] = calistir('database/demo_seed.php', $env);
    $ikinci = $sayilar();
    $olaylar2 = $demoOlaylar();
    check('ikinci kurulum olay kimliklerini korur (yeni olay yok)', array_column($olaylar1, 'id') === array_column($olaylar2, 'id') && str_contains($out2, 'olay eklendi') && str_contains($out2, ', 0 olay eklendi'), [$olaylar1, $olaylar2, $out2]);
    $kronolojik = static function (array $ol): bool {
        $zaman = array_column($ol, 'created_at');
        $sirali = $zaman;
        sort($sirali);
        return $zaman === $sirali;
    };
    check('olaylar kimlik sırasıyla kronolojik (akış id DESC)', count($olaylar1) >= 6 && $kronolojik($olaylar1) && $kronolojik($olaylar2), $olaylar2);
    check('korunan olayların zamanı yeni geçmişe kaydırılır', strtotime(end($olaylar2)['created_at'] . ' UTC') >= strtotime(end($olaylar1)['created_at'] . ' UTC'), [end($olaylar1), end($olaylar2)]);

    // 6 saatten eski olaylar (ör. önceki gün kurulum): silinir, yenileri artan sırayla eklenir
    Db::run("UPDATE events SET created_at = created_at - INTERVAL 7 HOUR WHERE circle_id <> ? AND type IN ('arrive','leave')", [$yabanciC]);
    [$kod, $out3] = calistir('database/demo_seed.php', $env);
    $olaylar3 = $demoOlaylar();
    check('eski olaylar yenilenir, sayı aynı, sıra kronolojik', $kod === 0 && count($olaylar3) === count($olaylar2) && min(array_column($olaylar3, 'id')) > max(array_column($olaylar2, 'id')) && $kronolojik($olaylar3), [$olaylar3, $out3]);
    check('yenilenmiş olaylar ikinci çalıştırmada korunur', (static function () use ($env, $demoOlaylar, $olaylar3): bool {
        [$k] = calistir('database/demo_seed.php', $env);
        return $k === 0 && array_column($demoOlaylar(), 'id') === array_column($olaylar3, 'id');
    })());
    $ikinci = $sayilar();
    check('ikinci kurulum aynı sayıda kayıt bırakır', $kod === 0 && $ilk === $ikinci, [$ilk, $ikinci, $out2]);
    check('ikinci kurulum yeni hesap/çember oluşturmaz', !str_contains($out2, 'oluşturuldu'), $out2);

    $u = [];
    foreach (['alex' => 'review@ailemnerede.balkay.net', 'emma' => 'review.emma@ailemnerede.balkay.net', 'leo' => 'review.leo@ailemnerede.balkay.net'] as $k => $e) {
        $u[$k] = Db::one('SELECT * FROM users WHERE email = ?', [$e]);
    }
    check('üç kullanıcı, dil İngilizce', $u['alex'] && $u['emma'] && $u['leo'] && $u['alex']['lang'] === 'en' && $u['emma']['lang'] === 'en' && $u['leo']['lang'] === 'en', $u);
    check('Alex şifresi ortamdan; Emma/Leo bu şifreyle giremez', password_verify($sifre, $u['alex']['password_hash']) && !password_verify($sifre, $u['emma']['password_hash']) && !password_verify($sifre, $u['leo']['password_hash']));
    $riza = Db::all('SELECT type, granted FROM consents WHERE user_id = ? ORDER BY type', [$u['alex']['id']]);
    check('rızalar: KVKK + konum evet, yolculuk özeti ve yurt dışı bildirim hayır', array_column($riza, 'granted', 'type') == ['kvkk_notice' => 1, 'location' => 1, 'push_abroad' => 0, 'trip_summary' => 0], $riza);
    // Pro'nun sürüş raporu incelemede boş görünmesin: Emma ve Leo yolculuk özetini (güncel rıza metniyle) paylaşır
    foreach (['emma', 'leo'] as $k) {
        check("$k: yolculuk özeti paylaşılıyor (güncel rıza)", \AilemNerede\Services\Circles::hizGorunur((int) $u[$k]['id']));
        $y = Db::one('SELECT COUNT(*) n, MIN(started_at) a, MAX(started_at) b, MIN(distance_m) d FROM trips WHERE user_id = ?', [$u[$k]['id']]);
        check("$k: örnek yolculuklar (son 3 hafta, 7 günden eskiler de var, 30 günlük saklamadan genç)", (int) $y['n'] >= 8
            && strtotime($y['a'] . ' UTC') < time() - 8 * 86400 && strtotime($y['a'] . ' UTC') > time() - 25 * 86400
            && strtotime($y['b'] . ' UTC') > time() - 86400 && (int) $y['d'] > 1000, $y);
    }
    check('yolculuk bitişi başlangıcından sonra ve İstanbul\'da', (int) Db::value(
        'SELECT COUNT(*) FROM trips WHERE user_id IN (?, ?) AND (ended_at <= started_at OR start_lat NOT BETWEEN 40.8 AND 41.3 OR end_lng NOT BETWEEN 28.6 AND 29.4 OR max_speed_kmh < avg_speed_kmh)',
        [$u['emma']['id'], $u['leo']['id']]
    ) === 0);
    check('Alex\'e örnek yolculuk yazılmaz (gerçek cihazı yazar)', (int) Db::value('SELECT COUNT(*) FROM trips WHERE user_id = ?', [$u['alex']['id']]) === 0);

    $c = Db::one("SELECT * FROM circles WHERE name = 'Demo Family' AND id <> ?", [$yabanciC]);
    check('demo çemberi ayrı oluşturuldu', $c !== null, $c);
    $uyeler = Db::all('SELECT user_id, role, sharing_enabled FROM circle_members WHERE circle_id = ? ORDER BY user_id', [$c['id'] ?? 0]);
    check('Demo Family: Alex yönetici, Emma ve Leo üye', array_column($uyeler, 'role', 'user_id') == [$u['alex']['id'] => 'admin', $u['emma']['id'] => 'member', $u['leo']['id'] => 'member'], $uyeler);
    $yerler = Db::all('SELECT name, icon, lat, lng FROM places WHERE circle_id = ? ORDER BY name', [$c['id'] ?? 0]);
    check('yerler: Home, School, Work (İstanbul)', array_column($yerler, 'name') === ['Home', 'School', 'Work'] && array_reduce($yerler, static fn ($ok, $p) => $ok && $p['lat'] > 40.8 && $p['lat'] < 41.3 && $p['lng'] > 28.6 && $p['lng'] < 29.4, true), $yerler);

    foreach (['alex', 'emma', 'leo'] as $k) {
        $ll = Db::one('SELECT battery, recorded_at FROM last_locations WHERE user_id = ?', [$u[$k]['id']]);
        check("$k: son konum ve pil var", $ll !== null && $ll['battery'] !== null && strtotime($ll['recorded_at'] . ' UTC') > time() - 120, $ll);
    }
    foreach (['emma', 'leo'] as $k) {
        $g = Db::one('SELECT COUNT(*) n, MIN(recorded_at) a, MAX(recorded_at) b FROM locations WHERE user_id = ?', [$u[$k]['id']]);
        check("$k: 24 saatlik geçmiş", (int) $g['n'] >= 140 && strtotime($g['a'] . ' UTC') <= time() - 86000 && strtotime($g['b'] . ' UTC') >= time() - 120, $g);
    }
    $nerede = static fn (int $uid) => Db::value('SELECT p.name FROM place_presence pp JOIN places p ON p.id = pp.place_id WHERE pp.user_id = ? AND pp.inside = 1', [$uid]);
    check('Emma okulda, Leo evde', $nerede((int) $u['emma']['id']) === 'School' && $nerede((int) $u['leo']['id']) === 'Home');
    check('akışta varış/ayrılış olayları', (int) Db::value("SELECT COUNT(*) FROM events WHERE circle_id = ? AND type IN ('arrive','leave')", [$c['id']]) >= 6);

    echo "Demo çemberindeki sandbox Pro kaydı\n";
    // İnceleme öncesi deneme ya da önceki incelemecinin satın alımı çemberi Pro bırakırsa Paketler'de satın alma
    // düğmeleri görünmez: kurulum demo çemberinin sandbox kayıtlarını siler; canlı (production) kayda dokunmaz
    $abone = static fn (string $txn, string $ortam) => Db::insert('subscriptions', ['user_id' => $u['alex']['id'], 'circle_id' => $c['id'],
        'platform' => 'apple', 'product_id' => 'ailemnerede_pro_yillik', 'original_transaction_id' => $txn, 'status' => 'active',
        'environment' => $ortam, 'expires_at' => gmdate('Y-m-d H:i:s', time() + 3600)]);
    $abone('demo-sandbox', 'sandbox');
    $abone('demo-canli', 'production');
    [$kod, $out] = calistir('database/demo_seed.php', $env);
    $kalan = Db::all('SELECT original_transaction_id t FROM subscriptions WHERE circle_id = ? ORDER BY id', [$c['id']]);
    check('demo çemberinin sandbox aboneliği silinir, canlı kayıt kalır', $kod === 0 && array_column($kalan, 't') === ['demo-canli'] && str_contains($out, 'sandbox'), [$kalan, $out]);
    check('demo dışı çemberin sandbox aboneliğine dokunulmaz', $yabanciDurum() == $yabanciIlk, $yabanciDurum());
    Db::run("DELETE FROM subscriptions WHERE original_transaction_id = 'demo-canli'");

    echo "Tazeleme\n";
    $once = $sayilar();
    $sonOnce = Db::value('SELECT MAX(id) FROM locations');
    sleep(1);
    [$kod, $out] = calistir('cron/demo_tazele.php');
    $sonra = $sayilar();
    check('demo_tazele çalışır', $kod === 0 && substr_count($out, 'konum yenilendi') === 2, $out);
    check('Emma ve Leo için birer yeni nokta; olay yok', $sonra['locations'] === $once['locations'] + 2 && $sonra['events'] === $once['events'], [$once, $sonra]);
    foreach (['emma' => 'School', 'leo' => 'Home'] as $k => $yerAdi) {
        $p = Db::one('SELECT lat, lng FROM places WHERE circle_id = ? AND name = ?', [$c['id'], $yerAdi]);
        $l = Db::one('SELECT ll.*, (SELECT MAX(id) FROM locations WHERE user_id = ll.user_id) son FROM last_locations ll WHERE user_id = ?', [$u[$k]['id']]);
        $d = \AilemNerede\Services\Geo::distance((float) $p['lat'], (float) $p['lng'], (float) $l['lat'], (float) $l['lng']);
        check("$k: taze konum $yerAdi yakınında (≤40 m)", $d <= 40.5 && (int) $l['son'] > (int) $sonOnce && strtotime($l['recorded_at'] . ' UTC') >= time() - 5, [$d, $l]);
    }
    check('tazeleme demo dışı kullanıcıya dokunmaz', $yabanciDurum() == $yabanciIlk, $yabanciDurum());
    check('Alex\'e dokunulmaz', (int) Db::value('SELECT COUNT(*) FROM locations WHERE user_id = ? AND id > ?', [$u['alex']['id'], $sonOnce]) === 0);

    echo "İncelemeci Alex'i silerse\n";
    Accounts::delete((int) $u['alex']['id']);
    check('Alex silindi, çember Emma/Leo ile kaldı', Db::value('SELECT 1 FROM users WHERE id = ?', [$u['alex']['id']]) === null && (int) Db::value('SELECT COUNT(*) FROM circle_members WHERE circle_id = ?', [$c['id']]) === 2);
    [$kod, $out] = calistir('database/demo_seed.php', $env);
    $yeniAlex = Db::one("SELECT id FROM users WHERE email = 'review@ailemnerede.balkay.net'");
    check('yeniden kurulum Alex\'i aynı çembere yönetici olarak bağlar', $kod === 0 && $yeniAlex !== null
        && Db::value('SELECT role FROM circle_members WHERE circle_id = ? AND user_id = ?', [$c['id'], $yeniAlex['id']]) === 'admin'
        && Db::value("SELECT role FROM circle_members WHERE circle_id = ? AND user_id = ?", [$c['id'], $u['emma']['id']]) === 'member'
        && (int) Db::value('SELECT COUNT(*) FROM circles') === 2, $out);
    check('demo dışı kullanıcı ve aynı adlı demo dışı çembere dokunulmadı (kurulum + tazeleme)', $yabanciDurum() == $yabanciIlk, [$yabanciIlk, $yabanciDurum()]);
} finally {
    $admin?->exec("DROP DATABASE IF EXISTS `$DB`");
}

echo "\n$passed başarılı, $failures başarısız\n";
exit($failures === 0 ? 0 : 1);
