<?php
declare(strict_types=1);

// Firebase hizmet hesabının sunucuya kurulması (veritabanı ve ağ gerekmez): php tests/firebase_test.php
// Google'a gerçek istek gitmez: HTTP katmanı sahte bir işlevle değiştirilir.

spl_autoload_register(static function (string $class): void {
    $prefix = 'AilemNerede\\';
    if (strncmp($class, $prefix, strlen($prefix)) === 0) {
        require dirname(__DIR__) . '/src/' . str_replace('\\', '/', substr($class, strlen($prefix))) . '.php';
    }
});

use AilemNerede\Core\Config;
use AilemNerede\Services\FirebaseAnahtari;
use AilemNerede\Services\GoogleAuth;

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
        echo "  ✗ $label\n";
        if ($ctx !== null) {
            echo '    ' . substr(is_string($ctx) ? $ctx : var_export($ctx, true), 0, 800) . "\n";
        }
    }
}

/** Geçici config klasörü: config.example.php kopyası (+ isteğe bağlı config.php) */
function geciciConfig(?string $configPhp = null): string
{
    $d = sys_get_temp_dir() . '/firebase-test-' . bin2hex(random_bytes(4));
    mkdir($d, 0750);
    copy(dirname(__DIR__) . '/config/config.example.php', "$d/config.example.php");
    if ($configPhp !== null) {
        file_put_contents("$d/config.php", $configPhp);
    }
    return $d;
}

function sil(string $d): void
{
    foreach (glob("$d/{,.}*", GLOB_BRACE) ?: [] as $f) {
        if (is_file($f)) {
            unlink($f);
        }
    }
    @rmdir($d);
}

function akis(string $metin)
{
    $s = fopen('php://memory', 'r+');
    fwrite($s, $metin);
    rewind($s);
    return $s;
}

$rsa = openssl_pkey_new(['private_key_type' => OPENSSL_KEYTYPE_RSA, 'private_key_bits' => 2048]);
openssl_pkey_export($rsa, $pem);
$pub = openssl_pkey_get_details($rsa)['key'];
$parca = substr(preg_replace('/\s+/', '', preg_replace('/-----[^-]+-----/', '', $pem)), 40, 40);
$ec = openssl_pkey_new(['private_key_type' => OPENSSL_KEYTYPE_EC, 'curve_name' => 'prime256v1']);
openssl_pkey_export($ec, $pemEc);

const PROJE = 'ailem-nerede-1a2b3';
const EPOSTA = 'firebase-adminsdk-x1y2z@ailem-nerede-1a2b3.iam.gserviceaccount.com';
$hesap = [
    'type' => 'service_account',
    'project_id' => PROJE,
    'private_key_id' => 'abc123',
    'private_key' => $pem,
    'client_email' => EPOSTA,
    'client_id' => '1234567890',
    'auth_uri' => 'https://accounts.google.com/o/oauth2/auth',
    'token_uri' => 'https://oauth2.googleapis.com/token',
];
// Firebase konsolunun indirdiği biçim: girintili, çok satırlı, anahtardaki satır sonları \n kaçışlı
$json = json_encode($hesap, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES);

echo "Config: config/firebase.php fcm'yi açar\n";
$d = geciciConfig();
Config::load($d);
check('firebase.php yokken fcm kapalı', Config::get('fcm.enabled') === false);
file_put_contents("$d/firebase.php", "<?php return ['enabled' => true, 'service_account_file' => __DIR__ . '/firebase-hizmet-hesabi.php', 'baska' => 1];\n");
Config::load($d);
check('firebase.php fcm.enabled ve hesap dosyasını verir', Config::get('fcm.enabled') === true && Config::get('fcm.service_account_file') === "$d/firebase-hizmet-hesabi.php");
check('firebase.php yalnızca fcm alanlarını değiştirir', Config::get('fcm.baska') === null && Config::get('store.google.package_name') === 'net.balkay.ailemnerede');
putenv('AN_FCM_ENABLED=false');
Config::load($d);
check('AN_FCM_ENABLED ortam değişkeni yine önceliklidir', Config::get('fcm.enabled') === false);
putenv('AN_FCM_ENABLED');
if (posix_geteuid() !== 0) {
    chmod("$d/firebase.php", 0);
    Config::load($d);
    check('Okunamayan firebase.php yok sayılır', Config::get('fcm.enabled') === false);
}
sil($d);

