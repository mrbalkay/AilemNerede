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

use AilemNerede\Controllers\AuthController;
use AilemNerede\Core\Config;
use AilemNerede\Core\Deferred;
use AilemNerede\Core\Dil;
use AilemNerede\Core\HttpException;
use AilemNerede\Services\Push;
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

echo "Profil fotoğrafı\n";
/** GD ile düz renkli resim üretir */
function resim(int $w, int $h, string $tur = 'png'): string
{
    $im = imagecreatetruecolor($w, $h);
    imagefill($im, 0, 0, imagecolorallocate($im, 20, 120, 200));
    ob_start();
    $tur === 'png' ? imagepng($im) : imagejpeg($im, null, 90);
    return (string) ob_get_clean();
}
// A ve B aynı çemberde; C dışarıda
[, $r] = call('POST', '/circles', ['name' => 'Foto'], $B);
$fcid = (int) ($r['circle']['id'] ?? 0);
$kod = $r['circle']['invite']['code'] ?? '';
[$s, $r] = call('POST', '/circles/join', ['code' => $kod], $A);
check('(hazırlık) A çembere katılır', $s === 200 || $s === 201, $r);
$A = giris($aEmail, 'yeni-sifre-12');
[, $r] = call('GET', '/me', null, $A);
$ozet = array_values(array_filter($r['circles'] ?? [], fn ($c) => $c['id'] === $fcid))[0] ?? [];
check('/me çember özetinde üye sayısı', ($ozet['member_count'] ?? null) === 2, $ozet);

[$s, $r] = call('POST', '/me/photo', ['photo' => base64_encode(resim(800, 600))], $A);
check('fotoğraf yüklenir', $s === 200 && is_int($r['user']['photo_version'] ?? null), $r);
$surum = $r['user']['photo_version'] ?? 0;
[$s, $tur, $govde] = callRaw('GET', "/users/$aId/photo?v=$surum", null, $A);
$boyut = $govde !== '' ? @getimagesizefromstring($govde) : false;
check('kare 512 JPEG olur', $s === 200 && str_starts_with($tur, 'image/jpeg') && $boyut !== false && $boyut[0] === 512 && $boyut[1] === 512, [$s, $tur, $boyut]);

// GD çıktısına elle Exif (APP1) bölümü eklenir: içinde konum olduğunu varsay
$jpeg = resim(300, 300, 'jpeg');
$exif = "Exif\0\0" . str_repeat('GPS-41.0,29.0;', 20);
$exifli = substr($jpeg, 0, 2) . "\xFF\xE1" . pack('n', strlen($exif) + 2) . $exif . substr($jpeg, 2);
check('(hazırlık) Exif eklendi', str_contains($exifli, 'Exif') && @getimagesizefromstring($exifli) !== false);
[$s, $r] = call('POST', '/me/photo', ['photo' => base64_encode($exifli)], $A);
[, , $govde] = callRaw('GET', "/users/$aId/photo", null, $A);
check('EXIF atılır', $s === 200 && $govde !== '' && !str_contains($govde, 'Exif') && !str_contains($govde, 'GPS-41'), $s);
// Telefon fotoğrafı: pikseller yan, EXIF Orientation=6 (90° saat yönünde döndürülerek gösterilir).
// Saklanan resmin sol yarısı kırmızı, sağ yarısı mavi: doğru döndürülünce kırmızı üstte olur.
$yan = imagecreatetruecolor(800, 600);
imagefilledrectangle($yan, 0, 0, 399, 599, imagecolorallocate($yan, 220, 20, 20));
imagefilledrectangle($yan, 400, 0, 799, 599, imagecolorallocate($yan, 20, 20, 220));
ob_start();
imagejpeg($yan, null, 95);
$yanJpeg = (string) ob_get_clean();
$tiff = "MM\0*" . pack('N', 8) . pack('n', 1) . pack('nnN', 0x0112, 3, 1) . pack('nn', 6, 0) . pack('N', 0);
$app1 = "Exif\0\0" . $tiff;
$yonlu = substr($yanJpeg, 0, 2) . "\xFF\xE1" . pack('n', strlen($app1) + 2) . $app1 . substr($yanJpeg, 2);
[$s, $r] = call('POST', '/me/photo', ['photo' => base64_encode($yonlu)], $A);
[, , $govde] = callRaw('GET', "/users/$aId/photo", null, $A);
$im = $govde !== '' ? @imagecreatefromstring($govde) : false;
$renk = function ($im, int $x, int $y): array {
    $c = imagecolorat($im, $x, $y);
    return [($c >> 16) & 0xFF, $c & 0xFF];
};
[$ustK, $ustM] = $im ? $renk($im, 256, 40) : [0, 0];
[$altK, $altM] = $im ? $renk($im, 256, 470) : [0, 0];
check('EXIF yönü uygulanır (yan çekilmiş fotoğraf dik görünür)', $s === 200 && $ustK > 150 && $ustM < 100 && $altM > 150 && $altK < 100, [$s, $ustK, $ustM, $altK, $altM]);
[$s, $r] = call('POST', '/me/photo', ['photo' => base64_encode($exifli)], $A);
[, , $govde] = callRaw('GET', "/users/$aId/photo", null, $A);
check('küçük kare kendi boyutunda kalır', (@getimagesizefromstring($govde) ?: [0])[0] === 300);
check('yeni yükleme sürümü değiştirir', ($r['user']['photo_version'] ?? 0) !== $surum, $r);

