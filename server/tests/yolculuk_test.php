<?php
declare(strict_types=1);

// Yolculuk algılamanın birim testi (veritabanı gerekmez): php tests/yolculuk_test.php

spl_autoload_register(static function (string $class): void {
    $prefix = 'AilemNerede\\';
    if (strncmp($class, $prefix, strlen($prefix)) === 0) {
        require dirname(__DIR__) . '/src/' . str_replace('\\', '/', substr($class, strlen($prefix))) . '.php';
    }
});

use AilemNerede\Core\Dil;
use AilemNerede\Services\Events;
use AilemNerede\Services\Geo;
use AilemNerede\Services\Yolculuk;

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
        echo "  ✗ $label\n    " . json_encode($ctx, JSON_UNESCAPED_UNICODE) . "\n";
    }
}

const T0 = 1_800_000_000;
const ENLEM = 41.0;
/** 1 metre doğuya kaç derece boylam (41. enlemde) */
define('M_BOYLAM', 1 / (111_195.0 * cos(deg2rad(ENLEM))));

function nokta(int $t, float $doguM, ?float $hiz, float $dogruluk = 10.0, float $kuzeyM = 0.0): array
{
    return [
        'lat' => ENLEM + $kuzeyM / 111_195.0,
        'lng' => 29.0 + $doguM * M_BOYLAM,
        'accuracy' => $dogruluk,
        'speed' => $hiz,
        'ts' => T0 + $t,
    ];
}

/**
 * Doğuya sabit hızda sürüş: her $aralik saniyede bir nokta.
 * @return list<array<string,mixed>>
 */
function surus(int $basT, float $basM, float $hiz, int $sure, int $aralik = 30): array
{
    $out = [];
    for ($t = $aralik; $t <= $sure; $t += $aralik) {
        $out[] = nokta($basT + $t, $basM + $hiz * $t, $hiz);
    }
    return $out;
}

/** Noktaları tek tek (her biri ayrı yükleme gibi, durum JSON'a yazılıp okunarak) işler */
function tekTek(array $noktalar, ?array $durum = null): array
{
    $biten = [];
    foreach ($noktalar as $n) {
        [$durum, $b] = Yolculuk::ilerlet($durum, [$n]);
        $durum = json_decode(json_encode($durum), true);
        array_push($biten, ...$b);
    }
    return [$durum, $biten];
}

echo "Araba yolculuğu\n";
// Evde (0 m), 10 dk 15 m/s (54 km/sa) doğuya: 9000 m; bir noktada 25 m/s; varışta 8 dk sonra yalnızca nabız noktası
$ev = nokta(0, 0, 0.0);
$yol = surus(0, 0, 15.0, 600);
$yol[10]['speed'] = 25.0; // 90 km/sa
$varis = nokta(600 + 480, 9000 + 20, 0.0);
[$durum, $biten] = Yolculuk::ilerlet(null, [$ev, ...$yol, $varis]);
check('tek yolculuk biter', count($biten) === 1, $biten);
$y = $biten[0] ?? [];
check('mesafe ≈ 9 km', abs(($y['mesafe_m'] ?? 0) - 9000) < 150, $y);
check('en yüksek hız 90 km/sa', abs(($y['en_hiz_kmh'] ?? 0) - 90.0) < 0.01, $y);
check('başlangıç evden, bitiş son hareket noktası', ($y['bas_ts'] ?? 0) === T0 && ($y['bit_ts'] ?? 0) === T0 + 600, $y);
check('süre ve ortalama hız', ($y['sure_s'] ?? 0) === 600 && abs(($y['ort_kmh'] ?? 0) - 54.0) < 1.5, $y);
check('bitiş konumu varış yeri', abs(($y['bit_lng'] ?? 0) - (29.0 + 9000 * M_BOYLAM)) < 0.0002, $y);
check('yolculuk bitince durumda açık yolculuk kalmaz', ($durum['yolculuk'] ?? null) === null, $durum);

echo "Parça parça gelen noktalar\n";
[$d2, $b2] = tekTek([$ev, ...$yol, $varis]);
check('tek tek işlenince de aynı sonuç', count($b2) === 1 && abs($b2[0]['mesafe_m'] - $y['mesafe_m']) < 1 && $b2[0]['en_hiz_kmh'] === $y['en_hiz_kmh'], $b2);
[$d3, $b3] = Yolculuk::ilerlet(null, [$ev, ...array_slice($yol, 0, 8)]);
check('yolculuk sürerken bildirim yok, durumda açık yolculuk var', $b3 === [] && ($d3['yolculuk'] ?? null) !== null, $d3);
[$d3, $b3] = Yolculuk::ilerlet(json_decode(json_encode($d3), true), [...array_slice($yol, 8), $varis]);
check('kalan noktalarla biter', count($b3) === 1 && abs($b3[0]['mesafe_m'] - $y['mesafe_m']) < 1, $b3);