echo "\nGirdi okuma\n";
$g = FirebaseAnahtari::girdiOku(akis($json . "\nsonra gelen satır\n"));
check('Çok satırlı JSON okunur, bitince durur', ($g['hatalar'] ?? []) === [] && ($g['hesap']['project_id'] ?? '') === PROJE, $g['hatalar'] ?? null);
$g = FirebaseAnahtari::girdiOku(akis("\xEF\xBB\xBF\n\n" . json_encode($hesap, JSON_UNESCAPED_SLASHES) . "\r\n"));
check('Tek satır, BOM ve boş satırlar tolere edilir', ($g['hesap']['client_email'] ?? '') === EPOSTA, $g['hatalar'] ?? null);
$g = FirebaseAnahtari::girdiOku(akis(substr($json, 0, 200)));
check('Yarım JSON: hata', ($g['hesap'] ?? null) === null && $g['hatalar'] !== [], $g['hatalar'] ?? null);
$g = FirebaseAnahtari::girdiOku(akis(''));
check('Boş girdi: hata', ($g['hesap'] ?? null) === null && str_contains(implode(' ', $g['hatalar']), 'JSON'), $g['hatalar'] ?? null);
check('Hata iletisinde girdi görünmez', !str_contains(implode(' ', FirebaseAnahtari::girdiOku(akis(substr($json, 0, 900)))['hatalar']), $parca));

echo "\nBiçim denetimi\n";
check('Geçerli hesap: hata yok', FirebaseAnahtari::denetle($hesap) === [], FirebaseAnahtari::denetle($hesap));
$h = FirebaseAnahtari::denetle(['type' => 'authorized_user'] + $hesap);
check('type service_account değilse hata', count($h) === 1 && str_contains($h[0], 'service_account'), $h);
$h = FirebaseAnahtari::denetle(['project_id' => 'Kötü proje!'] + $hesap);
check('project_id biçimi yanlışsa hata', count($h) === 1 && str_contains($h[0], 'project_id'), $h);
$h = FirebaseAnahtari::denetle(['client_email' => 'birisi@gmail.com'] + $hesap);
check('client_email hizmet hesabı değilse hata', count($h) === 1 && str_contains($h[0], 'client_email'), $h);
$h = FirebaseAnahtari::denetle(['private_key' => "-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----\n"] + $hesap);
check('Okunamayan anahtar reddedilir', count($h) === 1 && str_contains($h[0], 'private_key'), $h);
$h = FirebaseAnahtari::denetle(['private_key' => $pemEc] + $hesap);
check('RSA olmayan anahtar reddedilir', count($h) === 1 && str_contains($h[0], 'RSA'), $h);
$h = FirebaseAnahtari::denetle(['token_uri' => 'https://saldirgan.example/token'] + $hesap);
check('token_uri Google dışındaysa reddedilir (imzalı onay başka yere gitmesin)', count($h) === 1 && str_contains($h[0], 'token_uri'), $h);
$h = FirebaseAnahtari::denetle(['type' => 'x', 'project_id' => '', 'client_email' => '', 'private_key' => '']);
check('Birden çok hata birlikte söylenir', count($h) === 4, $h);
check('Hata iletilerinde anahtar görünmez', !str_contains(implode(' ', FirebaseAnahtari::denetle(['private_key' => $pemEc] + $hesap)), substr($pemEc, 40, 30)));

echo "\nGoogle'da deneme (sahte HTTP)\n";
/** @param list<array{0:int,1:string}> $yanitlar sırayla */
function sahteHttp(int $kod, string $govde, array &$istekler): callable
{
    return static function (string $yontem, string $adres, ?string $g, array $basliklar) use ($kod, $govde, &$istekler): array {
        $istekler[] = [$yontem, $adres, $g];
        return [$kod, $govde];
    };
}
$ist = [];
$s = FirebaseAnahtari::dene($hesap, sahteHttp(200, '{"access_token":"ya29.deneme","expires_in":3599}', $ist));
check('200 ve erişim jetonu: tamam', $s['durum'] === 'tamam', $s);
check('Jeton isteği Google token adresine POST, JWT onayıyla', ($ist[0][0] ?? '') === 'POST' && ($ist[0][1] ?? '') === 'https://oauth2.googleapis.com/token'
    && str_contains((string) ($ist[0][2] ?? ''), 'grant_type=urn'), $ist);
