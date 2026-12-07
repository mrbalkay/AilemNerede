<?php
declare(strict_types=1);

namespace AilemNerede\Controllers;

use AilemNerede\Core\Auth;
use AilemNerede\Core\Db;
use AilemNerede\Core\Dil;
use AilemNerede\Core\HttpException;
use AilemNerede\Core\RateLimiter;
use AilemNerede\Core\Request;
use AilemNerede\Core\Response;
use AilemNerede\Core\V;
use AilemNerede\Services\Accounts;
use AilemNerede\Services\Circles;
use AilemNerede\Services\Mailer;

final class AuthController
{
    /** Aydınlatma metni / rıza metni sürümü. Metin değişince artırın. */
    public const CONSENT_VERSION = '2026-12-v3';

    private const COLORS = ['#0E7C7B', '#F2724B', '#6C5CE7', '#E84393', '#00A8E8', '#F5A623', '#27AE60', '#8E44AD'];

    public static function register(Request $req): Response
    {
        RateLimiter::hit('register:' . $req->ip, 10, 3600);
        $b = $req->body;
        $name = V::str($b, 'name', 1, 60);
        $email = V::email($b);
        $password = (string) V::str($b, 'password', 8, 128);
        // 13 yaşından küçükler kendi hesabını açamaz: yalnızca 'adult' (18+) ve 'minor' (13-17).
        // 'child' açık bir iletiyle, diğer bilinmeyen değerler genel doğrulama hatasıyla reddedilir.
        if (($b['age_group'] ?? null) === 'child') {
            throw HttpException::badRequest(Dil::t('13 yaşından küçükler hesap açamaz.', 'Children under 13 cannot create an account.'), ['field' => 'age_group', 'allowed' => ['adult', 'minor']]);
        }
        $ageGroup = V::oneOf($b, 'age_group', ['adult', 'minor'], 'adult');

        $consents = is_array($b['consents'] ?? null) ? $b['consents'] : [];
        if (($consents['kvkk_notice'] ?? false) !== true) {
            throw HttpException::badRequest(Dil::t('KVKK aydınlatma metnini okuduğunuzu onaylamalısınız.', 'Please confirm that you have read the privacy notice.'), ['field' => 'consents.kvkk_notice']);
        }
        if (($consents['location'] ?? false) !== true) {
            throw HttpException::badRequest(Dil::t('Konum verilerinizin çemberinizle paylaşılmasına açık rıza vermelisiniz.', 'Please give your explicit consent to sharing your location with your circle.'), ['field' => 'consents.location']);
        }
        // 13-17: en az 13 yaşında olduğunu açıkça onaylamalı (eski sürümler bu alanı göndermez)
        if ($ageGroup === 'minor' && ($consents['age_13_plus'] ?? false) !== true) {
            throw HttpException::badRequest(Dil::t('13 yaşından küçükler hesap açamaz.', 'Children under 13 cannot create an account.'), ['field' => 'age_group']);
        }
        if ($ageGroup === 'minor' && ($consents['guardian'] ?? false) !== true) {
            throw HttpException::badRequest(Dil::t('18 yaşından küçükler için veli/vasi onayı gereklidir.', 'Users under 18 need the consent of a parent or guardian.'), ['field' => 'consents.guardian']);
        }

        if (Db::value('SELECT 1 FROM users WHERE email = ?', [$email])) {
            throw HttpException::conflict('email_taken', Dil::t('Bu e-posta adresiyle zaten bir hesap var.', 'An account with this email address already exists.'));
        }

        [$userId, $token] = Db::transaction(static function () use ($name, $email, $password, $ageGroup, $consents, $req, $b) {
            $userId = Db::insert('users', [
                'email' => $email,
                'password_hash' => password_hash($password, PASSWORD_DEFAULT),
                'name' => $name,
                'avatar_color' => self::COLORS[random_int(0, count(self::COLORS) - 1)],
                'age_group' => $ageGroup,
            ]);
            // Ayrı yazılır: migration eksikse (sütun yok) kayıt yine de tamamlanır
            Accounts::setLang($userId, Dil::kod());
            foreach (['kvkk_notice', 'location', 'guardian', 'age_13_plus', 'push_abroad', 'trip_summary'] as $type) {
                if (array_key_exists($type, $consents)) {
                    Db::insert('consents', [
                        'user_id' => $userId,
                        'type' => $type,
                        'version' => self::CONSENT_VERSION,
                        'granted' => $consents[$type] === true ? 1 : 0,
                        'ip' => $req->ip,
                    ]);
                }
            }
            $deviceId = self::upsertDevice($userId, is_array($b['device'] ?? null) ? $b['device'] : null);
            return [$userId, Auth::issue($userId, $deviceId)];
        });

        return new Response(['token' => $token, 'user' => self::userOut(self::loadUser($userId))], 201);
    }

