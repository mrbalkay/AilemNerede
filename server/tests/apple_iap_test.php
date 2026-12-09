<?php
declare(strict_types=1);

// Apple In-App Purchase anahtarının sunucuya kurulması (veritabanı ve ağ gerekmez): php tests/apple_iap_test.php
// Apple'a gerçek istek gitmez: HTTP katmanı sahte bir işlevle değiştirilir.

spl_autoload_register(static function (string $class): void {
    $prefix = 'AilemNerede\\';
    if (strncmp($class, $prefix, strlen($prefix)) === 0) {
        require dirname(__DIR__) . '/src/' . str_replace('\\', '/', substr($class, strlen($prefix))) . '.php';
    }
});

use AilemNerede\Core\Config;
use AilemNerede\Services\AppleIapAnahtari;
use AilemNerede\Services\Magaza;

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
    $d = sys_get_temp_dir() . '/apple-iap-test-' . bin2hex(random_bytes(4));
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

/** JWT'nin 64 baytlık r||s imzasını openssl_verify'ın istediği DER biçimine çevirir */
function rawToDer(string $raw): string
{
    $int = static function (string $b): string {
        $b = ltrim($b, "\x00");
        if ($b === '' || (ord($b[0]) & 0x80) !== 0) {
            $b = "\x00" . $b;
        }
        return "\x02" . chr(strlen($b)) . $b;
    };
    $seq = $int(substr($raw, 0, 32)) . $int(substr($raw, 32, 32));
    return "\x30" . chr(strlen($seq)) . $seq;
}

function b64d(string $s): string
{
    return (string) base64_decode(strtr($s, '-_', '+/') . str_repeat('=', (4 - strlen($s) % 4) % 4));
}

$ec = openssl_pkey_new(['private_key_type' => OPENSSL_KEYTYPE_EC, 'curve_name' => 'prime256v1']);
openssl_pkey_export($ec, $pem);
$pub = openssl_pkey_get_details($ec)['key'];
$govde = trim(preg_replace('/-----[^-]+-----/', '', $pem));
$govdeTek = preg_replace('/\s+/', '', $govde);
$p384 = openssl_pkey_new(['private_key_type' => OPENSSL_KEYTYPE_EC, 'curve_name' => 'secp384r1']);
openssl_pkey_export($p384, $pem384);
$rsa = openssl_pkey_new(['private_key_type' => OPENSSL_KEYTYPE_RSA, 'private_key_bits' => 2048]);
openssl_pkey_export($rsa, $pemRsa);

const ISSUER = '57246542-96fe-1a63-e053-0824d011072a';
const KEYID = '2X9R4HXF34';
$girdi = ISSUER . "\n" . KEYID . "\n" . $pem;

echo "Config: config/apple-iap.php store.apple'a eklenir\n";
$d = geciciConfig("<?php return ['store' => ['apple' => ['issuer_id' => 'eski', 'key_id' => 'ESKI', 'bundle_id' => 'net.ornek']]];\n");
Config::load($d);
check('apple-iap.php yokken config.php geçerli', Config::get('store.apple.issuer_id') === 'eski');
file_put_contents("$d/apple-iap.php", "<?php return ['issuer_id' => 'yeni', 'key_id' => 'YENI', 'private_key_file' => __DIR__ . '/apple-iap-anahtari.php', 'bundle_id' => 'kotu'];\n");
Config::load($d);
check('apple-iap.php issuer_id ve key_id config.php\'nin yerine geçer', Config::get('store.apple.issuer_id') === 'yeni' && Config::get('store.apple.key_id') === 'YENI');
check('apple-iap.php anahtar dosyasını gösterir', Config::get('store.apple.private_key_file') === "$d/apple-iap-anahtari.php");
check('apple-iap.php yalnızca anahtar alanlarını değiştirir (bundle_id config.php\'deki kalır)', Config::get('store.apple.bundle_id') === 'net.ornek');
check('Diğer store ayarları yerinde', Config::get('store.google.package_name') === 'net.balkay.ailemnerede');
if (posix_geteuid() !== 0) {
    // Okunamayan dosya (ör. root'a ait kalmış) siteyi düşürmez: yok sayılır
    chmod("$d/apple-iap.php", 0);
    Config::load($d);
    check('Okunamayan apple-iap.php yok sayılır', Config::get('store.apple.issuer_id') === 'eski');
}
sil($d);