parse_str((string) ($ist[0][2] ?? ''), $form);
[$h64, $c64, $s64] = explode('.', (string) ($form['assertion'] ?? '..')) + ['', '', ''];
$claims = json_decode((string) base64_decode(strtr($c64, '-_', '+/')), true);
check('Onay FCM kapsamı ve hizmet hesabıyla', ($claims['scope'] ?? '') === 'https://www.googleapis.com/auth/firebase.messaging' && ($claims['iss'] ?? '') === EPOSTA, $claims);
check('Onay imzası açık anahtarla doğrulanır', openssl_verify("$h64.$c64", (string) base64_decode(strtr($s64, '-_', '+/')), $pub, OPENSSL_ALGO_SHA256) === 1);
check('Yalnızca jeton istenir, mesaj gönderilmez', count($ist) === 1 && !str_contains($ist[0][1], 'fcm.googleapis.com'), $ist);
$ist = [];
$s = FirebaseAnahtari::dene($hesap, sahteHttp(400, '{"error":"invalid_grant","error_description":"Invalid JWT Signature."}', $ist));
check('400 invalid_grant: reddedildi', $s['durum'] === 'reddedildi', $s);
check('Reddedilme iletisi yeni anahtar oluşturmayı söyler', str_contains(FirebaseAnahtari::sonucMesaji($s), 'Hizmet hesapları'), FirebaseAnahtari::sonucMesaji($s));
$s = FirebaseAnahtari::dene($hesap, sahteHttp(401, '{"error":"invalid_client"}', $ist));
check('401: reddedildi', $s['durum'] === 'reddedildi', $s);
$s = FirebaseAnahtari::dene($hesap, sahteHttp(0, '', $ist));
check('Ulaşılamıyor: belirsiz', $s['durum'] === 'belirsiz' && str_contains(FirebaseAnahtari::sonucMesaji($s), '--dene'), $s);
$s = FirebaseAnahtari::dene($hesap, sahteHttp(503, '', $ist));
check('5xx: belirsiz', $s['durum'] === 'belirsiz', $s);

echo "\nKurulum (kaydetme)\n";
$cikti = '';
$yaz = static function (string $s) use (&$cikti): void {
    $cikti .= $s . "\n";
};
$tamam = '{"access_token":"ya29.deneme","expires_in":3599}';
$d = geciciConfig();
$ist = [];
$kod = FirebaseAnahtari::kur($d, akis($json), $yaz, null, sahteHttp(200, $tamam, $ist));
check('Kabul edilen hesap kaydedilir (çıkış 0)', $kod === 0, $cikti);
$hd = "$d/firebase-hizmet-hesabi.php";
check('İki dosya, izinler 640', is_file("$d/firebase.php") && is_file($hd) && (fileperms("$d/firebase.php") & 0777) === 0640 && (fileperms($hd) & 0777) === 0640, glob("$d/*"));
check('Geçici dosya kalmaz', glob("$d/.firebase*") === [] && count(glob("$d/*")) === 3, glob("$d/{,.}*", GLOB_BRACE));
$ayar = is_file("$d/firebase.php") ? require "$d/firebase.php" : [];
check('firebase.php fcm\'yi açar ve hesap dosyasını gösterir', ($ayar['enabled'] ?? null) === true && ($ayar['service_account_file'] ?? '') === $hd, $ayar);
$icerik = is_file($hd) ? require $hd : null;
check('Hesap dosyası JSON metni döndürür (GoogleAuth okur)', is_string($icerik) && (GoogleAuth::serviceAccount($hd)['client_email'] ?? '') === EPOSTA);
check('Hesap dosyası doğrudan istendiğinde çıktı vermez', is_file($hd) && in_array(shell_exec('php ' . escapeshellarg($hd)), ['', null], true));
check('Çıktıda anahtar ve jeton yok', !str_contains($cikti, $parca) && !str_contains($cikti, 'BEGIN') && !str_contains($cikti, 'ya29'), $cikti);
check('Çıktı kaydedildiğini ve projeyi söyler', str_contains($cikti, 'kaydedildi') && str_contains($cikti, PROJE), $cikti);
Config::load($d);
check('Kayıttan sonra fcm açık ve hesap okunur', Config::get('fcm.enabled') === true && GoogleAuth::serviceAccount((string) Config::get('fcm.service_account_file')) !== null);
check('Durum: var', FirebaseAnahtari::durum() === 'var');
$ist = [];
$cikti = '';
check('Kayıtlıyı deneme: tamam (çıkış 0)', FirebaseAnahtari::kayitliyiDene($yaz, sahteHttp(200, $tamam, $ist)) === 0 && count($ist) === 1, $cikti);
check('Kayıtlıyı deneme: Google\'a ulaşılamıyor (çıkış 3)', FirebaseAnahtari::kayitliyiDene($yaz, sahteHttp(0, '', $ist)) === 3);
check('Kayıtlıyı deneme: reddedildi (çıkış 1)', FirebaseAnahtari::kayitliyiDene($yaz, sahteHttp(400, '{"error":"invalid_grant"}', $ist)) === 1);

