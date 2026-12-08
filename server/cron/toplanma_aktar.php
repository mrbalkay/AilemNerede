<?php
declare(strict_types=1);

// Resmî açık veriden afet ve acil durum toplanma alanlarını içe aktarır. Elle çalıştırılır; haftalık
// cron önerilir (Hestia > Cron): 40 4 * * 1 php /home/KULLANICI/web/ALANADI/public_html/cron/toplanma_aktar.php izmir
//
//   php cron/toplanma_aktar.php izmir                  kaynağın adresinden indirir ve yazar
//   php cron/toplanma_aktar.php izmir --dosya=<csv>    indirmek yerine dosyadan okur
//   php cron/toplanma_aktar.php izmir --deneme         yazmadan sayıları basar
//   php cron/toplanma_aktar.php --liste                kaynakları listeler
//
// Kaynak eklemek için: src/Services/ToplanmaAlanlari.php > KAYNAKLAR. Uygulamada gösterim yönetim
// panelindeki toplanma_alanlari bayrağıyla açılır (lisans ve hukuki kontrolden sonra).

// Yalnızca komut satırından çalışır; web isteğine 404
if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

require dirname(__DIR__) . '/src/bootstrap.php';

use AilemNerede\Services\ToplanmaAlanlari;

// Seçenekler kaynak adından önce ya da sonra yazılabilir (getopt ilk konumsal argümanda durur)
$secenek = [];
$adlar = [];
foreach (array_slice($argv, 1) as $a) {
    if (preg_match('/^--([a-z]+)(?:=(.*))?$/', $a, $m)) {
        $secenek[$m[1]] = $m[2] ?? true;
    } else {
        $adlar[] = $a;
    }
}
$kaynaklar = ToplanmaAlanlari::KAYNAKLAR;
if (isset($secenek['liste'])) {
    foreach ($kaynaklar as $ad => $k) {
        echo "$ad\t{$k['ad']}\t{$k['license']}\t{$k['url']}\n";
    }
    exit(0);
}
if ($adlar === []) {
    fwrite(STDERR, "Kullanım: php cron/toplanma_aktar.php <kaynak> [--dosya=<csv>] [--deneme]\nKaynaklar: " . implode(', ', array_keys($kaynaklar)) . "\n");
    exit(1);
}
$hata = false;
foreach ($adlar as $ad) {
    if (!isset($kaynaklar[$ad])) {
        fwrite(STDERR, "Bilinmeyen kaynak: $ad (kaynaklar: " . implode(', ', array_keys($kaynaklar)) . ")\n");
        $hata = true;
        continue;
    }
    $k = $kaynaklar[$ad];
    $csv = isset($secenek['dosya']) ? @file_get_contents((string) $secenek['dosya']) : ToplanmaAlanlari::indir($k['url']);
    if (!is_string($csv) || $csv === '') {
        fwrite(STDERR, date('c') . " $ad: veri alınamadı\n");
        $hata = true;
        continue;
    }
    $alanlar = ToplanmaAlanlari::ayristir($csv, $k);
    if ($alanlar === []) {
        // Biçim değişmiş olabilir: eski kayıtlar silinmez
        fwrite(STDERR, date('c') . " $ad: geçerli kayıt bulunamadı (sütun adları değişmiş olabilir), veritabanına dokunulmadı\n");
        $hata = true;
        continue;
    }
    if (isset($secenek['deneme'])) {
        echo date('c') . " [deneme] $ad: " . count($alanlar) . " alan okundu\n";
        continue;
    }
    $s = ToplanmaAlanlari::kaydet($ad, $alanlar);
    echo date('c') . " $ad: {$s['yazilan']} alan yazıldı, {$s['silinen']} eski kayıt silindi\n";
}
exit($hata ? 1 : 0);