    public static function login(Request $req): Response
    {
        $b = $req->body;
        $email = V::email($b);
        $password = (string) V::str($b, 'password', 1, 128);
        RateLimiter::hit('login:' . $req->ip, 30, 900);
        RateLimiter::hit('login:' . $email, 10, 900);

        $user = Db::one('SELECT * FROM users WHERE email = ?', [$email]);
        if ($user === null || !password_verify($password, (string) $user['password_hash'])) {
            throw new HttpException(401, 'invalid_credentials', Dil::t('E-posta veya şifre hatalı.', 'Incorrect email or password.'));
        }
        if ($user['suspended_at'] !== null) {
            throw HttpException::suspended();
        }
        if (password_needs_rehash((string) $user['password_hash'], PASSWORD_DEFAULT)) {
            Db::run('UPDATE users SET password_hash = ? WHERE id = ?', [password_hash($password, PASSWORD_DEFAULT), $user['id']]);
        }
        // Giriş yapılan uygulamanın dili: bildirimler ve e-postalar bu dilde gider
        if (($user['lang'] ?? null) !== Dil::kod()) {
            if (Accounts::setLang((int) $user['id'], Dil::kod())) {
                $user['lang'] = Dil::kod();
            }
        }
        $deviceId = self::upsertDevice((int) $user['id'], is_array($b['device'] ?? null) ? $b['device'] : null);
        $token = Auth::issue((int) $user['id'], $deviceId);
        return new Response(['token' => $token, 'user' => self::userOut($user)]);
    }

    public static function logout(Request $req): Response
    {
        $sid = Auth::sessionId();
        $did = Auth::deviceId();
        if ($did !== null) {
            // Bu cihaz artık bildirim almasın
            Db::run('UPDATE devices SET push_token = NULL WHERE id = ?', [$did]);
        }
        Db::run('DELETE FROM sessions WHERE id = ?', [$sid]);
        return new Response([], 204);
    }

    public static function forgot(Request $req): Response
    {
        $email = V::email($req->body);
        RateLimiter::hit('forgot:' . $req->ip, 10, 3600);
        RateLimiter::hit('forgot:' . $email, 3, 3600);
        // SELECT *: lang sütunu henüz yoksa (migration eksik) sorgu yine çalışır, dil Türkçe sayılır
        $user = Db::one('SELECT * FROM users WHERE email = ?', [$email]);
        if ($user !== null) {
            $code = str_pad((string) random_int(0, 999999), 6, '0', STR_PAD_LEFT);
            Db::run('UPDATE password_resets SET used_at = UTC_TIMESTAMP() WHERE user_id = ? AND used_at IS NULL', [$user['id']]);
            Db::insert('password_resets', [
                'user_id' => $user['id'],
                'code_hash' => hash('sha256', $code),
                'expires_at' => gmdate('Y-m-d H:i:s', time() + 1800),
            ]);
            // E-posta, isteği yapan cihazın değil hesabın kayıtlı dilinde gider
            $lang = Dil::gecerli($user['lang'] ?? null);
            Mailer::send(
                $email,
                Dil::t('Ailem Nerede? şifre sıfırlama kodunuz', 'Your Ailem Nerede? password reset code', $lang),
                Dil::t(
                    "Merhaba {$user['name']},\n\nŞifre sıfırlama kodunuz: $code\n\nKod 30 dakika geçerlidir. Bu isteği siz yapmadıysanız bu e-postayı yok sayabilirsiniz.\n\nAilem Nerede?",
                    "Hi {$user['name']},\n\nYour password reset code: $code\n\nThe code is valid for 30 minutes. If you didn't request this, you can safely ignore this email.\n\nAilem Nerede?",
                    $lang
                )
            );
        }
        // Hesabın var olup olmadığını açığa vurmamak için her durumda aynı yanıt
        return new Response(['ok' => true]);
    }