// Reddedilen yeni hesap eskisinin üzerine yazılmaz
$eski = file_get_contents($hd);
$eskiAyar = file_get_contents("$d/firebase.php");
$rsa2 = openssl_pkey_new(['private_key_type' => OPENSSL_KEYTYPE_RSA, 'private_key_bits' => 2048]);
openssl_pkey_export($rsa2, $pem2);
$json2 = json_encode(['private_key' => $pem2] + $hesap, JSON_UNESCAPED_SLASHES);
$cikti = '';
$kod = FirebaseAnahtari::kur($d, akis($json2), $yaz, null, sahteHttp(400, '{"error":"invalid_grant"}', $ist));
check('Reddedilen hesap: çıkış 1, kaydedilmez, eskisi yerinde', $kod === 1 && file_get_contents($hd) === $eski && file_get_contents("$d/firebase.php") === $eskiAyar && str_contains($cikti, 'kaydedilmedi'), $cikti);

// Google'a ulaşılamazsa kaydedilir, uyarılır
$cikti = '';
$kod = FirebaseAnahtari::kur($d, akis($json2), $yaz, null, sahteHttp(0, '', $ist));
check('Ulaşılamayınca kaydedilir (çıkış 0) ve uyarılır', $kod === 0 && str_contains($cikti, 'UYARI') && (GoogleAuth::serviceAccount($hd)['private_key'] ?? '') === $pem2, $cikti);

// Biçim hatasında Google'a hiç sorulmaz
$cikti = '';
$ist = [];
$kod = FirebaseAnahtari::kur($d, akis(json_encode(['type' => 'authorized_user'] + $hesap)), $yaz, null, sahteHttp(200, $tamam, $ist));
check('Biçim hatası: çıkış 1, Google\'a istek yok', $kod === 1 && $ist === [] && str_contains($cikti, 'service_account'), $cikti);

// Ayar yazılamazsa (ilk kurulum) hesap dosyası da kalmaz
$d2 = geciciConfig();
mkdir("$d2/firebase.php");
touch("$d2/firebase.php/engel");
$cikti = '';
$kod = FirebaseAnahtari::kur($d2, akis($json), $yaz, null, sahteHttp(200, $tamam, $ist));
unlink("$d2/firebase.php/engel");
rmdir("$d2/firebase.php");
check('Ayar yazılamayınca çıkış 1, hesap dosyası kalmaz', $kod === 1 && str_contains($cikti, 'yazılamadı') && !is_file("$d2/firebase-hizmet-hesabi.php"), $cikti);
sil($d2);

// İstem işlevi çağrılır (CLI terminalde soru yazar ve girdiyi gizler)
$alanlar = [];
FirebaseAnahtari::kur($d, akis($json), $yaz, static function (string $alan) use (&$alanlar): void {
    $alanlar[] = $alan;
}, sahteHttp(200, $tamam, $ist));
check('İstem: json', $alanlar === ['json'], $alanlar);