[$s, $r] = call('POST', '/me/photo', ['photo' => base64_encode('merhaba')], $A);
check('resim olmayan veri reddedilir', $s === 400 && ($r['error']['code'] ?? '') === 'invalid_image', $r);
[$s, $r] = call('POST', '/me/photo', ['photo' => base64_encode(resim(40, 40))], $A);
check('çok küçük resim reddedilir', $s === 400 && ($r['error']['code'] ?? '') === 'invalid_image', $r);
[$s, $r] = call('POST', '/me/photo', ['photo' => base64_encode(str_repeat("\0", 700_001))], $A);
check('çok büyük fotoğraf reddedilir', $s === 400 && ($r['error']['code'] ?? '') === 'invalid_image', $r);
[$s, $r] = call('POST', '/me/photo', ['photo' => '***'], $A);
check('base64 olmayan veri reddedilir', $s === 400, $r);

[$s, $tur] = callRaw('GET', "/users/$aId/photo", null, $B);
check('çember üyesi fotoğrafı görür', $s === 200 && str_starts_with($tur, 'image/jpeg'), $s);
[$s, $r] = call('GET', "/users/$aId/photo", null, $C);
check('çember dışı fotoğraf 404', $s === 404, $r);
[$s, $r] = call('GET', "/users/$bId/photo", null, $A);
check('fotoğrafı olmayan 404 (aynı yanıt)', $s === 404, $r);
[$s] = callRaw('GET', "/users/$aId/photo");
check('jetonsuz fotoğraf 401', $s === 401);

[$s, $r] = call('GET', "/circles/$fcid", null, $B);
$uye = array_values(array_filter($r['members'] ?? [], fn ($m) => $m['id'] === $aId))[0] ?? [];
check('üye çıktısında photo_version', is_int($uye['photo_version'] ?? null), $uye);
$uyeB = array_values(array_filter($r['members'] ?? [], fn ($m) => $m['id'] === $bId))[0] ?? [];
check('fotoğrafsız üyede photo_version null', array_key_exists('photo_version', $uyeB) && $uyeB['photo_version'] === null, $uyeB);

[$s, $r] = call('GET', '/me/export', null, $A);
check('veri indirmede fotoğraf', $s === 200 && ($r['photo']['format'] ?? '') === 'jpeg' && @getimagesizefromstring(base64_decode((string) ($r['photo']['base64'] ?? ''))) !== false, array_keys($r));

[$s, $r] = call('DELETE', "/circles/$fcid/members/$aId", null, $A);
[$s2] = call('GET', "/users/$aId/photo", null, $B);
check('çemberden çıkınca fotoğraf 404', ($s === 200 || $s === 204) && $s2 === 404, [$s, $r, $s2]);

[$s, $r] = call('DELETE', '/me/photo', null, $A);
[$s2] = call('GET', "/users/$aId/photo", null, $A);
check('fotoğraf silinir', $s === 200 && array_key_exists('photo_version', $r['user'] ?? []) && $r['user']['photo_version'] === null && $s2 === 404, $r);

[$s, $r] = call('POST', '/me/photo', ['photo' => base64_encode(resim(200, 200))], $C);
[$s] = call('DELETE', '/me', ['password' => 'gizli-sifre-1'], $C);
$kalan = (int) db()->query("SELECT COUNT(*) FROM user_photos WHERE user_id = $cId")->fetchColumn();
check('hesap silinince fotoğraf silinir', $s === 204 && $kalan === 0, [$s, $kalan]);

echo "E-posta değiştirme\n";
$kodu = function (string $to): string {
    $son = array_values(array_filter(postalar($to), fn ($m) => preg_match('/\b\d{6}\b/', $m['text'])));
    preg_match('/\b(\d{6})\b/', end($son)['text'] ?? '', $m);
    return $m[1] ?? '';
};
$yeni = "hesap-yeni+$run@example.com";
[$s, $r] = call('POST', '/me/email', ['email' => $yeni, 'current_password' => 'yanlis'], $B);
check('yanlış şifreyle kod gitmez', $s === 400 && ($r['error']['code'] ?? '') === 'invalid_credentials' && postalar($yeni) === [], $r);
[$s, $r] = call('POST', '/me/email', ['email' => $bEmail, 'current_password' => 'gizli-sifre-1'], $B);
check('aynı adres reddedilir', $s === 400, $r);
[$s, $r] = call('POST', '/me/email', ['email' => 'adres-degil', 'current_password' => 'gizli-sifre-1'], $B);
check('geçersiz adres reddedilir', $s === 400, $r);

