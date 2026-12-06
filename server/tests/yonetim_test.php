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
