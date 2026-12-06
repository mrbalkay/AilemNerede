<?php
declare(strict_types=1);

// Düz yerleşim (public_html), kurulum sihirbazı ve yönetim paneli testleri.
// Sunucuyu kendisi kurar: deploy/paketle.sh ile paket üretir, php -S ile başlatır.
//   AN_APP_ENV=test AN_DB_HOST=127.0.0.1 AN_DB_NAME=ailemnerede_test AN_DB_USER=an AN_DB_PASS=an \
//     php tests/yonetim_test.php [test_adi ...]

$ROOT = dirname(__DIR__);
$TMP = sys_get_temp_dir();
$PKG = "$TMP/an-paket";
$WEB = "$TMP/an-web";
$PORT = 8090;
$BASE = "http://127.0.0.1:$PORT";

$passed = 0;
$failures = 0;

function check(string $label, bool $ok, mixed $ctx = null): void
{
    global $failures, $passed;
    if ($ok) {
        $passed++;
        echo "  ✓ $label\n";
        return;
    }
    $failures++;
    echo "  ✗ $label\n";
    if ($ctx !== null) {
        echo '    ' . substr(is_string($ctx) ? $ctx : json_encode($ctx, JSON_UNESCAPED_UNICODE), 0, 800) . "\n";
    }
}

/** HTTP isteği. $jar: çerezleri tutan dizi (istemci başına). @return array{0:int,1:string,2:array<string,string>} */
function http(string $method, string $path, array|string|null $form = null, array $headers = [], ?array &$jar = null): array
{
    global $BASE;
    $ch = curl_init(str_starts_with($path, 'http') ? $path : $BASE . $path);
    $h = [];
    foreach ($headers as $k => $v) {
        $h[] = "$k: $v";
    }
    if ($jar) {
        $h[] = 'Cookie: ' . implode('; ', array_map(fn ($k, $v) => "$k=$v", array_keys($jar), $jar));
    }
    if ($form !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, is_array($form) ? http_build_query($form) : $form);
    }
    $respHeaders = [];
    curl_setopt_array($ch, [
        CURLOPT_CUSTOMREQUEST => $method,
        CURLOPT_HTTPHEADER => $h,
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_TIMEOUT => 30,
        CURLOPT_HEADERFUNCTION => static function ($c, string $line) use (&$respHeaders, &$jar): int {
            if (str_contains($line, ':')) {
                [$k, $v] = array_map('trim', explode(':', $line, 2));
                $lk = strtolower($k);
                if ($lk === 'set-cookie') {
                    $respHeaders['set-cookie'][] = $v;
                    [$pair] = explode(';', $v, 2);
                    [$ck, $cv] = array_map('trim', explode('=', $pair, 2) + [1 => '']);
                    if ($jar !== null || true) {
                        $jar ??= [];
                        if ($cv === '' || stripos($v, 'expires=Thu, 01 Jan 1970') !== false || stripos($v, 'Max-Age=0') !== false) {
                            unset($jar[$ck]);
                        } else {
                            $jar[$ck] = $cv;
                        }
                    }
                } else {
                    $respHeaders[$lk] = $v;
                }
            }
            return strlen($line);
        },
    ]);
    $body = (string) curl_exec($ch);
    $status = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return [$status, $body, $respHeaders];
}

/** JSON API çağrısı (api/v1) */
function api(string $method, string $path, ?array $body = null, ?string $token = null): array
{
    $headers = ['Accept' => 'application/json'];
    if ($body !== null) {
        $headers['Content-Type'] = 'application/json';
    }
    if ($token !== null) {
        $headers['Authorization'] = "Bearer $token";
    }
    [$s, $b] = http($method, '/api/v1' . $path, $body === null ? null : json_encode($body), $headers);
    return [$s, $b === '' ? [] : (json_decode($b, true) ?? ['_raw' => $b])];
}

function db(): PDO
{
    static $pdo = null;
    return $pdo ??= new PDO(
        sprintf('mysql:host=%s;port=%s;dbname=%s;charset=utf8mb4', getenv('AN_DB_HOST') ?: '127.0.0.1', getenv('AN_DB_PORT') ?: '3306', getenv('AN_DB_NAME') ?: 'ailemnerede_test'),
        getenv('AN_DB_USER') ?: 'an',
        getenv('AN_DB_PASS') ?: 'an',
        [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC]
    );
}

/** Paket içinde PHP kodu çalıştırır (bootstrap yüklü). Çıktıyı döndürür. */
function php_in_pkg(string $code): string
{
    global $PKG;
    $file = tempnam(sys_get_temp_dir(), 'an') . '.php';
    file_put_contents($file, "<?php\nrequire '$PKG/public_html/src/bootstrap.php';\n$code\n");
    $out = (string) shell_exec(PHP_BINARY . ' ' . escapeshellarg($file) . ' 2>&1');
    unlink($file);
    return $out;
}

