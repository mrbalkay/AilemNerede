<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Config;

/**
 * AFAD Deprem Dairesi Başkanlığı'nın deprem servisi (anahtar yok). Yalnızca sunucu sorgular;
 * uygulamalar kendi sunucumuza bağlanır.
 *
 * - Adres: config > disaster.afad_url (eski deprem.afad.gov.tr/apiv2/... adresi 302 ile buraya gider)
 * - Yalnızca en güncel 1000 olay sorgulanabilir; tüm saatler UTC; sayılar metin olarak gelir
 * - Olaylar eventID ile tekilleştirilir; isEventUpdate/lastUpdateDate güncellemeleri gösterir
 * - 10 saniyeden sık sorgulama yeni veri getirmez
 */
final class Afad
{
    public const VARSAYILAN_ADRES = 'https://servisnet.afad.gov.tr/apigateway/deprem/apiv2/event/filter';
    public const ATIF = 'AFAD Deprem Dairesi Başkanlığı';
    /** İlk çalıştırmada ya da uzun kesintiden sonra en fazla bu kadar geriye bakılır (sn) */
    public const EN_UZUN_GERI_SN = 7 * 86400;
    /** Kesintiden sonra son başarılı sorgudan bu kadar öncesinden başlanır (sn) */
    public const PAYLASIM_GECIKMESI_SN = 600;

    public static function adres(): string
    {
        $a = trim((string) Config::get('disaster.afad_url', ''));
        return $a !== '' ? $a : self::VARSAYILAN_ADRES;
    }

    /**
     * Sorgunun başlangıcı (UTC, sn). AFAD start/end'i olay saatine göre süzer; bu yüzden her tur en az
     * düzeltme + tazelik süresi kadar geriye bakar: olaydan dakikalar sonra yayımlanan depremler (30 dk
     * kuralı) ve kontrol açıldıktan 2 saate kadar gelen büyüklük düzeltmeleri her turda yeniden görülür.
     * Değişmeyen olaylar Afet::depremKaydet'te "ayni" sayılıp geçilir. Uzun kesintiden sonra son başarılı
     * sorgudan PAYLASIM_GECIKMESI_SN öncesinden, en fazla EN_UZUN_GERI_SN geriye.
     * @param int|null $sonBasarili son başarılı sorgunun zamanı (yoksa null)
     */
    public static function sorguBaslangici(?int $sonBasarili, int $simdi): int
    {
        $enEski = $simdi - self::EN_UZUN_GERI_SN;
        if ($sonBasarili === null) {
            return $enEski;
        }
        return max($enEski, min($sonBasarili - self::PAYLASIM_GECIKMESI_SN, $simdi - Afet::DUZELTME_SN - Afet::TAZELIK_SN));
    }

    /** Sorgu adresi: start/end UTC, en küçük büyüklük, yeniden eskiye, en fazla $limit olay */
    public static function sorguAdresi(int $baslangic, int $bitis, float $minBuyukluk = 3.0, int $limit = 500): string
    {
        $q = http_build_query([
            'start' => gmdate('Y-m-d\TH:i:s', $baslangic),
            'end' => gmdate('Y-m-d\TH:i:s', $bitis),
            'minmag' => $minBuyukluk,
            'orderby' => 'timedesc',
            'limit' => $limit,
            'format' => 'json',
        ]);
        $a = self::adres();
        return $a . (str_contains($a, '?') ? '&' : '?') . $q;
    }

