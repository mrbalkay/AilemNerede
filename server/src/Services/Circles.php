<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Db;
use AilemNerede\Core\Dil;
use AilemNerede\Core\HttpException;

final class Circles
{
    /** Davet kodu alfabesi: karışan karakterler (0/O, 1/I/L) yok */
    private const ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    public const INVITE_DAYS = 7;

    /** @return array<string,mixed> üyelik satırı; üye değilse 404 */
    public static function requireMember(int $circleId, int $userId): array
    {
        $m = Db::one(
            'SELECT cm.*, c.name AS circle_name FROM circle_members cm
               JOIN circles c ON c.id = cm.circle_id
              WHERE cm.circle_id = ? AND cm.user_id = ?',
            [$circleId, $userId]
        );
        if ($m === null) {
            throw HttpException::notFound(Dil::t('Çember bulunamadı.', 'Circle not found.'));
        }
        return $m;
    }

    /** @return array<string,mixed> */
    public static function requireAdmin(int $circleId, int $userId): array
    {
        $m = self::requireMember($circleId, $userId);
        if ($m['role'] !== 'admin') {
            throw HttpException::forbidden(Dil::t('Bu işlemi yalnızca çember yöneticisi yapabilir.', 'Only a circle admin can do this.'));
        }
        return $m;
    }

    /** Görüntüleyen, hedef kişinin konumunu bu çemberde görebilir mi? */
    public static function canSeeLocation(int $circleId, int $viewerId, int $targetId): bool
    {
        if ($viewerId === $targetId) {
            return true;
        }
        $row = Db::one(
            'SELECT t.sharing_enabled FROM circle_members v
               JOIN circle_members t ON t.circle_id = v.circle_id AND t.user_id = ?
              WHERE v.circle_id = ? AND v.user_id = ?',
            [$targetId, $circleId, $viewerId]
        );
        return $row !== null && (int) $row['sharing_enabled'] === 1;
    }

    /** @return list<int> */
    public static function memberIds(int $circleId, ?int $exceptUserId = null): array
    {
        $ids = array_map('intval', array_column(
            Db::all('SELECT user_id FROM circle_members WHERE circle_id = ?', [$circleId]),
            'user_id'
        ));
        return array_values(array_filter($ids, static fn (int $id) => $id !== $exceptUserId));
    }

    /** Kullanıcının üye olduğu çemberler. @return list<array<string,mixed>> */
    public static function ofUser(int $userId, bool $onlySharing = false): array
    {
        return Db::all(
            'SELECT c.id, c.name, cm.role, cm.sharing_enabled,
                    (SELECT COUNT(*) FROM circle_members x WHERE x.circle_id = c.id) AS member_count
               FROM circle_members cm
               JOIN circles c ON c.id = cm.circle_id
              WHERE cm.user_id = ?' . ($onlySharing ? ' AND cm.sharing_enabled = 1' : '') . '
              ORDER BY cm.joined_at',
            [$userId]
        );
    }

    /** @return array{code:string,expires_at:string} */
    public static function newInvite(int $circleId): array
    {
        for ($i = 0; $i < 10; $i++) {
            $code = '';
            for ($j = 0; $j < 6; $j++) {
                $code .= self::ALPHABET[random_int(0, strlen(self::ALPHABET) - 1)];
            }
            $expires = gmdate('Y-m-d H:i:s', time() + self::INVITE_DAYS * 86400);
            try {
                Db::run('UPDATE circles SET invite_code = ?, invite_expires_at = ? WHERE id = ?', [$code, $expires, $circleId]);
                return ['code' => $code, 'expires_at' => self::iso($expires)];
            } catch (\PDOException $e) {
                if ($e->getCode() !== '23000') {
                    throw $e;
                }
            }
        }
        throw new \RuntimeException('Davet kodu üretilemedi');
    }

    /**
     * Üye çemberden ayrılırken: yönetici kalmazsa en eski üyeyi yönetici yap; kimse kalmazsa çemberi sil.
     */
    public static function removeMember(int $circleId, int $userId): void
    {
        Db::run('DELETE FROM circle_members WHERE circle_id = ? AND user_id = ?', [$circleId, $userId]);
        Db::run('DELETE pp FROM place_presence pp JOIN places p ON p.id = pp.place_id WHERE p.circle_id = ? AND pp.user_id = ?', [$circleId, $userId]);
        $remaining = (int) Db::value('SELECT COUNT(*) FROM circle_members WHERE circle_id = ?', [$circleId]);
        if ($remaining === 0) {
            Db::run('DELETE FROM circles WHERE id = ?', [$circleId]);
            return;
        }
        $admins = (int) Db::value("SELECT COUNT(*) FROM circle_members WHERE circle_id = ? AND role = 'admin'", [$circleId]);
        if ($admins === 0) {
            Db::run(
                "UPDATE circle_members SET role = 'admin' WHERE circle_id = ? ORDER BY joined_at, user_id LIMIT 1",
                [$circleId]
            );
        }
    }

    /**
     * Kişinin anlık hızı ve yönü çemberine gösterilebilir mi: son yolculuk rızası verilmiş ve güncel
     * metin sürümünde olmalı (anlık hız eski metinde yoktu). Kişi kendi hızını her zaman görür.
     */
    public static function hizGorunur(int $userId): bool
    {
        $r = Db::one(
            "SELECT granted, version FROM consents WHERE user_id = ? AND type = 'trip_summary' ORDER BY id DESC LIMIT 1",
            [$userId]
        );
        return $r !== null && (int) $r['granted'] === 1 && $r['version'] === \AilemNerede\Controllers\AuthController::TRIP_CONSENT_VERSION;
    }

    public static function iso(?string $mysqlUtc): ?string
    {
        if ($mysqlUtc === null) {
            return null;
        }
        $dt = new \DateTimeImmutable($mysqlUtc, new \DateTimeZone('UTC'));
        return $dt->format(str_contains($mysqlUtc, '.') ? 'Y-m-d\TH:i:s.v\Z' : 'Y-m-d\TH:i:s\Z');
    }
}
