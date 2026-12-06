<?php
declare(strict_types=1);

namespace AilemNerede\Admin;

use AilemNerede\Core\Config;
use AilemNerede\Core\Db;
use AilemNerede\Core\RateLimiter;
use AilemNerede\Site\Router;

/**
 * Yönetici oturumu: sunucu tarafında saklanan opak jeton (__Host-an_yonetim), 12 saat hareketsizlikte biter.
 * Her POST CSRF jetonu ister. admin.allowed_ips doluysa diğer adreslere 404.
 */
final class AdminAuth
{
    public const COOKIE = '__Host-an_yonetim';
    private const LOGIN_COOKIE = '__Host-an_giris';
    private const IDLE_SECONDS = 43200;

    /** @var array<string,mixed>|null */
    private static ?array $admin = null;
    private static ?int $sessionId = null;
    private static string $csrf = '';

    /** Son başarısız girişin nedeni: 'sifre' | 'kod' */
    public static string $lastError = '';

    public static function ip(): string
    {
        return (string) ($_SERVER['REMOTE_ADDR'] ?? '');
    }

    /** İzinli IP listesi doluysa ve istek dışından geliyorsa 404 */
    public static function guardIp(): void
    {
        $list = array_values(array_filter((array) Config::get('admin.allowed_ips', []), 'is_string'));
        if ($list !== [] && !IpList::contains($list, self::ip())) {
            Router::notFound();
            throw new Halt();
        }
    }

    /** @return array<string,mixed>|null oturum açmış yönetici */
    public static function current(): ?array
    {
        if (self::$admin !== null) {
            return self::$admin;
        }
        $token = (string) ($_COOKIE[self::COOKIE] ?? '');
        if ($token === '' || strlen($token) > 128) {
            return null;
        }
        $row = Db::one(
            'SELECT s.id AS sid, s.csrf, a.id, a.username, a.totp_secret IS NOT NULL AS totp, a.last_login_at
               FROM admin_sessions s JOIN admin_users a ON a.id = s.admin_id
              WHERE s.token_hash = ? AND s.expires_at > UTC_TIMESTAMP() AND a.disabled = 0',
            [hash('sha256', $token)]
        );
        if ($row === null) {
            return null;
        }
        Db::run(
            'UPDATE admin_sessions SET last_used_at = UTC_TIMESTAMP(), expires_at = UTC_TIMESTAMP() + INTERVAL ' . self::IDLE_SECONDS . ' SECOND WHERE id = ?',
            [$row['sid']]
        );
        self::$sessionId = (int) $row['sid'];
        self::$csrf = (string) $row['csrf'];
        unset($row['sid'], $row['csrf']);
        $row['id'] = (int) $row['id'];
        $row['totp'] = (bool) $row['totp'];
        return self::$admin = $row;
    }

    /** @return array<string,mixed> */
    public static function require(): array
    {
        $admin = self::current();
        if ($admin === null) {
            header('Location: /yonetim/giris', true, 302);
            throw new Halt();
        }
        return $admin;
    }

    /** Yanlış bilgide false; hız sınırı aşılırsa HttpException (429). */
    public static function login(string $user, string $pass, ?string $totp): bool
    {
        $user = strtolower(trim($user));
        RateLimiter::hit('admin-login-ip:' . self::ip(), 10, 900, true);
        RateLimiter::hit('admin-login-user:' . $user, 5, 900, true);

        $row = Db::one('SELECT id, username, password_hash, totp_secret, totp_last_counter FROM admin_users WHERE username = ? AND disabled = 0', [$user]);
        // Kullanıcı yoksa da aynı sürede yanıt ver
        $hash = $row['password_hash'] ?? '$2y$10$hsVPlKK62Hu5BW6NEslJi..ekmwaJcPKarIDKHYkTKMXxuNVcb5lC';
        if (!password_verify($pass, (string) $hash) || $row === null) {
            self::$lastError = 'sifre';
            self::audit('giris.basarisiz', $user);
            return false;
        }
        if ($row['totp_secret'] !== null) {
            $counter = Totp::match((string) $row['totp_secret'], (string) $totp);
            // Aynı kod (ya da daha eskisi) ikinci kez kabul edilmez. Denetim ve kayıt tek koşullu
            // UPDATE'tir: aynı anda gelen iki istekten yalnızca biri sayacı ilerletebilir.
            if ($counter === null || Db::run(
                'UPDATE admin_users SET totp_last_counter = ? WHERE id = ? AND (totp_last_counter IS NULL OR totp_last_counter < ?)',
                [$counter, $row['id'], $counter]
            )->rowCount() !== 1) {
                self::$lastError = 'kod';
                self::audit('giris.basarisiz', $user, ['neden' => 'kod']);
                return false;
            }
        }
        // Başarılı giriş kullanıcı adının deneme hakkını tüketmez
        RateLimiter::reset('admin-login-user:' . $user, 900);
        if (password_needs_rehash((string) $row['password_hash'], PASSWORD_DEFAULT)) {
            Db::run('UPDATE admin_users SET password_hash = ? WHERE id = ?', [self::hashPassword($pass), $row['id']]);
        }

        $token = bin2hex(random_bytes(32));
        Db::run('DELETE FROM admin_sessions WHERE admin_id = ? AND expires_at < UTC_TIMESTAMP()', [$row['id']]);
        $sid = Db::insert('admin_sessions', [
            'admin_id' => $row['id'],
            'token_hash' => hash('sha256', $token),
            'csrf' => bin2hex(random_bytes(32)),
            'expires_at' => gmdate('Y-m-d H:i:s', time() + self::IDLE_SECONDS),
        ]);
        Db::run('UPDATE admin_users SET last_login_at = UTC_TIMESTAMP() WHERE id = ?', [$row['id']]);
        self::setCookie(self::COOKIE, $token);
        self::setCookie(self::LOGIN_COOKIE, '', true);
        self::$admin = ['id' => (int) $row['id'], 'username' => (string) $row['username'], 'totp' => $row['totp_secret'] !== null];
        self::$sessionId = $sid;
        self::audit('giris', (string) $row['username']);
        return true;
    }

