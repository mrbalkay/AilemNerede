<?php
declare(strict_types=1);

// Her dakika çalıştırın (Hestia > Cron): * * * * * php /home/KULLANICI/web/ALANADI/public_html/cron/deprem.php
// AFAD'ın yayımladığı depremleri çeker (dakikada 3 tur, 20 sn arayla), kaydeder ve afet modu açıksa
// etki alanındaki ailelere "İyi misin?" sorar (Services/Afet.php). Bu bir erken uyarı sistemi değildir:
// yalnızca AFAD'ın yayımladığı, gerçekleşmiş depremlere tepki verir. AFAD'a ulaşılamazsa sessizce
// sonraki tura bırakır ve error_log'a yazar. Çıktı yalnızca yeni ya da güncellenen deprem olunca yazılır.
// Her tur en az son 2,5 saati çeker (Afad::sorguBaslangici): gecikmeli yayımlanan depremler ve sonradan gelen
// büyüklük düzeltmeleri kaçmaz. Kaydedilip işlenemeyen deprem (ör. veritabanı hatası) sonraki turda yeniden işlenir.
//
//   php cron/deprem.php                    normal çalışma (3 tur)
//   php cron/deprem.php --olay=<eventID>   kayıtlı tek olayı yeniden işler
//   php cron/deprem.php --deneme           hiçbir şey yazmadan ne yapacağını basar (diğerleriyle birlikte de)
//   php cron/deprem.php --dosya=<json>     AFAD yerine dosyadan okur, tek tur (test ve elle deneme)
//   php cron/deprem.php --dosya=<json> --pencere
//                                          dosyadaki olayları normal turun AFAD sorgu penceresine göre süzer
//                                          (AFAD'ın olay saatine göre süzmesinin benzeri; son sorgu zamanı değişmez)
//   php cron/deprem.php -v                 her turda özet yazar

// Yalnızca komut satırından çalışır; web isteğine 404
if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

require dirname(__DIR__) . '/src/bootstrap.php';

use AilemNerede\Core\Db;
use AilemNerede\Core\Deferred;
use AilemNerede\Services\Afad;
use AilemNerede\Services\Afet;
use AilemNerede\Services\Features;

const TUR = 3;
const TUR_ARASI_SN = 20;

$secenek = getopt('v', ['olay:', 'deneme', 'dosya:', 'pencere']);
$deneme = isset($secenek['deneme']);
$ayrintili = isset($secenek['v']);
$olay = isset($secenek['olay']) ? (string) $secenek['olay'] : null;
$dosya = isset($secenek['dosya']) ? (string) $secenek['dosya'] : null;
$pencere = isset($secenek['pencere']);

/** AFAD sorgusunun başlangıcı: son başarılı sorguya göre (Afad::sorguBaslangici) */
$baslangic = static function (int $simdi): int {
    $son = Db::value("SELECT v FROM system_state WHERE k = 'afad.son_sorgu'");
    return Afad::sorguBaslangici($son !== null && ctype_digit((string) $son) ? (int) $son : null, $simdi);
};

$yaz = static function (string $s): void {
    echo date('c') . " $s\n";
};
$rapor = static function (array $r) use ($yaz, $deneme): void {
    $ozet = [];
    foreach (['acilan', 'degistirilen', 'dokunulmayan', 'genisletilen', 'kapatilan', 'sorulan'] as $k) {
        if (($r[$k] ?? []) !== []) {
            $ozet[] = "$k: " . implode(',', $r[$k]);
        }
    }
    $yaz(($deneme ? '[deneme] ' : '') . 'olay ' . ($r['deprem'] ?? '?') . ' M' . ($r['buyukluk'] ?? '?')
        . ' yarıçap ' . ($r['yaricap_km'] ?? '-') . ' km'
        . ($ozet !== [] ? ' · ' . implode(' · ', $ozet) : '')
        . (($r['not'] ?? null) !== null ? ' · ' . $r['not'] : ''));
};

// Normal çalışma bir dakikayı aşabilir: önceki çalışma sürerken ikincisi başlamaz
$kilit = fopen(sys_get_temp_dir() . '/ailemnerede-deprem.lock', 'c');
$normal = $olay === null && $dosya === null && !$deneme;
if ($kilit === false || !flock($kilit, $normal ? LOCK_EX | LOCK_NB : LOCK_EX)) {
    if ($ayrintili) {
        $yaz('önceki çalışma sürüyor, atlandı');
    }
    exit(0);
}

// --olay: kayıtlı tek olayı yeniden işler
if ($olay !== null) {
    $id = Db::value("SELECT id FROM earthquakes WHERE source = 'afad' AND source_event_id = ?", [$olay]);
    if ($id === null) {
        fwrite(STDERR, "Olay kayıtlı değil: $olay\n");
        exit(1);
    }
    $rapor(Afet::depremIsle((int) $id, null, $deneme));
    Deferred::run();
    exit(0);
}

/**
 * Olayları kaydeder (deneme modunda yalnızca karşılaştırır); yeni, büyüklüğü güncellenen ya da daha önce
 * kaydedilip işlenemeyen (Afet::depremKaydet > islenmeli) olayları işler. Bir olaydaki hata diğerlerini
 * durdurmaz; işlenemeyen olay işlenmemiş kalır ve sonraki turda yeniden denenir.
 * @param list<array<string,mixed>> $olaylar
 * @return int hata veren olay sayısı
 */
