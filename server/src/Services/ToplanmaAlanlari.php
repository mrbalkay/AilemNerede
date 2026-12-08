<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Db;

/**
 * Resmî açık veriden afet ve acil durum toplanma alanları. Yeni kaynak eklemek için KAYNAKLAR'a bir
 * satır yazın (adres, lisans, atıf ve CSV sütun adları); cron/toplanma_aktar.php <kaynak> içe aktarır.
 * Uygulamada gösterim toplanma_alanlari bayrağıyla açılır (hukuki kontrolden sonra).
 */
final class ToplanmaAlanlari
{
    /** En yakın alan araması yarıçapı (m); bu yarıçapta kayıt yoksa "kapsam yok" */
    public const ARAMA_M = 10000;

    /**
     * Kaynaklar. sutunlar: alan => CSV başlığında aranacak adlar (büyük/küçük harf ve Türkçe karakter
     * farkı gözetilmez, ilk bulunan kullanılır).
     */
    public const KAYNAKLAR = [
        'izmir' => [
            'ad' => 'İzmir Büyükşehir Belediyesi',
            'url' => 'https://openfiles.izmir.bel.tr/100104/docs/izbb-afet-ve-acil-durum-toplanma-alanlari.csv',
            'license' => 'CC BY 4.0',
            'attribution' => 'Kaynak: İzmir Büyükşehir Belediyesi Açık Veri Portalı (CC BY 4.0)',
            'province' => 'İzmir',
            'sutunlar' => [
                'id' => ['ACIKLAMA'],
                'name' => ['ADI'],
                'lat' => ['ENLEM'],
                'lng' => ['BOYLAM'],
                'district' => ['ILCE'],
                'neighborhood' => ['MAHALLE'],
                'street' => ['YOL'],
                'door' => ['KAPINO'],
            ],
            // Türkiye sınırları içinde olmayan koordinat bozuk sayılır
            'kutu' => [35.5, 42.5, 25.5, 45.0],
        ],
    ];

