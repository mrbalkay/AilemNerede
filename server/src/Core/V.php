<?php
declare(strict_types=1);

namespace AilemNerede\Core;

/** Girdi doğrulama yardımcıları. Hatalarda 400 fırlatır. */
final class V
{
    /** @param array<string,mixed> $src */
    public static function str(array $src, string $key, int $min = 1, int $max = 255, bool $required = true): ?string
    {
        $v = $src[$key] ?? null;
        if ($v === null || $v === '') {
            if ($required) {
                throw HttpException::badRequest(Dil::t("'$key' alanı zorunludur.", "'$key' is required."), ['field' => $key]);
            }
            return null;
        }
        if (!is_string($v)) {
            throw HttpException::badRequest(Dil::t("'$key' metin olmalıdır.", "'$key' must be text."), ['field' => $key]);
        }
        $v = trim(preg_replace('/[\x00-\x1F\x7F]/u', '', $v) ?? '');
        $len = mb_strlen($v);
        if ($len < $min || $len > $max) {
            throw HttpException::badRequest(Dil::t("'$key' $min-$max karakter olmalıdır.", "'$key' must be $min-$max characters long."), ['field' => $key]);
        }
        return $v;
    }

    /** @param array<string,mixed> $src */
    public static function email(array $src, string $key = 'email'): string
    {
        $v = mb_strtolower((string) self::str($src, $key, 3, 190));
        if (!filter_var($v, FILTER_VALIDATE_EMAIL)) {
            throw HttpException::badRequest(Dil::t('Geçerli bir e-posta adresi girin.', 'Please enter a valid email address.'), ['field' => $key]);
        }
        return $v;
    }

    /** @param array<string,mixed> $src */
    public static function num(array $src, string $key, float $min, float $max, bool $required = true): ?float
    {
        $v = $src[$key] ?? null;
        if ($v === null) {
            if ($required) {
                throw HttpException::badRequest(Dil::t("'$key' alanı zorunludur.", "'$key' is required."), ['field' => $key]);
            }
            return null;
        }
        if (!is_int($v) && !is_float($v)) {
            throw HttpException::badRequest(Dil::t("'$key' sayı olmalıdır.", "'$key' must be a number."), ['field' => $key]);
        }
        $f = (float) $v;
        if (is_nan($f) || $f < $min || $f > $max) {
            throw HttpException::badRequest(Dil::t("'$key' geçersiz.", "'$key' is invalid."), ['field' => $key]);
        }
        return $f;
    }

    /** @param array<string,mixed> $src */
    public static function int(array $src, string $key, int $min, int $max, bool $required = true): ?int
    {
        $f = self::num($src, $key, $min, $max, $required);
        return $f === null ? null : (int) round($f);
    }

    /** @param array<string,mixed> $src */
    public static function bool(array $src, string $key, ?bool $default = null): bool
    {
        $v = $src[$key] ?? $default;
        if (!is_bool($v)) {
            throw HttpException::badRequest(Dil::t("'$key' true/false olmalıdır.", "'$key' must be true or false."), ['field' => $key]);
        }
        return $v;
    }

    /** @param list<string> $allowed @param array<string,mixed> $src */
    public static function oneOf(array $src, string $key, array $allowed, ?string $default = null): string
    {
        $v = $src[$key] ?? $default;
        if (!is_string($v) || !in_array($v, $allowed, true)) {
            throw HttpException::badRequest(Dil::t("'$key' geçersiz.", "'$key' is invalid."), ['field' => $key, 'allowed' => $allowed]);
        }
        return $v;
    }

    /** ISO-8601 → 'Y-m-d H:i:s.v' UTC */
    public static function isoToUtc(mixed $v, string $key = 'recorded_at'): string
    {
        if (!is_string($v) || $v === '') {
            throw HttpException::badRequest(Dil::t("'$key' ISO-8601 tarih olmalıdır.", "'$key' must be an ISO 8601 date."), ['field' => $key]);
        }
        try {
            $dt = new \DateTimeImmutable($v);
        } catch (\Exception) {
            throw HttpException::badRequest(Dil::t("'$key' ISO-8601 tarih olmalıdır.", "'$key' must be an ISO 8601 date."), ['field' => $key]);
        }
        return $dt->setTimezone(new \DateTimeZone('UTC'))->format('Y-m-d H:i:s.v');
    }

    public static function color(mixed $v): ?string
    {
        if ($v === null) {
            return null;
        }
        if (!is_string($v) || !preg_match('/^#[0-9A-Fa-f]{6}$/', $v)) {
            throw HttpException::badRequest(Dil::t('Renk #RRGGBB biçiminde olmalıdır.', 'Color must be in #RRGGBB format.'), ['field' => 'avatar_color']);
        }
        return strtoupper($v);
    }
}
