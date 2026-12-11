<?php
declare(strict_types=1);

namespace AilemNerede\Admin;

use AilemNerede\Core\Surum;

/** Yönetim paneli düzeni. Sayfalar sunucuda üretilir; harici kaynak, satır içi betik veya stil yoktur. */
final class View
{
    private const MENU = [
        'ozet' => ['/yonetim', 'Özet'],
        'kullanicilar' => ['/yonetim/kullanicilar', 'Kullanıcılar'],
        'pro' => ['/yonetim/pro', 'Pro'],
        'sigorta' => ['/yonetim/sigorta', 'Sigorta'],
        'ziyaretciler' => ['/yonetim/ziyaretciler', 'Ziyaretçiler'],
        'ozellikler' => ['/yonetim/ozellikler', 'Özellikler'],
        'yoneticiler' => ['/yonetim/yoneticiler', 'Yöneticiler'],
    ];

    private const LOGO = '<svg viewBox="0 0 48 48" aria-hidden="true"><path fill="#073B37" d="M24 3C13.5 3 6 10.8 6 20.6 6 33.4 24 46 24 46s18-12.6 18-25.4C42 10.8 34.5 3 24 3z"/><path fill="#fff" d="M24 11.2c.55 0 1.1.18 1.55.56l7.07 5.95c.56.5.88 1.18.88 1.92V27.8a2.17 2.17 0 0 1-2.17 2.17H16.67a2.17 2.17 0 0 1-2.17-2.17v-8.17c0-.74.32-1.43.88-1.92l7.07-5.95c.45-.38 1-.56 1.55-.56z"/><circle cx="24" cy="22.1" r="3.45" fill="#F6B93B"/></svg>';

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
            . '<link rel="icon" href="/favicon.svg?v=2" type="image/svg+xml"><link rel="stylesheet" href="/assets/site.css?v=5"><link rel="stylesheet" href="/assets/yonetim.css?v=3"></head>'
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
        $surum = Surum::bilgi();
        echo '</main><footer class="panel-surum">Sunucu sürümü ' . self::e(Surum::metin())
            . ($surum['derlendi'] !== '' ? ' · derlendi ' . self::e($surum['derlendi']) : '') . '</footer></body></html>';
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

    private const MESSAGES = [
        'askiya-alindi' => 'Kullanıcı askıya alındı; tüm oturumları kapatıldı.',
        'askidan-cikti' => 'Kullanıcı askıdan çıkarıldı.',
        'silindi' => 'Hesap ve bağlı tüm veriler silindi.',
        'kaza-beta-acik' => 'Kaza algılama beta erişimi açıldı.',
        'kaza-beta-kapali' => 'Kaza algılama beta erişimi kapatıldı.',
        'kaydedildi' => 'Kaydedildi.',
        'eklendi' => 'Yönetici eklendi.',
        'sifre' => 'Şifren değişti.',
        'totp-acik' => 'İki aşamalı doğrulama açıldı.',
        'totp-kapali' => 'İki aşamalı doğrulama kapatıldı.',
    ];

    /** ?m= ile gelen sabit bildirim */
    public static function flash(): string
    {
        $m = self::MESSAGES[(string) ($_GET['m'] ?? '')] ?? null;
        return $m === null ? '' : '<p class="bildiri basarili" role="status">' . self::e($m) . '</p>';
    }

    public static function redirect(string $to): void
    {
        header('Location: ' . $to, true, 302);
    }

    /** Form içinde CSRF alanı */
    public static function csrfField(): string
    {
        return '<input type="hidden" name="csrf" value="' . self::e(AdminAuth::csrf()) . '">';
    }

    // -----------------------------------------------------------------------------------------
    // Biçim yardımcıları
    // -----------------------------------------------------------------------------------------

    public static function n(int|float|null $v): string
    {
        return number_format((float) $v, 0, ',', '.');
    }

    /** UTC tarih-saat → Türkiye saati "06.12.2026 14:05" */
    public static function dt(?string $utc, bool $time = true): string
    {
        if ($utc === null || $utc === '') {
            return '—';
        }
        $d = new \DateTimeImmutable($utc, new \DateTimeZone('UTC'));
        return $d->setTimezone(new \DateTimeZone('Europe/Istanbul'))->format($time ? 'd.m.Y H:i' : 'd.m.Y');
    }

    /** "2026-12-06" → "6 Ara" */
    public static function day(string $ymd): string
    {
        static $ay = ['Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara'];
        $t = strtotime($ymd);
        return (int) date('j', $t) . ' ' . $ay[(int) date('n', $t) - 1];
    }

    // -----------------------------------------------------------------------------------------
    // Grafikler: satır içi SVG, harici kaynak yok. Her çubuk grubunda <title> ipucu,
    // çok serilide gösterge, her grafikte tablo görünümü.
    // -----------------------------------------------------------------------------------------