echo "Yolculuk sayılmayanlar\n";
$yuruyus = [nokta(0, 0, 0.0)];
for ($t = 60; $t <= 1800; $t += 60) {
    $yuruyus[] = nokta($t, 1.4 * $t, 1.4);
}
$yuruyus[] = nokta(1800 + 600, 1.4 * 1800, 0.0);
[, $b] = Yolculuk::ilerlet(null, $yuruyus);
check('yürüyüş (2,5 km, 5 km/sa) yolculuk değil', $b === [], $b);
$kisa = [nokta(0, 0, 0.0), ...surus(0, 0, 10.0, 60), nokta(60 + 600, 600, 0.0)];
[, $b] = Yolculuk::ilerlet(null, $kisa);
check('600 m kısa hareket bildirilmez', $b === [], $b);

echo "Trafik ve ışıklar tek yolculuk\n";
$trafik = [nokta(0, 0, 0.0), ...surus(0, 0, 15.0, 300)];          // 4500 m
for ($t = 330; $t <= 690; $t += 30) {                               // 6 dk 2 m/s sürünme (720 m)
    $trafik[] = nokta($t, 4500 + 2.0 * ($t - 300), 2.0);
}
$trafik = [...$trafik, ...surus(690, 4500 + 780, 15.0, 300)];        // yine 4500 m
$trafik[] = nokta(990 + 600, 4500 + 780 + 4500, 0.0);
[, $b] = Yolculuk::ilerlet(null, $trafik);
check('6 dk trafikte sürünme yolculuğu bölmez', count($b) === 1 && abs($b[0]['mesafe_m'] - 9780) < 200, $b);
$isik = [nokta(0, 0, 0.0), ...surus(0, 0, 15.0, 300)];
$isik[] = nokta(300 + 200, 4500 + 5, 0.0);                          // ışıkta 3+ dk, hiç yer değiştirmeden
$isik = [...$isik, ...surus(500, 4505, 15.0, 300)];
$isik[] = nokta(800 + 600, 4505 + 4500, 0.0);
[, $b] = Yolculuk::ilerlet(null, $isik);
check('kırmızı ışıkta beklemek yolculuğu bölmez', count($b) === 1, $b);

echo "Telefon kapalı kaldıysa\n";
$bosluk = [nokta(0, 0, 0.0), ...surus(0, 0, 15.0, 600), nokta(600 + 7200, 60_000, 0.0)];
[$d, $b] = Yolculuk::ilerlet(null, $bosluk);
check('2 saatlik boşlukta yolculuk son hareketle biter, boşluk mesafeye eklenmez', count($b) === 1 && abs($b[0]['mesafe_m'] - 9000) < 150 && $b[0]['bit_ts'] === T0 + 600, $b);
check('boşluktan sonra yeni yolculuk açılmaz (nokta duruyor)', ($d['yolculuk'] ?? null) === null, $d);

$ikinci = [nokta(0, 0, 0.0), ...surus(0, 0, 15.0, 600)];
foreach (surus(600 + 7200, 60_000, 15.0, 300) as $n) {
    $ikinci[] = $n;                                                  // telefon açılınca hemen yolda
}
$ikinci[] = nokta(7800 + 300 + 600, 60_000 + 4500, 0.0);
[, $b] = Yolculuk::ilerlet(null, $ikinci);
check('boşluktan sonra başlayan yolculuk boşluğun öbür ucundan başlar', count($b) === 2
    && abs($b[1]['bas_lng'] - (29.0 + (60_000 + 450) * M_BOYLAM)) < 0.0002 && abs($b[1]['mesafe_m'] - 4050) < 150, $b);

