<?php
declare(strict_types=1);

namespace AilemNerede\Services;

final class Geo
{
    /** İki nokta arası mesafe (metre), haversine */
    public static function distance(float $lat1, float $lng1, float $lat2, float $lng2): float
    {
        $r = 6371000.0;
        $dLat = deg2rad($lat2 - $lat1);
        $dLng = deg2rad($lng2 - $lng1);
        $a = sin($dLat / 2) ** 2 + cos(deg2rad($lat1)) * cos(deg2rad($lat2)) * sin($dLng / 2) ** 2;
        return 2 * $r * asin(min(1.0, sqrt($a)));
    }

    /**
     * Histerezisli yer içi/dışı kararı. Sınırda zıplamayı (sürekli vardı/ayrıldı) önler.
     * Girmek için: mesafe ≤ yarıçap. Çıkmak için: mesafe > yarıçap + tampon.
     * @return bool|null null → belirsiz, durum değişmesin
     */
    public static function insideDecision(float $distance, float $radius, ?float $accuracy, ?bool $wasInside): ?bool
    {
        $acc = $accuracy ?? 50.0;
        $buffer = max(50.0, min($acc, 150.0));
        if ($distance <= $radius) {
            return true;
        }
        if ($distance > $radius + $buffer) {
            return false;
        }
        // Tampon bölgede: önceki durumu koru
        return $wasInside;
    }

    /**
     * Uzun nokta listelerini seyreltme (her N noktadan birini al, ilk ve son korunur).
     * @template T @param list<T> $points @return list<T>
     */
    public static function thin(array $points, int $max): array
    {
        $n = count($points);
        if ($n <= $max) {
            return $points;
        }
        $step = $n / $max;
        $out = [];
        for ($i = 0.0; (int) $i < $n - 1; $i += $step) {
            $out[] = $points[(int) $i];
        }
        $out[] = $points[$n - 1];
        return $out;
    }
}