if (posix_geteuid() !== 0) {
    $ro = geciciConfig();
    chmod($ro, 0550);
    $cikti = '';
    $kod = FirebaseAnahtari::kur($ro, akis($json), $yaz, null, sahteHttp(200, $tamam, $ist));
    check('Yazılamayan config/: çıkış 1 ve açıklama', $kod === 1 && str_contains($cikti, 'yazılamıyor'), $cikti);
    chmod($ro, 0750);
    sil($ro);
}
sil($d);

$d = geciciConfig();
Config::load($d);
$cikti = '';
check('Kayıtlı hesap yokken durum: yok; deneme çıkış 1', FirebaseAnahtari::durum() === 'yok' && FirebaseAnahtari::kayitliyiDene($yaz) === 1 && str_contains($cikti, '--firebase-anahtar'), $cikti);
sil($d);

echo "\nRoot, başka bir kullanıcının config/ klasörüne yazmaz\n";
if (posix_geteuid() === 0) {
    $d = geciciConfig();
    $sahip = posix_getpwnam('nobody') ?: posix_getpwnam('daemon');
    chown($d, $sahip['uid']);
    $cikti = '';
    $ist = [];
    $kod = FirebaseAnahtari::kur($d, akis($json), $yaz, null, sahteHttp(200, $tamam, $ist));
    check('Root + başkasının klasörü: çıkış 1, güncelleyiciye yönlendirir, Google\'a sorulmaz', $kod === 1 && str_contains($cikti, 'ailemnerede-guncelle --firebase-anahtar')
        && $ist === [] && glob("$d/firebase*") === [], $cikti);
    sil($d);

    $agac = sys_get_temp_dir() . '/firebase-agac-' . bin2hex(random_bytes(4));
    mkdir("$agac/deploy", 0755, true);
    mkdir("$agac/src", 0755, true);
    copy(dirname(__DIR__) . '/deploy/firebase-kur.php', "$agac/deploy/firebase-kur.php");
    file_put_contents("$agac/src/bootstrap.php", "<?php file_put_contents(__DIR__ . '/root-calisti', 'x'); exit(0);\n");
    chown($agac, $sahip['uid']);
    $o = shell_exec('php ' . $agac . '/deploy/firebase-kur.php --durum 2>&1; echo "cikis=$?"');
    check('Root + başkasının kodu: firebase-kur.php reddeder, bootstrap çalışmaz', str_contains((string) $o, 'cikis=2') && !is_file("$agac/src/root-calisti"), $o);
    @unlink("$agac/src/root-calisti");
    unlink("$agac/src/bootstrap.php");
    unlink("$agac/deploy/firebase-kur.php");
    rmdir("$agac/src");
    rmdir("$agac/deploy");
    rmdir($agac);
} else {
    echo "  (root değil, atlandı)\n";
}

echo "\nKomut satırı (deploy/firebase-kur.php)\n";
$cli = dirname(__DIR__) . '/deploy/firebase-kur.php';
$calistir = static function (string $arg, string $stdin) use ($cli): array {
    $p = proc_open(['php', $cli, ...($arg === '' ? [] : [$arg])], [0 => ['pipe', 'r'], 1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pipes);
    fwrite($pipes[0], $stdin);
    fclose($pipes[0]);
    $out = stream_get_contents($pipes[1]) . stream_get_contents($pipes[2]);
    return [proc_close($p), $out];
};
[$k, $o] = $calistir('', json_encode(['type' => 'x', 'private_key' => $pemEc] + $hesap, JSON_UNESCAPED_SLASHES));
check('Yanlış girdi: çıkış 1, Google\'a sorulmaz', $k === 1 && str_contains($o, 'service_account') && !str_contains($o, 'Google\'a soruluyor'), $o);
check('Komut çıktısında anahtar yok', !str_contains($o, 'BEGIN') && !str_contains($o, substr($pemEc, 40, 30)), $o);
[$k, $o] = $calistir('--durum', '');
check('--durum: var ya da yok yazar', $k === 0 && preg_match('/^Firebase hizmet hesabı: (var|yok)/m', $o) === 1, $o);
[$k, $o] = $calistir('--help', '');
check('--help: kullanım', $k === 0 && str_contains($o, '--dene'), $o);
[$k, $o] = $calistir('--bilinmeyen', '');
check('Bilinmeyen seçenek: çıkış 2', $k === 2, $o);

echo "\n$passed başarılı, $failures başarısız\n";
exit($failures > 0 ? 1 : 0);
