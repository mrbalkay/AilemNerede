<?php
declare(strict_types=1);

namespace AilemNerede\Admin;

use AilemNerede\Core\Db;
use AilemNerede\Services\Visits;

/**
 * Yönetim paneli sayıları. Günler Türkiye saatine göredir (UTC+3, yaz saati yok).
 * Hiçbir sorgu konum, yer, geçmiş veya sohbet tablosuna dokunmaz.
 */
final class Stats
{
    private const TOP_COLUMNS = ['path', 'referrer_host', 'utm_source', 'device', 'browser', 'os', 'bot_name'];
    /** created_at (UTC) → Türkiye günü */
    private const TR_DAY = 'DATE(%s + INTERVAL 3 HOUR)';

    /** Gece temizlik görevinin son çalışma zamanı (UTC), hiç çalışmadıysa null */
    public static function cronLastRun(): ?string
    {
        $v = Db::value("SELECT updated_at FROM system_state WHERE k = 'cron.temizlik'");
        return $v === null ? null : (string) $v;
    }

    public static function today(): string
    {
        return Visits::today();
    }

    /** Bugün dahil son $days günün ilk günü */
    public static function since(int $days): string
    {
        return date('Y-m-d', strtotime(self::today() . ' -' . max(0, $days - 1) . ' day'));
    }

    /** @return array<string,int> gün => yeni kayıt (eksik günler 0) */
    public static function signups(int $days): array
    {
        $from = self::since($days);
        $out = self::emptyDays($from, self::today());
        $expr = sprintf(self::TR_DAY, 'created_at');
        foreach (Db::all("SELECT $expr AS d, COUNT(*) AS n FROM users WHERE $expr >= ? GROUP BY d", [$from]) as $r) {
            $out[(string) $r['d']] = (int) $r['n'];
        }
        return $out;
    }

    public static function signupCount(int $days): int
    {
        $expr = sprintf(self::TR_DAY, 'created_at');
        return (int) Db::value("SELECT COUNT(*) FROM users WHERE $expr >= ?", [self::since($days)]);
    }

    /** Son $days gün içinde en az bir gün uygulamayı kullanan farklı kullanıcı */
    public static function activeUsers(int $days): int
    {
        return (int) Db::value('SELECT COUNT(DISTINCT user_id) FROM user_activity_days WHERE day >= ?', [self::since($days)]);
    }

    /** Pro: aktif ya da ek süredeki aboneliği olan bir çemberin üyesi (uygulamadaki tanımla aynı) */
    public static function proSql(string $userCol = 'u.id'): string
    {
        // Satın alan kişi çemberden ayrıldıysa çember Pro sayılmaz (Plans::tier ile aynı kural)
        return "EXISTS (SELECT 1 FROM subscriptions s JOIN circle_members pcm ON pcm.circle_id = s.circle_id
                          JOIN circle_members pay ON pay.circle_id = s.circle_id AND pay.user_id = s.user_id
                         WHERE pcm.user_id = $userCol AND s.status IN ('active','grace')
                           AND (s.expires_at IS NULL OR s.expires_at > UTC_TIMESTAMP()))";
    }

    /** @return array<string,int> */
    public static function totals(): array
    {
        return [
            'kullanici' => (int) Db::value('SELECT COUNT(*) FROM users'),
            'askida' => (int) Db::value('SELECT COUNT(*) FROM users WHERE suspended_at IS NOT NULL'),
            'cocuk' => (int) Db::value("SELECT COUNT(*) FROM users WHERE age_group = 'minor'"),
            'cember' => (int) Db::value('SELECT COUNT(*) FROM circles'),
            'pro' => (int) Db::value('SELECT COUNT(*) FROM users u WHERE ' . self::proSql()),
            'abonelik' => (int) Db::value("SELECT COUNT(*) FROM subscriptions WHERE status IN ('active','grace') AND (expires_at IS NULL OR expires_at > UTC_TIMESTAMP())"),
        ];
    }

    /**
     * Sınıflandırma: bot_name dolu → imzalı bot; değilse js_confirmed=1 → insan; değilse 30 dakikadan eski → olası bot;
     * son 30 dakikadaki onaysızlar "bekleyen" sayılır ve insana eklenmez.
     * @return array{unique:int, views:int, human:int, bot:int, likely_bot:int, pending:int, total:int,
     *               daily:array<string,array{insan:int,imzali_bot:int,olasi_bot:int,bekleyen:int,tekil:int}>}
     */
    public static function visits(string $from, string $to): array
    {
        $s = Visits::summary($from, $to);
        $daily = self::emptyDays($from, $to, ['insan' => 0, 'imzali_bot' => 0, 'olasi_bot' => 0, 'bekleyen' => 0, 'tekil' => 0]);
        foreach (Visits::daily($from, $to) as $d => $row) {
            $daily[$d] = $row;
        }
        return [
            'unique' => $s['tekil'], 'views' => $s['goruntuleme'], 'human' => $s['insan'], 'bot' => $s['imzali_bot'],
            'likely_bot' => $s['olasi_bot'], 'pending' => $s['bekleyen'], 'total' => $s['toplam'], 'daily' => $daily,
        ];
    }

    /**
     * En çok görülen değerler. $scope: 'insan' (JS onaylı, imzasız) ya da 'bot' (imzalı botlar).
     * @return list<array{deger:string, n:int}>
     */
    public static function top(string $column, string $from, string $to, int $limit = 10, string $scope = 'insan'): array
    {
        if (!in_array($column, self::TOP_COLUMNS, true)) {
            throw new \InvalidArgumentException("İzin verilmeyen sütun: $column");
        }
        $where = $scope === 'bot' ? 'bot_name IS NOT NULL' : 'bot_name IS NULL AND js_confirmed = 1';
        return array_map(
            static fn ($r) => ['deger' => (string) $r['deger'], 'n' => (int) $r['n']],
            Db::all(
                "SELECT $column AS deger, COUNT(*) AS n FROM visits
                  WHERE day BETWEEN ? AND ? AND $where AND $column IS NOT NULL AND $column <> ''
                  GROUP BY $column ORDER BY n DESC, deger LIMIT " . max(1, min(100, $limit)),
                [$from, $to]
            )
        );
    }

    /** @return array<string,mixed> */
    private static function emptyDays(string $from, string $to, mixed $value = 0): array
    {
        $out = [];
        for ($t = strtotime($from); $t <= strtotime($to); $t = strtotime('+1 day', $t)) {
            $out[date('Y-m-d', $t)] = $value;
        }
        return $out;
    }
}