echo "\nGirdi okuma\n";
$g = AppleIapAnahtari::girdiOku(akis($girdi));
check('Issuer ID, Key ID ve çok satırlı PEM okunur', $g['issuer_id'] === ISSUER && $g['key_id'] === KEYID && str_contains($g['pem'], $govde), $g);
$g = AppleIapAnahtari::girdiOku(akis("\n  " . strtoupper(ISSUER) . "  \r\n" . strtolower(KEYID) . "\r\n\r\n" . str_replace("\n", "\r\n", $pem) . "sonra gelen satır\n"));
check('Boş satır, boşluk, CRLF, büyük/küçük harf tolere edilir', $g['issuer_id'] === ISSUER && $g['key_id'] === KEYID, $g);
check('PEM END satırında biter (sonrası okunmaz)', !str_contains($g['pem'], 'sonra gelen'));
$g = AppleIapAnahtari::girdiOku(akis(ISSUER . "\nAuthKey_" . KEYID . ".p8\n-----BEGIN PRIVATE KEY----- $govdeTek -----END PRIVATE KEY-----\n"));
check('Tek satıra yapışmış PEM ve AuthKey_KEYID.p8 dosya adı kabul edilir', $g['key_id'] === KEYID && openssl_pkey_get_private($g['pem']) !== false, $g);
$g = AppleIapAnahtari::girdiOku(akis(ISSUER . "\n" . KEYID . "\n-----BEGIN PRIVATE KEY-----\n" . substr($govde, 0, 40) . "\n"));
check('END satırı gelmezse hata', ($g['hatalar'] ?? []) !== [] && str_contains(implode(' ', $g['hatalar']), 'END PRIVATE KEY'), $g);
$g = AppleIapAnahtari::girdiOku(akis(ISSUER . "\n" . KEYID . "\n-----BEGIN PRIVATE KEY-----\nAAAAENDAAAA\nBBBB\n-----END PRIVATE KEY-----\n"));
check('Base64 içinde "END" geçmesi okumayı erken bitirmez', ($g['hatalar'] ?? []) === [] && str_contains($g['pem'], 'AAAAENDAAAABBBB'), $g);
$g = AppleIapAnahtari::girdiOku(akis(''));
check('Boş girdi hata verir', ($g['hatalar'] ?? []) !== []);

echo "\nBiçim denetimi\n";
$h = AppleIapAnahtari::denetle(['issuer_id' => ISSUER, 'key_id' => KEYID, 'pem' => $pem]);
check('Geçerli girdi: hata yok', $h === [], $h);
$h = AppleIapAnahtari::denetle(['issuer_id' => 'abc', 'key_id' => KEYID, 'pem' => $pem]);
check('Issuer ID UUID değilse hata', count($h) === 1 && str_contains($h[0], 'Issuer ID'), $h);
$h = AppleIapAnahtari::denetle(['issuer_id' => ISSUER, 'key_id' => 'ABC123', 'pem' => $pem]);
check('Key ID 10 karakter değilse hata', count($h) === 1 && str_contains($h[0], 'Key ID'), $h);
$h = AppleIapAnahtari::denetle(['issuer_id' => ISSUER, 'key_id' => KEYID, 'pem' => $pemRsa]);
check('RSA anahtarı reddedilir', count($h) === 1 && str_contains($h[0], 'P-256'), $h);
$h = AppleIapAnahtari::denetle(['issuer_id' => ISSUER, 'key_id' => KEYID, 'pem' => $pem384]);
check('P-384 anahtarı reddedilir', count($h) === 1 && str_contains($h[0], 'P-256'), $h);
$h = AppleIapAnahtari::denetle(['issuer_id' => ISSUER, 'key_id' => KEYID, 'pem' => "-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----\n"]);
check('Okunamayan anahtar reddedilir', count($h) === 1, $h);
$h = AppleIapAnahtari::denetle(['issuer_id' => 'x', 'key_id' => 'y', 'pem' => 'z']);
check('Birden çok hata birlikte söylenir', count($h) === 3, $h);
check('Hata iletilerinde anahtar görünmez', !str_contains(implode(' ', AppleIapAnahtari::denetle(['issuer_id' => ISSUER, 'key_id' => KEYID, 'pem' => $pemRsa])), substr(preg_replace('/\s+/', '', preg_replace('/-----[^-]+-----/', '', $pemRsa)), 20, 30)));

