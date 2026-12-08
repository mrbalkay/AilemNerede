<?php
declare(strict_types=1);

// Afet modu birim testleri (veritabanı gerekmez): php tests/afet_test.php
// Etki yarıçapı tablosu, haversine, 30 dakika kuralı, AFAD yanıtının ve toplanma alanı CSV'sinin ayrıştırılması.

spl_autoload_register(static function (string $class): void {
    $prefix = 'AilemNerede\\';
    if (strncmp($class, $prefix, strlen($prefix)) === 0) {
        require dirname(__DIR__) . '/src/' . str_replace('\\', '/', substr($class, strlen($prefix))) . '.php';
    }
});

use AilemNerede\Services\Afad;
use AilemNerede\Services\Afet;
use AilemNerede\Services\Events;
use AilemNerede\Services\Features;
use AilemNerede\Services\ToplanmaAlanlari;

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
            echo '    ' . substr(json_encode($ctx, JSON_UNESCAPED_UNICODE), 0, 600) . "\n";
        }
    }
}

echo "Etki yarıçapı\n";
$tablo = [
    [4.4, null], [4.5, 50], [4.9, 50], [5.0, 80], [5.4, 80], [5.5, 120],
    [5.9, 120], [6.0, 200], [6.9, 200], [7.0, 400], [7.8, 400], [0.0, null], [3.0, null],
];
foreach ($tablo as [$m, $beklenen]) {
    $r = Afet::etkiYaricapiKm($m);
    check(sprintf('M%.1f → %s', $m, $beklenen === null ? 'yok' : "$beklenen km"), $r === $beklenen, $r);
}
check('Ayrıştırmadan gelen kayan noktalı 4.9 (4.8999999) → 50 km', Afet::etkiYaricapiKm(4.8999999) === 50);
check('4.45 yuvarlanınca 4.5 → 50 km', Afet::etkiYaricapiKm(4.45) === 50);
check('Eşik 5.0 yapılınca M4.9 yalnızca listelenir', Afet::etkiYaricapiKm(4.9, 5.0) === null);
check('Eşik 5.0 yapılınca M5.0 → 80 km', Afet::etkiYaricapiKm(5.0, 5.0) === 80);
check('Eşik 4.5\'in altına inmez (4.0 verilse de M4.4 listelenir)', Afet::etkiYaricapiKm(4.4, 4.0) === null);

echo "Haversine\n";
$d = Afet::mesafeKm(41.0082, 28.9784, 39.9334, 32.8597); // İstanbul - Ankara
check("İstanbul-Ankara ≈ 350 km ($d)", abs($d - 350.0) < 5);
check('Aynı nokta 0 km', Afet::mesafeKm(38.42, 27.14, 38.42, 27.14) === 0.0);
$enlemDerece = Afet::mesafeKm(38.0, 27.0, 39.0, 27.0);
check("1 enlem derecesi ≈ 111,2 km ($enlemDerece)", abs($enlemDerece - 111.195) < 0.1);
check('Mesafe simetrik', abs(Afet::mesafeKm(38.0, 27.0, 39.5, 29.0) - Afet::mesafeKm(39.5, 29.0, 38.0, 27.0)) < 1e-9);
$izmirManisa = Afet::mesafeKm(38.4237, 27.1428, 38.6191, 27.4289);
check("İzmir-Manisa ≈ 33 km: M4.5 etki alanında, M4.4'te kimseye sorulmaz ($izmirManisa)", $izmirManisa < 50 && $izmirManisa > 25);

echo "30 dakika kuralı\n";
$t = 1_800_000_000;
check('Az önce olan deprem taze', Afet::tazeMi($t - 60, $t));
check('Tam 30 dakika önce: taze', Afet::tazeMi($t - 1800, $t));
check('30 dakika 1 saniye önce: eski (kontrol açılmaz)', !Afet::tazeMi($t - 1801, $t));
check('2 saat önce: eski', !Afet::tazeMi($t - 7200, $t));
check('Saat farkıyla gelecekte görünen olay taze sayılır', Afet::tazeMi($t + 30, $t));