    /**
     * CSV'yi ayrıştırır (saf fonksiyon). Ayırıcı (; , sekme) ve UTF-8 BOM kendiliğinden tanınır; UTF-8
     * olmayan dosya Windows-1254 sayılır. Kimlik sütunu boş ya da dosyada tekrarlıysa kimlik ad ve
     * koordinattan türetilir (her içe aktarmada aynı).
     * @param array<string,mixed> $kaynak KAYNAKLAR satırı
     * @return list<array{source_id:string,name:string,address:?string,district:?string,province:?string,lat:float,lng:float}>
     */
    public static function ayristir(string $csv, array $kaynak): array
    {
        if (str_starts_with($csv, "\xEF\xBB\xBF")) {
            $csv = substr($csv, 3);
        }
        if (!mb_check_encoding($csv, 'UTF-8')) {
            $csv = (string) mb_convert_encoding($csv, 'UTF-8', 'Windows-1254');
        }
        $satirlar = preg_split('/\r\n|\n|\r/', $csv) ?: [];
        $baslikSatiri = array_shift($satirlar);
        if ($baslikSatiri === null || trim($baslikSatiri) === '') {
            return [];
        }
        $ayirici = self::ayirici($baslikSatiri);
        $baslik = array_map(static fn ($h) => self::anahtar((string) $h), str_getcsv($baslikSatiri, $ayirici, '"', ''));
        $sutun = [];
        foreach ($kaynak['sutunlar'] as $alan => $adlar) {
            foreach ($adlar as $ad) {
                $i = array_search(self::anahtar($ad), $baslik, true);
                if ($i !== false) {
                    $sutun[$alan] = $i;
                    break;
                }
            }
        }
        if (!isset($sutun['name'], $sutun['lat'], $sutun['lng'])) {
            return [];
        }
        $al = static function (array $r, string $alan) use ($sutun): ?string {
            if (!isset($sutun[$alan])) {
                return null;
            }
            $v = trim(preg_replace('/[\x00-\x1F\x7F]/u', '', (string) ($r[$sutun[$alan]] ?? '')) ?? '');
            return $v === '' ? null : $v;
        };
        [$minLat, $maxLat, $minLng, $maxLng] = $kaynak['kutu'] ?? [-90, 90, -180, 180];

        $kayitlar = [];
        $kimlikSayisi = [];
        foreach ($satirlar as $satir) {
            if (trim($satir) === '') {
                continue;
            }
            $r = str_getcsv($satir, $ayirici, '"', '');
            $ad = $al($r, 'name');
            $lat = self::sayi($al($r, 'lat'));
            $lng = self::sayi($al($r, 'lng'));
            if ($ad === null || $lat === null || $lng === null || $lat < $minLat || $lat > $maxLat || $lng < $minLng || $lng > $maxLng) {
                continue;
            }
            $kimlik = $al($r, 'id');
            if ($kimlik !== null && !preg_match('/^[0-9A-Za-z][0-9A-Za-z._\-\/]{0,58}$/', $kimlik)) {
                $kimlik = null;
            }
            if ($kimlik !== null) {
                $kimlikSayisi[$kimlik] = ($kimlikSayisi[$kimlik] ?? 0) + 1;
            }
            $adres = implode(' ', array_filter([
                $al($r, 'neighborhood') !== null ? $al($r, 'neighborhood') . ' Mah.' : null,
                $al($r, 'street'),
                $al($r, 'door') !== null ? 'No: ' . $al($r, 'door') : null,
            ]));
            $kayitlar[] = [
                'kimlik' => $kimlik,
                'name' => mb_substr($ad, 0, 160),
                'address' => $adres !== '' ? mb_substr($adres, 0, 200) : null,
                'district' => ($d = $al($r, 'district')) !== null ? mb_substr($d, 0, 60) : null,
                'province' => isset($kaynak['province']) ? (string) $kaynak['province'] : null,
                'lat' => round($lat, 7),
                'lng' => round($lng, 7),
            ];
        }
        $out = [];
        $gorulen = [];
        foreach ($kayitlar as $k) {
            $id = $k['kimlik'] !== null && $kimlikSayisi[$k['kimlik']] === 1
                ? $k['kimlik']
                : 'h' . substr(sha1($k['name'] . '|' . $k['lat'] . '|' . $k['lng']), 0, 20);
            if (isset($gorulen[$id])) {
                continue; // birebir aynı satır
            }
            $gorulen[$id] = true;
            unset($k['kimlik']);
            $out[] = ['source_id' => $id] + $k;
        }
        return $out;
    }