    public static function reset(Request $req): Response
    {
        $b = $req->body;
        $email = V::email($b);
        $code = (string) V::str($b, 'code', 6, 6);
        $password = (string) V::str($b, 'password', 8, 128);
        RateLimiter::hit('reset:' . $req->ip, 20, 3600);

        $row = Db::one(
            'SELECT pr.* FROM password_resets pr JOIN users u ON u.id = pr.user_id
              WHERE u.email = ? AND pr.used_at IS NULL AND pr.expires_at > UTC_TIMESTAMP()
              ORDER BY pr.id DESC LIMIT 1',
            [$email]
        );
        if ($row === null || (int) $row['attempts'] >= 5) {
            throw HttpException::badRequest(Dil::t('Kod geçersiz veya süresi dolmuş.', 'The code is invalid or has expired.'));
        }
        if (!hash_equals((string) $row['code_hash'], hash('sha256', $code))) {
            Db::run('UPDATE password_resets SET attempts = attempts + 1 WHERE id = ?', [$row['id']]);
            throw HttpException::badRequest(Dil::t('Kod geçersiz veya süresi dolmuş.', 'The code is invalid or has expired.'));
        }
        Db::transaction(static function () use ($row, $password) {
            Db::run('UPDATE users SET password_hash = ? WHERE id = ?', [password_hash($password, PASSWORD_DEFAULT), $row['user_id']]);
            Db::run('UPDATE password_resets SET used_at = UTC_TIMESTAMP() WHERE id = ?', [$row['id']]);
            // Tüm oturumları kapat
            Db::run('DELETE FROM sessions WHERE user_id = ?', [$row['user_id']]);
        });
        return new Response(['ok' => true]);
    }

    public static function me(Request $req): Response
    {
        $u = self::loadUser(Auth::id());
        return new Response([
            'user' => self::userOut($u),
            'consents' => [
                'push_abroad' => self::hasConsent(Auth::id(), 'push_abroad'),
                // null: hiç sorulmamış (eski hesaplar); uygulama bir kez sorar
                'trip_summary' => self::consentState(Auth::id(), 'trip_summary'),
            ],
            'circles' => array_map(static fn ($c) => [
                'id' => (int) $c['id'],
                'name' => $c['name'],
                'role' => $c['role'],
                'sharing_enabled' => (bool) $c['sharing_enabled'],
                'member_count' => (int) $c['member_count'],
            ], Circles::ofUser(Auth::id())),
        ]);
    }

    public static function updateMe(Request $req): Response
    {
        $b = $req->body;
        $fields = [];
        if (array_key_exists('name', $b)) {
            $fields['name'] = V::str($b, 'name', 1, 60);
        }
        if (array_key_exists('avatar_color', $b)) {
            $fields['avatar_color'] = V::color($b['avatar_color']);
        }
        if (array_key_exists('password', $b)) {
            $current = (string) V::str($b, 'current_password', 1, 128);
            $hash = (string) Db::value('SELECT password_hash FROM users WHERE id = ?', [Auth::id()]);
            if (!password_verify($current, $hash)) {
                throw new HttpException(400, 'invalid_credentials', Dil::t('Mevcut şifre hatalı.', 'Your current password is incorrect.'));
            }
            $fields['password_hash'] = password_hash((string) V::str($b, 'password', 8, 128), PASSWORD_DEFAULT);
        }
        if ($fields !== []) {
            $set = implode(', ', array_map(static fn ($k) => "$k = ?", array_keys($fields)));
            Db::run("UPDATE users SET $set WHERE id = ?", [...array_values($fields), Auth::id()]);
        }
        return new Response(['user' => self::userOut(self::loadUser(Auth::id()))]);
    }

    /**
     * Hesabı ve tüm kişisel verileri kalıcı olarak siler (KVKK m.7, App Store 5.1.1(v), Google Play).
     * Şifre doğrulaması istenir.
     */
    public static function deleteMe(Request $req): Response
    {
        $password = (string) V::str($req->body, 'password', 1, 128);
        $userId = Auth::id();
        $hash = (string) Db::value('SELECT password_hash FROM users WHERE id = ?', [$userId]);
        if (!password_verify($password, $hash)) {
            throw new HttpException(400, 'invalid_credentials', Dil::t('Şifre hatalı.', 'Incorrect password.'));
        }
        Accounts::delete($userId);
        return new Response([], 204);
    }

