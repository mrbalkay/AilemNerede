<?php
declare(strict_types=1);

namespace AilemNerede\Core;

/**
 * Opak oturum jetonları. İstemci yalnızca jetonu, sunucu ise SHA-256 özetini tutar.
 * Jeton süresi her kullanımda uzar (kayan süre); çıkış ve hesap silmede anında iptal edilir.
 */
final class Auth
{
    /** @var array<string,mixed>|null */
    private static ?array $user = null;
    private static ?int $sessionId = null;
    private static ?int $deviceId = null;

    public static function issue(int $userId, ?int $deviceId): string
    {
        $token = rtrim(strtr(base64_encode(random_bytes(32)), '+/', '-_'), '=');
        $days = (int) Config::get('retention.session_days', 180);
        Db::insert('sessions', [
            'user_id' => $userId,
            'device_id' => $deviceId,
            'token_hash' => hash('sha256', $token),
            'expires_at' => gmdate('Y-m-d H:i:s', time() + $days * 86400),
        ]);
        return $token;
    }

    public static function authenticate(Request $req): void
    {
        $token = $req->bearerToken();
        if ($token === null) {
            throw HttpException::unauthorized();
        }
        $row = Db::one(
            'SELECT s.id AS session_id, s.device_id, s.last_used_at, u.*
               FROM sessions s JOIN users u ON u.id = s.user_id
              WHERE s.token_hash = ? AND s.expires_at > UTC_TIMESTAMP()',
            [hash('sha256', $token)]
        );
        if ($row === null) {
            throw HttpException::unauthorized(Dil::t(
                'Oturumunuzun süresi doldu. Lütfen tekrar giriş yapın.',
                'Your session has expired. Please sign in again.'
            ));
        }
        if ($row['suspended_at'] !== null) {
            throw HttpException::suspended();
        }
        self::$sessionId = (int) $row['session_id'];
        self::$deviceId = $row['device_id'] !== null ? (int) $row['device_id'] : null;
        unset($row['session_id'], $row['device_id'], $row['password_hash']);

        // Dil: istemci dilini açıkça bildirdiyse ve kayıtlıdan farklıysa güncelle (bildirimler alıcının
        // dilinde gider). Başlık göndermeyen eski sürümler kayıtlı dili değiştirmez.
        if (Dil::acik() && Dil::kod() !== ($row['lang'] ?? null)) {
            if (\AilemNerede\Services\Accounts::setLang((int) $row['id'], Dil::kod())) {
                $row['lang'] = Dil::kod();
            }
        }
        self::$user = $row;

        // Günlük aktiflik (DAU/WAU/MAU): günde en fazla bir satır, konum içermez
        Db::run('INSERT IGNORE INTO user_activity_days (user_id, day) VALUES (?, ?)', [(int) $row['id'], \AilemNerede\Services\Visits::today()]);

        // Kayan süre: en fazla 10 dakikada bir güncelle
        if (strtotime((string) $row['last_used_at'] . ' UTC') < time() - 600) {
            $days = (int) Config::get('retention.session_days', 180);
            Db::run(
                'UPDATE sessions SET last_used_at = UTC_TIMESTAMP(), expires_at = ? WHERE id = ?',
                [gmdate('Y-m-d H:i:s', time() + $days * 86400), self::$sessionId]
            );
            if (self::$deviceId !== null) {
                Db::run('UPDATE devices SET last_seen_at = UTC_TIMESTAMP() WHERE id = ?', [self::$deviceId]);
            }
        }
    }

    public static function id(): int
    {
        if (self::$user === null) {
            throw HttpException::unauthorized();
        }
        return (int) self::$user['id'];
    }

    /** @return array<string,mixed> */
    public static function user(): array
    {
        if (self::$user === null) {
            throw HttpException::unauthorized();
        }
        return self::$user;
    }

    public static function sessionId(): ?int
    {
        return self::$sessionId;
    }

    public static function deviceId(): ?int
    {
        return self::$deviceId;
    }

    public static function reset(): void
    {
        self::$user = null;
        self::$sessionId = null;
        self::$deviceId = null;
    }
}
