<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Db;

/**
 * Çerezsiz site ziyaretçi sayımı. IP saklanmaz: ziyaretçi yalnızca sha256(günlük tuz + IP + UA)
 * özetiyle ayırt edilir; tuz gün bitince silinir ve özet bir daha hiçbir IP'ye bağlanamaz.
 * Do Not Track / Sec-GPC gönderenler hiç kaydedilmez.
 */
final class Visits
{
    /** Büyük/küçük harf duyarsız; ilk eşleşen ad kaydedilir. */
    private const BOTS = [
        'Googlebot', 'bingbot', 'YandexBot', 'Baiduspider', 'DuckDuckBot', 'Applebot', 'AhrefsBot', 'SemrushBot',
        'MJ12bot', 'DotBot', 'PetalBot', 'Bytespider', 'GPTBot', 'ClaudeBot', 'CCBot', 'facebookexternalhit',
        'Twitterbot', 'LinkedInBot', 'WhatsApp', 'TelegramBot', 'Slackbot', 'Discordbot', 'curl', 'Wget',
        'python-requests', 'python-urllib', 'Go-http-client', 'okhttp', 'Java/', 'HeadlessChrome', 'Lighthouse',
        'UptimeRobot',
    ];

    /** Kaydı yapılmayan yollar */
    private const SKIP = ['/yonetim', '/api', '/z', '/kurulum', '/setup.php'];

    /** JS onayı bu süre içinde gelmezse görüntüleme "olası bot" sayılır */
    public const CONFIRM_MINUTES = 30;

    /** Ziyaret günü Türkiye saatine göre */
    public static function today(): string
    {
        return (new \DateTimeImmutable('now', new \DateTimeZone('Europe/Istanbul')))->format('Y-m-d');
    }

    public static function optedOut(): bool
    {
        return ($_SERVER['HTTP_DNT'] ?? '') === '1' || ($_SERVER['HTTP_SEC_GPC'] ?? '') === '1';
    }

    /** Sayfa görüntülemesini kaydeder; görüntüleme kimliğini döndürür (kayıt yapılmadıysa null). */
    /** Web uygulaması kabuğundan aynı ziyaretçinin bir günde açabileceği en çok kayıt */
    private const APP_DAILY_CAP = 100;

    /**
     * @param ?string $referrer işaretçinin bildirdiği gelinen sayfa (yalnızca web uygulaması; yoksa Referer başlığı)
     * @param ?string $utm işaretçinin bildirdiği utm_source (yoksa sorgu dizesi)
     */
    public static function record(string $path, bool $jsConfirmed = false, ?string $referrer = null, ?string $utm = null): ?string
    {
        if (self::optedOut()) {
            return null;
        }
        foreach (self::SKIP as $p) {
            if ($path === $p || str_starts_with($path, $p . '/')) {
                return null;
            }
        }
        try {
            $ua = substr((string) ($_SERVER['HTTP_USER_AGENT'] ?? ''), 0, 512);
            $c = self::classify($ua);
            $viewId = bin2hex(random_bytes(16));
            $hash = self::visitorHash((string) ($_SERVER['REMOTE_ADDR'] ?? ''), $ua);
            if ($referrer !== null && (int) Db::value("SELECT COUNT(*) FROM visits WHERE day = ? AND visitor_hash = ? AND path LIKE '/app%'", [self::today(), $hash]) >= self::APP_DAILY_CAP) {
                return null; // işaretçi kötüye kullanılarak sayılar şişirilemesin
            }
            $utm ??= isset($_GET['utm_source']) && is_string($_GET['utm_source']) ? $_GET['utm_source'] : null;
            Db::insert('visits', [
                'day' => self::today(),
                'visitor_hash' => $hash,
                'view_id' => $viewId,
                'path' => mb_substr($path, 0, 255),
                'referrer_host' => self::referrerHost($referrer ?? (string) ($_SERVER['HTTP_REFERER'] ?? '')),
                'utm_source' => $utm !== null && trim($utm) !== '' ? mb_substr(trim($utm), 0, 80) : null,
                'device' => $c['device'],
                'browser' => $c['browser'],
                'os' => $c['os'],
                'bot_name' => $c['bot'],
                'js_confirmed' => $jsConfirmed ? 1 : 0,
            ]);
            return $viewId;
        } catch (\Throwable $e) {
            // Sayım hiçbir zaman sayfayı bozmamalı
            error_log('Ziyaret kaydı yazılamadı: ' . $e->getMessage());
            return null;
        }
    }