$isle = static function (array $olaylar) use ($deneme, $rapor, $yaz, $ayrintili): int {
    $sayac = ['yeni' => 0, 'buyukluk' => 0, 'guncellendi' => 0, 'ayni' => 0];
    $hata = 0;
    // Eskiden yeniye: artçı kuralı (büyük olan kalır) sıradan bağımsız olsa da akış doğal sırada yazılır
    usort($olaylar, static fn ($a, $b) => strcmp($a['occurred_at'], $b['occurred_at']));
    foreach ($olaylar as $o) {
        if ($deneme) {
            $eski = Db::one("SELECT * FROM earthquakes WHERE source = 'afad' AND source_event_id = ?", [$o['event_id']]);
            $durum = $eski === null ? 'yeni' : (abs((float) $eski['magnitude'] - $o['magnitude']) >= 0.05 ? 'buyukluk' : 'ayni');
            $sayac[$durum]++;
            $islenmemis = $eski !== null && ($eski['processed_magnitude'] === null || abs((float) $eski['processed_magnitude'] - (float) $eski['magnitude']) >= 0.05);
            if ($durum !== 'ayni' || $islenmemis) {
                $eq = [
                    'id' => $eski['id'] ?? null,
                    'source_event_id' => $o['event_id'],
                ] + $o;
                $rapor(Afet::isle($eq, null, true));
            }
            continue;
        }
        try {
            $k = Afet::depremKaydet($o);
            $sayac[$k['durum']]++;
            if ($k['islenmeli']) {
                $r = Afet::depremIsle($k['id']);
                // Eşiğin altındaki ve hiçbir şey yapılmayan olaylar sessizce kaydedilir
                if ($ayrintili || array_filter([$r['acilan'] ?? [], $r['degistirilen'] ?? [], $r['genisletilen'] ?? [], $r['kapatilan'] ?? [], $r['dokunulmayan'] ?? []]) !== []) {
                    $rapor($r);
                }
            }
        } catch (\Throwable $e) {
            // Deprem işlenmemiş kalır (processed_magnitude): sonraki tur yeniden işler
            $hata++;
            error_log('[ailemnerede] deprem.php: olay ' . $o['event_id'] . ': ' . get_class($e) . ': ' . $e->getMessage());
            $yaz('HATA: olay ' . $o['event_id'] . ': ' . $e->getMessage());
        }
    }
    if ($ayrintili || $deneme) {
        $yaz(($deneme ? '[deneme] ' : '') . sprintf('%d olay: %d yeni, %d büyüklüğü değişen, %d güncellenen, %d aynı',
            count($olaylar), $sayac['yeni'], $sayac['buyukluk'], $sayac['guncellendi'], $sayac['ayni'])
            . ($hata > 0 ? ", $hata hata" : ''));
    }
    return $hata;
};

// --dosya: AFAD yerine dosyadan, tek tur
if ($dosya !== null) {
    $json = @file_get_contents($dosya);
    $olaylar = is_string($json) ? Afad::ayristir($json) : null;
    if ($olaylar === null) {
        fwrite(STDERR, "Dosya okunamadı ya da AFAD biçiminde değil: $dosya\n");
        exit(1);
    }
    if ($pencere) {
        $simdi = time();
        $bas = gmdate('Y-m-d H:i:s', $baslangic($simdi));
        $bit = gmdate('Y-m-d H:i:s', $simdi + 60);
        $olaylar = array_values(array_filter($olaylar, static fn ($o) => $o['occurred_at'] >= $bas && $o['occurred_at'] <= $bit));
    }
    $hata = $isle($olaylar);
    Deferred::run();
    exit($hata > 0 ? 1 : 0);
}

for ($tur = 1; $tur <= TUR; $tur++) {
    if ($tur > 1) {
        sleep(TUR_ARASI_SN);
        // Beklerken sunucu boşta kalan bağlantıyı kapatmış olabilir (düşük wait_timeout).
        Db::kapat();
    }
    Features::reset();
    $simdi = time();
    try {
        $olaylar = Afad::cek($baslangic($simdi), $simdi + 60);
    } catch (\Throwable $e) {
        error_log('[ailemnerede] deprem.php: ' . get_class($e) . ': ' . $e->getMessage());
        $yaz('HATA: ' . $e->getMessage());
        continue;
    }
    if ($olaylar === null) {
        if ($ayrintili) {
            $yaz("tur $tur: AFAD'a ulaşılamadı, sonraki tura bırakıldı");
        }
        continue;
    }
    $hata = $isle($olaylar);
    if ($hata > 0) {
        // Son sorgu zamanı ilerletilmez: sonraki tur aynı aralığı yeniden çeker, işlenemeyenleri yeniden işler
        Deferred::run();
        continue;
    }
    if (!$deneme) {
        Db::run("REPLACE INTO system_state (k, v, updated_at) VALUES ('afad.son_sorgu', ?, UTC_TIMESTAMP())", [(string) $simdi]);
        Db::run("REPLACE INTO system_state (k, v, updated_at) VALUES ('cron.deprem', 'tamam', UTC_TIMESTAMP())");
    }
    Deferred::run();
    if ($deneme) {
        break; // deneme modunda tek tur yeter
    }
}