echo "AFAD sorgu penceresi\n";
// AFAD start/end'i olay saatine göre süzer: gecikmeli yayımlanan olaylar ve sonradan gelen büyüklük düzeltmeleri
// (kontrol olaydan en geç 30 dk sonra açılır, 2 saat düzeltilebilir) her turda yeniden görülmeli
$geri = Afet::DUZELTME_SN + Afet::TAZELIK_SN;
check('İlk çalıştırma: 7 gün geriye', Afad::sorguBaslangici(null, $t) === $t - 7 * 86400);
check('20 sn önce sorgulanmış olsa da düzeltme + tazelik süresi kadar geriye bakılır', Afad::sorguBaslangici($t - 20, $t) === $t - $geri, Afad::sorguBaslangici($t - 20, $t) - $t);
check('Olaydan 15 dk sonra yayımlanan deprem pencerede', Afad::sorguBaslangici($t - 20, $t) <= $t - 15 * 60);
check('Kontrol olaydan 30 dk sonra açılıp 2 saat sonra düzeltilse de olay pencerede', Afad::sorguBaslangici($t - 20, $t) <= $t - Afet::TAZELIK_SN - Afet::DUZELTME_SN);
check('Uzun kesintiden sonra son başarılı sorgudan 10 dk öncesinden', Afad::sorguBaslangici($t - 5 * 3600, $t) === $t - 5 * 3600 - 600);
check('En fazla 7 gün geriye', Afad::sorguBaslangici($t - 30 * 86400, $t) === $t - 7 * 86400);

echo "Afet nesnesi sayaçları\n";
$uyeler = [
    ['asked' => true, 'status' => 'safe'], ['asked' => true, 'status' => 'pending'],
    ['asked' => false, 'status' => 'safe'], ['asked' => false, 'status' => 'help'], ['asked' => false, 'status' => 'pending'],
];
check('Yalnızca sorulan üyeler sayılır: asked = safe + help + pending', Afet::sayaclar($uyeler) === ['asked' => 2, 'safe' => 1, 'help' => 0, 'pending' => 1], Afet::sayaclar($uyeler));
check('Sorulan üyenin yardım yanıtı sayılır', Afet::sayaclar([['asked' => true, 'status' => 'help']]) === ['asked' => 1, 'safe' => 0, 'help' => 1, 'pending' => 0]);

echo "Ücretli pakete bağlanamayan bayraklar\n";
check('Afet modu ve toplanma alanları hep ücretsiz', in_array('afet_modu', Features::HEP_UCRETSIZ, true) && in_array('toplanma_alanlari', Features::HEP_UCRETSIZ, true) && in_array(Afet::BAYRAK, Features::HEP_UCRETSIZ, true));

echo "AFAD yanıtının ayrıştırılması\n";
$olaylar = Afad::ayristir((string) file_get_contents(__DIR__ . '/fixtures/afad_ornek.json'));
check('Fixture çözümlendi; geçersiz satırlar atlandı (6 satırdan 3 olay)', is_array($olaylar) && count($olaylar) === 3, $olaylar);
$ilk = $olaylar[0] ?? [];
check('eventID metin olarak saklanır', ($ilk['event_id'] ?? null) === '736590', $ilk);
check('Sayılar metinden sayıya çevrilir', ($ilk['lat'] ?? null) === 39.2045 && ($ilk['lng'] ?? null) === 28.1626 && ($ilk['magnitude'] ?? null) === 5.2 && ($ilk['depth_km'] ?? null) === 9.6, $ilk);
check('Saat UTC olarak alınır (bölgesiz AFAD saati değişmez)', ($ilk['occurred_at'] ?? null) === '2026-12-08 20:59:41', $ilk);
check('Güncelleme bilgisi okunur', ($ilk['is_update'] ?? null) === true && ($ilk['last_update'] ?? null) === '2026-12-08 21:04:10', $ilk);
check('Yer, il, ilçe, büyüklük türü', ($ilk['location'] ?? null) === 'Sındırgı (Balıkesir)' && ($ilk['province'] ?? null) === 'Balıkesir' && ($ilk['district'] ?? null) === 'Sındırgı' && ($ilk['mag_type'] ?? null) === 'ML', $ilk);
$ucuncu = $olaylar[2] ?? [];
check('Sayı olarak gelen değerler de kabul edilir', ($ucuncu['lat'] ?? null) === 38.934 && ($ucuncu['magnitude'] ?? null) === 4.5 && ($ucuncu['mag_type'] ?? null) === 'Mw', $ucuncu);
check('Güncelleme olmayan olay: is_update false, last_update null', ($olaylar[1]['is_update'] ?? null) === false && array_key_exists('last_update', $olaylar[1] ?? []) && $olaylar[1]['last_update'] === null);
check('Boş mahalle bilgisi sorun çıkarmaz, il/ilçe okunur', ($ucuncu['province'] ?? null) === 'İzmir' && ($ucuncu['district'] ?? null) === 'Dikili');
check('Bölge bilgili saat UTC\'ye çevrilir', (Afad::ayristir('[{"eventID":"1","latitude":"40","longitude":"29","magnitude":"4","date":"2026-12-08T23:30:00+03:00"}]')[0]['occurred_at'] ?? null) === '2026-12-08 20:30:00');
check('Dizi olmayan yanıt null', Afad::ayristir('{"error":"x"}') === null && Afad::ayristir('bozuk') === null);
check('Boş dizi boş liste', Afad::ayristir('[]') === []);
check('Geçersiz eventID atlanır', Afad::ayristir('[{"eventID":"1 OR 1","latitude":"40","longitude":"29","magnitude":"4","date":"2026-12-08T20:00:00"}]') === []);
check('Sorgu adresi: start/end UTC, minmag, timedesc, limit', str_starts_with(Afad::sorguAdresi(0, 60, 3.0, 500), Afad::VARSAYILAN_ADRES . '?start=1970-01-01T00%3A00%3A00&end=1970-01-01T00%3A01%3A00&minmag=3&orderby=timedesc&limit=500'), Afad::sorguAdresi(0, 60));
check('Atıf', Afad::ATIF === 'AFAD Deprem Dairesi Başkanlığı');

