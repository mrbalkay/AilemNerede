<?php
declare(strict_types=1);

// Hesap ekranı uçtan uca testi: bildirim tercihleri, şifre değiştirme, profil fotoğrafı, e-posta değiştirme.
// Çalışan sunucu ister (api_test.php gibi):
//   php -S 127.0.0.1:8080 -t public tests/dev-router.php &
//   AN_APP_ENV=test AN_DB_... php tests/hesap_test.php http://127.0.0.1:8080

spl_autoload_register(static function (string $class): void {
    $prefix = 'AilemNerede\\';
    if (strncmp($class, $prefix, strlen($prefix)) === 0) {
        require dirname(__DIR__) . '/src/' . str_replace('\\', '/', substr($class, strlen($prefix))) . '.php';
    }
});

use AilemNerede\Core\Config;
use AilemNerede\Services\Events;

Config::load(dirname(__DIR__) . '/config');

$base = rtrim($argv[1] ?? 'http://127.0.0.1:8080', '/') . '/api/v1';
$mailFile = sys_get_temp_dir() . '/ailemnerede-test-mail.jsonl';

$failures = 0;
$passed = 0;

function call(string $method, string $path, ?array $body = null, ?string $token = null): array
{
    [$status, , $raw] = callRaw($method, $path, $body, $token);
    return [$status, $raw === '' ? [] : (json_decode($raw, true) ?? ['_raw' => $raw])];
}

/** @return array{0:int,1:string,2:string} durum, içerik türü, gövde */
function callRaw(string $method, string $path, ?array $body = null, ?string $token = null): array
{
    global $base;
    $ch = curl_init($base . $path);
    $headers = ['Accept: application/json'];
    if ($body !== null) {
        $headers[] = 'Content-Type: application/json';
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body));
    }
    if ($token !== null) {
        $headers[] = 'Authorization: Bearer ' . $token;
    }
    curl_setopt_array($ch, [
        CURLOPT_CUSTOMREQUEST => $method,
        CURLOPT_HTTPHEADER => $headers,
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_TIMEOUT => 20,
    ]);
    $raw = (string) curl_exec($ch);
    $status = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    $type = (string) curl_getinfo($ch, CURLINFO_CONTENT_TYPE);
    curl_close($ch);
    return [$status, $type, $raw];
}

function check(string $label, bool $ok, mixed $ctx = null): void
{
    global $failures, $passed;
    if ($ok) {
        $passed++;
        echo "  ✓ $label\n";
    } else {
        $failures++;
        echo "  ✗ $label\n";
        if ($ctx !== null) {
            echo '    ' . substr(json_encode($ctx, JSON_UNESCAPED_UNICODE | JSON_INVALID_UTF8_SUBSTITUTE), 0, 600) . "\n";
        }
    }
}

function db(): PDO
{
    static $pdo = null;
    return $pdo ??= new PDO(
        sprintf('mysql:host=%s;port=%s;dbname=%s;charset=utf8mb4', getenv('AN_DB_HOST') ?: '127.0.0.1', getenv('AN_DB_PORT') ?: '3306', getenv('AN_DB_NAME') ?: 'ailemnerede_test'),
        getenv('AN_DB_USER') ?: 'an',
        getenv('AN_DB_PASS') ?: 'an',
        [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]
    );
}

function device(): array
{
    return ['install_id' => sprintf('%08x-%04x-4%03x-a%03x-%012x', random_int(0, 0xffffffff), random_int(0, 0xffff), random_int(0, 0xfff), random_int(0, 0xfff), random_int(0, 0xffffffffffff)), 'platform' => 'android', 'app_version' => '1.1.0'];
}

/** @return array{0:string,1:int} jeton, kullanıcı kimliği */
function kaydol(string $ad, string $eposta, string $sifre = 'gizli-sifre-1'): array
{
    [$s, $r] = call('POST', '/auth/register', ['name' => $ad, 'email' => $eposta, 'password' => $sifre, 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true], 'device' => device()]);
    if ($s !== 201) {
        fwrite(STDERR, "Kayıt başarısız: $s " . json_encode($r) . "\n");
        exit(1);
    }
    return [$r['token'], (int) $r['user']['id']];
}

function giris(string $eposta, string $sifre = 'gizli-sifre-1'): string
{
    [, $r] = call('POST', '/auth/login', ['email' => $eposta, 'password' => $sifre, 'device' => device()]);
    return (string) ($r['token'] ?? '');
}

