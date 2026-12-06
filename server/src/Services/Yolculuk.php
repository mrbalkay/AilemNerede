<?php
declare(strict_types=1);

namespace AilemNerede\Services;

/**
 * Konum noktalarından yolculuk (araçla gidilen yol) algılar. Saf mantık: veritabanına dokunmaz;
 * kullanıcı başına durum alır, yeni noktalarla ilerletir, biten yolculukları döndürür.
 *
 * Telefon hareket ederken her ~30 m'de (Android'de en sık 30 sn'de) bir nokta gönderir; dururken
 * yalnızca 10 dakikalık nabız noktaları gelir. Kurallar buna göre:
 *  - Yolculuk, hız 15 km/sa'i geçince başlar (yürüyüş ve koşu sayılmaz).
 *  - Durmak: hız 15 km/sa altında. Uzun boşluktan sonra gelen yavaş nokta, telefonun boşluk boyunca
 *    30 m bile kıpırdamadığını gösterir: durulan yer bir önceki noktadır.
 *  - Yolculuk, 5 dakika durup durulan yerden 250 m'den az uzaklaşınca ya da 15 dakika hiç hızlanmayınca
 *    biter; trafikte sürünmek (yer değiştirerek) ve kırmızı ışık yolculuğu bölmez.
 *  - 20 dakikadan uzun veri boşluğu (telefon kapalı) yolculuğu son noktada bitirir.
 *  - 1 km'den kısa ya da 2 dakikadan kısa hareketler bildirilmez.
 *
 * @phpstan-type Nokta array{lat: float, lng: float, accuracy: ?float, speed: ?float, ts: int}
 */
final class Yolculuk
{
    /** m/sn: 15 km/sa */
    public const HAREKET_HIZI = 15 / 3.6;
    public const DURMA_SN = 300;
    public const DURMA_YARICAPI_M = 250.0;
    public const UZUN_DURMA_SN = 900;
    public const BOSLUK_SN = 1200;
    public const EN_AZ_MESAFE_M = 1000.0;
    public const EN_AZ_SURE_SN = 120;
    /** Bundan kötü doğruluktaki noktalar hiç kullanılmaz */
    public const EN_KOTU_DOGRULUK_M = 100.0;
    /** Hız ölçümü için gereken doğruluk */
    public const HIZ_DOGRULUGU_M = 50.0;
    /** m/sn: bunun üstü GPS hatası sayılır (252 km/sa) */
    public const EN_YUKSEK_GECERLI_HIZ = 70.0;

    /**
     * @param array<string,mixed>|null $durum önceki çağrının döndürdüğü durum (JSON'dan okunmuş olabilir)
     * @param list<array<string,mixed>> $noktalar kronolojik sıralı
     * @return array{0: array<string,mixed>, 1: list<array<string,mixed>>} [yeni durum, biten yolculuklar]
     */
    public static function ilerlet(?array $durum, array $noktalar): array
    {
        $son = $durum['son'] ?? null;
        $y = $durum['yolculuk'] ?? null;
        $biten = [];

        foreach ($noktalar as $p) {
            $acc = isset($p['accuracy']) ? (float) $p['accuracy'] : null;
            if ($acc !== null && $acc > self::EN_KOTU_DOGRULUK_M) {
                continue;
            }
            $n = [
                'lat' => (float) $p['lat'],
                'lng' => (float) $p['lng'],
                'acc' => $acc,
                'hiz' => isset($p['speed']) && $p['speed'] !== null && (float) $p['speed'] >= 0 ? (float) $p['speed'] : null,
                'ts' => (int) $p['ts'],
            ];
            if ($son !== null && $n['ts'] <= (int) $son['ts']) {
                continue; // işlenmiş ya da sırası bozuk nokta
            }

            $d = $son !== null ? Geo::distance((float) $son['lat'], (float) $son['lng'], $n['lat'], $n['lng']) : 0.0;
            $dt = $son !== null ? $n['ts'] - (int) $son['ts'] : 0;
            $hiz = self::hiz($n, $son, $d, $dt);
            $hareketli = $hiz !== null && $hiz >= self::HAREKET_HIZI;

            // Uzun veri boşluğu: açık yolculuk son bilinen noktada biter, boşluk mesafeye eklenmez
            if ($y !== null && $dt > self::BOSLUK_SN) {
                if ($y['durma'] === null) {
                    $y['durma'] = self::durmaNoktasi($son, (float) $y['mesafe']);
                }
                if ($t = self::bitir($y)) {
                    $biten[] = $t;
                }
                $y = null;
                $son = null; // yeni yolculuk boşluğun öbür ucundan başlamasın
                $d = 0.0;
                $dt = 0;
                $hiz = $n['hiz'];
                $hareketli = $hiz !== null && $hiz >= self::HAREKET_HIZI;
            }

            if ($y === null) {
                if ($hareketli) {
                    // Kalkış: bir önceki nokta yakın zamandaysa yol oradan başlar (evden çıkış)
                    $bas = $son !== null && $dt <= self::BOSLUK_SN ? $son : $n;
                    $y = [
                        'bas_ts' => $son !== null && $dt <= 120 ? (int) $son['ts'] : $n['ts'],
                        'bas_lat' => $bas['lat'],
                        'bas_lng' => $bas['lng'],
                        'mesafe' => $bas === $son ? $d : 0.0,
                        'en_hiz' => self::olcum($hiz, $n),
                        'son_hareket_ts' => $n['ts'],
                        'durma' => null,
                    ];
                }
            } else {
                if ($hareketli) {
                    $y['mesafe'] += $d;
                    $y['en_hiz'] = self::enBuyuk($y['en_hiz'], self::olcum($hiz, $n));
                    $y['son_hareket_ts'] = $n['ts'];
                    $y['durma'] = null;
                } else {
                    if ($y['durma'] === null) {
                        // İlk yavaş nokta. Uzun süre nokta gelmediyse telefon kıpırdamamıştır: durulan yer öncekidir.
                        $y['durma'] = $dt >= 120
                            ? self::durmaNoktasi($son, (float) $y['mesafe'])
                            : self::durmaNoktasi($n, (float) $y['mesafe'] + $d);
                    }
                    $y['mesafe'] += $d;
                    $durdu = $n['ts'] - (int) $y['durma']['ts'];
                    $uzaklik = Geo::distance((float) $y['durma']['lat'], (float) $y['durma']['lng'], $n['lat'], $n['lng']);
                    if (($durdu >= self::DURMA_SN && $uzaklik < self::DURMA_YARICAPI_M) || $n['ts'] - (int) $y['son_hareket_ts'] >= self::UZUN_DURMA_SN) {
                        if ($t = self::bitir($y)) {
                            $biten[] = $t;
                        }
                        $y = null;
                    } elseif ($uzaklik >= self::DURMA_YARICAPI_M) {
                        // Yavaş ama yer değiştiriyor (trafik): durma noktası ileri taşınır
                        $y['durma'] = self::durmaNoktasi($n, (float) $y['mesafe']);
                    }
                }
            }
            $son = $n;
        }

        return [['son' => $son, 'yolculuk' => $y], $biten];
    }