[$s, $r] = call('POST', '/me/email', ['email' => $yeni, 'current_password' => 'gizli-sifre-1'], $B);
$k1 = $kodu($yeni);
check('kod yeni adrese gider', $s === 200 && ($r['ok'] ?? false) === true && $k1 !== '' && str_contains(postalar($yeni)[0]['text'] ?? '', '15 dakika'), $r);
[$s, $r] = call('POST', '/me/email', ['email' => $yeni, 'current_password' => 'gizli-sifre-1'], $B);
$k2 = $kodu($yeni);
[$s, $r] = call('POST', '/me/email/verify', ['code' => $k1], $B);
check('yeni istek eski kodu geçersiz kılar', $k1 === $k2 || $s === 400, [$s, $r]);
$yanlis = $k2 === '000000' ? '111111' : '000000';
[$s, $r] = call('POST', '/me/email/verify', ['code' => $yanlis], $B);
check('yanlış kod reddedilir', $s === 400 && ($r['error']['message'] ?? '') === 'Kod geçersiz veya süresi dolmuş.', $r);
[$s, $r] = call('POST', '/me/email/verify', ['code' => 'abc'], $B);
check('altı haneli olmayan kod reddedilir', $s === 400, $r);

db()->prepare('UPDATE email_changes SET expires_at = UTC_TIMESTAMP() - INTERVAL 1 MINUTE WHERE user_id = ? AND used_at IS NULL')->execute([$bId]);
[$s, $r] = call('POST', '/me/email/verify', ['code' => $k2], $B);
check('süresi dolan kod geçmez', $s === 400, $r);

[$s, $r] = call('POST', '/me/email', ['email' => $yeni, 'current_password' => 'gizli-sifre-1'], $B);
$k3 = $kodu($yeni);
$yanlis = $k3 === '000000' ? '111111' : '000000';
for ($i = 0; $i < 5; $i++) {
    call('POST', '/me/email/verify', ['code' => $yanlis], $B);
}
[$s, $r] = call('POST', '/me/email/verify', ['code' => $k3], $B);
check('beş yanlıştan sonra doğru kod da geçmez', $s === 400, $r);

[$s, $r] = call('POST', '/me/email', ['email' => $yeni, 'current_password' => 'gizli-sifre-1'], $B);
$k4 = $kodu($yeni);
[$s, $r] = call('POST', '/me/email/verify', ['code' => $k4], $B);
check('doğru kodla e-posta değişir', $s === 200 && ($r['user']['email'] ?? '') === $yeni, $r);
check('yeni adresle giriş', giris($yeni) !== '');
check('eski adresle giriş yapılamaz', giris($bEmail) === '');
$eski = array_values(array_filter(postalar($bEmail), fn ($m) => str_contains($m['subject'], 'değiştirildi')));
$maskeli = substr($yeni, 0, 1) . '***@example.com';
check('eski adrese bilgi gider', count($eski) === 1 && str_contains($eski[0]['text'], $maskeli) && !str_contains($eski[0]['text'], $yeni), $eski);
$destek = (string) Config::get('legal.contact_email', '');
check('bilgi e-postası yanıtlamaya değil destek adresine yönlendirir', count($eski) === 1 && !str_contains($eski[0]['text'], 'yanıtlayarak')
    && ($destek === '' || str_contains($eski[0]['text'], $destek)), [$destek, $eski[0]['text'] ?? '']);

[$s, $r] = call('POST', '/me/email/verify', ['code' => $k4], $B);
check('kod ikinci kez kullanılamaz', $s === 400, $r);

// Kullanılan adres: yanıt aynı, o adrese kod gitmez, diğer hesap değişmez
$once = count(postalar($aEmail));
[$s, $r] = call('POST', '/me/email', ['email' => strtoupper($aEmail), 'current_password' => 'gizli-sifre-1'], $B);
$gelen = array_slice(postalar($aEmail), $once);
[$s2, $r2] = call('POST', '/me/email/verify', ['code' => '123456'], $B);
[, $ra] = call('GET', '/me', null, $A);
check('kullanılan adres sızdırılmaz', $s === 200 && ($r['ok'] ?? false) === true && count($gelen) === 1
    && !preg_match('/\b\d{6}\b/', $gelen[0]['text']) && str_contains($gelen[0]['text'], 'zaten')
    && $s2 === 400 && ($ra['user']['email'] ?? '') === $aEmail, [$r, $gelen, $s2]);

