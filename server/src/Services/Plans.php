<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Config;
use AilemNerede\Core\Db;

/**
 * Çemberin paketi ve pakete bağlı sınırlar.
 * Bir abonelik bütün çemberi kapsar; satın alan kişi o çemberde kaldıkça geçerlidir.
 * Gold, Pro'nun her şeyini kapsar.
 */
final class Plans
{
    public const FREE = 'free';
    public const PRO = 'pro';
    public const GOLD = 'gold';

    public const PRO_HISTORY_DAYS = 90;
    public const FREE_MAX_PLACES = 30;
    public const PRO_MAX_PLACES = 100;

    /** Etkin abonelik koşulu (s takma adlı subscriptions için) */
    public const ACTIVE_SQL = "s.status IN ('active','grace') AND (s.expires_at IS NULL OR s.expires_at > UTC_TIMESTAMP())";

    /** @var array<int,string> */
    private static array $cache = [];

    /** Paketlerin sırası: ücretsiz 0, Pro 1, Gold 2 (yükseltme mi düşürme mi, hangisi önce) */
    public static function seviye(string $tier): int
    {
        return match ($tier) {
            self::GOLD => 2,
            self::PRO => 1,
            default => 0,
        };
    }

    public static function tier(int $circleId): string
    {
        if (!isset(self::$cache[$circleId])) {
            $tiers = array_column(Db::all(
                'SELECT DISTINCT s.tier FROM subscriptions s
                   JOIN circle_members cm ON cm.circle_id = s.circle_id AND cm.user_id = s.user_id
                  WHERE s.circle_id = ? AND ' . self::ACTIVE_SQL,
                [$circleId]
            ), 'tier');
            self::$cache[$circleId] = in_array(self::GOLD, $tiers, true) ? self::GOLD
                : ($tiers !== [] ? self::PRO : self::FREE);
        }
        return self::$cache[$circleId];
    }

    /** Pro ya da üstü (Gold) */
    public static function isPro(int $circleId): bool
    {
        return self::tier($circleId) !== self::FREE;
    }

    /** Kişinin üye olduğu çemberlerden en az biri Pro mu */
    public static function userIsPro(int $userId): bool
    {
        return (bool) Db::value(
            'SELECT 1 FROM circle_members m WHERE m.user_id = ? AND m.circle_id IN (' . self::proCircleSql() . ') LIMIT 1',
            [$userId]
        );
    }

    /** Kişinin üye olduğu çemberlerden en az biri Gold mu (Pro yetmez) */
    public static function userIsGold(int $userId): bool
    {
        return (bool) Db::value(
            'SELECT 1 FROM circle_members m WHERE m.user_id = ? AND m.circle_id IN (' . self::proCircleSql() . " AND s.tier = '" . self::GOLD . "') LIMIT 1",
            [$userId]
        );
    }

    /**
     * Kişinin kendi satın aldığı, hâlâ geçerli abonelik hangi çemberde. Birden çoksa (ör. Gold'a geçerken
     * dönem sonuna kadar süren Pro) üst paket, sonra en geç biten.
     * @return array{circle_id:int,circle_name:string,platform:string,tier:string,token_hash:?string}|null
     */
    public static function ownSubscription(int $userId): ?array
    {
        $r = Db::one(
            'SELECT s.circle_id, c.name, s.platform, s.tier, s.token_hash FROM subscriptions s
               JOIN circle_members cm ON cm.circle_id = s.circle_id AND cm.user_id = s.user_id
               JOIN circles c ON c.id = s.circle_id
              WHERE s.user_id = ? AND ' . self::ACTIVE_SQL . '
              ORDER BY s.tier = ? DESC, s.expires_at DESC LIMIT 1',
            [$userId, self::GOLD]
        );
        return $r === null ? null : [
            'circle_id' => (int) $r['circle_id'], 'circle_name' => (string) $r['name'], 'platform' => (string) $r['platform'], 'tier' => (string) $r['tier'],
            // Google Play satın alma jetonunun SHA-256 özeti: uygulama Pro → Gold geçişinde cihazdaki Play hesabının
            // bu aboneliği taşıyıp taşımadığını eşleştirir (başka hesabın aboneliği değiştirilmesin)
            'token_hash' => $r['token_hash'] !== null ? (string) $r['token_hash'] : null,
        ];
    }

    /** Pro çemberlerin id'lerini veren alt sorgu */
    public static function proCircleSql(): string
    {
        return 'SELECT s.circle_id FROM subscriptions s
                  JOIN circle_members cm ON cm.circle_id = s.circle_id AND cm.user_id = s.user_id
                 WHERE ' . self::ACTIVE_SQL;
    }

    public static function freeHistoryDays(): int
    {
        return (int) Config::get('retention.history_days', 30);
    }

    public static function historyDays(int $circleId): int
    {
        return self::isPro($circleId) ? max(self::PRO_HISTORY_DAYS, self::freeHistoryDays()) : self::freeHistoryDays();
    }

    public static function maxPlaces(int $circleId): int
    {
        return self::isPro($circleId) ? self::PRO_MAX_PLACES : self::FREE_MAX_PLACES;
    }

    /** @return array{tier:string,history_days:int,max_places:int,driving_report:bool} */
    public static function out(int $circleId): array
    {
        return [
            'tier' => self::tier($circleId),
            'history_days' => self::historyDays($circleId),
            'max_places' => self::maxPlaces($circleId),
            'driving_report' => self::isPro($circleId),
        ];
    }

    public static function reset(): void
    {
        self::$cache = [];
    }
}
