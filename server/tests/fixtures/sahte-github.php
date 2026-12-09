<?php
// tests/guncelleyici_test.sh için sahte GitHub (PHP yerleşik sunucusunun yönlendirici betiği).
//   php -S 127.0.0.1:PORT tests/fixtures/sahte-github.php
// Ortam: SAHTE_KOK  SURUM.txt ve public_html.zip'in durduğu klasör.
//          SAHTE_KOK/anahtar  beklenen erişim anahtarı (yoksa yetkili istekler hep reddedilir)
//          SAHTE_KOK/gizli    varsa depo gizlidir: anonim indirme adresi 404 verir
//          SAHTE_KOK/gecikme  varsa paket yavaş verilir (testte süreç listesi bu arada okunur)
//          SAHTE_KOK/yarim    varsa paket yarıda kesilir (başlık tam boyu söyler, gövdenin yarısı gelir)
//        SAHTE_GUNLUK  her istek bir satır: yöntem, adres, yetki durumu, Accept. Anahtarın kendisi yazılmaz.
// Gerçek GitHub gibi: sürüm bilgisi ve varlık indirme yetki ister; varlık indirme başka bir
// sunucuya (burada "localhost") yönlendirir ve o sunucu Authorization başlığı görürse reddeder.
$kok = getenv('SAHTE_KOK');
$gunluk = getenv('SAHTE_GUNLUK');
$basliklar = array_change_key_case(getallheaders(), CASE_LOWER);
$adres = $_SERVER['REQUEST_URI'];
$yol = parse_url($adres, PHP_URL_PATH);
$beklenen = is_file("$kok/anahtar") ? trim(file_get_contents("$kok/anahtar")) : null;
$yetki = $basliklar['authorization'] ?? null;
$yetkiDurumu = $yetki === null ? 'yok' : (($beklenen !== null && hash_equals("Bearer $beklenen", $yetki)) ? 'dogru' : 'yanlis');
$kabul = $basliklar['accept'] ?? '';
file_put_contents($gunluk, sprintf("%s %s %s yetki=%s accept=%s\n",
    $_SERVER['REQUEST_METHOD'], $_SERVER['HTTP_HOST'] ?? '', $adres, $yetkiDurumu, $kabul), FILE_APPEND);

$varliklar = [301 => 'notlar.txt', 302 => 'SURUM.txt', 303 => 'public_html.zip'];

function json_ver(int $kod, array $veri): void
{
    http_response_code($kod);
    header('Content-Type: application/json');
    echo json_encode($veri);
}

function dosya_ver(string $dosya): void
{
    if (!is_file($dosya)) {
        http_response_code(404);
        echo 'Not Found';
        return;
    }
    header('Content-Type: application/octet-stream');
    if (basename($dosya) === 'public_html.zip' && is_file(dirname($dosya) . '/yarim')) {
        // Bağlantı indirme sırasında kopmuş gibi: HTTP 200, ama gövde eksik
        $icerik = (string) file_get_contents($dosya);
        header('Content-Length: ' . strlen($icerik));
        echo substr($icerik, 0, intdiv(strlen($icerik), 2));
        return;
    }
    readfile($dosya);
}

function yetkisiz(): void
{
    json_ver(401, ['message' => 'Bad credentials', 'status' => '401']);
}

if (preg_match('#^/repos/[^/]+/[^/]+/releases/tags/sunucu-son$#', $yol)) {
    if ($yetkiDurumu !== 'dogru') {
        yetkisiz();
        return true;
    }
    $liste = [];
    foreach ($varliklar as $no => $ad) {
        // Gerçek yanıttaki gibi iç içe "id" alanları da vardır; ayrıştırıcı bunlara kanmamalı
        $liste[] = ['url' => "https://api.github.com/x/$no", 'id' => $no, 'name' => $ad,
            'uploader' => ['login' => 'github-actions[bot]', 'id' => 41898282], 'size' => 1];
    }
    json_ver(200, ['id' => 1, 'tag_name' => 'sunucu-son', 'name' => 'Son sunucu paketi', 'author' => ['id' => 7], 'assets' => $liste]);
    return true;
}

if (preg_match('#^/repos/[^/]+/[^/]+/releases/assets/(\d+)$#', $yol, $e)) {
    if ($yetkiDurumu !== 'dogru') {
        yetkisiz();
        return true;
    }
    $ad = $varliklar[(int) $e[1]] ?? null;
    if ($ad === null) {
        json_ver(404, ['message' => 'Not Found']);
        return true;
    }
    if ($kabul !== 'application/octet-stream') {
        // GitHub bu durumda dosyayı değil, varlık bilgisini (JSON) verir
        json_ver(200, ['id' => (int) $e[1], 'name' => $ad]);
        return true;
    }
    // Nesne deposu başka bir sunucudadır: yalnızca imzalı adresle verir
    $port = $_SERVER['SERVER_PORT'];
    http_response_code(302);
    header("Location: http://localhost:$port/nesneler/$ad?imza=gecici");
    return true;
}

if (preg_match('#^/nesneler/([A-Za-z_.]+)$#', $yol, $e)) {
    if ($yetki !== null) {
        // Anahtar nesne deposuna sızmamalı (curl başka sunucuya yönlendirmede başlığı bırakır)
        file_put_contents($gunluk, "SIZINTI: nesne deposuna Authorization gönderildi\n", FILE_APPEND);
        http_response_code(400);
        echo 'Authorization not allowed';
        return true;
    }
    if ($e[1] === 'public_html.zip' && is_file("$kok/gecikme")) {
        sleep(2);
    }
    dosya_ver("$kok/{$e[1]}");
    return true;
}

if (preg_match('#^/[^/]+/[^/]+/releases/download/sunucu-son/([A-Za-z_.]+)$#', $yol, $e)) {
    if (is_file("$kok/gizli")) {
        http_response_code(404);
        echo 'Not Found';
        return true;
    }
    dosya_ver("$kok/{$e[1]}");
    return true;
}

http_response_code(404);
echo 'Not Found';
return true;