    /** Sayfadaki betikten gelen onay: yalnızca son 30 dakikanın kaydı */
    public static function confirm(string $viewId): void
    {
        if (!preg_match('/^[a-f0-9]{32}$/', $viewId)) {
            return;
        }
        Db::run(
            'UPDATE visits SET js_confirmed = 1 WHERE view_id = ? AND created_at > UTC_TIMESTAMP() - INTERVAL ' . self::CONFIRM_MINUTES . ' MINUTE',
            [$viewId]
        );
    }

    /** POST /z: v=<görüntüleme kimliği> veya (web uygulaması kabuğu) p=<yol>. Her durumda 204. */
    public static function beacon(): void
    {
        try {
            $v = $_POST['v'] ?? null;
            $p = $_POST['p'] ?? null;
            if (is_string($v) && $v !== '') {
                self::confirm($v);
            } elseif (is_string($p) && ($p === '/app' || str_starts_with($p, '/app/')) && strlen($p) <= 255) {
                $r = $_POST['r'] ?? '';
                $u = $_POST['u'] ?? '';
                self::record($p, true, is_string($r) ? substr($r, 0, 512) : '', is_string($u) && $u !== '' ? $u : null);
            }
        } catch (\Throwable $e) {
            error_log('Ziyaret onayı yazılamadı: ' . $e->getMessage());
        }
        http_response_code(204);
        header('Cache-Control: no-store');
    }

    public static function visitorHash(string $ip, string $ua): string
    {
        $day = self::today();
        $salt = Db::value('SELECT salt FROM visit_salts WHERE day = ?', [$day]);
        if ($salt === null) {
            Db::run('INSERT IGNORE INTO visit_salts (day, salt) VALUES (?, ?)', [$day, bin2hex(random_bytes(32))]);
            // Gizlilik sözü cron'a bağlı kalmasın: yeni günün tuzu oluşurken eskiler silinir
            Db::run('DELETE FROM visit_salts WHERE day < ?', [$day]);
            $salt = Db::value('SELECT salt FROM visit_salts WHERE day = ?', [$day]);
        }
        return hash('sha256', $salt . '|' . $ip . '|' . $ua);
    }

    /** @return array{device:string, browser:string, os:string, bot:?string} */
    public static function classify(string $ua): array
    {
        $bot = null;
        if (trim($ua) === '') {
            $bot = 'bos-ua';
        } else {
            foreach (self::BOTS as $name) {
                if (stripos($ua, $name) !== false) {
                    $bot = $name;
                    break;
                }
            }
        }

        $os = match (true) {
            (bool) preg_match('/iPhone|iPad|iPod/i', $ua) => 'iOS',
            stripos($ua, 'Android') !== false => 'Android',
            stripos($ua, 'Windows') !== false => 'Windows',
            stripos($ua, 'CrOS') !== false => 'ChromeOS',
            stripos($ua, 'Macintosh') !== false || stripos($ua, 'Mac OS X') !== false => 'macOS',
            stripos($ua, 'Linux') !== false || stripos($ua, 'X11') !== false => 'Linux',
            default => 'Diğer',
        };

        $browser = match (true) {
            stripos($ua, 'Edg/') !== false || stripos($ua, 'EdgA/') !== false || stripos($ua, 'EdgiOS/') !== false => 'Edge',
            stripos($ua, 'OPR/') !== false || stripos($ua, 'Opera') !== false => 'Opera',
            stripos($ua, 'SamsungBrowser') !== false => 'Samsung Internet',
            stripos($ua, 'YaBrowser') !== false => 'Yandex',
            stripos($ua, 'Firefox/') !== false || stripos($ua, 'FxiOS/') !== false => 'Firefox',
            stripos($ua, 'Chrome/') !== false || stripos($ua, 'CriOS/') !== false => 'Chrome',
            stripos($ua, 'Safari/') !== false => 'Safari',
            default => 'Diğer',
        };

        $device = match (true) {
            (bool) preg_match('/iPad|Tablet/i', $ua) || (stripos($ua, 'Android') !== false && stripos($ua, 'Mobile') === false) => 'tablet',
            (bool) preg_match('/Mobi|iPhone|iPod|Android/i', $ua) => 'mobil',
            in_array($os, ['Windows', 'macOS', 'Linux', 'ChromeOS'], true) => 'masaustu',
            default => 'diger',
        };

        return ['device' => $device, 'browser' => $browser, 'os' => $os, 'bot' => $bot];
    }

