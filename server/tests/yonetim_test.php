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
exec("AN_SURUM='1.2.3 (45)' AN_COMMIT=0123456789abcdef0123456789abcdef01234567 AN_DERLENDI='2026-12-06 18:00 UTC' bash " . escapeshellarg("$ROOT/deploy/paketle.sh") . ' ' . escapeshellarg($PKG) . ' ' . escapeshellarg($WEB) . ' 2>&1', $out, $code);
if ($code !== 0 || !is_file("$PKG/public_html/index.php")) {
    echo "Paket üretilemedi:\n" . implode("\n", $out) . "\n";
    exit(1);
}
$server = proc_open(
    // opcache kapalı: test, config.php'yi ayrı bir CLI sürecinden yazar (üretimde yazan istek önbelleği kendisi temizler)
    [PHP_BINARY, '-d', 'opcache.enable=0', '-S', "127.0.0.1:$PORT", '-t', "$PKG/public_html", "$PKG/public_html/index.php"],
    [0 => ['pipe', 'r'], 1 => ['file', "$TMP/an-paket-sunucu.log", 'w'], 2 => ['file', "$TMP/an-paket-sunucu.log", 'a']],
    $pipes,
    null,
    // Kurulum sihirbazının güvenlik adımı sunucunun kendisine istek atar: birden çok işçi gerekir
    array_merge(getenv(), ['PHP_CLI_SERVER_WORKERS' => '4'])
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
    foreach (['/src/bootstrap.php', '/src/Core/Db.php', '/src/Site/Pages/index.php', '/src/Site/Pages/kvkk.php', '/config/config.example.php', '/config/surum.php', '/database/migrations/001_temel.php', '/database/migrate.php', '/cron/temizlik.php'] as $p) {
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
    [$s, $r] = api('GET', '/me', null, $token);
    check('Askıya alınınca açık oturum 403 account_suspended (401 değil)', $s === 403 && ($r['error']['code'] ?? '') === 'account_suspended', [$s, $r]);
    [$s, $r] = api('POST', '/auth/login', ['email' => $email, 'password' => 'gizli-sifre-1']);
    check('Askıdaki kullanıcı girişi 403 account_suspended', $s === 403 && ($r['error']['code'] ?? '') === 'account_suspended', $r);
    [$s, $r] = api('POST', '/auth/login', ['email' => $email, 'password' => 'yanlis-sifre']);
    check('Askıda ama şifre yanlışsa 401', $s === 401, [$s, $r]);
    php_in_pkg("\\AilemNerede\\Services\\Accounts::unsuspend($id);");
    [$s] = api('GET', '/me', null, $token);
    check('Askı kalkınca eski oturum geçersiz (401, yeniden giriş)', $s === 401, $s);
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

// --- Kurulum sihirbazı yardımcıları ---------------------------------------------------------

function kurulum_dosya(string $ad): string
{
    global $PKG;
    return "$PKG/public_html/config/$ad";
}

function kurulum_anahtar_uret(): array
{
    global $PKG;
    exec(PHP_BINARY . ' ' . escapeshellarg("$PKG/public_html/setup.php") . ' anahtar 2>&1', $out, $code);
    $text = implode("\n", $out);
    preg_match('/\b([A-HJ-NP-Z2-9]{24})\b/', $text, $m);
    return [$m[1] ?? null, $code, $text];
}

function csrf_of(string $html): string
{
    preg_match('/name="csrf" value="([^"]+)"/', $html, $m);
    return $m[1] ?? '';
}

/** Sihirbaz adımına POST. @return array{0:int,1:string,2:array} */
function kurulum_post(string $adim, array $form, array &$jar): array
{
    [, $html] = http('GET', "/setup.php?adim=$adim", null, [], $jar);
    $form['csrf'] = csrf_of($html);
    return http('POST', "/setup.php?adim=$adim", $form, ['Content-Type' => 'application/x-www-form-urlencoded'], $jar);
}

function adim_of(array $headers): string
{
    return preg_match('/adim=([a-z]+)/', (string) ($headers['location'] ?? ''), $m) ? $m[1] : '';
}

function tablolari_sil(): void
{
    $pdo = db();
    $pdo->exec('SET FOREIGN_KEY_CHECKS = 0');
    foreach ($pdo->query('SHOW TABLES')->fetchAll(PDO::FETCH_COLUMN) as $t) {
        $pdo->exec("DROP TABLE `$t`");
    }
    $pdo->exec('SET FOREIGN_KEY_CHECKS = 1');
}

function mysql_formu(array $over = []): array
{
    return $over + [
        'host' => getenv('AN_DB_HOST') ?: '127.0.0.1', 'port' => getenv('AN_DB_PORT') ?: '3306',
        'name' => getenv('AN_DB_NAME') ?: 'ailemnerede_test', 'user' => getenv('AN_DB_USER') ?: 'an',
        'pass' => getenv('AN_DB_PASS') ?: 'an',
    ];
}

/** Yeni anahtar üretir, yeni oturumla anahtarı girer ve denetim adımını geçer. */
function kurulum_baslat(): array
{
    [$key] = kurulum_anahtar_uret();
    $jar = [];
    [$s, , $h] = kurulum_post('anahtar', ['anahtar' => strtolower((string) $key)], $jar);
    check('Anahtar kabul edilir', $s === 302 && adim_of($h) !== 'anahtar', [$s, $h['location'] ?? '']);
    if (adim_of($h) === 'denetim') {
        [$s, , $h] = kurulum_post('denetim', [], $jar);
        check('Denetim adımı geçer', $s === 302 && adim_of($h) === 'mysql', [$s, $h['location'] ?? '']);
    }
    return [$key, $jar];
}

$tests['totp_rfc6238'] = static function (): void {
    $out = php_in_pkg('
        $s = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ";
        echo \AilemNerede\Admin\Totp::code($s, 59), "|";
        echo \AilemNerede\Admin\Totp::verify($s, "287082", 1, 59) ? "ok" : "no", "|";
        echo \AilemNerede\Admin\Totp::verify($s, "287083", 1, 59) ? "ok" : "no", "|";
        echo strlen(\AilemNerede\Admin\Totp::generateSecret()), "|";
        echo \AilemNerede\Admin\Totp::uri("ABC", "ali");
    ');
    $p = explode('|', trim($out));
    check('RFC 6238 vektörü T=59 → 287082', ($p[0] ?? '') === '287082', $out);
    check('Doğru kod doğrulanır, yanlış kod reddedilir', ($p[1] ?? '') === 'ok' && ($p[2] ?? '') === 'no', $out);
    check('Gizli anahtar 32 karakter base32', ($p[3] ?? '') === '32', $out);
    check('otpauth adresi', ($p[4] ?? '') === 'otpauth://totp/Ailem%20Nerede%3F:ali?secret=ABC&issuer=Ailem%20Nerede%3F', $out);
};

$tests['kurulum_hata_yakalanir'] = static function (): void {
    $kilit = kurulum_dosya('kurulum-kilidi.php');
    $kilitVar = is_file($kilit) && rename($kilit, "$kilit.yedek");
    file_put_contents(kurulum_dosya('kurulum-anahtari.php'), "<?php throw new RuntimeException('deneme-hatasi');");
    [$s, $b] = http('GET', '/setup.php');
    check('Sihirbazdaki beklenmeyen hata anlaşılır sayfa olarak gösterilir', $s === 500 && str_contains($b, 'Sihirbaz çalıştırılamadı') && str_contains($b, 'deneme-hatasi'), [$s, substr(strip_tags($b), 0, 300)]);
    @unlink(kurulum_dosya('kurulum-anahtari.php'));
    if ($kilitVar) {
        rename("$kilit.yedek", $kilit);
    }
};

$tests['kurulum_anahtar_root_sahiplik'] = static function (): void {
    if (!function_exists('posix_getuid') || posix_getuid() !== 0) {
        echo "    (root değil, atlandı)\n";
        return;
    }
    $dir = dirname(kurulum_dosya('x'));
    $kilit = kurulum_dosya('kurulum-kilidi.php');
    $kilitVar = is_file($kilit) && rename($kilit, "$kilit.yedek");
    chown($dir, 65534);
    [$key] = kurulum_anahtar_uret();
    clearstatcache();
    $sahip = @fileowner(kurulum_dosya('kurulum-anahtari.php'));
    check('Root ile üretilen anahtar dosyası site klasörünün sahibine devredilir', $key !== null && $sahip === 65534, [$key, $sahip]);
    chown($dir, 0);
    @unlink(kurulum_dosya('kurulum-anahtari.php'));
    if ($kilitVar) {
        rename("$kilit.yedek", $kilit);
    }
};

$tests['kurulum_anahtarsiz_red'] = static function (): void {
    @unlink(kurulum_dosya('kurulum-anahtari.php'));
    @unlink(kurulum_dosya('kurulum-kilidi.php'));
    [$s, $b] = http('GET', '/setup.php');
    check('Anahtar yokken sihirbaz SSH talimatı gösterir', $s === 200 && str_contains($b, 'php setup.php anahtar'), [$s, substr($b, 0, 300)]);
    global $PKG;
    check('Anahtar yokken sayfa sunucudaki gerçek yolu göstermez', !str_contains($b, "$PKG/public_html"), substr(strip_tags($b), 0, 400));
    [$s] = http('POST', '/setup.php?adim=mysql', mysql_formu(), ['Content-Type' => 'application/x-www-form-urlencoded']);
    check('Anahtar yokken POST 403', $s === 403, $s);
};

$tests['yanlis_mysql'] = static function (): void {
    @unlink(kurulum_dosya('config.php'));
    [, $jar] = kurulum_baslat();
    [$s, $b] = kurulum_post('mysql', mysql_formu(['pass' => 'yanlis-sifre']), $jar);
    check('Yanlış şifre: aynı adım ve "Bağlantı kurulamadı"', $s === 200 && str_contains($b, 'Bağlantı kurulamadı'), [$s, substr(strip_tags($b), 0, 300)]);
    check('Yanlış şifrede config.php yazılmaz', !is_file(kurulum_dosya('config.php')));
    [$s] = http('POST', '/setup.php?adim=mysql', mysql_formu(), ['Content-Type' => 'application/x-www-form-urlencoded'], $jar);
    check('CSRF jetonsuz POST 400', $s === 400, $s);
};

$tests['kurulum_devam'] = static function (): void {
    tablolari_sil();
    @unlink(kurulum_dosya('config.php'));
    [$key, $jar] = kurulum_baslat();
    [$s, , $h] = kurulum_post('mysql', mysql_formu(), $jar);
    check('MySQL adımı geçer → tablolar', $s === 302 && adim_of($h) === 'tablolar', [$s, $h['location'] ?? '']);
    check('config.php yazıldı, izin 0640', is_file(kurulum_dosya('config.php')) && (fileperms(kurulum_dosya('config.php')) & 0777) === 0640, @decoct(fileperms(kurulum_dosya('config.php')) & 0777));
    $yeni = [];
    [$s, , $h] = kurulum_post('anahtar', ['anahtar' => (string) $key], $yeni);
    check('Yeni oturum aynı anahtarla tablolar adımından devam eder', $s === 302 && adim_of($h) === 'tablolar', [$s, $h['location'] ?? '']);
    [$s] = http('GET', '/setup.php?adim=yonetici', null, [], $yeni);
    check('Sonraki adımlara atlanamaz', $s === 302, $s);
    php_in_pkg('\AilemNerede\Services\Migrator::apply();');
};

$tests['kurulum_totp_sayaci'] = static function (): void {
    tablolari_sil();
    @unlink(kurulum_dosya('config.php'));
    [, $jar] = kurulum_baslat();
    kurulum_post('mysql', mysql_formu(), $jar);
    kurulum_post('tablolar', [], $jar);
    kurulum_post('site', [
        'base_url' => 'http://127.0.0.1:8090', 'controller_name' => 'Deneme Ltd.', 'controller_address' => 'İstanbul',
        'contact_email' => 'kvkk@ornek.com', 'mail_from' => 'noreply@ornek.com', 'smtp_host' => '', 'smtp_port' => '587',
        'smtp_user' => '', 'smtp_pass' => '', 'smtp_secure' => 'tls',
    ], $jar);
    kurulum_post('yonetici', ['username' => 'totp_kurulum', 'password' => 'uzun-guclu-sifre-1', 'password2' => 'uzun-guclu-sifre-1', 'allowed_ips' => '', 'totp' => '1'], $jar);
    [, $b] = http('GET', '/setup.php?adim=yonetici', null, [], $jar);
    preg_match('#class="gizli-anahtar"><code>([A-Z2-7 ]+)</code>#', $b, $m);
    $secret = str_replace(' ', '', $m[1] ?? '');
    check('Sihirbaz iki aşamalı doğrulama anahtarını gösterir', $secret !== '', substr(strip_tags($b), 0, 300));
    $kod = trim(php_in_pkg('echo \AilemNerede\Admin\Totp::code(' . var_export($secret, true) . ');'));
    [$s, , $h] = kurulum_post('yonetici', ['totp_kodu' => $kod], $jar);
    $sayac = db()->query("SELECT totp_last_counter FROM admin_users WHERE username = 'totp_kurulum'")->fetchColumn();
    check('Sihirbazda onaylanan kod kaydedilir, girişte yeniden kullanılamaz', $s === 302 && $sayac !== null && $sayac !== false, [$s, $h['location'] ?? '', $sayac]);
};

$tests['kurulum_tam_akis'] = static function (): void {
    tablolari_sil();
    @unlink(kurulum_dosya('config.php'));
    [, $jar] = kurulum_baslat();
    [$s, , $h] = kurulum_post('mysql', mysql_formu(), $jar);
    $cfg = @file_get_contents(kurulum_dosya('config.php')) ?: '';
    check('config.php test veritabanı bilgilerini içerir', str_contains($cfg, "'" . (getenv('AN_DB_NAME') ?: 'ailemnerede_test') . "'") && str_contains($cfg, "'" . (getenv('AN_DB_USER') ?: 'an') . "'"), $cfg);
    [$s, , $h] = kurulum_post('tablolar', [], $jar);
    $tables = db()->query('SHOW TABLES')->fetchAll(PDO::FETCH_COLUMN);
    check('Tablolar kurulur → site', $s === 302 && adim_of($h) === 'site' && in_array('users', $tables, true) && in_array('visits', $tables, true), [$s, $h['location'] ?? '', count($tables)]);
    [$s, , $h] = kurulum_post('site', [
        'base_url' => 'http://127.0.0.1:8090', 'controller_name' => 'Deneme Ltd.', 'controller_address' => 'İstanbul',
        'contact_email' => 'kvkk@ornek.com', 'mail_from' => 'noreply@ornek.com', 'smtp_host' => '', 'smtp_port' => '587',
        'smtp_user' => '', 'smtp_pass' => '', 'smtp_secure' => 'tls',
    ], $jar);
    check('Site adımı → yonetici', $s === 302 && adim_of($h) === 'yonetici', [$s, $h['location'] ?? '']);
    [$s, $b] = kurulum_post('yonetici', ['username' => 'deneme_yonetici', 'password' => 'kisa-sifre1', 'password2' => 'kisa-sifre1', 'allowed_ips' => ''], $jar);
    check('12 karakterden kısa şifre reddedilir', $s === 200 && str_contains($b, '12'), [$s, substr(strip_tags($b), 0, 200)]);
    [$s, $b] = kurulum_post('yonetici', ['username' => 'deneme_yonetici', 'password' => 'uzun-guclu-sifre-1', 'password2' => 'uzun-guclu-sifre-1', 'allowed_ips' => '10.0.0.0/8, banana'], $jar);
    check('Geçersiz IP listesi reddedilir', $s === 200 && str_contains($b, 'banana'), [$s, substr(strip_tags($b), 0, 200)]);
    [$s, , $h] = kurulum_post('yonetici', ['username' => 'deneme_yonetici', 'password' => 'uzun-guclu-sifre-1', 'password2' => 'uzun-guclu-sifre-1', 'allowed_ips' => ''], $jar);
    $admin = db()->query("SELECT * FROM admin_users WHERE username = 'deneme_yonetici'")->fetch();
    check('Yönetici oluşur → guvenlik', $s === 302 && adim_of($h) === 'guvenlik' && $admin && password_verify('uzun-guclu-sifre-1', $admin['password_hash']), [$s, $h['location'] ?? '']);
    [$s, $b] = kurulum_post('guvenlik', [], $jar);
    check('Güvenlik denetimi geçer ve bitti sayfası cron satırını gösterir', $s === 200 && str_contains($b, 'cron/temizlik.php') && str_contains($b, 'setup.php'), [$s, substr(strip_tags($b), 0, 400)]);
    check('Kilit dosyası var, anahtar dosyası yok', is_file(kurulum_dosya('kurulum-kilidi.php')) && !is_file(kurulum_dosya('kurulum-anahtari.php')));
    check('Özel klasördeki PHP dışı dosya sunuluyorsa bitti sayfası nginx ek dosyası uyarısı verir', str_contains($b, 'data-k="nginx-uyari"'), substr(strip_tags($b), 0, 600));
    check('nginx komutu hem HTTPS hem HTTP dosyasını kurar', str_contains($b, 'nginx.ssl.conf_ailemnerede') && str_contains($b, '/nginx.conf_ailemnerede'), substr(strip_tags($b), 0, 600));
};

$tests['kurulum_kilitli'] = static function (): void {
    [$s, $b] = http('GET', '/setup.php');
    check('Kilitliyken setup.php 403 ve "Kurulum tamamlandı"', $s === 403 && str_contains($b, 'Kurulum tamamlandı'), [$s, substr(strip_tags($b), 0, 200)]);
    [, $code, $text] = kurulum_anahtar_uret();
    check('Kilitliyken CLI anahtar çıkış kodu 1', $code === 1 && str_contains($text, 'Kurulum tamamlanmış'), [$code, $text]);
};

// --- Yönetici yardımcıları ----------------------------------------------------------------

function yonetici_olustur(string $username, string $password, ?string $totp = null): void
{
    $pdo = db();
    $pdo->prepare('DELETE FROM admin_users WHERE username = ?')->execute([$username]);
    $pdo->prepare('INSERT INTO admin_users (username, password_hash, totp_secret) VALUES (?, ?, ?)')
        ->execute([$username, password_hash($password, PASSWORD_DEFAULT), $totp]);
}

function hiz_sinirini_sifirla(): void
{
    db()->exec('DELETE FROM rate_limits');
}

/** Giriş formunu açar, gönderir. @return array{0:int,1:string,2:array} */
function yonetici_giris_yap(string $username, string $password, array &$jar, string $kod = ''): array
{
    [, $html] = http('GET', '/yonetim/giris', null, [], $jar);
    return http('POST', '/yonetim/giris', ['csrf' => csrf_of($html), 'username' => $username, 'password' => $password, 'kod' => $kod], ['Content-Type' => 'application/x-www-form-urlencoded'], $jar);
}

/** Oturum açmış yönetici çerez kavanozu */
function yonetici_oturumu(): array
{
    hiz_sinirini_sifirla();
    yonetici_olustur('test_panel', 'panel-sifresi-uzun-1');
    $jar = [];
    [$s] = yonetici_giris_yap('test_panel', 'panel-sifresi-uzun-1', $jar);
    if ($s !== 302) {
        echo "    (yönetici girişi başarısız: $s)\n";
    }
    return $jar;
}

function config_ayarla(string $php): void
{
    php_in_pkg('$c = \AilemNerede\Setup\ConfigWriter::current(); ' . $php . ' \AilemNerede\Setup\ConfigWriter::write($c);');
}

$tests['yonetici_giris'] = static function (): void {
    hiz_sinirini_sifirla();
    yonetici_olustur('giris_deneme', 'dogru-sifre-12345');
    $jar = [];
    [$s] = http('GET', '/yonetim', null, [], $jar);
    check('Oturumsuz /yonetim 302 girişe', $s === 302, $s);
    [$s, $b] = yonetici_giris_yap('giris_deneme', 'yanlis-sifre-12345', $jar);
    check('Yanlış şifre: "Kullanıcı adı veya şifre hatalı"', $s === 401 && str_contains($b, 'Kullanıcı adı veya şifre hatalı'), [$s, substr(strip_tags($b), 0, 200)]);
    [$s, $b, $h] = yonetici_giris_yap('giris_deneme', 'dogru-sifre-12345', $jar);
    $cookie = implode(' ', $h['set-cookie'] ?? []);
    check('Doğru şifre 302 /yonetim', $s === 302 && ($h['location'] ?? '') === '/yonetim', [$s, $h['location'] ?? '']);
    check('Çerez __Host-an_yonetim HttpOnly, Secure, SameSite=Strict', str_contains($cookie, '__Host-an_yonetim=') && stripos($cookie, 'HttpOnly') !== false && stripos($cookie, 'Secure') !== false && stripos($cookie, 'SameSite=Strict') !== false, $cookie);
    [$s, $b, $h] = http('GET', '/yonetim', null, [], $jar);
    check('Oturumla /yonetim 200, noindex ve no-store', $s === 200 && str_contains($h['cache-control'] ?? '', 'no-store') && str_contains($h['x-robots-tag'] ?? '', 'noindex'), [$s, $h]);
    check('Yönetim sayfası sıkı CSP gönderir', str_contains($h['content-security-policy'] ?? '', "default-src 'self'") && str_contains($h['content-security-policy'] ?? '', "frame-ancestors 'none'"), $h['content-security-policy'] ?? '');
    http('POST', '/yonetim/cikis', ['csrf' => csrf_of($b)], ['Content-Type' => 'application/x-www-form-urlencoded'], $jar);
    [$s, , $h] = http('GET', '/yonetim', null, [], $jar);
    check('Çıkış sonrası /yonetim 302 girişe', $s === 302 && str_contains($h['location'] ?? '', '/yonetim/giris'), [$s, $h['location'] ?? '']);
    $n = (int) db()->query("SELECT COUNT(*) FROM admin_audit WHERE action = 'giris' AND target = 'giris_deneme'")->fetchColumn();
    check('Başarılı giriş işlem günlüğüne yazılır', $n >= 1, $n);
};

$tests['giris_hiz_siniri'] = static function (): void {
    hiz_sinirini_sifirla();
    yonetici_olustur('hiz_deneme', 'dogru-sifre-12345');
    $statuses = [];
    for ($i = 0; $i < 6; $i++) {
        $jar = [];
        [$statuses[]] = yonetici_giris_yap('hiz_deneme', 'yanlis-' . $i . '-sifre', $jar);
    }
    check('Aynı kullanıcı adıyla 6. deneme 429', $statuses[5] === 429 && $statuses[4] === 401, $statuses);
    hiz_sinirini_sifirla();
};

$tests['csrf_red'] = static function (): void {
    $jar = yonetici_oturumu();
    [$s] = http('POST', '/yonetim/cikis', [], ['Content-Type' => 'application/x-www-form-urlencoded'], $jar);
    check('Oturumlu ama jetonsuz POST 400', $s === 400, $s);
    [$s] = http('GET', '/yonetim', null, [], $jar);
    check('Jetonsuz POST oturumu kapatmaz', $s === 200, $s);
    $bos = [];
    [$s] = http('POST', '/yonetim/giris', ['username' => 'test_panel', 'password' => 'panel-sifresi-uzun-1'], ['Content-Type' => 'application/x-www-form-urlencoded'], $bos);
    check('Jetonsuz giriş POST 400', $s === 400, $s);
};

$tests['totp_zorunlu'] = static function (): void {
    hiz_sinirini_sifirla();
    $secret = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
    yonetici_olustur('totp_deneme', 'dogru-sifre-12345', $secret);
    $jar = [];
    [$s, $b] = yonetici_giris_yap('totp_deneme', 'dogru-sifre-12345', $jar);
    check('TOTP açıkken kodsuz giriş reddedilir', $s === 401 && !isset($jar['__Host-an_yonetim']), [$s, substr(strip_tags($b), 0, 200)]);
    [$s] = yonetici_giris_yap('totp_deneme', 'dogru-sifre-12345', $jar, '000000');
    check('Yanlış kod reddedilir', $s === 401, $s);
    $kod = trim(php_in_pkg("echo \\AilemNerede\\Admin\\Totp::code('$secret');"));
    [$s] = yonetici_giris_yap('totp_deneme', 'dogru-sifre-12345', $jar, $kod);
    check('Doğru kodla giriş kabul', $s === 302 && isset($jar['__Host-an_yonetim']), [$s, $kod]);
};

$tests['ip_kisiti'] = static function (): void {
    $jar = yonetici_oturumu();
    config_ayarla("\$c['admin']['allowed_ips'] = ['10.0.0.0/8'];");
    [$s1] = http('GET', '/yonetim', null, [], $jar);
    [$s2] = http('GET', '/yonetim/giris');
    config_ayarla("\$c['admin']['allowed_ips'] = [];");
    check('İzinli IP dışından /yonetim 404', $s1 === 404, $s1);
    check('İzinli IP dışından giriş sayfası da 404', $s2 === 404, $s2);
    [$s] = http('GET', '/yonetim', null, [], $jar);
    check('Kısıt kalkınca 200', $s === 200, $s);
};

// --- Yönetim sayfaları --------------------------------------------------------------------

function panel_post(string $path, array $form, array &$jar): array
{
    [, $html] = http('GET', '/yonetim', null, [], $jar);
    $form['csrf'] = csrf_of($html);
    return http('POST', $path, $form, ['Content-Type' => 'application/x-www-form-urlencoded'], $jar);
}

function tek_eposta(string $on): string
{
    return $on . bin2hex(random_bytes(4)) . '@ornek.com';
}

$tests['ozet_sayilar'] = static function (): void {
    $jar = yonetici_oturumu();
    $ids = [];
    for ($i = 0; $i < 3; $i++) {
        [, , $ids[]] = register_user(tek_eposta('ozet'));
    }
    php_in_pkg("\\AilemNerede\\Services\\Accounts::suspend({$ids[0]});");
    $bugun = trim(php_in_pkg('echo \AilemNerede\Services\Visits::today();'));
    $n = (int) db()->query("SELECT COUNT(*) FROM users WHERE DATE(created_at + INTERVAL 3 HOUR) = '$bugun'")->fetchColumn();
    [$s, $b] = http('GET', '/yonetim', null, [], $jar);
    check("Özet bugünkü yeni kayıt sayısını gösterir ($n, askıdaki dahil)", $s === 200 && str_contains($b, 'data-k="kayit-bugun">' . $n . '<'), [$s, $n, substr(strip_tags($b), 0, 300)]);
    check('Özette grafik var (satır içi SVG, erişilebilir başlık)', str_contains($b, '<svg') && str_contains($b, '<title>'), substr($b, 0, 100));
    check('Panelde sunucu sürümü', str_contains($b, 'Sunucu sürümü 1.2.3 (45) · 0123456') && str_contains($b, '2026-12-06 18:00 UTC'), substr(strip_tags($b), -300));
};

$tests['kullanici_arama_turkce'] = static function (): void {
    $jar = yonetici_oturumu();
    $email = tek_eposta('ayse');
    register_user($email, 'Ayşe Şimşek');
    foreach (['ŞİMŞEK', 'ayşe', strtoupper($email)] as $q) {
        [$s, $b] = http('GET', '/yonetim/kullanicilar?q=' . rawurlencode($q), null, [], $jar);
        check("Arama '$q' kullanıcıyı bulur", $s === 200 && str_contains($b, $email), [$s, substr(strip_tags($b), 0, 300)]);
    }
};

$tests['kullanici_detay_konum_yok'] = static function (): void {
    $jar = yonetici_oturumu();
    $email = tek_eposta('konum');
    [, $token, $id] = register_user($email, 'Konum Kişi');
    [, $c] = api('POST', '/circles', ['name' => 'Ailem'], $token);
    $cid = $c['circle']['id'] ?? 0;
    [$s1] = api('POST', "/circles/$cid/places", ['name' => 'Okul', 'icon' => 'school', 'lat' => 41.0123, 'lng' => 29.0456, 'radius_m' => 150], $token);
    [$s2] = api('POST', '/locations', ['points' => [['lat' => 41.0123, 'lng' => 29.0456, 'accuracy' => 10, 'recorded_at' => gmdate('Y-m-d\TH:i:s') . '.000Z']], 'battery' => ['level' => 50, 'charging' => false]], $token);
    check('Kullanıcı yer ve konum gönderdi', $s1 === 201 && $s2 === 200, [$s1, $s2]);
    foreach (["/yonetim/kullanicilar/$id", '/yonetim/kullanicilar?q=' . rawurlencode($email)] as $p) {
        [$s, $b] = http('GET', $p, null, [], $jar);
        $leak = array_values(array_filter(['41.0123', '29.0456', 'Okul'], static fn ($x) => str_contains($b, $x)));
        if (preg_match('/\b(lat|lng|latitude|longitude)\b/i', $b, $m)) {
            $leak[] = $m[0];
        }
        check("$p konum/yer bilgisi içermez", $s === 200 && str_contains($b, $email) && $leak === [], [$s, $leak]);
    }
    [$s, $b] = http('GET', "/yonetim/kullanicilar/$id", null, [], $jar);
    check('Detayda çember üyeliği görünür (ad, rol)', str_contains($b, 'Ailem') && str_contains($b, 'Yönetici'), substr(strip_tags($b), 0, 400));
};

$tests['kullanici_detay_guncelleme_rizasi'] = static function (): void {
    // Küçük güncelleme (Shorebird, yurt dışı) rızası bildirim rızası gibi okunur adıyla görünür
    $jar = yonetici_oturumu();
    [, $token, $id] = register_user(tek_eposta('otariza'), 'Güncelleme Kişi');
    [$s1] = api('PUT', '/me/consents', ['ota_abroad' => true], $token);
    [$s2] = api('PUT', '/me/consents', ['ota_abroad' => false], $token);
    check('Kullanıcı güncelleme rızasını verdi ve geri aldı', $s1 === 200 && $s2 === 200, [$s1, $s2]);
    [$s, $b] = http('GET', "/yonetim/kullanicilar/$id", null, [], $jar);
    $metin = html_entity_decode(strip_tags($b), ENT_QUOTES);
    check('Detayda güncelleme rızası okunur adıyla (ham tür adı değil)', $s === 200 && str_contains($metin, 'Küçük güncellemelerin yurt dışından (Shorebird) alınması') && !str_contains($metin, 'ota_abroad'), mb_substr($metin, (int) mb_strpos($metin, 'Rızalar'), 400));
    check('Detayda verme ve geri alma kayıtları', substr_count($metin, 'Küçük güncellemelerin yurt dışından (Shorebird) alınması') === 2 && str_contains($metin, 'Geri aldı'), '');
};

$tests['askiya_al_islem'] = static function (): void {
    $jar = yonetici_oturumu();
    $email = tek_eposta('askiislem');
    [, $token, $id] = register_user($email);
    [$s, , $h] = panel_post("/yonetim/kullanicilar/$id/askiya-al", [], $jar);
    check('Askıya al 302 detaya döner', $s === 302 && str_contains($h['location'] ?? '', "/yonetim/kullanicilar/$id"), [$s, $h['location'] ?? '']);
    [$s, $r] = api('GET', '/me', null, $token);
    check('Kullanıcının açık oturumu 403 account_suspended', $s === 403 && ($r['error']['code'] ?? '') === 'account_suspended', [$s, $r]);
    $a = (int) db()->query("SELECT COUNT(*) FROM admin_audit WHERE action = 'user.suspend' AND target = 'user:$id'")->fetchColumn();
    check('admin_audit user.suspend', $a === 1, $a);
    [, $b] = http('GET', "/yonetim/kullanicilar/$id", null, [], $jar);
    check('Detayda "Askıda" durumu', str_contains($b, 'Askıda'), substr(strip_tags($b), 0, 300));
    panel_post("/yonetim/kullanicilar/$id/askidan-cikar", [], $jar);
    [$s] = api('POST', '/auth/login', ['email' => $email, 'password' => 'gizli-sifre-1']);
    check('Askıdan çıkarınca giriş 200', $s === 200, $s);
};

$tests['kaza_beta_anahtari'] = static function (): void {
    $jar = yonetici_oturumu();
    $email = tek_eposta('kazabeta');
    [, $token, $id] = register_user($email);
    [$s, $b] = http('GET', "/yonetim/kullanicilar/$id", null, [], $jar);
    check('Detayda kaza algılama beta kapalı görünür', $s === 200 && str_contains($b, 'data-k="kaza-beta">Kapalı<')
        && str_contains($b, 'action="/yonetim/kullanicilar/' . $id . '/kaza-beta-ac"'), [$s, mb_substr(strip_tags($b), 0, 400)]);
    [$s] = http('POST', "/yonetim/kullanicilar/$id/kaza-beta-ac", [], ['Content-Type' => 'application/x-www-form-urlencoded'], $jar);
    $beta = (int) db()->query("SELECT kaza_beta FROM users WHERE id = $id")->fetchColumn();
    check('CSRF jetonsuz beta açılmaz (400)', $s === 400 && $beta === 0, [$s, $beta]);
    [$s, , $h] = panel_post("/yonetim/kullanicilar/$id/kaza-beta-ac", [], $jar);
    $beta = (int) db()->query("SELECT kaza_beta FROM users WHERE id = $id")->fetchColumn();
    check('Beta açılır, detaya döner', $s === 302 && $beta === 1 && str_contains($h['location'] ?? '', "/yonetim/kullanicilar/$id?m=kaza-beta-acik"), [$s, $beta, $h['location'] ?? '']);
    $a = (int) db()->query("SELECT COUNT(*) FROM admin_audit WHERE action = 'user.crash_beta_on' AND target = 'user:$id'")->fetchColumn();
    check('admin_audit user.crash_beta_on', $a === 1, $a);
    [, $r] = api('GET', '/features', null, $token);
    check('Uygulama beta erişimini görür', ($r['crash_detection']['beta'] ?? null) === true, $r['crash_detection'] ?? $r);
    [, $b] = http('GET', "/yonetim/kullanicilar/$id?m=kaza-beta-acik", null, [], $jar);
    check('Detayda açık ve bildiri', str_contains($b, 'data-k="kaza-beta">Açık<') && str_contains($b, 'Kaza algılama beta erişimi açıldı')
        && str_contains($b, 'action="/yonetim/kullanicilar/' . $id . '/kaza-beta-kapat"'), mb_substr(strip_tags($b), 0, 400));
    [$s] = panel_post("/yonetim/kullanicilar/$id/kaza-beta-kapat", [], $jar);
    $beta = (int) db()->query("SELECT kaza_beta FROM users WHERE id = $id")->fetchColumn();
    $a = (int) db()->query("SELECT COUNT(*) FROM admin_audit WHERE action = 'user.crash_beta_off' AND target = 'user:$id'")->fetchColumn();
    check('Beta kapatılır, günlüğe yazılır', $s === 302 && $beta === 0 && $a === 1, [$s, $beta, $a]);
};

$tests['sil_onaysiz_red'] = static function (): void {
    $jar = yonetici_oturumu();
    $email = tek_eposta('silme');
    [, , $id] = register_user($email);
    panel_post("/yonetim/kullanicilar/$id/sil", ['onay' => 'baska@ornek.com'], $jar);
    $var = (int) db()->query("SELECT COUNT(*) FROM users WHERE id = $id")->fetchColumn();
    check('Yanlış e-posta onayıyla kullanıcı silinmez', $var === 1, $var);
    [$s, , $h] = panel_post("/yonetim/kullanicilar/$id/sil", ['onay' => strtoupper($email)], $jar);
    $var = (int) db()->query("SELECT COUNT(*) FROM users WHERE id = $id")->fetchColumn();
    check('Doğru onayla silinir, listeye döner', $var === 0 && $s === 302 && str_contains($h['location'] ?? '', '/yonetim/kullanicilar'), [$var, $s]);
    $a = (int) db()->query("SELECT COUNT(*) FROM admin_audit WHERE action = 'user.delete' AND target = 'user:$id'")->fetchColumn();
    check('admin_audit user.delete', $a === 1, $a);
    $kalan = (int) db()->query('SELECT COUNT(*) FROM admin_audit WHERE details LIKE ' . db()->quote('%' . $email . '%') . ' OR target LIKE ' . db()->quote('%' . $email . '%'))->fetchColumn();
    check('Silinen kullanıcının e-postası işlem günlüğünde kalmaz', $kalan === 0, $kalan);
};

$tests['tuz_cronsuz_silinir'] = static function (): void {
    $pdo = db();
    $bugun = trim(php_in_pkg('echo \AilemNerede\Services\Visits::today();'));
    $dun = date('Y-m-d', strtotime($bugun . ' -1 day'));
    $pdo->prepare('DELETE FROM visit_salts WHERE day = ?')->execute([$bugun]);
    $pdo->prepare('INSERT IGNORE INTO visit_salts (day, salt) VALUES (?, ?)')->execute([$dun, str_repeat('b', 64)]);
    http('GET', '/', null, ['User-Agent' => CHROME_UA . ' tuz-' . bin2hex(random_bytes(3))]);
    $gunler = $pdo->query('SELECT day FROM visit_salts')->fetchAll(PDO::FETCH_COLUMN);
    check('Cron olmadan da dünkü tuz bugünün tuzu oluşunca silinir', $gunler === [$bugun], $gunler);
};

$tests['cron_uyarisi'] = static function (): void {
    global $PKG;
    $jar = yonetici_oturumu();
    db()->exec("DELETE FROM system_state WHERE k = 'cron.temizlik'");
    [$s, $b] = http('GET', '/yonetim', null, [], $jar);
    check('Temizlik görevi hiç çalışmadıysa Özet uyarır', $s === 200 && str_contains($b, 'data-k="cron-uyari"'), [$s, substr(strip_tags($b), 0, 300)]);
    db()->exec("REPLACE INTO system_state (k, v, updated_at) VALUES ('cron.temizlik', 'tamam', UTC_TIMESTAMP() - INTERVAL 3 DAY)");
    [, $b] = http('GET', '/yonetim', null, [], $jar);
    check('Son çalışma 48 saatten eskiyse Özet uyarır', str_contains($b, 'data-k="cron-uyari"'));
    shell_exec(PHP_BINARY . ' ' . escapeshellarg("$PKG/public_html/cron/temizlik.php") . ' 2>&1');
    [, $b] = http('GET', '/yonetim', null, [], $jar);
    check('Temizlik görevi çalışınca uyarı kalkar', !str_contains($b, 'data-k="cron-uyari"'));
};

$tests['yonetici_sifre_oturumlar'] = static function (): void {
    $a = yonetici_oturumu();
    $b = [];
    [$s] = yonetici_giris_yap('test_panel', 'panel-sifresi-uzun-1', $b);
    check('İkinci cihazdan giriş', $s === 302, $s);
    [$s] = panel_post('/yonetim/yoneticiler', ['islem' => 'sifre', 'current' => 'panel-sifresi-uzun-1', 'password' => 'yeni-panel-sifresi-2', 'password2' => 'yeni-panel-sifresi-2'], $a);
    check('Şifre değişti', $s === 302, $s);
    [$s] = http('GET', '/yonetim', null, [], $b);
    check('Şifre değişince diğer oturum kapanır', $s === 302, $s);
    [$s] = http('GET', '/yonetim', null, [], $a);
    check('Şifreyi değiştiren oturum açık kalır', $s === 200, $s);
    $c = [];
    yonetici_giris_yap('test_panel', 'yeni-panel-sifresi-2', $c);
    $secret = trim(php_in_pkg('echo \AilemNerede\Admin\Totp::generateSecret();'));
    $kod = trim(php_in_pkg('echo \AilemNerede\Admin\Totp::code(' . var_export($secret, true) . ');'));
    [$s] = panel_post('/yonetim/yoneticiler', ['islem' => 'totp-onayla', 'secret' => $secret, 'kod' => $kod], $a);
    check('İki aşamalı doğrulama açıldı', $s === 302, $s);
    [$s] = http('GET', '/yonetim', null, [], $c);
    check('İki aşamalı doğrulama açılınca diğer oturum kapanır', $s === 302, $s);
    [$s] = http('GET', '/yonetim', null, [], $a);
    check('Açan oturum açık kalır', $s === 200, $s);
};

$tests['xss_kacis'] = static function (): void {
    $jar = yonetici_oturumu();
    $email = tek_eposta('xss');
    [$s] = register_user($email, '<script>alert(1)</script>');
    [, $b] = http('GET', '/yonetim/kullanicilar?q=' . rawurlencode($email), null, [], $jar);
    check('Ad kaçışlı yazılır', $s === 201 && str_contains($b, '&lt;script&gt;alert(1)&lt;/script&gt;') && !str_contains($b, '<script>alert'), [$s, substr($b, 0, 100)]);
};

$tests['ziyaretci_sayfasi'] = static function (): void {
    $jar = yonetici_oturumu();
    http('GET', '/', null, ['User-Agent' => CHROME_UA . ' sayfa']);
    http('GET', '/', null, ['User-Agent' => 'curl/8.5.0']);
    $st = json_decode(php_in_pkg('$g = \AilemNerede\Services\Visits::today(); echo json_encode(\AilemNerede\Admin\Stats::visits($g, $g));'), true) ?: [];
    check('Stats::visits alanları', isset($st['unique'], $st['views'], $st['human'], $st['bot'], $st['likely_bot'], $st['pending'], $st['daily']), $st);
    [$s, $b] = http('GET', '/yonetim/ziyaretciler?aralik=bugun', null, [], $jar);
    foreach (['tekil' => 'unique', 'goruntuleme' => 'views', 'insan' => 'human', 'bot' => 'bot', 'olasi-bot' => 'likely_bot'] as $k => $f) {
        $v = number_format((int) ($st[$f] ?? -1), 0, ',', '.');
        check("Ziyaretçi sayfası $k = $v", $s === 200 && str_contains($b, 'data-k="' . $k . '">' . $v . '<'), [$s, $k, $v]);
    }
    check('Bot adları listelenir', str_contains($b, 'curl'), '');
    [$s] = http('GET', '/yonetim/ziyaretciler?aralik=90', null, [], $jar);
    check('90 günlük aralık 200', $s === 200, $s);
};

$tests['ozellik_degistir'] = static function (): void {
    $jar = yonetici_oturumu();
    [, $token] = register_user(tek_eposta('ozellik'));
    [$s, , $h] = panel_post('/yonetim/ozellikler', ['flag' => 'chat', 'enabled' => '1', 'premium_only' => '0'], $jar);
    [, $r] = api('GET', '/features', null, $token);
    check('Sohbet açılınca /features chat=true', $s === 302 && ($r['flags']['chat'] ?? null) === true, [$s, $r]);
    $a = (int) db()->query("SELECT COUNT(*) FROM admin_audit WHERE action = 'feature.update' AND target = 'chat'")->fetchColumn();
    check('admin_audit feature.update', $a >= 1, $a);
    panel_post('/yonetim/ozellikler', ['flag' => 'chat', 'enabled' => '0', 'premium_only' => '0'], $jar);
    [, $r] = api('GET', '/features', null, $token);
    check('Kapatınca chat=false', ($r['flags']['chat'] ?? null) === false, $r);
    [$s] = panel_post('/yonetim/ozellikler', ['flag' => 'olmayan', 'enabled' => '1'], $jar);
    check('Bilinmeyen bayrak 400', $s === 400, $s);
    // Afet modu ve toplanma alanları ücretli pakete bağlanamaz
    $acik = db()->query("SELECT flag_key, enabled FROM feature_flags WHERE flag_key IN ('afet_modu', 'toplanma_alanlari')")->fetchAll(PDO::FETCH_KEY_PAIR);
    foreach ($acik as $flag => $enabled) {
        [$s] = panel_post('/yonetim/ozellikler', ['flag' => $flag, 'enabled' => (string) $enabled, 'premium_only' => '1'], $jar);
        $pro = (int) db()->query("SELECT premium_only FROM feature_flags WHERE flag_key = " . db()->quote($flag))->fetchColumn();
        check("$flag için \"yalnızca Pro\" kaydedilmez", $s === 302 && $pro === 0, [$s, $pro]);
    }
    [, $b] = http('GET', '/yonetim/ozellikler', null, [], $jar);
    check('Afet bayraklarında "yalnızca Pro" kutusu yok', count($acik) === 2 && !str_contains($b, 'afet_modu yalnızca Pro') && !str_contains($b, 'toplanma_alanlari yalnızca Pro')
        && str_contains($b, 'chat yalnızca Pro'), substr($b, 0, 200));
};

$tests['yonetici_ekle'] = static function (): void {
    $jar = yonetici_oturumu();
    db()->exec("DELETE FROM admin_users WHERE username = 'yeni_yonetici'");
    [$s, $b] = panel_post('/yonetim/yoneticiler', ['islem' => 'ekle', 'username' => 'yeni_yonetici', 'password' => '11-karakter'], $jar);
    $n = (int) db()->query("SELECT COUNT(*) FROM admin_users WHERE username = 'yeni_yonetici'")->fetchColumn();
    check('11 karakter şifre reddedilir', $n === 0 && $s === 400 && str_contains($b, '12'), [$s, $n]);
    [$s] = panel_post('/yonetim/yoneticiler', ['islem' => 'ekle', 'username' => 'yeni_yonetici', 'password' => '12-karakterr'], $jar);
    $n = (int) db()->query("SELECT COUNT(*) FROM admin_users WHERE username = 'yeni_yonetici'")->fetchColumn();
    check('12 karakter şifre kabul', $n === 1 && $s === 302, [$s, $n]);
    $id = (int) db()->query("SELECT id FROM admin_users WHERE username = 'yeni_yonetici'")->fetchColumn();
    panel_post('/yonetim/yoneticiler', ['islem' => 'devre-disi', 'id' => (string) $id], $jar);
    $d = (int) db()->query("SELECT disabled FROM admin_users WHERE id = $id")->fetchColumn();
    check('Yönetici devre dışı bırakılır', $d === 1, $d);
    $me = (int) db()->query("SELECT id FROM admin_users WHERE username = 'test_panel'")->fetchColumn();
    [$s] = panel_post('/yonetim/yoneticiler', ['islem' => 'devre-disi', 'id' => (string) $me], $jar);
    check('Kendini devre dışı bırakamaz', $s === 400, $s);
    [$s, $b] = http('GET', '/yonetim/gunluk', null, [], $jar);
    check('İşlem günlüğü sayfası admin.create gösterir', $s === 200 && str_contains($b, 'admin.create'), $s);
    foreach (['/yonetim/pro', '/yonetim/yoneticiler', '/yonetim/ozellikler', '/yonetim/kullanicilar?filtre=askida', '/yonetim/kullanicilar?filtre=pro&sira=ad', '/yonetim/kullanicilar?filtre=cocuk&sayfa=2'] as $p) {
        [$s] = http('GET', $p, null, [], $jar);
        check("$p 200", $s === 200, $s);
    }
};

$tests['konum_sozu_yayinda'] = static function (): void {
    foreach (['/', '/kvkk', '/gizlilik'] as $p) {
        [$s, $b] = http('GET', $p, null, ['DNT' => '1']);
        check("$p konum sözünü içerir", $s === 200 && str_contains($b, 'Yönetim panelimizde konum görüntüleme yoktur'), $s);
    }
    [, $b] = http('GET', '/gizlilik', null, ['DNT' => '1']);
    check('/gizlilik ziyaret istatistiğini açıklar ("IP adresini saklamayız")', str_contains($b, 'IP adresini saklamayız') && str_contains($b, '400 gün'), '');
};

$tests['totp_tekrar_kullanilamaz'] = static function (): void {
    hiz_sinirini_sifirla();
    $secret = trim(php_in_pkg('echo \AilemNerede\Admin\Totp::generateSecret();'));
    yonetici_olustur('totp_tekrar', 'dogru-sifre-12345', $secret);
    $kod = trim(php_in_pkg('echo \AilemNerede\Admin\Totp::code(' . var_export($secret, true) . ');'));
    $a = [];
    [$s] = yonetici_giris_yap('totp_tekrar', 'dogru-sifre-12345', $a, $kod);
    check('Kodla ilk giriş 302', $s === 302, $s);
    $b = [];
    [$s, $body] = yonetici_giris_yap('totp_tekrar', 'dogru-sifre-12345', $b, $kod);
    check('Aynı kod ikinci kez kullanılamaz', $s === 401 && str_contains($body, 'Doğrulama kodu'), [$s, substr(strip_tags($body), 0, 200)]);
};

$tests['totp_eszamanli_giris'] = static function (): void {
    global $PKG;
    hiz_sinirini_sifirla();
    $secret = trim(php_in_pkg('echo \AilemNerede\Admin\Totp::generateSecret();'));
    yonetici_olustur('totp_yaris', 'dogru-sifre-12345', $secret);
    $calistir = static function (array $kaymalar) use ($PKG, $secret): array {
        $bas = microtime(true) + 1.5;
        $islemler = [];
        foreach ($kaymalar as $i => [$kayma, $gecikme]) {
            $dosya = tempnam(sys_get_temp_dir(), 'an') . '.php';
            file_put_contents($dosya, "<?php\nrequire '$PKG/public_html/src/bootstrap.php';\n"
                . '$_SERVER["REMOTE_ADDR"] = "10.9.9.' . ($i + 1) . '";'
                . '$kod = \AilemNerede\Admin\Totp::code(' . var_export($secret, true) . ', null, ' . $kayma . ');'
                . '\AilemNerede\Core\Db::pdo();'
                . 'while (microtime(true) < ' . ($bas + $gecikme) . ') { usleep(50); }'
                . 'echo \AilemNerede\Admin\AdminAuth::login("totp_yaris", "dogru-sifre-12345", $kod) ? "evet" : "hayir";');
            $islemler[] = [proc_open([PHP_BINARY, $dosya], [1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $borular), $borular, $dosya];
        }
        $sonuc = [];
        foreach ($islemler as [$p, $borular, $dosya]) {
            $sonuc[] = trim(stream_get_contents($borular[1]) . stream_get_contents($borular[2]));
            proc_close($p);
            unlink($dosya);
        }
        return $sonuc;
    };
    // Kodlar 30 sn'lik adıma bağlı: sınıra yakınsa bekle ki iki işlem aynı adımda kod üretsin
    $sinirdanUzak = static function (): void {
        while (30 - time() % 30 < 5) {
            usleep(200000);
        }
    };
    $sinirdanUzak();
    $sonuc = $calistir([[0, 0], [0, 0]]);
    sort($sonuc);
    check('Aynı kodla aynı anda iki giriş: yalnızca biri kabul edilir', $sonuc === ['evet', 'hayir'], $sonuc);
    hiz_sinirini_sifirla();
    $sinirdanUzak();
    $adim = intdiv(time(), 30);
    db()->exec('UPDATE admin_users SET totp_last_counter = ' . ($adim - 1) . " WHERE username = 'totp_yaris'");
    $calistir([[1, 0], [0, 0.03]]);
    $sonra = (int) db()->query("SELECT totp_last_counter FROM admin_users WHERE username = 'totp_yaris'")->fetchColumn();
    check('Eşzamanlı girişlerde kayıtlı adım geriye gitmez', $sonra === $adim + 1, [$adim, $sonra]);
    hiz_sinirini_sifirla();
};

$tests['basarili_giris_sinira_sayilmaz'] = static function (): void {
    hiz_sinirini_sifirla();
    yonetici_olustur('cok_giris', 'dogru-sifre-12345');
    $durumlar = [];
    for ($i = 0; $i < 7; $i++) {
        $j = [];
        [$durumlar[]] = yonetici_giris_yap('cok_giris', 'dogru-sifre-12345', $j);
    }
    check('Art arda 7 başarılı giriş hız sınırına takılmaz', array_unique($durumlar) === [302], $durumlar);
    hiz_sinirini_sifirla();
};

$tests['migration_yarim_kalmis'] = static function (): void {
    global $PKG;
    db()->exec("DELETE FROM schema_migrations WHERE version = '003_yonetim'");
    exec(PHP_BINARY . ' ' . escapeshellarg("$PKG/public_html/database/migrate.php") . ' 2>&1', $out, $code);
    $var = (int) db()->query("SELECT COUNT(*) FROM schema_migrations WHERE version = '003_yonetim'")->fetchColumn();
    check('Tabloları zaten kurulmuş migration yeniden çalışınca takılmaz, kaydı yazılır', $code === 0 && $var === 1, [$code, implode("\n", $out)]);
};

$tests['kilit_yazilamazsa_hata'] = static function (): void {
    $hedef = kurulum_dosya('yazilamaz-' . bin2hex(random_bytes(3)) . '.php');
    mkdir($hedef);
    $out = php_in_pkg('$m = new ReflectionMethod(\AilemNerede\Setup\Wizard::class, "writePhp"); $m->setAccessible(true);'
        . ' try { $m->invoke(null, ' . var_export($hedef, true) . ', ["a" => 1]); echo "sessiz"; } catch (Throwable $e) { echo "hata"; }');
    @rmdir($hedef);
    foreach (glob(dirname($hedef) . '/.kurulum-*') ?: [] as $f) {
        @unlink($f);
    }
    check('Kurulum dosyası yazılamazsa sessizce geçilmez', trim($out) === 'hata', $out);
};

$tests['panel_hata_sayfasi'] = static function (): void {
    $jar = yonetici_oturumu();
    db()->exec('RENAME TABLE system_state TO system_state_yedek');
    [$s, $b] = http('GET', '/yonetim', null, [], $jar);
    db()->exec('RENAME TABLE system_state_yedek TO system_state');
    check('Paneldeki beklenmeyen hata 500 ve panel düzeninde ileti', $s === 500 && str_contains($b, 'Beklenmeyen bir hata') && !str_contains($b, 'SQLSTATE'), [$s, substr(strip_tags($b), 0, 300)]);
};

$tests['z_isaretci_sinir_ve_kaynak'] = static function (): void {
    $ua = CHROME_UA . ' isaret-' . bin2hex(random_bytes(3));
    $once = son_ziyaret_id();
    [$s] = http('POST', '/z', ['p' => '/app/', 'r' => 'https://www.google.com/search?q=aile', 'u' => 'kampanya'], ['User-Agent' => $ua, 'Content-Type' => 'application/x-www-form-urlencoded']);
    $rows = ziyaretler_sonra($once);
    check('/app ziyaretinde gelinen site ve utm_source işaretçiden alınır', count($rows) === 1 && $rows[0]['referrer_host'] === 'www.google.com' && $rows[0]['utm_source'] === 'kampanya', $rows);
    for ($i = 0; $i < 105; $i++) {
        http('POST', '/z', ['p' => '/app/x'], ['User-Agent' => $ua, 'Content-Type' => 'application/x-www-form-urlencoded']);
    }
    $n = count(ziyaretler_sonra($once));
    check('Aynı ziyaretçi günde en çok 100 web uygulaması kaydı açabilir', $n === 100, $n);
};

$tests['yonetim_kayit_saklama'] = static function (): void {
    global $PKG;
    $pdo = db();
    $pdo->exec("INSERT INTO admin_audit (admin_id, action, target, details, ip, created_at) VALUES (NULL, 'eski.kayit', 'x', NULL, '127.0.0.1', UTC_TIMESTAMP() - INTERVAL 800 DAY)");
    $pdo->exec("INSERT INTO admin_audit (admin_id, action, target, details, ip, created_at) VALUES (NULL, 'yeni.kayit', 'x', NULL, '127.0.0.1', UTC_TIMESTAMP() - INTERVAL 10 DAY)");
    $aid = (int) $pdo->query("SELECT id FROM admin_users ORDER BY id LIMIT 1")->fetchColumn();
    $pdo->prepare("INSERT INTO admin_sessions (admin_id, token_hash, csrf, expires_at) VALUES (?, ?, ?, UTC_TIMESTAMP() - INTERVAL 1 DAY)")
        ->execute([$aid, hash('sha256', 'eski-' . bin2hex(random_bytes(4))), bin2hex(random_bytes(8))]);
    shell_exec(PHP_BINARY . ' ' . escapeshellarg("$PKG/public_html/cron/temizlik.php") . ' 2>&1');
    $eski = (int) $pdo->query("SELECT COUNT(*) FROM admin_audit WHERE action = 'eski.kayit'")->fetchColumn();
    $yeni = (int) $pdo->query("SELECT COUNT(*) FROM admin_audit WHERE action = 'yeni.kayit'")->fetchColumn();
    $oturum = (int) $pdo->query('SELECT COUNT(*) FROM admin_sessions WHERE expires_at < UTC_TIMESTAMP()')->fetchColumn();
    check('İşlem günlüğü 730 günden eskiyse silinir, yenisi durur', $eski === 0 && $yeni >= 1, [$eski, $yeni]);
    check('Süresi dolmuş yönetici oturumları silinir', $oturum === 0, $oturum);
};

$tests['eposta_aramasi_turkce_buyuk_i'] = static function (): void {
    $jar = yonetici_oturumu();
    $email = tek_eposta('irem');
    register_user($email, 'Deneme Kişi');
    [$s, $b] = http('GET', '/yonetim/kullanicilar?q=' . rawurlencode('İREM'), null, [], $jar);
    check("E-posta aramasında 'İREM' irem@ adresini bulur", $s === 200 && str_contains($b, $email), [$s, substr(strip_tags($b), 0, 300)]);
};

$tests['kvkk_harita_saglayicisi'] = static function (): void {
    [$s, $b] = http('GET', '/kvkk');
    $metin = html_entity_decode(strip_tags($b));
    check('Aydınlatma metni haritanın sağlayıcısını (OpenFreeMap) adıyla yazar', $s === 200 && str_contains($metin, 'OpenFreeMap'), substr($metin, (int) strpos($metin, 'Harita'), 300));
    check('Eski varsayılan sağlayıcı (OpenStreetMap Vakfı) artık yazılmaz', !str_contains($metin, 'OpenStreetMap Vakfı'), '');
    check('Web sürümündeki kütüphane kaynağı da yazılır', str_contains($metin, 'unpkg.com'), '');
};

$tests['gizlilik_kaza_algilama'] = static function (): void {
    $beklenen = [
        '/gizlilik' => ['Kaza algılama', "112'nin yerini tutmaz", 'ham verisi telefondan çıkmaz', 'sigorta şirketlerine', '90 gün'],
        '/kvkk' => ['Kaza algılama', "112'nin yerini tutmaz", 'en yüksek darbe', 'sigorta şirketlerine ya da acentelere verilmez', '90 gün'],
        '/en/privacy' => ['Crash detection', 'does not replace 112', 'never leaves your phone', 'insurance companies', '90 days'],
        '/en/privacy-notice' => ['Crash detection', 'does not replace 112', 'peak impact', 'never given to insurance companies', '90 days'],
    ];
    foreach ($beklenen as $yol => $parcalar) {
        [$s, $b] = http('GET', $yol);
        $metin = html_entity_decode(strip_tags($b), ENT_QUOTES);
        $eksik = array_values(array_filter($parcalar, static fn ($p) => !str_contains($metin, $p)));
        check("$yol kaza algılamayı anlatır", $s === 200 && $eksik === [], [$s, $eksik]);
        check("$yol metin sürümü 2026-12-v10", str_contains($metin, '2026-12-v10'), '');
        check("$yol \"hayat kurtarır\" ya da \"her kazayı algılar\" demez", !preg_match('/hayat kurtar|her kazayı algılar|saves lives|detects every crash/iu', $metin), '');
    }
};

$tests['sayfalar_calisir'] = static function (): void {
    foreach (['/', '/kvkk', '/gizlilik', '/kosullar', '/hesap-silme', '/davet/ABC123'] as $p) {
        [$s, $b] = http('GET', $p);
        check("$p 200 ve HTML", $s === 200 && str_contains($b, '<html'), [$s, substr($b, 0, 200)]);
    }
    [$s, $r] = api('GET', '/health');
    check('/api/v1/health çalışır', $s === 200 && ($r['ok'] ?? false) === true, $r);
    check('/api/v1/health paketin sürümünü söyler', ($r['version'] ?? '') === '1.2.3 (45) · 0123456', $r);
    [$s, $b] = http('GET', '/app/olmayan/yol');
    check('/app derin bağlantı web uygulaması kabuğunu döndürür', $s === 200 && str_contains($b, 'flutter_bootstrap.js'), [$s, substr($b, 0, 200)]);
    [$s] = http('GET', '/yok-boyle-sayfa');
    check('Bilinmeyen sayfa 404', $s === 404, $s);
};

$tests['gizlilik_uzaktan_guncelleme'] = static function (): void {
    // Uzaktan küçük güncelleme (Shorebird): ne gittiği, ne gitmediği, yurt dışı aktarım ve dayanağı yazılır.
    // Dayanak ayrı, isteğe bağlı açık rızadır (bildirimlerdeki gibi); sorgu yalnızca rızadan sonra yapılır,
    // rıza Ben > Hesap ayarları'ndan geri alınır.
    $beklenen = [
        '/gizlilik' => ['Uygulama güncellemeleri', 'Shorebird', 'rastgele bir kurulum kimliği', 'konumun', 'ABD', 'açık rıza', 'Küçük güncellemeleri otomatik al', 'Ben > Hesap ayarları', 'varsayılan olarak kapalı'],
        '/kvkk' => ['Uygulama güncellemeleri', 'Shorebird', 'rastgele bir kurulum kimliği', 'konumunuz', 'ABD', 'KVKK m.9', 'KVKK m.5/1', 'ayrıca verdiğiniz', 'Ben > Hesap ayarları', 'varsayılan olarak kapalı'],
        '/en/privacy' => ['App updates', 'Shorebird', 'random install ID', 'your location', 'United States', 'explicit consent', 'Get small updates automatically', 'Me > Account settings', 'off by default'],
        '/en/privacy-notice' => ['App updates', 'Shorebird', 'random install ID', 'your location', 'United States', 'KVKK Art. 9', 'KVKK Art. 5/1', 'separate', 'Me > Account settings', 'off by default'],
    ];
    foreach ($beklenen as $yol => $parcalar) {
        [$s, $b] = http('GET', $yol);
        $metin = html_entity_decode(strip_tags($b), ENT_QUOTES);
        $eksik = array_values(array_filter($parcalar, static fn ($p) => !str_contains($metin, $p)));
        check("$yol uzaktan güncellemeyi (Shorebird) anlatır", $s === 200 && $eksik === [], [$s, $eksik]);
        // Eski dayanak (meşru menfaat) ve "giriş yapınca sorulur" artık yazılmaz
        $eski = array_values(array_filter(['hata düzeltmelerini mağaza güncellemesi beklemeden iletmek:', 'bug fixes without waiting for a store update, so that', 'hesabınıza giriş yaptıktan sonra, açıldığında', 'hesabına giriş yaptıktan sonra, açıldığında', 'after you sign in to your account, when it opens'], static fn ($p) => str_contains($metin, $p)));
        check("$yol güncellemeleri meşru menfaate ya da yalnızca girişe bağlamaz", $eski === [], $eski);
    }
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
