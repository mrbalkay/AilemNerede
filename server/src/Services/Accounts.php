<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Db;

/** Hesap yaşam döngüsü: askıya alma, askıyı kaldırma, silme. */
final class Accounts
{
    /**
     * Kullanıcının dilini (users.lang) kaydeder. Sütun henüz yoksa (dosyalar yüklenmiş ama
     * `php database/migrate.php` çalıştırılmamış) hata vermez: dil kaydedilmez, istek sürer.
     * Böylece yarım kalmış bir güncelleme girişi ve oturumlu istekleri kilitlemez.
     */
    public static function setLang(int $userId, string $lang): bool
    {
        try {
            Db::run('UPDATE users SET lang = ? WHERE id = ?', [$lang, $userId]);
            return true;
        } catch (\PDOException $e) {
            if (!self::sutunYok($e)) {
                throw $e;
            }
            self::migrationUyarisi();
            return false;
        }
    }

    /** MySQL/MariaDB 1054: bilinmeyen sütun (migration uygulanmamış) */
    public static function sutunYok(\PDOException $e): bool
    {
        return (int) ($e->errorInfo[1] ?? 0) === 1054;
    }

    /** İstek başına bir kez günlüğe yazar */
    public static function migrationUyarisi(): void
    {
        static $yazildi = false;
        if (!$yazildi) {
            $yazildi = true;
            error_log('Ailem Nerede?: users.lang sütunu yok, dil kaydedilemedi. `php database/migrate.php` çalıştırın.');
        }
    }

    /**
     * Hesabı askıya alır, bildirim jetonlarını boşaltır. Oturum satırları durur ama
     * kullanılamaz: açık uygulama her istekte 403 account_suspended alır ve kullanıcı
     * neden çıkarıldığını görür (silinseydi genel "oturum doldu" 401'i alırdı).
     */
    public static function suspend(int $userId): void
    {
        Db::transaction(static function () use ($userId) {
            Db::run('UPDATE users SET suspended_at = UTC_TIMESTAMP() WHERE id = ? AND suspended_at IS NULL', [$userId]);
            Db::run('UPDATE devices SET push_token = NULL WHERE user_id = ?', [$userId]);
        });
    }

    /** Askıyı kaldırır; askı öncesi oturumlar kapanır, kullanıcı yeniden giriş yapar. */
    public static function unsuspend(int $userId): void
    {
        Db::transaction(static function () use ($userId) {
            Db::run('UPDATE users SET suspended_at = NULL WHERE id = ?', [$userId]);
            Db::run('DELETE FROM sessions WHERE user_id = ?', [$userId]);
        });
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
