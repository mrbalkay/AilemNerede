<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Db;

/** Hesap yaşam döngüsü: askıya alma, askıyı kaldırma, silme. */
final class Accounts
{
    /** Hesabı askıya alır: tüm oturumları kapatır, bildirim jetonlarını boşaltır. */
    public static function suspend(int $userId): void
    {
        Db::transaction(static function () use ($userId) {
            Db::run('UPDATE users SET suspended_at = UTC_TIMESTAMP() WHERE id = ? AND suspended_at IS NULL', [$userId]);
            Db::run('DELETE FROM sessions WHERE user_id = ?', [$userId]);
            Db::run('UPDATE devices SET push_token = NULL WHERE user_id = ?', [$userId]);
        });
    }

    public static function unsuspend(int $userId): void
    {
        Db::run('UPDATE users SET suspended_at = NULL WHERE id = ?', [$userId]);
    }

    /** Hesabı ve ona bağlı tüm verileri siler; yöneticisi olduğu çemberlerde yönetimi devreder. */
    public static function delete(int $userId): void
    {
        Db::transaction(static function () use ($userId) {
            foreach (Circles::ofUser($userId) as $c) {
                Circles::removeMember((int) $c['id'], $userId);
            }
            Db::run('DELETE FROM users WHERE id = ?', [$userId]); // diğer tüm tablolar CASCADE
        });
    }
}