echo "\nJWT\n";
$jwt = Magaza::appleJwtUret(ISSUER, KEYID, $pem, 'net.balkay.ailemnerede');
[$h64, $c64, $s64] = explode('.', $jwt);
$hdr = json_decode(b64d($h64), true);
$cl = json_decode(b64d($c64), true);
check('Başlık ES256 ve kid', $hdr === ['alg' => 'ES256', 'kid' => KEYID, 'typ' => 'JWT'], $hdr);
check('Gövde iss, aud, bid', $cl['iss'] === ISSUER && $cl['aud'] === 'appstoreconnect-v1' && $cl['bid'] === 'net.balkay.ailemnerede' && $cl['exp'] > $cl['iat'], $cl);
check('İmza açık anahtarla doğrulanır', openssl_verify("$h64.$c64", rawToDer(b64d($s64)), $pub, OPENSSL_ALGO_SHA256) === 1);

echo "\nCanlı deneme (sahte HTTP)\n";
/** @param array<string,int> $kodlar host => HTTP kodu */
function sahteHttp(array $kodlar, array &$istekler): callable
{
    return static function (string $yontem, string $adres, ?string $govde, array $basliklar) use ($kodlar, &$istekler): array {
        $istekler[] = [$yontem, $adres, $basliklar];
        $host = (string) parse_url($adres, PHP_URL_HOST);
        return [$kodlar[$host] ?? 0, ''];
    };
}
const CANLI = 'api.storekit.itunes.apple.com';
const SANDBOX = 'api.storekit-sandbox.itunes.apple.com';

$ist = [];
$s = AppleIapAnahtari::dene(ISSUER, KEYID, $pem, 'net.balkay.ailemnerede', sahteHttp([CANLI => 404], $ist));
check('Canlı 404: anahtar kabul edildi', $s['durum'] === 'tamam', $s);
check('Önce canlı ortama GET', ($ist[0][0] ?? '') === 'GET' && str_starts_with($ist[0][1], 'https://' . CANLI . '/inApps/v1/'), $ist);
check('Yetki başlığı Bearer JWT', (bool) preg_grep('/^Authorization: Bearer [\w-]+\.[\w-]+\.[\w-]+$/', $ist[0][2]), $ist[0][2] ?? null);
check('Kabul edilince sandbox\'a sorulmaz', count($ist) === 1, $ist);

$ist = [];
$s = AppleIapAnahtari::dene(ISSUER, KEYID, $pem, 'b', sahteHttp([CANLI => 0, SANDBOX => 400], $ist));
check('Canlıya ulaşılamaz, sandbox 400: kabul edildi', $s['durum'] === 'tamam' && count($ist) === 2 && str_contains($ist[1][1], SANDBOX), $s);

$ist = [];
$s = AppleIapAnahtari::dene(ISSUER, KEYID, $pem, 'b', sahteHttp([CANLI => 401, SANDBOX => 401], $ist));
check('İkisi de 401: reddedildi', $s['durum'] === 'reddedildi', $s);
$m = AppleIapAnahtari::sonucMesaji($s, 'net.balkay.ailemnerede');
check('401 iletisi In-App Purchase anahtarını ve Entegrasyonlar sayfasını söyler',
    str_contains($m, 'In-App Purchase') && str_contains($m, 'Entegrasyonlar') && str_contains($m, 'Issuer ID') && str_contains($m, 'App Store Connect API'), $m);

$ist = [];
$s = AppleIapAnahtari::dene(ISSUER, KEYID, $pem, 'b', sahteHttp([CANLI => 0, SANDBOX => 503], $ist));
check('Ulaşılamıyor / 5xx: belirsiz', $s['durum'] === 'belirsiz', $s);
check('Belirsiz iletisi --dene ile yeniden denemeyi söyler', str_contains(AppleIapAnahtari::sonucMesaji($s, 'b'), '--dene'));