    public static function logout(): void
    {
        if (self::current() !== null) {
            self::audit('cikis', (string) self::$admin['username']);
            Db::run('DELETE FROM admin_sessions WHERE id = ?', [self::$sessionId]);
        }
        self::setCookie(self::COOKIE, '', true);
        self::$admin = null;
        self::$sessionId = null;
    }

    /** Bu yöneticinin şu anki dışındaki tüm oturumlarını kapatır (şifre değişince, 2FA açılınca). */
    public static function endOtherSessions(int $adminId): void
    {
        Db::run('DELETE FROM admin_sessions WHERE admin_id = ? AND id <> ?', [$adminId, (int) self::$sessionId]);
    }

    public static function csrf(): string
    {
        self::current();
        return self::$csrf;
    }

    /** Oturumlu POST isteklerinde CSRF jetonu; geçersizse 400 */
    public static function checkCsrf(): void
    {
        $given = (string) ($_POST['csrf'] ?? '');
        if (self::csrf() === '' || !hash_equals(self::csrf(), $given)) {
            View::message('Oturum doğrulanamadı', 'Form süresi dolmuş olabilir. Sayfayı yenileyip tekrar deneyin.', 400);
            throw new Halt();
        }
    }

    /** Giriş formu için oturum öncesi CSRF (çift gönderimli çerez) */
    public static function loginCsrf(): string
    {
        $t = (string) ($_COOKIE[self::LOGIN_COOKIE] ?? '');
        if (!preg_match('/^[a-f0-9]{64}$/', $t)) {
            $t = bin2hex(random_bytes(32));
            self::setCookie(self::LOGIN_COOKIE, $t);
            $_COOKIE[self::LOGIN_COOKIE] = $t;
        }
        return $t;
    }

    public static function checkLoginCsrf(): void
    {
        $c = (string) ($_COOKIE[self::LOGIN_COOKIE] ?? '');
        if ($c === '' || !hash_equals($c, (string) ($_POST['csrf'] ?? ''))) {
            View::message('Oturum doğrulanamadı', 'Giriş formunun süresi dolmuş olabilir. Sayfayı yenileyip tekrar deneyin.', 400);
            throw new Halt();
        }
    }

    /** @param array<string,mixed> $details */
    public static function audit(string $action, ?string $target, array $details = []): void
    {
        Db::insert('admin_audit', [
            'admin_id' => self::$admin['id'] ?? null,
            'action' => substr($action, 0, 60),
            'target' => $target !== null ? mb_substr($target, 0, 120) : null,
            'details' => $details === [] ? null : json_encode($details, JSON_UNESCAPED_UNICODE),
            'ip' => substr(self::ip(), 0, 45),
        ]);
    }

    public static function hashPassword(string $password): string
    {
        return password_hash($password, PASSWORD_DEFAULT);
    }

    private static function setCookie(string $name, string $value, bool $expire = false): void
    {
        setcookie($name, $value, [
            'expires' => $expire ? 1 : 0,
            'path' => '/',
            'secure' => true,
            'httponly' => true,
            'samesite' => 'Strict',
        ]);
    }
}
