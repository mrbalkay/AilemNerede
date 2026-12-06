<?php
declare(strict_types=1);

namespace AilemNerede\Admin;

/** RFC 6238 zaman tabanlı tek kullanımlık şifre (SHA1, 6 hane, 30 saniye). */
final class Totp
{
    private const ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

    /** 160 bitlik rastgele gizli anahtar, base32 (32 karakter) */
    public static function generateSecret(): string
    {
        return self::base32Encode(random_bytes(20));
    }

    public static function code(string $secret, ?int $time = null, int $offset = 0): string
    {
        $counter = intdiv($time ?? time(), 30) + $offset;
        $hash = hash_hmac('sha1', pack('J', $counter), self::base32Decode($secret), true);
        $o = ord($hash[19]) & 0x0F;
        $bin = ((ord($hash[$o]) & 0x7F) << 24) | (ord($hash[$o + 1]) << 16) | (ord($hash[$o + 2]) << 8) | ord($hash[$o + 3]);
        return str_pad((string) ($bin % 1000000), 6, '0', STR_PAD_LEFT);
    }

    /** Saat kaymasına karşı ±$window adım kabul edilir. */
    public static function verify(string $secret, string $code, int $window = 1, ?int $time = null): bool
    {
        return self::match($secret, $code, $window, $time) !== null;
    }

    /** Kodun eşleştiği zaman adımı (sayaç); eşleşmezse null. Tekrar kullanımı önlemek için saklanır. */
    public static function match(string $secret, string $code, int $window = 1, ?int $time = null): ?int
    {
        $code = preg_replace('/\s+/', '', $code) ?? '';
        if (!preg_match('/^\d{6}$/', $code) || $secret === '') {
            return null;
        }
        $time ??= time(); // saat bir kez okunur: dönen adım, eşleşen kodun adımıyla aynı olsun
        $base = intdiv($time, 30);
        for ($i = -$window; $i <= $window; $i++) {
            if (hash_equals(self::code($secret, $time, $i), $code)) {
                return $base + $i;
            }
        }
        return null;
    }

    public static function uri(string $secret, string $username): string
    {
        $issuer = rawurlencode('Ailem Nerede?');
        return 'otpauth://totp/' . $issuer . ':' . rawurlencode($username) . '?secret=' . $secret . '&issuer=' . $issuer;
    }

    private static function base32Encode(string $bin): string
    {
        $bits = '';
        foreach (str_split($bin) as $c) {
            $bits .= str_pad(decbin(ord($c)), 8, '0', STR_PAD_LEFT);
        }
        $out = '';
        foreach (str_split($bits, 5) as $chunk) {
            $out .= self::ALPHABET[bindec(str_pad($chunk, 5, '0'))];
        }
        return $out;
    }

    private static function base32Decode(string $s): string
    {
        $s = strtoupper(preg_replace('/[\s=]/', '', $s) ?? '');
        $bits = '';
        foreach (str_split($s) as $c) {
            $v = strpos(self::ALPHABET, $c);
            if ($v === false) {
                return '';
            }
            $bits .= str_pad(decbin($v), 5, '0', STR_PAD_LEFT);
        }
        $out = '';
        foreach (str_split($bits, 8) as $byte) {
            if (strlen($byte) === 8) {
                $out .= chr(bindec($byte));
            }
        }
        return $out;
    }
}