echo "\nKurulum (kaydetme)\n";
$cikti = '';
$yaz = static function (string $s) use (&$cikti): void {
    $cikti .= $s . "\n";
};
$d = geciciConfig();
$ist = [];
$kod = AppleIapAnahtari::kur($d, akis($girdi), $yaz, null, sahteHttp([CANLI => 404], $ist));
check('Kabul edilen anahtar kaydedilir (çıkış 0)', $kod === 0, $cikti);
// Anahtar Key ID'li ayrı dosyaya yazılır: yenilemede eski ayar hiçbir an yeni anahtarı göstermez
$k1 = "$d/apple-iap-anahtari-" . KEYID . '.php';
check('İki dosya yazılır (anahtar Key ID\'li dosyada)', is_file("$d/apple-iap.php") && is_file($k1), glob("$d/*"));
check('İzinler 640', is_file("$d/apple-iap.php") && is_file($k1) && (fileperms("$d/apple-iap.php") & 0777) === 0640 && (fileperms($k1) & 0777) === 0640,
    is_file("$d/apple-iap.php") && is_file($k1) ? decoct(fileperms("$d/apple-iap.php") & 0777) . ' ' . decoct(fileperms($k1) & 0777) : null);
check('Geçici dosya kalmaz', glob("$d/.apple-iap*") === [] && count(glob("$d/*")) === 3, glob("$d/{,.}*", GLOB_BRACE));
$ayar = is_file("$d/apple-iap.php") ? require "$d/apple-iap.php" : [];
check('apple-iap.php issuer_id, key_id, anahtar dosyası', ($ayar['issuer_id'] ?? '') === ISSUER && ($ayar['key_id'] ?? '') === KEYID && ($ayar['private_key_file'] ?? '') === $k1, $ayar);
$anahtar = is_file($k1) ? require $k1 : '';
check('Anahtar dosyası PEM döndürür (Magaza okur)', is_string($anahtar) && openssl_pkey_get_private($anahtar) !== false);
check('Dosya doğrudan istendiğinde çıktı vermez', is_file($k1) && in_array(shell_exec('php ' . escapeshellarg($k1)), ['', null], true));
check('Çıktıda anahtar yok', !str_contains($cikti, substr($govdeTek, 10, 40)) && !str_contains($cikti, 'BEGIN PRIVATE'), $cikti);
check('Çıktı kaydedildiğini ve Apple kabulünü söyler', str_contains($cikti, 'kaydedildi') && str_contains($cikti, 'tamam'), $cikti);
Config::load($d);
check('Kayıttan sonra Magaza anahtarı yapılandırılmış sayar', Magaza::appleConfigured());
check('Durum: var', AppleIapAnahtari::durum() === 'var');

// Reddedilen yeni anahtar eskisinin üzerine yazılmaz
$eski = (string) @file_get_contents($k1);
$eskiAyar = file_get_contents("$d/apple-iap.php");
$cikti = '';
$ec2 = openssl_pkey_new(['private_key_type' => OPENSSL_KEYTYPE_EC, 'curve_name' => 'prime256v1']);
openssl_pkey_export($ec2, $pem2);
$kod = AppleIapAnahtari::kur($d, akis("11111111-2222-3333-4444-555555555555\nAAAAAAAAAA\n$pem2"), $yaz, null, sahteHttp([CANLI => 401, SANDBOX => 401], $ist));
check('Reddedilen anahtar: çıkış 1', $kod === 1, $cikti);
check('Reddedilen anahtar kaydedilmez, eskisi yerinde', (string) @file_get_contents($k1) === $eski && file_get_contents("$d/apple-iap.php") === $eskiAyar && !is_file("$d/apple-iap-anahtari-AAAAAAAAAA.php"));
check('Reddedilince "kaydedilmedi" denir', str_contains($cikti, 'kaydedilmedi'), $cikti);