    /** KVKK m.11: kişisel verilere erişim hakkı — makine okunabilir dışa aktarım */
    public static function export(Request $req): Response
    {
        $uid = Auth::id();
        RateLimiter::hit('export:' . $uid, 5, 3600);
        $u = self::loadUser($uid);
        return new Response([
            'generated_at' => gmdate('c'),
            'user' => self::userOut($u),
            'consents' => Db::all('SELECT type, version, granted, ip, created_at FROM consents WHERE user_id = ?', [$uid]),
            'devices' => Db::all('SELECT platform, app_version, model, created_at, last_seen_at FROM devices WHERE user_id = ?', [$uid]),
            'circles' => Circles::ofUser($uid),
            'locations' => Db::all(
                'SELECT lat, lng, accuracy, speed, battery, charging, recorded_at FROM locations WHERE user_id = ? ORDER BY recorded_at',
                [$uid]
            ),
            'events' => Db::all('SELECT circle_id, type, data, created_at FROM events WHERE actor_id = ? ORDER BY id', [$uid]),
            'sos_alerts' => Db::all('SELECT lat, lng, message, status, created_at, resolved_at FROM sos_alerts WHERE user_id = ?', [$uid]),
            'trips' => Db::all(
                'SELECT started_at, ended_at, start_lat, start_lng, end_lat, end_lng, distance_m, max_speed_kmh, avg_speed_kmh FROM trips WHERE user_id = ? ORDER BY started_at',
                [$uid]
            ),
        ]);
    }

    /**
     * İsteğe bağlı rızaların güncellenmesi; istekte en az biri bulunmalıdır.
     * push_abroad: bildirimlerin Firebase (Google, ABD) üzerinden iletilmesi için yurt dışına aktarım
     * rızası (KVKK m.9). Geri alınırsa tüm cihaz bildirim jetonları silinir.
     * trip_summary: biten yolculukların özetinin (mesafe, süre, hız) çemberlerle paylaşılması. Geri
     * alınırsa saklanan yolculuklar, yarım yolculuk durumu ve akıştaki özetler silinir.
     */
    public static function updateConsents(Request $req): Response
    {
        $uid = Auth::id();
        $b = $req->body;
        $types = array_values(array_filter(['push_abroad', 'trip_summary'], static fn ($t) => array_key_exists($t, $b)));
        if ($types === []) {
            throw HttpException::badRequest(Dil::t("'push_abroad' ya da 'trip_summary' alanı zorunludur.", "'push_abroad' or 'trip_summary' is required."));
        }
        $out = [];
        foreach ($types as $type) {
            $out[$type] = V::bool($b, $type);
        }
        Db::transaction(static function () use ($uid, $out, $req): void {
            // Konum yüklemesiyle aynı kilit (LocationController::upload): yarışta yolculuk yeniden oluşmasın
            Db::one('SELECT id FROM users WHERE id = ? FOR UPDATE', [$uid]);
            foreach ($out as $type => $granted) {
                Db::insert('consents', [
                    'user_id' => $uid,
                    'type' => $type,
                    'version' => self::CONSENT_VERSION,
                    'granted' => $granted ? 1 : 0,
                    'ip' => $req->ip,
                ]);
            }
            if (($out['push_abroad'] ?? true) === false) {
                Db::run('UPDATE devices SET push_token = NULL WHERE user_id = ?', [$uid]);
            }
            if (array_key_exists('trip_summary', $out)) {
                // Verilirken de silinir: rızadan önce başlamış yarım yolculuk özetlenmez
                Db::run('DELETE FROM trip_progress WHERE user_id = ?', [$uid]);
            }
            if (($out['trip_summary'] ?? true) === false) {
                Db::run('DELETE FROM trips WHERE user_id = ?', [$uid]);
                Db::run("DELETE FROM events WHERE actor_id = ? AND type = 'trip_completed'", [$uid]);
            }
        });
        return new Response(['consents' => [
            'push_abroad' => array_key_exists('push_abroad', $out) ? $out['push_abroad'] : self::hasConsent($uid, 'push_abroad'),
            'trip_summary' => array_key_exists('trip_summary', $out) ? $out['trip_summary'] : self::consentState($uid, 'trip_summary'),
        ]]);
    }