    /**
     * Olayları çeker. Ağ hatasında, HTTP hatasında (ör. 503) ya da bozuk yanıtta null döner ve
     * error_log'a yazar; çağıran sessizce sonraki tura bırakır.
     * @return list<array<string,mixed>>|null
     */
    public static function cek(int $baslangic, int $bitis, float $minBuyukluk = 3.0, int $limit = 500): ?array
    {
        $url = self::sorguAdresi($baslangic, $bitis, $minBuyukluk, $limit);
        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_FOLLOWLOCATION => true,
            CURLOPT_MAXREDIRS => 3,
            CURLOPT_CONNECTTIMEOUT => 5,
            CURLOPT_TIMEOUT => (int) Config::get('disaster.afad_timeout', 10),
            CURLOPT_HTTPHEADER => ['Accept: application/json'],
            CURLOPT_USERAGENT => 'AilemNerede-Sunucu/1.0',
        ]);
        $govde = curl_exec($ch);
        $durum = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
        $hata = curl_error($ch);
        curl_close($ch);
        if (!is_string($govde) || $durum !== 200) {
            error_log("[ailemnerede] AFAD sorgusu başarısız (HTTP $durum" . ($hata !== '' ? ", $hata" : '') . ')');
            return null;
        }
        $olaylar = self::ayristir($govde);
        if ($olaylar === null) {
            error_log('[ailemnerede] AFAD yanıtı çözümlenemedi: ' . substr($govde, 0, 200));
        }
        return $olaylar;
    }

    /**
     * AFAD JSON yanıtını ayrıştırır (saf fonksiyon: ağ ve veritabanı kullanmaz).
     * Geçersiz satırlar atlanır; yanıt bir dizi değilse null.
     * @return list<array{event_id:string,occurred_at:string,lat:float,lng:float,depth_km:?float,magnitude:float,mag_type:?string,location:string,province:?string,district:?string,is_update:bool,last_update:?string}>|null
     */
    public static function ayristir(string $json): ?array
    {
        $veri = json_decode($json, true);
        if (!is_array($veri) || ($veri !== [] && !array_is_list($veri))) {
            return null;
        }
        $out = [];
        foreach ($veri as $o) {
            if (!is_array($o)) {
                continue;
            }
            $id = self::metin($o['eventID'] ?? null, 40);
            $lat = self::sayi($o['latitude'] ?? null);
            $lng = self::sayi($o['longitude'] ?? null);
            $m = self::sayi($o['magnitude'] ?? null);
            $zaman = self::utc($o['date'] ?? null);
            if ($id === null || !preg_match('/^[A-Za-z0-9_.\-]+$/', $id) || $lat === null || $lng === null || $m === null || $zaman === null
                || $lat < -90 || $lat > 90 || $lng < -180 || $lng > 180 || $m < 0 || $m > 10) {
                continue;
            }
            $derinlik = self::sayi($o['depth'] ?? null);
            $out[] = [
                'event_id' => $id,
                'occurred_at' => $zaman,
                'lat' => $lat,
                'lng' => $lng,
                'depth_km' => $derinlik !== null && $derinlik >= 0 && $derinlik < 1000 ? round($derinlik, 2) : null,
                'magnitude' => round($m, 1),
                'mag_type' => self::metin($o['type'] ?? null, 10),
                'location' => self::metin($o['location'] ?? null, 160) ?? '',
                'province' => self::metin($o['province'] ?? null, 60),
                'district' => self::metin($o['district'] ?? null, 60),
                'is_update' => filter_var($o['isEventUpdate'] ?? false, FILTER_VALIDATE_BOOLEAN),
                'last_update' => self::utc($o['lastUpdateDate'] ?? null),
            ];
        }
        return $out;
    }

    /** "39.2045" / 39.2045 → 39.2045; virgüllü ondalık da kabul edilir */
    private static function sayi(mixed $v): ?float
    {
        if (is_int($v) || is_float($v)) {
            return is_finite((float) $v) ? (float) $v : null;
        }
        if (!is_string($v)) {
            return null;
        }
        $v = str_replace(',', '.', trim($v));
        return is_numeric($v) ? (float) $v : null;
    }

    private static function metin(mixed $v, int $max): ?string
    {
        if (is_int($v)) {
            $v = (string) $v;
        }
        if (!is_string($v)) {
            return null;
        }
        $v = trim(preg_replace('/[\x00-\x1F\x7F]/u', '', $v) ?? '');
        return $v === '' ? null : mb_substr($v, 0, $max);
    }

    /** AFAD saatleri UTC'dir ve çoğunlukla bölge bilgisi taşımaz: "2026-12-08T20:59:41" → "2026-12-08 20:59:41" */
    private static function utc(mixed $v): ?string
    {
        if (!is_string($v) || trim($v) === '') {
            return null;
        }
        try {
            $dt = new \DateTimeImmutable(trim($v), new \DateTimeZone('UTC'));
        } catch (\Exception) {
            return null;
        }
        return $dt->setTimezone(new \DateTimeZone('UTC'))->format('Y-m-d H:i:s');
    }
}