    private static function referrerHost(string $ref): ?string
    {
        $host = $ref !== '' ? parse_url($ref, PHP_URL_HOST) : null;
        if (!is_string($host) || $host === '') {
            return null;
        }
        $host = strtolower($host);
        $own = strtolower(explode(':', (string) ($_SERVER['HTTP_HOST'] ?? ''))[0]);
        return $host === $own ? null : substr($host, 0, 190);
    }

    /** SQL ifadesi: görüntülemenin sınıfı (insan / imzalı bot / olası bot / bekleyen) */
    public static function classSql(): string
    {
        return "CASE WHEN bot_name IS NOT NULL THEN 'imzali_bot'
                     WHEN js_confirmed = 1 THEN 'insan'
                     WHEN created_at < UTC_TIMESTAMP() - INTERVAL " . self::CONFIRM_MINUTES . " MINUTE THEN 'olasi_bot'
                     ELSE 'bekleyen' END";
    }

    /**
     * Tarih aralığı (dahil) özeti. "bekleyen": JS onayı için 30 dakikası dolmamış imzasız görüntüleme;
     * insana eklenmez (çoğu sonradan onaylanır ya da olası bota düşer).
     * Tekil ziyaretçi: insan görüntülemelerinde günlük farklı ziyaretçi özetlerinin toplamı
     * (tuz günlük olduğundan günler arası eşleştirme yapılamaz).
     * @return array{toplam:int, goruntuleme:int, tekil:int, insan:int, imzali_bot:int, olasi_bot:int, bekleyen:int}
     */
    public static function summary(string $from, string $to): array
    {
        $cls = self::classSql();
        $row = Db::one(
            "SELECT COUNT(*) AS toplam,
                    SUM(c = 'insan') AS insan, SUM(c = 'bekleyen') AS bekleyen,
                    SUM(c = 'imzali_bot') AS imzali_bot, SUM(c = 'olasi_bot') AS olasi_bot,
                    COUNT(DISTINCT CASE WHEN c = 'insan' THEN CONCAT(day, visitor_hash) END) AS tekil
               FROM (SELECT day, visitor_hash, $cls AS c FROM visits WHERE day BETWEEN ? AND ?) v",
            [$from, $to]
        ) ?? [];
        return [
            'toplam' => (int) ($row['toplam'] ?? 0),
            'goruntuleme' => (int) ($row['insan'] ?? 0),
            'tekil' => (int) ($row['tekil'] ?? 0),
            'insan' => (int) ($row['insan'] ?? 0),
            'imzali_bot' => (int) ($row['imzali_bot'] ?? 0),
            'olasi_bot' => (int) ($row['olasi_bot'] ?? 0),
            'bekleyen' => (int) ($row['bekleyen'] ?? 0),
        ];
    }

    /** @return array<string,array{insan:int,imzali_bot:int,olasi_bot:int,bekleyen:int,tekil:int}> gün => sayılar */
    public static function daily(string $from, string $to): array
    {
        $cls = self::classSql();
        $out = [];
        foreach (Db::all(
            "SELECT day, SUM(c = 'insan') AS insan, SUM(c = 'imzali_bot') AS imzali_bot, SUM(c = 'olasi_bot') AS olasi_bot,
                    SUM(c = 'bekleyen') AS bekleyen, COUNT(DISTINCT CASE WHEN c = 'insan' THEN visitor_hash END) AS tekil
               FROM (SELECT day, visitor_hash, $cls AS c FROM visits WHERE day BETWEEN ? AND ?) v GROUP BY day",
            [$from, $to]
        ) as $r) {
            $out[(string) $r['day']] = array_map('intval', array_diff_key($r, ['day' => 1]));
        }
        return $out;
    }
}
