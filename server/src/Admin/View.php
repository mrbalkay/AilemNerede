<?php
declare(strict_types=1);

namespace AilemNerede\Admin;

/** Yönetim paneli düzeni. Sayfalar sunucuda üretilir; harici kaynak, satır içi betik veya stil yoktur. */
final class View
{
    private const MENU = [
        'ozet' => ['/yonetim', 'Özet'],
        'kullanicilar' => ['/yonetim/kullanicilar', 'Kullanıcılar'],
        'pro' => ['/yonetim/pro', 'Pro'],
        'ziyaretciler' => ['/yonetim/ziyaretciler', 'Ziyaretçiler'],
        'ozellikler' => ['/yonetim/ozellikler', 'Özellikler'],
        'yoneticiler' => ['/yonetim/yoneticiler', 'Yöneticiler'],
    ];

    private const LOGO = '<svg viewBox="0 0 48 48" aria-hidden="true"><path fill="#0B4F4A" d="M24 3C13.5 3 6 10.8 6 20.6 6 33.4 24 46 24 46s18-12.6 18-25.4C42 10.8 34.5 3 24 3z"/><path fill="#fff" d="M24 12.5 14.5 21h2.7v9.5h13.6V21h2.7z"/><circle cx="24" cy="24.6" r="2.6" fill="#F6C445"/></svg>';

    public static function e(mixed $s): string
    {
        return htmlspecialchars((string) $s, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
    }

    public static function headers(int $status = 200): void
    {
        http_response_code($status);
        header('Content-Type: text/html; charset=utf-8');
        header('X-Robots-Tag: noindex, nofollow');
        header('Cache-Control: no-store');
        header("Content-Security-Policy: default-src 'self'; img-src 'self' data:; style-src 'self'; frame-ancestors 'none'; form-action 'self'; base-uri 'none'");
        header('X-Frame-Options: DENY');
        header('X-Content-Type-Options: nosniff');
        header('Referrer-Policy: no-referrer');
    }

    private static function head(string $title, string $bodyClass): string
    {
        return '<!DOCTYPE html><html lang="tr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
            . '<meta name="robots" content="noindex, nofollow"><title>' . self::e($title) . ' · Yönetim · Ailem Nerede?</title>'
            . '<link rel="icon" href="/favicon.svg" type="image/svg+xml"><link rel="stylesheet" href="/assets/site.css?v=1"><link rel="stylesheet" href="/assets/yonetim.css?v=2"></head>'
            . '<body class="' . $bodyClass . '">';
    }

    /** Oturumlu panel sayfası. $body içeriği yazdırır. */
    public static function page(string $title, string $active, callable $body, int $status = 200): void
    {
        self::headers($status);
        $admin = AdminAuth::current();
        $nav = '';
        foreach (self::MENU as $key => [$href, $label]) {
            $nav .= '<a href="' . $href . '"' . ($key === $active ? ' aria-current="page"' : '') . '>' . $label . '</a>';
        }
        echo self::head($title, 'yonetim')
            . '<header class="panel-ust"><a class="marka" href="/yonetim">' . self::LOGO . '<span>Ailem Nerede?</span></a>'
            . '<nav class="panel-menu" aria-label="Yönetim menüsü">' . $nav . '</nav>'
            . '<form class="cikis" method="post" action="/yonetim/cikis"><input type="hidden" name="csrf" value="' . self::e(AdminAuth::csrf()) . '">'
            . '<span class="kim">' . self::e($admin['username'] ?? '') . '</span><button type="submit">Çıkış</button></form></header>'
            . '<main class="panel">';
        $body();
        echo '</main></body></html>';
    }

    /** Oturumsuz tek kartlık sayfa (giriş, hata) */
    public static function card(string $title, string $html, int $status = 200): void
    {
        self::headers($status);
        echo self::head($title, 'kurulum')
            . '<header class="kurulum-ust"><span class="marka">' . self::LOGO . '<span>Ailem Nerede?</span></span><span class="etiket">Yönetim</span></header>'
            . '<main class="kart dar">' . $html . '</main></body></html>';
    }

    public static function message(string $title, string $text, int $status): void
    {
        self::card($title, '<h1>' . self::e($title) . '</h1><p>' . self::e($text) . '</p><p><a class="dugme" href="/yonetim">Yönetim paneline dön</a></p>', $status);
    }

    /** Form içinde CSRF alanı */
    public static function csrfField(): string
    {
        return '<input type="hidden" name="csrf" value="' . self::e(AdminAuth::csrf()) . '">';
    }
}