echo "Trafikte sürünüp park\n";
$park = [nokta(0, 0, 0.0), ...surus(0, 0, 15.0, 300)];             // 4500 m
for ($t = 330; $t <= 780; $t += 30) {                               // 8 dk 2 m/s sürünme: 960 m
    $park[] = nokta($t, 4500 + 2.0 * ($t - 300), 2.0);
}
$park[] = nokta(780 + 600, 4500 + 960 + 5, 0.0);                    // park etti, 10 dk sonra nabız
[, $b] = Yolculuk::ilerlet(null, $park);
check('sürünmenin sonunda park edince yolculuk orada biter, sürünme mesafeye dahil', count($b) === 1
    && abs($b[0]['mesafe_m'] - 5460) < 150 && abs($b[0]['bit_lng'] - (29.0 + 5460 * M_BOYLAM)) < 0.0005, $b);

echo "Bozuk veri\n";
$titreme = [];
for ($t = 0, $i = 0; $t <= 1200; $t += 15, $i++) {
    $titreme[] = nokta($t, ($i % 2) * 120.0, null, 50.0, ($i % 3) * 40.0); // yerinde, ±120 m sıçrayan konum
}
[$d, $b] = Yolculuk::ilerlet(null, $titreme);
check('yerinde dururken konum sıçraması yolculuk sayılmaz', $b === [] && ($d['yolculuk'] ?? null) === null, [$b, $d['yolculuk'] ?? null]);
$bozuk = [nokta(0, 0, 0.0), ...surus(0, 0, 15.0, 600)];
$bozuk[5]['speed'] = 120.0;                                          // 432 km/sa: GPS hatası
$bozuk[7]['accuracy'] = 400.0;                                       // kötü konum: yok sayılır
$bozuk[7]['lat'] += 0.05;
$bozuk[] = nokta(600 + 480, 9000, 0.0);
[, $b] = Yolculuk::ilerlet(null, $bozuk);
check('gerçek dışı hız ve kötü konum hesaba girmez', count($b) === 1 && $b[0]['en_hiz_kmh'] === 54.0 && abs($b[0]['mesafe_m'] - 9000) < 150, $b);
$hizsiz = [nokta(0, 0, null), ...array_map(static function ($n) { $n['speed'] = null; return $n; }, surus(0, 0, 15.0, 600)), nokta(600 + 480, 9000, null)];
[, $b] = Yolculuk::ilerlet(null, $hizsiz);
check('cihaz hız vermezse konumlardan hesaplanır', count($b) === 1 && abs($b[0]['en_hiz_kmh'] - 54.0) < 2, $b);
$ilk = Yolculuk::ilerlet(null, [$ev, ...array_slice($yol, 0, 10)]);
[$d, $b] = Yolculuk::ilerlet($ilk[0], [...array_slice($yol, 0, 10), ...array_slice($yol, 10), $varis]);
check('daha önce işlenmiş noktalar ikinci kez sayılmaz', count($b) === 1 && abs($b[0]['mesafe_m'] - $y['mesafe_m']) < 1, $b);

echo "Bildirim metni\n";
$metin = static fn (array $d) => Events::text('trip_completed', ['name' => 'Ayşe'] + $d);
check('dakikalı metin', $metin(['distance_m' => 12_400, 'duration_s' => 1080, 'max_speed_kmh' => 86.4]) === ['🚗 Ayşe', '12,4 km yolu 18 dakikada tamamladı. En yüksek hız 86 km/sa.', 'alerts'], $metin(['distance_m' => 12_400, 'duration_s' => 1080, 'max_speed_kmh' => 86.4]));
check('tam saat', $metin(['distance_m' => 95_000, 'duration_s' => 3600, 'max_speed_kmh' => 110])[1] === '95,0 km yolu 1 saatte tamamladı. En yüksek hız 110 km/sa.', $metin(['distance_m' => 95_000, 'duration_s' => 3600, 'max_speed_kmh' => 110]));
check('saat ve dakika, binlik ayırıcı', $metin(['distance_m' => 1_234_500, 'duration_s' => 3900, 'max_speed_kmh' => 120])[1] === '1.234,5 km yolu 1 saat 5 dakikada tamamladı. En yüksek hız 120 km/sa.', $metin(['distance_m' => 1_234_500, 'duration_s' => 3900, 'max_speed_kmh' => 120]));
check('hız bilinmiyorsa hız yazılmaz', $metin(['distance_m' => 3000, 'duration_s' => 300, 'max_speed_kmh' => null])[1] === '3,0 km yolu 5 dakikada tamamladı.', $metin(['distance_m' => 3000, 'duration_s' => 300, 'max_speed_kmh' => null]));