// Anahtar yenilenirken ayar dosyası yazılamazsa: eski ayar eski anahtarını göstermeyi sürdürür, yeni anahtar dosyası kalmaz
rename("$d/apple-iap.php", "$d/ayar.yedek");
mkdir("$d/apple-iap.php");
touch("$d/apple-iap.php/engel");
$cikti = '';
$kod = AppleIapAnahtari::kur($d, akis("11111111-2222-3333-4444-555555555555\nAAAAAAAAAA\n$pem2"), $yaz, null, sahteHttp([CANLI => 404], $ist));
unlink("$d/apple-iap.php/engel");
rmdir("$d/apple-iap.php");
rename("$d/ayar.yedek", "$d/apple-iap.php");
check('Ayar yazılamayınca çıkış 1 ve açıklama', $kod === 1 && str_contains($cikti, 'yazılamadı') && str_contains($cikti, 'önceki anahtar'), $cikti);
check('Ayar yazılamayınca eski anahtar dosyası yerinde, yeni anahtar dosyası kalmaz', (string) @file_get_contents($k1) === $eski
    && !is_file("$d/apple-iap-anahtari-AAAAAAAAAA.php") && file_get_contents("$d/apple-iap.php") === $eskiAyar, glob("$d/{,.}*", GLOB_BRACE));

// Apple'a ulaşılamazsa kaydedilir, uyarı verilir; yenilemede eski anahtar dosyası (ve eski adlı dosya) silinir
file_put_contents("$d/apple-iap-anahtari.php", "<?php return 'eski bicim';\n");
$cikti = '';
$kod = AppleIapAnahtari::kur($d, akis("11111111-2222-3333-4444-555555555555\nAAAAAAAAAA\n$pem2"), $yaz, null, sahteHttp([], $ist));
check('Ulaşılamayınca kaydedilir (çıkış 0) ve uyarılır', $kod === 0 && str_contains($cikti, 'UYARI') && (require "$d/apple-iap.php")['key_id'] === 'AAAAAAAAAA', $cikti);
check('Yeni ayar yeni anahtar dosyasını gösterir', ((require "$d/apple-iap.php")['private_key_file'] ?? '') === "$d/apple-iap-anahtari-AAAAAAAAAA.php"
    && is_file("$d/apple-iap-anahtari-AAAAAAAAAA.php"));
check('Eski anahtar dosyaları silinir', !is_file($k1) && !is_file("$d/apple-iap-anahtari.php"), glob("$d/*"));
Config::load($d);
check('Magaza yeni anahtarı okur', Magaza::appleKey() === (require "$d/apple-iap-anahtari-AAAAAAAAAA.php") && Config::get('store.apple.key_id') === 'AAAAAAAAAA');

// Biçim hatasında Apple'a hiç sorulmaz
$cikti = '';
$ist = [];
$kod = AppleIapAnahtari::kur($d, akis("yanlis\nAAAAAAAAAA\n$pem2"), $yaz, null, sahteHttp([CANLI => 404], $ist));
check('Biçim hatası: çıkış 1, Apple\'a istek yok', $kod === 1 && $ist === [] && str_contains($cikti, 'Issuer ID'), $cikti);

// İstem işlevi her alan için çağrılır (CLI terminalde soru yazar ve PEM'i gizler)
$alanlar = [];
AppleIapAnahtari::kur($d, akis($girdi), $yaz, static function (string $alan) use (&$alanlar): void {
    $alanlar[] = $alan;
}, sahteHttp([CANLI => 404], $ist));
check('İstem sırası issuer_id, key_id, pem', $alanlar === ['issuer_id', 'key_id', 'pem'], $alanlar);

// Yazılamayan klasör
if (posix_geteuid() !== 0) {
    $ro = geciciConfig();
    chmod($ro, 0550);
    $cikti = '';
    $kod = AppleIapAnahtari::kur($ro, akis($girdi), $yaz, null, sahteHttp([CANLI => 404], $ist));
    check('Yazılamayan config/: çıkış 1 ve açıklama', $kod === 1 && str_contains($cikti, 'yazılamıyor'), $cikti);
    chmod($ro, 0750);
    sil($ro);
}
sil($d);

