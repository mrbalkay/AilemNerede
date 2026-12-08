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
use AilemNerede\Core\Deferred;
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

echo "\n$passed başarılı, $failures başarısız\n";
exit($failures === 0 ? 0 : 1);