    /** Son kararı: true/false, hiç sorulmamışsa null */
    public static function consentState(int $userId, string $type): ?bool
    {
        $v = Db::value(
            'SELECT granted FROM consents WHERE user_id = ? AND type = ? ORDER BY id DESC LIMIT 1',
            [$userId, $type]
        );
        return $v === null ? null : (bool) $v;
    }

    public static function hasConsent(int $userId, string $type): bool
    {
        return (bool) Db::value(
            'SELECT granted FROM consents WHERE user_id = ? AND type = ? ORDER BY id DESC LIMIT 1',
            [$userId, $type]
        );
    }

    public static function registerDevice(Request $req): Response
    {
        $b = $req->body;
        $deviceId = self::upsertDevice(Auth::id(), $b);
        if ($deviceId !== null && Auth::sessionId() !== null) {
            Db::run('UPDATE sessions SET device_id = ? WHERE id = ?', [$deviceId, Auth::sessionId()]);
        }
        return new Response(['ok' => true, 'device_id' => $deviceId]);
    }

    /** @param array<string,mixed>|null $d */
    private static function upsertDevice(int $userId, ?array $d): ?int
    {
        if ($d === null) {
            return null;
        }
        $installId = V::str($d, 'install_id', 36, 36);
        if (!preg_match('/^[0-9a-fA-F-]{36}$/', (string) $installId)) {
            throw HttpException::badRequest(Dil::t('install_id UUID olmalıdır.', 'install_id must be a UUID.'));
        }
        $platform = V::oneOf($d, 'platform', ['android', 'ios', 'web']);
        $pushToken = V::str($d, 'push_token', 10, 512, false);
        if ($pushToken !== null && !preg_match('/^[\x21-\x7E]+$/', $pushToken)) {
            throw HttpException::badRequest(Dil::t('push_token geçersiz.', 'push_token is invalid.'));
        }
        if ($pushToken !== null && !self::hasConsent($userId, 'push_abroad')) {
            $pushToken = null; // yurt dışı aktarım rızası yoksa bildirim jetonu saklanmaz
        }
        $appVersion = V::str($d, 'app_version', 1, 20, false);
        $model = V::str($d, 'model', 1, 80, false);

        if ($pushToken !== null) {
            // Aynı jeton başka bir hesapta kalmışsa (cihazda hesap değişimi) temizle
            Db::run('UPDATE devices SET push_token = NULL WHERE push_token = ? AND NOT (user_id = ? AND install_id = ?)', [$pushToken, $userId, $installId]);
        }
        Db::run(
            'INSERT INTO devices (user_id, install_id, platform, push_token, app_version, model)
             VALUES (?, ?, ?, ?, ?, ?)
             ON DUPLICATE KEY UPDATE platform = VALUES(platform),
                push_token = COALESCE(VALUES(push_token), push_token),
                app_version = COALESCE(VALUES(app_version), app_version),
                model = COALESCE(VALUES(model), model),
                last_seen_at = UTC_TIMESTAMP()',
            [$userId, $installId, $platform, $pushToken, $appVersion, $model]
        );
        return (int) Db::value('SELECT id FROM devices WHERE user_id = ? AND install_id = ?', [$userId, $installId]);
    }

    /** @return array<string,mixed> */
    private static function loadUser(int $id): array
    {
        $u = Db::one('SELECT * FROM users WHERE id = ?', [$id]);
        if ($u === null) {
            throw HttpException::unauthorized();
        }
        return $u;
    }

    /** @param array<string,mixed> $u @return array<string,mixed> */
    public static function userOut(array $u): array
    {
        return [
            'id' => (int) $u['id'],
            'name' => $u['name'],
            'email' => $u['email'],
            'avatar_color' => $u['avatar_color'],
            'age_group' => $u['age_group'],
            'lang' => Dil::gecerli($u['lang'] ?? null),
            'created_at' => Circles::iso((string) $u['created_at']),
        ];
    }
}
