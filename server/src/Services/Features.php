<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Db;
use AilemNerede\Core\Dil;
use AilemNerede\Core\HttpException;

/** Tam paket özelliklerinin açık/kapalı durumu ve premium kontrolü. */
final class Features
{
    /** @var array<string,array{enabled:bool,premium_only:bool}>|null */
    private static ?array $cache = null;

    /** @return array<string,array{enabled:bool,premium_only:bool}> */
    public static function all(): array
    {
        if (self::$cache === null) {
            self::$cache = [];
            foreach (Db::all('SELECT flag_key, enabled, premium_only FROM feature_flags') as $r) {
                self::$cache[(string) $r['flag_key']] = [
                    'enabled' => (bool) $r['enabled'],
                    'premium_only' => (bool) $r['premium_only'],
                ];
            }
        }
        return self::$cache;
    }

    /** Kullanıcının bir çemberde premium olup olmadığı (çemberdeki aktif abonelik) */
    public static function circleIsPremium(int $circleId): bool
    {
        return (bool) Db::value(
            "SELECT 1 FROM subscriptions WHERE circle_id = ? AND status IN ('active','grace')
               AND (expires_at IS NULL OR expires_at > UTC_TIMESTAMP()) LIMIT 1",
            [$circleId]
        );
    }

    public static function userHasPremium(int $userId): bool
    {
        return (bool) Db::value(
            "SELECT 1 FROM subscriptions s JOIN circle_members cm ON cm.circle_id = s.circle_id
              WHERE cm.user_id = ? AND s.status IN ('active','grace')
                AND (s.expires_at IS NULL OR s.expires_at > UTC_TIMESTAMP()) LIMIT 1",
            [$userId]
        );
    }

    public static function require(string $flag, ?int $userId = null): void
    {
        $f = self::all()[$flag] ?? null;
        if ($f === null || !$f['enabled']) {
            throw HttpException::featureDisabled($flag);
        }
        if ($f['premium_only'] && ($userId === null || !self::userHasPremium($userId))) {
            throw new HttpException(402, 'premium_required', Dil::t('Bu özellik Premium üyelikle kullanılabilir.', 'This feature is available with Premium.'), ['feature' => $flag]);
        }
    }

    public static function reset(): void
    {
        self::$cache = null;
    }
}