echo "Toplanma alanı CSV'si (İzmir)\n";
$alanlar = ToplanmaAlanlari::ayristir((string) file_get_contents(__DIR__ . '/fixtures/izmir_ornek.csv'), ToplanmaAlanlari::KAYNAKLAR['izmir']);
check('Bozuk koordinatlı satır atlandı (6 satırdan 5 alan)', count($alanlar) === 5, $alanlar);
$a0 = $alanlar[0] ?? [];
check('BOM atlandı, ACIKLAMA kimlik olur', ($a0['source_id'] ?? null) === '3509-024-01', $a0);
check('Ad, ilçe, il, koordinat', ($a0['name'] ?? null) === '1 NO LU AFET VE ACİL DURUM TOPLANMA ALANI' && ($a0['district'] ?? null) === 'ÇEŞME' && ($a0['province'] ?? null) === 'İzmir' && abs(($a0['lat'] ?? 0) - 38.3597397) < 1e-6, $a0);
check('Adres mahalle + yol', ($a0['address'] ?? null) === 'ÜNİVERSİTE Mah. 4261/1 Sk.', $a0);
check('Kapı numarası adrese eklenir', ($alanlar[1]['address'] ?? null) === 'ALSANCAK Mah. KIBRIS ŞEHİTLERİ Cd. No: 12', $alanlar[1] ?? null);
check('Tekrarlanan ACIKLAMA kimlik olmaz, ikisi ayrı kayıt', ($alanlar[1]['source_id'] ?? '') !== '3504-025-02' && ($alanlar[1]['source_id'] ?? '') !== ($alanlar[2]['source_id'] ?? ''), $alanlar);
check('"YENİ EKLENEN" kimlik olmaz, türetilir', str_starts_with((string) ($alanlar[3]['source_id'] ?? ''), 'h'), $alanlar[3] ?? null);
$yeniden = ToplanmaAlanlari::ayristir((string) file_get_contents(__DIR__ . '/fixtures/izmir_ornek.csv'), ToplanmaAlanlari::KAYNAKLAR['izmir']);
check('Türetilen kimlikler her içe aktarmada aynı', array_column($alanlar, 'source_id') === array_column($yeniden, 'source_id'));
check('Virgüllü ondalık koordinat', abs(($alanlar[4]['lat'] ?? 0) - 38.455) < 1e-9 && abs(($alanlar[4]['lng'] ?? 0) - 27.095) < 1e-9, $alanlar[4] ?? null);
$virgul = "ADI,ENLEM,BOYLAM\n\"Park, Alan\",38.4,27.1\n";
check('Virgülle ayrılmış dosya ve tırnaklı alan', (ToplanmaAlanlari::ayristir($virgul, ToplanmaAlanlari::KAYNAKLAR['izmir'])[0]['name'] ?? null) === 'Park, Alan');
check('Windows-1254 dosya UTF-8\'e çevrilir', (ToplanmaAlanlari::ayristir(mb_convert_encoding("ADI;ENLEM;BOYLAM\nŞİŞLİ ALANI;38.4;27.1\n", 'Windows-1254', 'UTF-8'), ToplanmaAlanlari::KAYNAKLAR['izmir'])[0]['name'] ?? null) === 'ŞİŞLİ ALANI');
check('Beklenen sütunlar yoksa boş liste (veritabanına dokunulmaz)', ToplanmaAlanlari::ayristir("A;B;C\n1;2;3\n", ToplanmaAlanlari::KAYNAKLAR['izmir']) === []);
check('İzmir kaynağı: lisans ve atıf', ToplanmaAlanlari::KAYNAKLAR['izmir']['license'] === 'CC BY 4.0'
    && ToplanmaAlanlari::KAYNAKLAR['izmir']['attribution'] === 'Kaynak: İzmir Büyükşehir Belediyesi Açık Veri Portalı (CC BY 4.0)');

