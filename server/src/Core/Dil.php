<?php
declare(strict_types=1);

namespace AilemNerede\Core;

/**
 * İstek dili: Türkçe ('tr') ya da İngilizce ('en').
 *
 * Accept-Language başlığının ilk dil etiketi 'tr' ise Türkçe, başka bir dilse İngilizce.
 * Başlık yoksa Türkçe: eski uygulama sürümleri başlık göndermez ve Türkçedir.
 * Komut satırında (cron, testler) istek yoktur; dil Türkçedir ya da ayarla() ile verilir.
 */
final class Dil
{
    public const DILLER = ['tr', 'en'];
    public const VARSAYILAN = 'tr';

    private static ?string $kod = null;
    private static bool $acik = false;
    private static bool $cozuldu = false;

    /** Geçerli isteğin dili: 'tr' ya da 'en' */
    public static function kod(): string
    {
        self::coz();
        return self::$kod ?? self::VARSAYILAN;
    }

    /** İstemci dilini açıkça bildirdi mi (Accept-Language başlığı var ve bir dil içeriyor)? */
    public static function acik(): bool
    {
        self::coz();
        return self::$acik;
    }

    /** $lang verilmezse istek dilinde, verilirse o dilde (ör. alıcının kayıtlı dili) metin */
    public static function t(string $tr, string $en, ?string $lang = null): string
    {
        return ($lang ?? self::kod()) === 'en' ? $en : $tr;
    }

    /** İstek dilini Accept-Language başlığından belirler (App::handle her istekte çağırır). */
    public static function istekten(?string $acceptLanguage): void
    {
        $kod = self::basliktan($acceptLanguage);
        self::$kod = $kod;
        self::$acik = $kod !== null;
        self::$cozuldu = true;
    }

    /** Dili elle belirler (testler, komut satırı). null → yeniden başlıktan çözülür. */
    public static function ayarla(?string $kod): void
    {
        self::$kod = $kod === null ? null : self::gecerli($kod);
        self::$acik = $kod !== null;
        self::$cozuldu = $kod !== null;
    }

    /** Saklanan/gelen değeri desteklenen bir dile indirger (bilinmeyen → 'tr'). */
    public static function gecerli(mixed $kod): string
    {
        return is_string($kod) && in_array($kod, self::DILLER, true) ? $kod : self::VARSAYILAN;
    }

    /** Başlığın ilk dil etiketi: 'tr*' → 'tr', başka dil → 'en', başlık yok/boş/'*' → null */
    public static function basliktan(?string $acceptLanguage): ?string
    {
        if ($acceptLanguage === null) {
            return null;
        }
        $ilk = strtolower(trim(explode(';', explode(',', $acceptLanguage)[0])[0]));
        if ($ilk === '' || $ilk === '*' || !preg_match('/^[a-z]{2,8}(-[a-z0-9]{1,8})*$/', $ilk)) {
            return null;
        }
        return explode('-', $ilk)[0] === 'tr' ? 'tr' : 'en';
    }

    private static function coz(): void
    {
        if (!self::$cozuldu) {
            // Request nesnesi oluşmadan atılan hatalar (ör. geçersiz JSON) için doğrudan sunucu değişkeni
            $h = $_SERVER['HTTP_ACCEPT_LANGUAGE'] ?? null;
            self::istekten(is_string($h) ? $h : null);
        }
    }
}