    /** m/sn: cihazın ölçtüğü hız, yoksa iki noktadan hesaplanan */
    private static function hiz(array $n, ?array $son, float $d, int $dt): ?float
    {
        if ($n['hiz'] !== null) {
            return $n['hiz'];
        }
        // Konum sıçraması hız sanılmasın: en az 10 sn ve iki noktanın doğruluk paylarının iki katı (en az 100 m)
        $esik = max(100.0, 2 * (($son['acc'] ?? 50.0) + ($n['acc'] ?? 50.0)));
        if ($son === null || $dt < 10 || $d < $esik) {
            return $son === null ? null : 0.0;
        }
        return $d / $dt;
    }

    /** En yüksek hıza yazılacak ölçüm: doğruluğu yetersiz ya da gerçek dışıysa null */
    private static function olcum(?float $hiz, array $n): ?float
    {
        if ($hiz === null || $hiz > self::EN_YUKSEK_GECERLI_HIZ) {
            return null;
        }
        if ($n['acc'] !== null && $n['acc'] > self::HIZ_DOGRULUGU_M) {
            return null;
        }
        return $hiz;
    }

    private static function enBuyuk(?float $a, ?float $b): ?float
    {
        return $a === null ? $b : ($b === null ? $a : max($a, $b));
    }

    private static function durmaNoktasi(array $n, float $mesafe): array
    {
        return ['lat' => $n['lat'], 'lng' => $n['lng'], 'ts' => (int) $n['ts'], 'mesafe' => $mesafe];
    }

    /** Durulan ana kadar olan yolculuk; bildirime değmeyecek kadar kısaysa null */
    private static function bitir(array $y): ?array
    {
        $durma = $y['durma'];
        $mesafe = (float) $durma['mesafe'];
        $bit = (int) $durma['ts'];
        $sure = $bit - (int) $y['bas_ts'];
        if ($mesafe < self::EN_AZ_MESAFE_M || $sure < self::EN_AZ_SURE_SN) {
            return null;
        }
        return [
            'bas_ts' => (int) $y['bas_ts'],
            'bit_ts' => $bit,
            'sure_s' => $sure,
            'bas_lat' => (float) $y['bas_lat'],
            'bas_lng' => (float) $y['bas_lng'],
            'bit_lat' => (float) $durma['lat'],
            'bit_lng' => (float) $durma['lng'],
            'mesafe_m' => round($mesafe),
            'en_hiz_kmh' => $y['en_hiz'] === null ? null : round((float) $y['en_hiz'] * 3.6, 1),
            'ort_kmh' => round($mesafe / $sure * 3.6, 1),
        ];
    }
}