function register_user(string $email, string $name = 'Deneme Kişi'): array
{
    [$s, $r] = api('POST', '/auth/register', [
        'name' => $name, 'email' => $email, 'password' => 'gizli-sifre-1',
        'consents' => ['kvkk_notice' => true, 'location' => true],
    ]);
    return [$s, $r['token'] ?? null, (int) ($r['user']['id'] ?? 0)];
}

// ---------------------------------------------------------------------------
// Paket ve sunucu
// ---------------------------------------------------------------------------
@mkdir($WEB, 0777, true);
file_put_contents("$WEB/index.html", '<!DOCTYPE html><html><head><script src="flutter_bootstrap.js" async></script></head><body></body></html>');
exec('rm -rf ' . escapeshellarg($PKG));
exec('bash ' . escapeshellarg("$ROOT/deploy/paketle.sh") . ' ' . escapeshellarg($PKG) . ' ' . escapeshellarg($WEB) . ' 2>&1', $out, $code);
if ($code !== 0 || !is_file("$PKG/public_html/index.php")) {
    echo "Paket üretilemedi:\n" . implode("\n", $out) . "\n";
    exit(1);
}
$server = proc_open(
    [PHP_BINARY, '-S', "127.0.0.1:$PORT", '-t', "$PKG/public_html", "$PKG/public_html/index.php"],
    [0 => ['pipe', 'r'], 1 => ['file', "$TMP/an-paket-sunucu.log", 'w'], 2 => ['file', "$TMP/an-paket-sunucu.log", 'a']],
    $pipes
);
register_shutdown_function(static function () use ($server) {
    proc_terminate($server);
});
for ($i = 0; $i < 40; $i++) {
    if (@fsockopen('127.0.0.1', $PORT)) {
        break;
    }
    usleep(100000);
}

// ---------------------------------------------------------------------------
// Testler
// ---------------------------------------------------------------------------
$tests = [];

$tests['ozel_klasorler_cikti_vermez'] = static function (): void {
    foreach (['/src/bootstrap.php', '/src/Core/Db.php', '/src/Site/Pages/index.php', '/src/Site/Pages/kvkk.php', '/config/config.example.php', '/database/migrations/001_temel.php', '/database/migrate.php', '/cron/temizlik.php'] as $p) {
        [$s, $b] = http('GET', $p);
        check("$p içerik vermez", in_array($s, [403, 404], true) || trim($b) === '', [$s, substr($b, 0, 200)]);
    }
};

$tests['migrator_idempotent'] = static function (): void {
    global $PKG;
    $pdo = db();
    $pdo->exec('SET FOREIGN_KEY_CHECKS = 0');
    foreach ($pdo->query('SHOW TABLES')->fetchAll(PDO::FETCH_COLUMN) as $t) {
        $pdo->exec("DROP TABLE `$t`");
    }
    $pdo->exec('SET FOREIGN_KEY_CHECKS = 1');
    $cmd = PHP_BINARY . ' ' . escapeshellarg("$PKG/public_html/database/migrate.php") . ' 2>&1';
    $first = (string) shell_exec($cmd);
    check('İlk çalıştırma migration uygular', str_contains($first, 'uygulandı'), $first);
    $second = (string) shell_exec($cmd);
    check('İkinci çalıştırma "Veritabanı güncel."', trim($second) === 'Veritabanı güncel.', $second);
    $tables = $pdo->query('SHOW TABLES')->fetchAll(PDO::FETCH_COLUMN);
    foreach (['admin_users', 'admin_sessions', 'admin_audit', 'user_activity_days', 'visits', 'visit_salts'] as $t) {
        check("$t tablosu var", in_array($t, $tables, true));
    }
    $col = $pdo->query("SHOW COLUMNS FROM users LIKE 'suspended_at'")->fetch();
    check('users.suspended_at sütunu var', $col !== false);
};

$tests['askiya_alma'] = static function (): void {
    $email = 'aski' . bin2hex(random_bytes(4)) . '@ornek.com';
    [$s, $token, $id] = register_user($email);
    check('Kayıt 201', $s === 201 && $token !== null, $s);
    $out = php_in_pkg("\\AilemNerede\\Services\\Accounts::suspend($id); echo 'tamam';");
    check('Accounts::suspend çalışır', trim($out) === 'tamam', $out);
    [$s] = api('GET', '/me', null, $token);
    check('Askıya alınınca eski jeton 401', $s === 401, $s);
    [$s, $r] = api('POST', '/auth/login', ['email' => $email, 'password' => 'gizli-sifre-1']);
    check('Askıdaki kullanıcı girişi 403 account_suspended', $s === 403 && ($r['error']['code'] ?? '') === 'account_suspended', $r);
    [$s, $r] = api('POST', '/auth/login', ['email' => $email, 'password' => 'yanlis-sifre']);
    check('Askıda ama şifre yanlışsa 401', $s === 401, [$s, $r]);
    php_in_pkg("\\AilemNerede\\Services\\Accounts::unsuspend($id);");
    [$s] = api('POST', '/auth/login', ['email' => $email, 'password' => 'gizli-sifre-1']);
    check('Askı kalkınca giriş 200', $s === 200, $s);
};