    /**
     * Kayıtları yazar; bu kaynağın listede olmayan eski kayıtlarını siler (liste boşsa silmez).
     * @param list<array<string,mixed>> $alanlar ayristir çıktısı
     * @return array{yazilan:int,silinen:int}
     */
    public static function kaydet(string $kaynakAdi, array $alanlar): array
    {
        $kaynak = self::KAYNAKLAR[$kaynakAdi];
        return Db::transaction(static function () use ($kaynakAdi, $kaynak, $alanlar): array {
            foreach ($alanlar as $a) {
                Db::run(
                    'INSERT INTO assembly_areas (source, source_id, name, address, district, province, lat, lng, license, attribution, updated_at)
                     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, UTC_TIMESTAMP())
                     ON DUPLICATE KEY UPDATE name = VALUES(name), address = VALUES(address), district = VALUES(district),
                       province = VALUES(province), lat = VALUES(lat), lng = VALUES(lng), license = VALUES(license),
                       attribution = VALUES(attribution), updated_at = UTC_TIMESTAMP()',
                    [$kaynakAdi, $a['source_id'], $a['name'], $a['address'], $a['district'], $a['province'], $a['lat'], $a['lng'], $kaynak['license'], $kaynak['attribution']]
                );
            }
            $silinen = 0;
            if ($alanlar !== []) {
                $ids = array_column($alanlar, 'source_id');
                $silinecek = array_values(array_diff(
                    array_column(Db::all('SELECT source_id FROM assembly_areas WHERE source = ?', [$kaynakAdi]), 'source_id'),
                    $ids
                ));
                foreach (array_chunk($silinecek, 500) as $parca) {
                    $yer = implode(',', array_fill(0, count($parca), '?'));
                    $silinen += Db::run("DELETE FROM assembly_areas WHERE source = ? AND source_id IN ($yer)", [$kaynakAdi, ...$parca])->rowCount();
                }
            }
            return ['yazilan' => count($alanlar), 'silinen' => $silinen];
        });
    }

    /**
     * Noktaya 10 km içindeki en yakın $limit alan.
     * @return list<array<string,mixed>>
     */
    public static function enYakin(float $lat, float $lng, int $limit): array
    {
        $km = self::ARAMA_M / 1000;
        $dLat = $km / 110.0;
        $dLng = $km / (111.32 * max(0.05, cos(deg2rad($lat))));
        $rows = Db::all(
            'SELECT * FROM assembly_areas WHERE lat BETWEEN ? AND ? AND lng BETWEEN ? AND ?',
            [$lat - $dLat, $lat + $dLat, $lng - $dLng, $lng + $dLng]
        );
        $out = [];
        foreach ($rows as $r) {
            $d = Geo::distance($lat, $lng, (float) $r['lat'], (float) $r['lng']);
            if ($d <= self::ARAMA_M) {
                $out[] = [
                    'id' => (int) $r['id'],
                    'name' => $r['name'],
                    'address' => $r['address'],
                    'district' => $r['district'],
                    'province' => $r['province'],
                    'lat' => (float) $r['lat'],
                    'lng' => (float) $r['lng'],
                    'distance_m' => (int) round($d),
                    'source' => $r['source'],
                    'license' => $r['license'],
                    'attribution' => $r['attribution'],
                ];
            }
        }
        usort($out, static fn ($a, $b) => $a['distance_m'] <=> $b['distance_m'] ?: $a['id'] <=> $b['id']);
        return array_slice($out, 0, $limit);
    }

    /** Kaynağın CSV'sini indirir; başarısızsa null */
    public static function indir(string $url): ?string
    {
        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_FOLLOWLOCATION => true,
            CURLOPT_MAXREDIRS => 3,
            CURLOPT_CONNECTTIMEOUT => 10,
            CURLOPT_TIMEOUT => 60,
            // Belediye sunucusu bazı istemci adlarında bağlantıyı kesiyor
            CURLOPT_USERAGENT => 'Mozilla/5.0 (compatible; AilemNerede-Sunucu/1.0)',
        ]);
        $govde = curl_exec($ch);
        $durum = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
        $hata = curl_error($ch);
        curl_close($ch);
        if (!is_string($govde) || $durum !== 200 || $govde === '') {
            error_log("[ailemnerede] toplanma alanı verisi indirilemedi (HTTP $durum" . ($hata !== '' ? ", $hata" : '') . "): $url");
            return null;
        }
        return $govde;
    }

    private static function ayirici(string $baslik): string
    {
        $sayilar = [';' => substr_count($baslik, ';'), ',' => substr_count($baslik, ','), "\t" => substr_count($baslik, "\t")];
        arsort($sayilar);
        return (string) array_key_first($sayilar);
    }

    /** Başlık karşılaştırması: büyük harf, Türkçe karakterler sadeleşir */
    private static function anahtar(string $s): string
    {
        $s = strtr(trim($s, " \t\"'"), ['ı' => 'i', 'İ' => 'I', 'ş' => 's', 'Ş' => 'S', 'ğ' => 'g', 'Ğ' => 'G', 'ü' => 'u', 'Ü' => 'U', 'ö' => 'o', 'Ö' => 'O', 'ç' => 'c', 'Ç' => 'C']);
        return strtoupper($s);
    }

    private static function sayi(?string $v): ?float
    {
        if ($v === null) {
            return null;
        }
        $v = str_replace(',', '.', $v);
        return is_numeric($v) ? (float) $v : null;
    }
}