echo "Şifre denemesi sınırı\n";
[$D, $dId] = kaydol('Deniz', "hesap-d+$run@example.com");
$durumlar = [];
for ($i = 0; $i < 10; $i++) {
    [$durumlar[]] = call('PATCH', '/me', ['current_password' => "yanlis-$i", 'password' => 'yeni-sifre-12'], $D);
}
[$s11] = call('PATCH', '/me', ['current_password' => 'gizli-sifre-1', 'password' => 'yeni-sifre-12'], $D);
[$sSil] = call('DELETE', '/me', ['password' => 'gizli-sifre-1'], $D);
check('mevcut şifre denemeleri saatte 10 ile sınırlı', array_unique($durumlar) === [400] && $s11 === 429 && $sSil === 429, [$durumlar, $s11, $sSil]);
[$s] = call('PATCH', '/me', ['name' => 'Deniz K'], $D);
check('şifresiz profil değişikliği sınırdan etkilenmez', $s === 200, $s);

echo "Bildirim kanal şeması\n";
$kanalSemasi = fn (string $install) => db()->query("SELECT channel_schema FROM devices WHERE install_id = '$install'")->fetchColumn();
$cihaz = device();
[$s, $r] = call('POST', '/devices', $cihaz + ['channel_schema' => 2], $D);
check('yeni uygulama kanal şemasını bildirir', $s === 200 && (int) $kanalSemasi($cihaz['install_id']) === 2, [$s, $kanalSemasi($cihaz['install_id'])]);
check('sunucu kaydettiği şemayı yanıtta onaylar', ($r['channel_schema'] ?? null) === 2, $r);
[$s, $r] = call('POST', '/devices', $cihaz, $D);
check('eski uygulamaya dönülünce şema silinir', $s === 200 && $kanalSemasi($cihaz['install_id']) === null && array_key_exists('channel_schema', $r) && $r['channel_schema'] === null, [$kanalSemasi($cihaz['install_id']), $r]);
[$s] = call('POST', '/devices', $cihaz + ['channel_schema' => 2], $D);
[$s2] = call('POST', '/devices', ['install_id' => $cihaz['install_id'], 'platform' => 'android'], $D);
check('sürümsüz kayıt şemayı korur', $s2 === 200 && (int) $kanalSemasi($cihaz['install_id']) === 2, $kanalSemasi($cihaz['install_id']));
[$s] = call('POST', '/devices', $cihaz + ['channel_schema' => 'iki'], $D);
check('şema sayı olmalı', $s === 400, $s);

echo "Göç yarım kalmışsa (channel_schema sütunu yok)\n";
db()->exec('ALTER TABLE devices DROP COLUMN channel_schema');
try {
    [$s, $r] = call('POST', '/devices', device() + ['channel_schema' => 2], $D);
    check('cihaz kaydı çalışır, şema onaylanmaz', $s === 200 && array_key_exists('channel_schema', $r) && $r['channel_schema'] === null, [$s, $r]);
    check('giriş çalışır', giris("hesap-d+$run@example.com") !== '');
    Push::$sent = [];
    Push::toUsers([$dId], 'SOS', 'Yardım', ['type' => 'sos'], 'acil');
    Deferred::run();
    check('bildirim yine gönderilir', count(Push::$sent) === 1 && (Push::$sent[0]['devices'] ?? 0) >= 0, Push::$sent);
} finally {
    db()->exec('ALTER TABLE devices ADD COLUMN channel_schema TINYINT UNSIGNED NULL AFTER app_version');
}

echo "Cihaz kaydı: bildirim jetonu saklandı mı (push_token_saved)\n";
[$E, $eId] = kaydol('Ece', "hesap-e+$run@example.com");
$eCihaz = device();
$satirJetonu = fn (string $install) => db()->query("SELECT push_token FROM devices WHERE install_id = '$install'")->fetchColumn();
[$s, $r] = call('POST', '/devices', $eCihaz + ['push_token' => "jeton-e1-$run"], $E);
check('rıza yokken jeton saklanmaz, yanıtta false', $s === 200 && ($r['push_token_saved'] ?? null) === false && $satirJetonu($eCihaz['install_id']) === null, [$s, $r]);
check('ok yine true (eski uygulamalar bozulmaz)', ($r['ok'] ?? null) === true, $r);
[$s, $r] = call('POST', '/devices', $eCihaz, $E);
check('istekte jeton yoksa push_token_saved null', $s === 200 && array_key_exists('push_token_saved', $r) && $r['push_token_saved'] === null, $r);
[$s] = call('PUT', '/me/consents', ['push_abroad' => true], $E);
[$s2, $r] = call('POST', '/devices', $eCihaz + ['push_token' => "jeton-e1-$run"], $E);
check('rıza varken jeton saklanır, yanıtta true', $s === 200 && $s2 === 200 && ($r['push_token_saved'] ?? null) === true && $satirJetonu($eCihaz['install_id']) === "jeton-e1-$run", [$s, $s2, $r]);
[$s, $r] = call('POST', '/devices', $eCihaz + ['push_token' => 'kisa'], $E);
check('geçersiz jeton 400 (alan dönmez)', $s === 400, [$s, $r]);