$tests['aktiflik_gunluk_tek_satir'] = static function (): void {
    [, $token, $id] = register_user('aktif' . bin2hex(random_bytes(4)) . '@ornek.com');
    for ($i = 0; $i < 3; $i++) {
        api('GET', '/me', null, $token);
    }
    $n = (int) db()->query("SELECT COUNT(*) FROM user_activity_days WHERE user_id = $id")->fetchColumn();
    check('Aynı gün 3 istek → user_activity_days 1 satır', $n === 1, $n);
};

const CHROME_UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

function son_ziyaret_id(): int
{
    return (int) db()->query('SELECT COALESCE(MAX(id), 0) FROM visits')->fetchColumn();
}

/** @return list<array<string,mixed>> */
function ziyaretler_sonra(int $id): array
{
    return db()->query("SELECT * FROM visits WHERE id > $id ORDER BY id")->fetchAll();
}

$tests['ziyaret_kaydi'] = static function (): void {
    $once = son_ziyaret_id();
    [$s, $html] = http('GET', '/', null, ['User-Agent' => CHROME_UA . ' kayit-' . bin2hex(random_bytes(3)), 'Referer' => 'https://www.google.com/search?q=aile']);
    $rows = ziyaretler_sonra($once);
    check('Ana sayfa görüntülemesi 1 satır yazar', $s === 200 && count($rows) === 1, [$s, count($rows)]);
    $r = $rows[0] ?? [];
    check('İnsan tarayıcısında bot_name boş, js_confirmed 0', array_key_exists('bot_name', $r) && $r['bot_name'] === null && (int) $r['js_confirmed'] === 0, $r);
    check('Cihaz/tarayıcı/işletim sistemi ayrılır', ($r['device'] ?? '') === 'masaustu' && ($r['browser'] ?? '') === 'Chrome' && ($r['os'] ?? '') === 'Windows', $r);
    check('Gelinen site yalnızca alan adı', ($r['referrer_host'] ?? '') === 'www.google.com', $r);
    $cols = db()->query('SHOW COLUMNS FROM visits')->fetchAll(PDO::FETCH_COLUMN);
    check('visits tablosunda IP sütunu yok', !in_array('ip', $cols, true), $cols);
    preg_match('/data-v="([a-f0-9]{32})"/', $html, $m);
    check('Sayfada görüntüleme kimliği var', isset($m[1]), substr($html, -400));
    [$s] = http('POST', '/z', ['v' => $m[1] ?? 'x'], ['Content-Type' => 'application/x-www-form-urlencoded']);
    $js = (int) db()->query('SELECT js_confirmed FROM visits WHERE id = ' . (int) ($r['id'] ?? 0))->fetchColumn();
    check('/z 204 ve görüntüleme JS onaylı', $s === 204 && $js === 1, [$s, $js]);
    [$s] = http('POST', '/z', ['v' => str_repeat('0', 32)], ['Content-Type' => 'application/x-www-form-urlencoded']);
    check('Geçersiz kimlikte de 204', $s === 204, $s);
    $once = son_ziyaret_id();
    [$s] = http('POST', '/z', ['p' => '/app/harita'], ['User-Agent' => CHROME_UA, 'Content-Type' => 'application/x-www-form-urlencoded']);
    $rows = ziyaretler_sonra($once);
    check('Kimliksiz /z (web uygulaması) JS onaylı yeni kayıt açar', $s === 204 && count($rows) === 1 && ($rows[0]['path'] ?? '') === '/app/harita' && (int) ($rows[0]['js_confirmed'] ?? 0) === 1, $rows);
    $once = son_ziyaret_id();
    http('POST', '/z', ['p' => '/yonetim'], ['User-Agent' => CHROME_UA, 'Content-Type' => 'application/x-www-form-urlencoded']);
    http('GET', '/yok-boyle-sayfa', null, ['User-Agent' => CHROME_UA]);
    check('/app dışı yollar ve 404 sayfaları kaydedilmez', ziyaretler_sonra($once) === [], ziyaretler_sonra($once));
};

$tests['bot_ayrimi'] = static function (): void {
    foreach (['Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)' => 'Googlebot', 'curl/8.5.0' => 'curl', '' => 'bos-ua'] as $ua => $bot) {
        $once = son_ziyaret_id();
        http('GET', '/kvkk', null, ['User-Agent' => $ua]);
        $rows = ziyaretler_sonra($once);
        check("UA '$ua' → bot_name $bot", count($rows) === 1 && $rows[0]['bot_name'] === $bot, $rows);
    }
};