/** @return list<array{to:string,subject:string,text:string}> bu adrese giden e-postalar */
function postalar(string $to): array
{
    global $mailFile;
    $out = [];
    foreach (@file($mailFile, FILE_IGNORE_NEW_LINES) ?: [] as $line) {
        $m = json_decode($line, true);
        if (is_array($m) && strcasecmp((string) ($m['to'] ?? ''), $to) === 0) {
            $out[] = $m;
        }
    }
    return $out;
}

$run = bin2hex(random_bytes(3));
$aEmail = "hesap-a+$run@example.com";
$bEmail = "hesap-b+$run@example.com";
$cEmail = "hesap-c+$run@example.com";
[$A, $aId] = kaydol('Ayşe', $aEmail);
[$B, $bId] = kaydol('Burak', $bEmail);
[$C, $cId] = kaydol('Cem', $cEmail);

echo "Bildirim tercihleri\n";
[$s, $r] = call('GET', '/me', null, $A);
check('bildirim tercihleri varsayılan açık', $s === 200 && ($r['user']['notify_battery_low'] ?? null) === true
    && ($r['user']['notify_trips'] ?? null) === true && array_key_exists('photo_version', $r['user'] ?? []) && $r['user']['photo_version'] === null, $r);
[$s, $r] = call('PATCH', '/me', ['notify_battery_low' => false], $A);
check('bildirim tercihi kapatılır', $s === 200 && ($r['user']['notify_battery_low'] ?? null) === false && ($r['user']['notify_trips'] ?? null) === true, $r);
[$s, $r] = call('PATCH', '/me', ['notify_trips' => 'evet'], $A);
check('bildirim tercihi boolean olmalı', $s === 400, $r);
$alicilar = Events::bildirimAlicilari('battery_low', [$aId, $bId]);
check('düşük pil bildirimi tercihe uyar', $alicilar === [$bId], $alicilar);
check('yolculuk bildirimi ayrı tercih', Events::bildirimAlicilari('trip_completed', [$aId, $bId]) === [$aId, $bId]);
check('diğer bildirimler süzülmez', Events::bildirimAlicilari('sos', [$aId, $bId]) === [$aId, $bId]);
check('boş alıcı listesi', Events::bildirimAlicilari('battery_low', []) === []);

echo "Şifre değiştirme\n";
$A2 = giris($aEmail);
$jeton = fn (string $t) => (int) db()->query("SELECT device_id FROM sessions WHERE token_hash = '" . hash('sha256', $t) . "'")->fetchColumn();
$d1 = $jeton($A);
$d2 = $jeton($A2);
db()->prepare("UPDATE devices SET push_token = 'jeton-bir-1234' WHERE id = ?")->execute([$d1]);
db()->prepare("UPDATE devices SET push_token = 'jeton-iki-1234' WHERE id = ?")->execute([$d2]);
[$s, $r] = call('PATCH', '/me', ['current_password' => 'yanlis-sifre', 'password' => 'yeni-sifre-12'], $A);
[$s2] = call('GET', '/me', null, $A2);
check('yanlış mevcut şifre', $s === 400 && ($r['error']['code'] ?? '') === 'invalid_credentials' && $s2 === 200, $r);
[$s, $r] = call('PATCH', '/me', ['current_password' => 'gizli-sifre-1', 'password' => 'yeni-sifre-12'], $A);
[$s1] = call('GET', '/me', null, $A);
[$s2] = call('GET', '/me', null, $A2);
check('şifre değişince diğer oturum kapanır, bu oturum açık kalır', $s === 200 && $s1 === 200 && $s2 === 401, [$s, $s1, $s2, $r]);
$jetonlar = db()->query("SELECT id, push_token FROM devices WHERE id IN ($d1, $d2)")->fetchAll(PDO::FETCH_KEY_PAIR);
check('diğer cihazın bildirim jetonu boşalır', ($jetonlar[$d1] ?? null) === 'jeton-bir-1234' && array_key_exists($d2, $jetonlar) && $jetonlar[$d2] === null, $jetonlar);
check('yeni şifreyle giriş', giris($aEmail, 'yeni-sifre-12') !== '');

echo "\n$passed başarılı, $failures başarısız\n";
exit($failures === 0 ? 0 : 1);