echo "Bildirim denemesi (POST /me/push-test; testte FCM kapalı)\n";
[$s] = call('POST', '/me/push-test', []);
check('oturum gerekir', $s === 401, $s);
call('POST', '/devices', ['install_id' => device()['install_id'], 'platform' => 'web'], $E);
[$s, $r] = call('POST', '/me/push-test', [], $E);
$eCihazSayisi = (int) db()->query("SELECT COUNT(*) FROM devices WHERE user_id = $eId AND platform <> 'web'")->fetchColumn();
check('FCM kapalı: sayılar döner, gönderim yok', $s === 200 && ($r['fcm_enabled'] ?? null) === false && ($r['consent'] ?? null) === true
    && ($r['devices'] ?? null) === $eCihazSayisi && $eCihazSayisi === 2 && ($r['with_token'] ?? null) === 1 && ($r['results'] ?? null) === [], [$s, $r]);
check('yanıtta jeton yok', !str_contains((string) json_encode($r), 'jeton-e1'), $r);
check('isteği yapan cihaz web: current_has_token null', array_key_exists('current_has_token', $r) && $r['current_has_token'] === null, $r);
call('POST', '/devices', $eCihaz, $E);
[$s, $r] = call('POST', '/me/push-test', [], $E);
check('isteği yapan cihazın jetonu var: current_has_token true', $s === 200 && ($r['current_has_token'] ?? null) === true, [$s, $r]);
[$s, $r] = call('POST', '/me/push-test', [], $D);
check('rıza yoksa consent false, jetonlu cihaz 0', $s === 200 && ($r['consent'] ?? null) === false && ($r['with_token'] ?? null) === 0 && ($r['results'] ?? null) === [], [$s, $r]);
check('rıza yoksa isteği yapan cihazın jetonu yok: current_has_token false', ($r['current_has_token'] ?? null) === false, $r);

echo "Bildirim denemesi: hız sınırı ve dil\n";
$sinirKullanici = 900000000 + random_int(0, 99999999);
$sinirAsildi = null;
for ($i = 1; $i <= 6; $i++) {
    try {
        AuthController::pushTestSiniri($sinirKullanici, true);
    } catch (HttpException $e) {
        $sinirAsildi ??= [$i, $e->status];
    }
}
check('10 dakikada 5 deneme, 6. deneme 429', $sinirAsildi === [6, 429], $sinirAsildi);
Dil::ayarla('en');
check('deneme bildirimi İngilizce', AuthController::pushTestMetni() === ['🔔 Test notification', 'Notifications are reaching this phone.'], AuthController::pushTestMetni());
Dil::ayarla('tr');
check('deneme bildirimi Türkçe', AuthController::pushTestMetni() === ['🔔 Deneme bildirimi', 'Bildirimler bu telefona ulaşıyor.'], AuthController::pushTestMetni());
Dil::ayarla(null);

echo "Bildirim rızasının metin sürümü\n";
$pushSurumu = static fn (int $uid) => db()->query("SELECT version FROM consents WHERE user_id = $uid AND type = 'push_abroad' ORDER BY id DESC LIMIT 1")->fetchColumn();
[$s] = call('PUT', '/me/consents', ['push_abroad' => true, 'push_abroad_version' => AuthController::PUSH_PROMPT_CONSENT_VERSION], $D);
check('ana ekran sorusunun metni kendi sürümüyle kaydedilir', $s === 200 && $pushSurumu($dId) === AuthController::PUSH_PROMPT_CONSENT_VERSION, [$s, $pushSurumu($dId)]);
[$s] = call('PUT', '/me/consents', ['push_abroad' => false, 'push_abroad_version' => 'bilinmeyen'], $D);
check('bilinmeyen sürüm genel sürümle kaydedilir', $s === 200 && $pushSurumu($dId) === AuthController::CONSENT_VERSION, [$s, $pushSurumu($dId)]);
[$s] = call('PUT', '/me/consents', ['push_abroad' => false], $D);
check('sürümsüz (Hesap anahtarı, eski uygulama) genel sürüm', $s === 200 && $pushSurumu($dId) === AuthController::CONSENT_VERSION, [$s, $pushSurumu($dId)]);

