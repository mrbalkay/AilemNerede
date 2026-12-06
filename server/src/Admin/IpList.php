<?php
declare(strict_types=1);

namespace AilemNerede\Admin;

/** İzinli IP listesi: tek adres (IPv4/IPv6) veya CIDR bloğu. */
final class IpList
{
    /** @return array{0:list<string>,1:list<string>} [geçerli girdiler, geçersiz girdiler] */
    public static function parse(string $text): array
    {
        $ok = [];
        $bad = [];
        foreach (preg_split('/[\s,;]+/', trim($text)) ?: [] as $item) {
            if ($item === '') {
                continue;
            }
            if (self::valid($item)) {
                $ok[] = $item;
            } else {
                $bad[] = $item;
            }
        }
        return [array_values(array_unique($ok)), $bad];
    }

    public static function valid(string $entry): bool
    {
        [$ip, $bits] = array_pad(explode('/', $entry, 2), 2, null);
        $bin = @inet_pton((string) $ip);
        if ($bin === false) {
            return false;
        }
        if ($bits === null) {
            return true;
        }
        return ctype_digit($bits) && (int) $bits <= strlen($bin) * 8;
    }

    /** @param list<string> $list */
    public static function contains(array $list, string $ip): bool
    {
        $addr = @inet_pton($ip);
        if ($addr === false) {
            return false;
        }
        foreach ($list as $entry) {
            [$net, $bits] = array_pad(explode('/', (string) $entry, 2), 2, null);
            $netBin = @inet_pton((string) $net);
            if ($netBin === false || strlen($netBin) !== strlen($addr)) {
                continue;
            }
            $bits = $bits === null ? strlen($addr) * 8 : (int) $bits;
            $full = intdiv($bits, 8);
            if (substr($addr, 0, $full) !== substr($netBin, 0, $full)) {
                continue;
            }
            $rest = $bits % 8;
            if ($rest === 0) {
                return true;
            }
            $mask = (0xFF << (8 - $rest)) & 0xFF;
            if ((ord($addr[$full]) & $mask) === (ord($netBin[$full]) & $mask)) {
                return true;
            }
        }
        return false;
    }
}