echo "Bildirim metinleri\n";
[$baslik, $metin, $kanal] = Events::text('afet_soru', ['magnitude' => 5.2, 'location' => 'Sındırgı (Balıkesir)'], 'tr');
check('afet_soru TR', $baslik === 'İyi misin?' && $metin === 'Yakınında 5,2 büyüklüğünde deprem oldu (AFAD). Ailene durumunu bildir.' && $kanal === 'acil', [$baslik, $metin, $kanal]);
[$baslik, $metin] = Events::text('afet_soru', ['magnitude' => 5.2], 'en');
check('afet_soru EN', $baslik === 'Are you OK?' && str_contains($metin, 'magnitude 5.2') && str_contains($metin, 'AFAD'), [$baslik, $metin]);
[$baslik, $metin, $kanal] = Events::text('afet_durum', ['magnitude' => 5.2, 'location' => 'Sındırgı (Balıkesir)', 'n' => 2], 'tr');
check('afet_durum TR', $baslik === 'Sındırgı (Balıkesir) 5,2 deprem' && $metin === 'Ailenden 2 kişi etki alanında. Durumlarını gör.' && $kanal === 'uyari', [$baslik, $metin]);
[$baslik, $metin, $kanal] = Events::text('afet_basladi', ['name' => 'Ayşe', 'is_test' => true], 'tr');
check('Deneme öneki (TR)', $baslik === "Deneme: Ayşe ailene 'İyi misin?' diye soruyor" && $kanal === 'acil', $baslik);
[$baslik] = Events::text('afet_basladi', ['name' => 'Ayşe', 'is_test' => true], 'en');
check('Deneme öneki (EN)', $baslik === 'Test: Ayşe is asking your family "Are you OK?"', $baslik);
[$baslik, , $kanal] = Events::text('afet_yardim', ['name' => 'Can'], 'tr');
check('afet_yardim acil kanalda', $baslik === '🆘 Can yardım istiyor' && $kanal === 'acil', $baslik);
[$baslik, , $kanal] = Events::text('afet_iyi', ['name' => 'Can'], 'tr');
check('afet_iyi uyarı kanalında', $baslik === '✅ Can iyi olduğunu bildirdi' && $kanal === 'uyari', $baslik);
[, $metin, $kanal] = Events::text('afet_duzeltme', ['magnitude' => 4.2], 'tr');
check('afet_duzeltme', $metin === 'AFAD depremin büyüklüğünü 4,2 olarak güncelledi. Afet modu kapatıldı.' && $kanal === 'uyari', $metin);
foreach (['afet_soru', 'afet_durum', 'afet_basladi', 'afet_iyi', 'afet_yardim', 'afet_duzeltme', 'afet_bitti'] as $tur) {
    check("$tur Events::TYPES içinde", in_array($tur, Events::TYPES, true));
}
$yasak = ['erken uyarı', 'deprem öncesi', '112 yerine', 'internetsiz', 'sessiz modda', 'early warning', 'before the earthquake', 'kandilli'];
$hepsi = '';
foreach (['afet_soru', 'afet_durum', 'afet_basladi', 'afet_iyi', 'afet_yardim', 'afet_duzeltme', 'afet_bitti'] as $tur) {
    foreach (['tr', 'en'] as $l) {
        $hepsi .= ' ' . implode(' ', array_slice(Events::text($tur, ['name' => 'X', 'magnitude' => 5, 'location' => 'Y', 'n' => 1], $l), 0, 2));
    }
}
$bulunan = array_values(array_filter($yasak, static fn ($y) => mb_stripos($hepsi, $y) !== false));
check('Bildirimlerde iddia ifadesi yok', $bulunan === [], $bulunan);
check('Uyarı metni', Afet::uyariMetni('tr') === "Bu bir erken uyarı sistemi değildir. Deprem bilgisi AFAD'ın yayımladığı resmî veridir. Acil durumda 112'yi arayın.");

echo "\n$passed başarılı, $failures başarısız\n";
exit($failures > 0 ? 1 : 0);