echo "FCM gönderimi (sahte HTTP; Google'a istek gitmez)\n";
$rsa = openssl_pkey_new(['private_key_type' => OPENSSL_KEYTYPE_RSA, 'private_key_bits' => 2048]);
openssl_pkey_export($rsa, $pem);
$saDosya = sys_get_temp_dir() . "/hesap-test-sa-$run.php";
file_put_contents($saDosya, '<?php return ' . var_export(json_encode([
    'type' => 'service_account', 'project_id' => 'deneme-proje', 'private_key' => $pem,
    'client_email' => "deneme-$run@deneme-proje.iam.gserviceaccount.com", 'token_uri' => 'https://oauth2.googleapis.com/token',
]), true) . ";\n");
$fcmLog = sys_get_temp_dir() . "/hesap-test-fcm-$run.log";
$eskiLog = ini_get('error_log');
ini_set('error_log', $fcmLog);
Config::set('fcm.enabled', true);
Config::set('fcm.service_account_file', $saDosya);
/** @var list<array{url:string,body:?string}> $istekler */
$istekler = [];
// Jetona göre FCM yanıtı: tamam, kayıtsız (404 UNREGISTERED), APNs anahtarı reddedildi (401), ağ hatası (0)
$fcmYanit = static function (string $jeton): array {
    $hata = static fn (int $kod, string $durum, string $fcm) => [$kod, json_encode(['error' => ['code' => $kod, 'message' => 'x', 'status' => $durum,
        'details' => [['@type' => 'type.googleapis.com/google.firebase.fcm.v1.FcmError', 'errorCode' => $fcm]]]])];
    return match (true) {
        str_starts_with($jeton, 'jeton-tamam') => [200, '{"name":"projects/deneme-proje/messages/1"}'],
        str_starts_with($jeton, 'jeton-kayitsiz') => $hata(404, 'NOT_FOUND', 'UNREGISTERED'),
        str_starts_with($jeton, 'jeton-apns') => $hata(401, 'UNAUTHENTICATED', 'THIRD_PARTY_AUTH_ERROR'),
        default => [0, ''],
    };
};
Push::$httpIslevi = static function (string $method, string $url, ?string $body, array $headers) use (&$istekler, $fcmYanit): array {
    $istekler[] = ['url' => $url, 'body' => $body];
    if (str_contains($url, 'oauth2.googleapis.com')) {
        return [200, '{"access_token":"sahte-erisim","expires_in":3600}'];
    }
    $m = json_decode((string) $body, true);
    return $fcmYanit((string) ($m['message']['token'] ?? ''));
};
try {
    [$F, $fId] = kaydol('Fatma', "hesap-f+$run@example.com");
    call('PUT', '/me/consents', ['push_abroad' => true], $F);
    $jetonlar = ["jeton-tamam-$run" => 'ios', "jeton-kayitsiz-$run" => 'android', "jeton-apns-$run" => 'ios', "jeton-ag-$run" => 'android'];
    foreach ($jetonlar as $j => $platform) {
        [$s, $r] = call('POST', '/devices', ['install_id' => device()['install_id'], 'platform' => $platform, 'app_version' => '1.2.5', 'channel_schema' => 2, 'push_token' => $j], $F);
        check("(hazırlık) $platform cihazı jetonla kaydedildi", $s === 200 && ($r['push_token_saved'] ?? null) === true, $r);
    }
    $fcmIstekleri = static function () use (&$istekler): array {
        return array_values(array_filter($istekler, static fn ($i) => str_contains($i['url'], 'fcm.googleapis.com')));
    };

    $istekler = [];
    $sonuc = Push::denemeGonder($fId, 'Test', 'Body');
    $hatalar = [];
    foreach ($sonuc['results'] as $x) {
        $hatalar[] = [$x['platform'], $x['ok'], $x['status'], $x['error']];
    }
    sort($hatalar);
    check('deneme: her jetonlu cihaza eşzamanlı gönderilir', count($fcmIstekleri()) === 4 && $sonuc['fcm_enabled'] === true && $sonuc['with_token'] === 4 && count($sonuc['results']) === 4, $sonuc);
    check('deneme: cihaz başına durum ve FCM hata kodu', $hatalar === [
        ['android', false, 0, 'NETWORK'], ['android', false, 404, 'UNREGISTERED'],
        ['ios', false, 401, 'THIRD_PARTY_AUTH_ERROR'], ['ios', true, 200, null],
    ], $hatalar);
    check('deneme: sürüm bilgisi döner', array_unique(array_column($sonuc['results'], 'app_version')) === ['1.2.5'], $sonuc['results']);
    check('deneme: sonuçta jeton yok', !str_contains((string) json_encode($sonuc), 'jeton-'), $sonuc);
    $m = json_decode((string) ($fcmIstekleri()[0]['body'] ?? ''), true)['message'] ?? [];
    check('deneme: sıradan uyarı kanalı, veri türü push_test', ($m['notification'] ?? null) === ['title' => 'Test', 'body' => 'Body']
        && ($m['data']['type'] ?? null) === 'push_test' && ($m['android']['notification']['channel_id'] ?? null) === 'uyari', $m);
    $kalan = db()->query("SELECT push_token FROM devices WHERE user_id = $fId AND push_token IS NOT NULL")->fetchAll(PDO::FETCH_COLUMN);
    sort($kalan);
    check('deneme: kayıtsız jeton silinir, diğerleri kalır', $kalan === ["jeton-ag-$run", "jeton-apns-$run", "jeton-tamam-$run"], $kalan);
    clearstatcache();
    $gunluk = (string) @file_get_contents($fcmLog);
    check('günlük: ağ hatası (durum 0) yazılır', str_contains($gunluk, 'FCM gönderilemedi: durum 0, hata NETWORK'), $gunluk);
    check('günlük: APNs reddi yazılır', str_contains($gunluk, 'durum 401, hata THIRD_PARTY_AUTH_ERROR'), $gunluk);
    check('günlük: jeton ve e-posta yazılmaz', !str_contains($gunluk, 'jeton-') && !str_contains($gunluk, '@'), $gunluk);

    $istekler = [];
    $sonuc = Push::denemeGonder($fId, 'Test', 'Body', false);
    check('deneme: rıza yoksa gönderilmez, sayılar döner', $istekler === [] && $sonuc['results'] === [] && $sonuc['with_token'] === 3, $sonuc);

    // İsteği yapan cihaz: önce ona gönderilir, sonuçta current ile işaretlenir
    $cihazNo = static fn (string $jeton): int => (int) db()->query("SELECT id FROM devices WHERE push_token = '$jeton'")->fetchColumn();
    $apnsNo = $cihazNo("jeton-apns-$run");
    $sonuc = Push::denemeGonder($fId, 'Test', 'Body', true, $apnsNo);
    $bu = array_values(array_filter($sonuc['results'], static fn ($x) => $x['current']));
    check('deneme: bu cihaz ilk sırada ve tek', count($bu) === 1 && $sonuc['results'][0]['current'] === true && $bu[0]['error'] === 'THIRD_PARTY_AUTH_ERROR', $sonuc);
    check('deneme: bu cihazın jetonu var', $sonuc['current_has_token'] === true, $sonuc);
    $kayitsizNo = (int) db()->query("SELECT id FROM devices WHERE user_id = $fId AND push_token IS NULL AND platform <> 'web' ORDER BY id DESC LIMIT 1")->fetchColumn();
    $istekler = [];
    $sonuc = Push::denemeGonder($fId, 'Test', 'Body', true, $kayitsizNo);
    check('deneme: bu cihazın jetonu yoksa current_has_token false, öbürlerine gönderilir', $sonuc['current_has_token'] === false
        && array_filter($sonuc['results'], static fn ($x) => $x['current']) === [] && count($fcmIstekleri()) === 3, $sonuc);
    $sonuc = Push::denemeGonder($fId, 'Test', 'Body', true);
    check('deneme: cihaz bilinmiyorsa current_has_token null', $sonuc['current_has_token'] === null, $sonuc);

    // Cihaz sayısında üst sınır: isteği yapan cihaz her zaman dahil
    for ($i = 1; $i <= 3; $i++) {
        call('POST', '/devices', ['install_id' => device()['install_id'], 'platform' => 'android', 'app_version' => '1.2.5', 'push_token' => "jeton-tamam-ek$i-$run"], $F);
    }
    $istekler = [];
    $sonuc = Push::denemeGonder($fId, 'Test', 'Body', true, $cihazNo("jeton-ag-$run"));
    check('deneme: en çok ' . Push::DENEME_EN_COK . ' cihaza gönderilir', $sonuc['with_token'] === 6 && count($sonuc['results']) === Push::DENEME_EN_COK && count($fcmIstekleri()) === Push::DENEME_EN_COK, $sonuc);
    check('deneme: sınırda da bu cihaz dahil', $sonuc['results'][0]['current'] === true && $sonuc['results'][0]['error'] === 'NETWORK', $sonuc['results'][0]);

    // Süre bütçesi yetmezse gönderilmez (uygulamanın zaman aşımından önce yanıt dönsün)
    Push::$denemeButcesi = 0;
    $istekler = [];
    $sonuc = Push::denemeGonder($fId, 'Test', 'Body');
    Push::$denemeButcesi = 15;
    check('deneme: süre bütçesi yetmezse SKIPPED, FCM isteği yok', $fcmIstekleri() === [] && array_unique(array_column($sonuc['results'], 'error')) === ['SKIPPED'], $sonuc);
    foreach (['ek1', 'ek2', 'ek3'] as $ek) {
        db()->exec("DELETE FROM devices WHERE push_token = 'jeton-tamam-$ek-$run'");
    }

    // Acil bildirim: jetonu olmayan alıcı sayısı günlüğe yazılır (kimlik ve ad yok)
    [, $gId] = kaydol('Gül', "hesap-g+$run@example.com");
    @unlink($fcmLog);
    $istekler = [];
    Push::toUsers([$fId, $gId], 'SOS', 'Yardım', ['type' => 'sos'], 'acil');
    Deferred::run();
    clearstatcache();
    $gunluk = (string) @file_get_contents($fcmLog);
    check('acil: jetonlu cihazlara gönderilir', count($fcmIstekleri()) === 3, count($fcmIstekleri()));
    check('acil: jetonsuz alıcı sayısı günlükte', str_contains($gunluk, 'Acil bildirim: 1/2 alıcının bildirim jetonlu cihazı yok'), $gunluk);
    $acilSatirlari = array_values(array_filter(explode("\n", $gunluk), static fn ($l) => str_contains($l, 'Acil bildirim')));
    check('acil: satırda yalnızca sayılar var (kimlik, ad yok)', $acilSatirlari !== [] && array_filter($acilSatirlari, static fn ($l) => !preg_match('~\[ailemnerede\] Acil bildirim: \d+/\d+ alıcının bildirim jetonlu cihazı yok$~u', $l)) === [], $acilSatirlari);
    @unlink($fcmLog);
    Push::toUsers([$fId, $gId], 'Okul', 'Vardı', ['type' => 'arrive'], 'varis');
    Deferred::run();
    clearstatcache();
    check('sıradan kanalda jetonsuz alıcı uyarısı yok', !str_contains((string) @file_get_contents($fcmLog), 'Acil bildirim'));

    // Erişim jetonu alınamazsa (Google'a ulaşılamadı, anahtar iptal) AUTH_TOKEN; hizmet hesabı sorunu değil
    @unlink(sys_get_temp_dir() . '/ailemnerede-g-' . md5("deneme-$run@deneme-proje.iam.gserviceaccount.com|https://www.googleapis.com/auth/firebase.messaging") . '.json');
    $oncekiHttp = Push::$httpIslevi;
    Push::$httpIslevi = static fn (string $method, string $url, ?string $body, array $headers): array => str_contains($url, 'oauth2.googleapis.com')
        ? [0, ''] : [200, '{}'];
    $sonuc = Push::denemeGonder($fId, 'Test', 'Body');
    Push::$httpIslevi = $oncekiHttp;
    check('deneme: erişim jetonu alınamazsa AUTH_TOKEN', array_unique(array_column($sonuc['results'], 'error')) === ['AUTH_TOKEN'] && count($sonuc['results']) === 3, $sonuc);

    // Hizmet hesabı okunamıyorsa deneme bunu söyler
    Config::set('fcm.service_account_file', sys_get_temp_dir() . "/yok-$run.php");
    $sonuc = Push::denemeGonder($fId, 'Test', 'Body');
    check('deneme: hizmet hesabı yoksa SERVER_CONFIG', array_unique(array_column($sonuc['results'], 'error')) === ['SERVER_CONFIG'] && count($sonuc['results']) === 3, $sonuc);
} finally {
    Push::$httpIslevi = null;
    Config::set('fcm.enabled', false);
    ini_set('error_log', (string) $eskiLog);
    @unlink($saDosya);
    @unlink($fcmLog);
    // GoogleAuth'un sahte hesap için yazdığı erişim jetonu önbelleği
    @unlink(sys_get_temp_dir() . '/ailemnerede-g-' . md5("deneme-$run@deneme-proje.iam.gserviceaccount.com|https://www.googleapis.com/auth/firebase.messaging") . '.json');
}

echo "FCM hata kodu çözümü\n";
check('ağ hatası', Push::hataKodu(0, '') === 'NETWORK');
check('ayrıntı yoksa genel durum', Push::hataKodu(400, '{"error":{"status":"INVALID_ARGUMENT"}}') === 'INVALID_ARGUMENT');
check('JSON değilse HTTP kodu', Push::hataKodu(502, '<html>') === 'HTTP_502');
check('beklenmeyen biçim günlüğe taşınmaz', Push::hataKodu(400, '{"error":{"status":"x y <z>"}}') === 'HTTP_400');

echo "\n$passed başarılı, $failures başarısız\n";
exit($failures === 0 ? 0 : 1);