$en = static fn (array $d) => Events::text('trip_completed', ['name' => 'Ayşe'] + $d, 'en');
check('İngilizce: dakikalı metin', $en(['distance_m' => 12_400, 'duration_s' => 1080, 'max_speed_kmh' => 86.4]) === ['🚗 Ayşe', 'Completed a 12.4 km trip in 18 minutes. Top speed 86 km/h.', 'alerts'], $en(['distance_m' => 12_400, 'duration_s' => 1080, 'max_speed_kmh' => 86.4]));
check('İngilizce: tam saat', $en(['distance_m' => 95_000, 'duration_s' => 3600, 'max_speed_kmh' => 110])[1] === 'Completed a 95.0 km trip in 1 hour. Top speed 110 km/h.', $en(['distance_m' => 95_000, 'duration_s' => 3600, 'max_speed_kmh' => 110]));
check('İngilizce: saat ve dakika, binlik ayırıcı', $en(['distance_m' => 1_234_500, 'duration_s' => 7260, 'max_speed_kmh' => 120])[1] === 'Completed a 1,234.5 km trip in 2 hours 1 minute. Top speed 120 km/h.', $en(['distance_m' => 1_234_500, 'duration_s' => 7260, 'max_speed_kmh' => 120]));
check('İngilizce: hız bilinmiyorsa hız yazılmaz', $en(['distance_m' => 3000, 'duration_s' => 60, 'max_speed_kmh' => null])[1] === 'Completed a 3.0 km trip in 1 minute.', $en(['distance_m' => 3000, 'duration_s' => 60, 'max_speed_kmh' => null]));
check('adsız olay: dile göre yedek ad', Events::text('arrive', ['place_name' => 'Okul'], 'tr')[1] === 'Bir üye vardı.' && Events::text('arrive', ['place_name' => 'Okul'], 'en')[1] === 'A member arrived.' && Events::text('member_joined', [], 'en')[0] === 'Circle' && Events::text('member_joined', [])[0] === 'Çember');

echo "Dil\n";
$baslik = static fn (?string $h) => Dil::basliktan($h);
check('Accept-Language: ilk etiket belirler', $baslik('tr') === 'tr' && $baslik('tr-TR,tr;q=0.9,en;q=0.8') === 'tr' && $baslik('TR-tr') === 'tr' && $baslik('en-US,en;q=0.9,tr;q=0.8') === 'en' && $baslik('de') === 'en' && $baslik(' fr-CA ; q=0.7') === 'en');
check('Başlık yok, boş ya da * ise dil bildirilmemiştir', $baslik(null) === null && $baslik('') === null && $baslik('  ') === null && $baslik('*') === null);
check('Komut satırında (istek yok) dil Türkçe', Dil::kod() === 'tr' && Dil::acik() === false && Dil::t('evet', 'yes') === 'evet');
Dil::ayarla('en');
check('ayarla ile dil değişir', Dil::kod() === 'en' && Dil::t('evet', 'yes') === 'yes' && Dil::t('evet', 'yes', 'tr') === 'evet' && Events::text('leave', ['name' => 'Can', 'place_name' => 'Okul'])[1] === 'Can left.');
Dil::istekten(null);
check('başlıksız istek Türkçe', Dil::kod() === 'tr' && Dil::acik() === false);
Dil::istekten('en-GB');
check('İngilizce istek', Dil::kod() === 'en' && Dil::acik() === true);
Dil::ayarla(null);

check('mesafe doğrulaması (Geo ile)', abs(Geo::distance(ENLEM, 29.0, ENLEM, 29.0 + 9000 * M_BOYLAM) - 9000) < 1);

echo "App Store sürüm sorgusu (iTunes Lookup yanıtı)\n";
$it = [\AilemNerede\Controllers\AppController::class, 'itunesSonucu'];
check('sürüm ve sayfa adresi okunur, izleme parametresi atılır', $it('{"resultCount":1,"results":[{"version":"1.2.0","trackViewUrl":"https://apps.apple.com/tr/app/ailem-nerede/id123?uo=4"}]}') === ['version' => '1.2.0', 'url' => 'https://apps.apple.com/tr/app/ailem-nerede/id123']);
check('yayımlanmamış uygulama (boş sonuç) boş döner', $it('{"resultCount":0,"results":[]}') === []);
check('bozuk ya da alınamayan yanıt boş döner', $it('<html>') === [] && $it(null) === []);
check('https olmayan adres alınmaz', $it('{"results":[{"version":"1.0.1","trackViewUrl":"http://x"}]}') === ['version' => '1.0.1']);

echo "\n$passed başarılı, $failures başarısız\n";
exit($failures === 0 ? 0 : 1);