echo "\nRoot, başka bir kullanıcının config/ klasörüne yazmaz (sembolik bağ yarışı, sahiplik devri olmasın)\n";
if (posix_geteuid() === 0) {
    $d = geciciConfig();
    $sahip = posix_getpwnam('nobody') ?: posix_getpwnam('daemon');
    chown($d, $sahip['uid']);
    chgrp($d, $sahip['gid']);
    $cikti = '';
    $ist = [];
    $kod = AppleIapAnahtari::kur($d, akis($girdi), $yaz, null, sahteHttp([CANLI => 404], $ist));
    check('Root + başkasının klasörü: çıkış 1, güncelleyiciye yönlendirir', $kod === 1 && str_contains($cikti, 'ailemnerede-guncelle --apple-anahtar'), $cikti);
    check('Root + başkasının klasörü: Apple\'a sorulmaz, dosya yazılmaz', $ist === [] && glob("$d/apple-iap*") === [] && glob("$d/.apple-iap*") === [], glob("$d/{,.}*", GLOB_BRACE));
    sil($d);

    // Komut satırı: başkasına ait kod ağacında root olarak çalıştırılırsa sitenin kodunu (bootstrap) hiç yüklemez
    $agac = sys_get_temp_dir() . '/apple-iap-agac-' . bin2hex(random_bytes(4));
    mkdir("$agac/deploy", 0755, true);
    mkdir("$agac/src", 0755, true);
    copy(dirname(__DIR__) . '/deploy/apple-iap-kur.php', "$agac/deploy/apple-iap-kur.php");
    copy(dirname(__DIR__) . '/deploy/ozellik.php', "$agac/deploy/ozellik.php");
    file_put_contents("$agac/src/bootstrap.php", "<?php file_put_contents(__DIR__ . '/root-calisti', 'x'); exit(0);\n");
    chown($agac, $sahip['uid']);
    foreach (['apple-iap-kur.php --durum', 'ozellik.php'] as $komut) {
        $o = shell_exec('php ' . $agac . '/deploy/' . $komut . ' 2>&1; echo "cikis=$?"');
        check("Root + başkasının kodu: $komut reddeder", str_contains((string) $o, 'cikis=2') && str_contains((string) $o, 'ailemnerede-guncelle'), $o);
    }
    check('Root + başkasının kodu: bootstrap.php root olarak çalışmaz', !is_file("$agac/src/root-calisti"));
    @unlink("$agac/src/root-calisti");
    foreach (["$agac/src/bootstrap.php", "$agac/deploy/apple-iap-kur.php", "$agac/deploy/ozellik.php"] as $f) {
        unlink($f);
    }
    rmdir("$agac/src");
    rmdir("$agac/deploy");
    rmdir($agac);
} else {
    echo "  (root değil, atlandı)\n";
}

echo "\nKomut satırı (deploy/apple-iap-kur.php)\n";
$cli = dirname(__DIR__) . '/deploy/apple-iap-kur.php';
$calistir = static function (string $arg, string $stdin) use ($cli): array {
    $p = proc_open(['php', $cli, ...($arg === '' ? [] : [$arg])], [0 => ['pipe', 'r'], 1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pipes);
    fwrite($pipes[0], $stdin);
    fclose($pipes[0]);
    $out = stream_get_contents($pipes[1]) . stream_get_contents($pipes[2]);
    return [proc_close($p), $out];
};
[$k, $o] = $calistir('', "yanlis\nKISA\n$pemRsa");
check('Yanlış girdi: çıkış 1, üç hata, Apple\'a sorulmaz', $k === 1 && str_contains($o, 'Issuer ID') && str_contains($o, 'Key ID') && str_contains($o, 'P-256') && !str_contains($o, 'Apple\'a soruluyor'), $o);
check('Komut çıktısında anahtar yok', !str_contains($o, 'BEGIN') && !str_contains($o, substr(preg_replace('/\s+/', '', preg_replace('/-----[^-]+-----/', '', $pemRsa)), 20, 30)), $o);
[$k, $o] = $calistir('--durum', '');
check('--durum: var ya da yok yazar', $k === 0 && preg_match('/^Apple IAP anahtarı: (var|yok)/m', $o) === 1, $o);
[$k, $o] = $calistir('--bilinmeyen', '');
check('Bilinmeyen seçenek: çıkış 2', $k === 2, $o);

echo "\n$passed başarılı, $failures başarısız\n";
exit($failures > 0 ? 1 : 0);
