<?php
declare(strict_types=1);

namespace AilemNerede\Services;

/**
 * Haritadaki son konumun seçimi. Telefon GPS bulamayınca baz istasyonu ya da Wi-Fi ile 500-1500 m
 * sapan konumlar gönderebilir; bunlar birkaç dakika önceki iyi GPS konumunun üstüne yazılırsa işaret
 * yanlış yere sıçrar. Kötü nokta geçmişe yine yazılır, yalnızca son konumu bozmaz.
 */
final class SonKonum
{
    /** Telefonun gönderebileceği hareket durumları */
    public const AKTIVITELER = ['still', 'walking', 'running', 'cycling', 'driving', 'unknown'];

    /** Bundan iyi doğruluktaki nokta her zaman kabul edilir (m) */
    public const IYI_DOGRULUK_M = 100.0;

    /** Önceki son konum bu kadar eskiyse kötü nokta da kabul edilir (sn) */
    public const ESKIME_SN = 300;

    /**
     * @param array{accuracy: ?float, ts: int}|null $onceki
     * @param array{accuracy: ?float, ts: int} $yeni
     */
    public static function guncellensinMi(?array $onceki, array $yeni): bool
    {
        if ($onceki === null) {
            return true;
        }
        if ($yeni['ts'] <= $onceki['ts']) {
            return false;
        }
        $acc = $yeni['accuracy'];
        $oncekiAcc = $onceki['accuracy'];
        return $acc === null
            || $acc <= self::IYI_DOGRULUK_M
            || $oncekiAcc === null
            || $yeni['ts'] - $onceki['ts'] > self::ESKIME_SN
            || $acc <= 3 * $oncekiAcc;
    }

    /** Geçerli hareket durumu ya da null */
    public static function aktivite(mixed $deger): ?string
    {
        return is_string($deger) && in_array($deger, self::AKTIVITELER, true) ? $deger : null;
    }
}