    /**
     * Günlük çubuk grafik. Tek seri ya da yığılmış çok seri.
     * @param array<string,array{label:string,color:string,values:list<int>}> $series
     * @param list<string> $labels x ekseni (gün) etiketleri
     */
    public static function barChart(string $title, array $series, array $labels): string
    {
        static $seq = 0;
        $id = 'grafik-' . (++$seq);
        $w = 720;
        $h = 220;
        $left = 44;
        $right = 8;
        $top = 10;
        $bottom = 26;
        $pw = $w - $left - $right;
        $ph = $h - $top - $bottom;
        $n = max(1, count($labels));
        $totals = [];
        for ($i = 0; $i < $n; $i++) {
            $totals[$i] = 0;
            foreach ($series as $s) {
                $totals[$i] += (int) ($s['values'][$i] ?? 0);
            }
        }
        $max = self::niceMax(max($totals ?: [0]));
        $slot = $pw / $n;
        $bw = max(2.0, min(40.0, $slot - 2));
        $y = static fn (float $v): float => $top + $ph - ($v / $max) * $ph;

        $svg = '<svg class="grafik" viewBox="0 0 ' . $w . ' ' . $h . '" role="img" aria-labelledby="' . $id . '-t"><title id="' . $id . '-t">' . self::e($title) . '</title>';
        // Izgara: 0, ¼, ½, ¾, tam
        for ($g = 0; $g <= 4; $g++) {
            $v = $max * $g / 4;
            $gy = round($y($v), 1);
            $svg .= '<line x1="' . $left . '" x2="' . ($w - $right) . '" y1="' . $gy . '" y2="' . $gy . '" stroke="' . ($g === 0 ? '#9DB0AD' : '#E3ECEA') . '" stroke-width="1"/>'
                . '<text x="' . ($left - 6) . '" y="' . ($gy + 4) . '" text-anchor="end" font-size="11" fill="#51625F">' . self::n($v) . '</text>';
        }
        $every = (int) ceil($n / 8);
        for ($i = 0; $i < $n; $i++) {
            $x = $left + $i * $slot + ($slot - $bw) / 2;
            $tip = [$labels[$i] ?? ''];
            $base = (float) $ph + $top;
            $g = '';
            $visible = array_values(array_filter(array_keys($series), static fn ($k) => (int) ($series[$k]['values'][$i] ?? 0) > 0));
            foreach ($series as $k => $s) {
                $v = (int) ($s['values'][$i] ?? 0);
                $tip[] = $s['label'] . ': ' . self::n($v);
                if ($v <= 0) {
                    continue;
                }
                $hgt = ($v / $max) * $ph;
                $isTop = $k === end($visible);
                $gap = $base < (float) $ph + $top ? 2.0 : 0.0; // segmentler arası 2px zemin boşluğu
                $y0 = $base - $gap;
                $y1 = max($top, $base - $hgt);
                if ($y0 - $y1 < 1) {
                    $y1 = $y0 - 1;
                }
                $g .= $isTop ? self::roundedTop($x, $y1, $bw, $y0 - $y1, $s['color']) : '<rect x="' . round($x, 1) . '" y="' . round($y1, 1) . '" width="' . round($bw, 1) . '" height="' . round($y0 - $y1, 1) . '" fill="' . $s['color'] . '"/>';
                $base = $y1;
            }
            // Geniş isabet alanı + ipucu
            $svg .= '<g class="cubuk"><title>' . self::e(implode("\n", $tip)) . '</title><rect x="' . round($left + $i * $slot, 1) . '" y="' . $top . '" width="' . round($slot, 1) . '" height="' . $ph . '" fill="transparent"/>' . $g . '</g>';
            if ($i % $every === 0 || $i === $n - 1 && $n <= 8) {
                $svg .= '<text x="' . round($x + $bw / 2, 1) . '" y="' . ($h - 8) . '" text-anchor="middle" font-size="11" fill="#51625F">' . self::e($labels[$i] ?? '') . '</text>';
            }
        }
        $svg .= '</svg>';

        $legend = '';
        if (count($series) > 1) {
            foreach ($series as $s) {
                $legend .= '<li><svg width="12" height="12" aria-hidden="true"><rect width="12" height="12" rx="3" fill="' . $s['color'] . '"/></svg>' . self::e($s['label']) . '</li>';
            }
            $legend = '<ul class="gosterge">' . $legend . '</ul>';
        }
        $head = '<tr><th>Gün</th>' . implode('', array_map(static fn ($s) => '<th>' . self::e($s['label']) . '</th>', $series)) . '</tr>';
        $rows = '';
        for ($i = $n - 1; $i >= 0; $i--) {
            $rows .= '<tr><td>' . self::e($labels[$i] ?? '') . '</td>' . implode('', array_map(static fn ($s) => '<td>' . self::n((int) ($s['values'][$i] ?? 0)) . '</td>', $series)) . '</tr>';
        }
        return '<figure class="grafik-kutu"><figcaption>' . self::e($title) . '</figcaption>' . $legend . $svg
            . '<details class="tablo-gorunum"><summary>Tablo olarak göster</summary><div class="kaydir"><table class="tablo"><thead>' . $head . '</thead><tbody>' . $rows . '</tbody></table></div></details></figure>';
    }

    private static function roundedTop(float $x, float $y, float $w, float $h, string $color): string
    {
        $r = min(4.0, $w / 2, $h);
        $x2 = $x + $w;
        $yb = $y + $h;
        $d = sprintf('M%.1f %.1fV%.1fQ%.1f %.1f %.1f %.1fH%.1fQ%.1f %.1f %.1f %.1fV%.1fZ', $x, $yb, $y + $r, $x, $y, $x + $r, $y, $x2 - $r, $x2, $y, $x2, $y + $r, $yb);
        return '<path d="' . $d . '" fill="' . $color . '"/>';
    }

    private static function niceMax(int $v): float
    {
        if ($v <= 4) {
            return 4;
        }
        $mag = 10 ** floor(log10($v));
        foreach ([1, 2, 2.5, 4, 5, 10] as $m) {
            if ($v <= $m * $mag) {
                $nice = $m * $mag;
                // 4 eşit aralık tam sayı olsun
                return fmod($nice, 4) === 0.0 ? $nice : ceil($nice / 4) * 4;
            }
        }
        return 10 * $mag;
    }
}