$tests['dnt_kayit_yok'] = static function (): void {
    $once = son_ziyaret_id();
    http('GET', '/', null, ['User-Agent' => CHROME_UA, 'DNT' => '1']);
    http('GET', '/gizlilik', null, ['User-Agent' => CHROME_UA, 'Sec-GPC' => '1']);
    check('DNT / Sec-GPC gönderen ziyaretçi kaydedilmez', ziyaretler_sonra($once) === []);
};

$tests['ayni_gun_ayni_kisi_tekil'] = static function (): void {
    $ua = CHROME_UA . ' tekil-' . bin2hex(random_bytes(3));
    $once = son_ziyaret_id();
    foreach (['/', '/kvkk', '/kosullar'] as $p) {
        http('GET', $p, null, ['User-Agent' => $ua]);
    }
    $rows = ziyaretler_sonra($once);
    check('3 sayfa → 3 satır', count($rows) === 3, count($rows));
    check('3 satırın ziyaretçi özeti aynı', count(array_unique(array_column($rows, 'visitor_hash'))) === 1, array_column($rows, 'visitor_hash'));
};

$tests['tuz_silinir'] = static function (): void {
    global $PKG;
    $pdo = db();
    $bugun = php_in_pkg('echo \AilemNerede\Services\Visits::today();');
    $dun = date('Y-m-d', strtotime(trim($bugun) . ' -1 day'));
    $pdo->prepare('INSERT IGNORE INTO visit_salts (day, salt) VALUES (?, ?)')->execute([$dun, str_repeat('a', 64)]);
    http('GET', '/', null, ['User-Agent' => CHROME_UA]); // bugünün tuzu oluşsun
    shell_exec(PHP_BINARY . ' ' . escapeshellarg("$PKG/public_html/cron/temizlik.php") . ' 2>&1');
    $gunler = $pdo->query('SELECT day FROM visit_salts')->fetchAll(PDO::FETCH_COLUMN);
    check('Dünkü tuz silinir', !in_array($dun, $gunler, true), $gunler);
    check('Bugünkü tuz durur', in_array(trim($bugun), $gunler, true), [$bugun, $gunler]);
};

$tests['js_yok_olasi_bot'] = static function (): void {
    $ozet = static fn (): array => json_decode(php_in_pkg('$g = \AilemNerede\Services\Visits::today(); echo json_encode(\AilemNerede\Services\Visits::summary($g, $g));'), true) ?: [];
    $once = $ozet();
    $pdo = db();
    $pdo->prepare("INSERT INTO visits (day, created_at, visitor_hash, view_id, path, device, browser, os, js_confirmed)
                   VALUES (?, UTC_TIMESTAMP() - INTERVAL 31 MINUTE, ?, ?, '/', 'masaustu', 'Chrome', 'Windows', 0)")
        ->execute([php_in_pkg('echo \AilemNerede\Services\Visits::today();'), str_repeat('b', 64), bin2hex(random_bytes(16))]);
    $sonra = $ozet();
    check('JS onayı gelmeyen 31 dakikalık görüntüleme "olası bot" sayılır', ($sonra['olasi_bot'] ?? -1) === ($once['olasi_bot'] ?? 0) + 1, [$once, $sonra]);
    check('Özet insan/imzalı bot/olası bot/tekil alanlarını verir', isset($sonra['insan'], $sonra['imzali_bot'], $sonra['tekil'], $sonra['goruntuleme']), $sonra);
};

$tests['sayfalar_calisir'] = static function (): void {
    foreach (['/', '/kvkk', '/gizlilik', '/kosullar', '/hesap-silme', '/davet/ABC123'] as $p) {
        [$s, $b] = http('GET', $p);
        check("$p 200 ve HTML", $s === 200 && str_contains($b, '<html'), [$s, substr($b, 0, 200)]);
    }
    [$s, $r] = api('GET', '/health');
    check('/api/v1/health çalışır', $s === 200 && ($r['ok'] ?? false) === true, $r);
    [$s, $b] = http('GET', '/app/olmayan/yol');
    check('/app derin bağlantı web uygulaması kabuğunu döndürür', $s === 200 && str_contains($b, 'flutter_bootstrap.js'), [$s, substr($b, 0, 200)]);
    [$s] = http('GET', '/yok-boyle-sayfa');
    check('Bilinmeyen sayfa 404', $s === 404, $s);
};

$only = array_slice($argv, 1);
foreach ($tests as $name => $fn) {
    if ($only && !in_array($name, $only, true)) {
        continue;
    }
    echo "\n$name\n";
    $fn();
}

echo "\n$passed başarılı, $failures başarısız\n";
exit($failures === 0 ? 0 : 1);
