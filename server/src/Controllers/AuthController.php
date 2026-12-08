<?php
declare(strict_types=1);

namespace AilemNerede\Controllers;

use AilemNerede\Core\Auth;
use AilemNerede\Core\Config;
use AilemNerede\Core\Db;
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
    public const CONSENT_VERSION = '2026-12-v2';

    /**
     * Yolculuk rızası metninin sürümü. v3: anlık hız ve gidiş yönü de kapsanır. Eski sürümde "evet"
     * diyenlere uygulama yeni metni bir kez sorar (/me'de trip_summary null döner); yanıtlayana kadar
     * hızları gizlidir, yolculuk özetleri eski rızayla sürer.
     */
    public const TRIP_CONSENT_VERSION = '2026-12-v3';

    /**
     * Gizlilik politikası, aydınlatma metni ve koşullar sayfalarında görünen metin sürümü.
     * Rıza kayıtlarının sürümünden ayrıdır: CONSENT_VERSION yükselirse eski uygulamaların
     * yolculuk rızası yeni sürüm sayılırdı (bkz. tripVersion).
     */
    public const TEXT_VERSION = '2026-12-v3';

    /**
     * Yolculuk rızasının kaydedilecek sürümü: yalnızca istemci güncel metni gösterdiğini
     * (trip_summary_version) bildirirse güncel sürüm. Eski uygulama eski metni gösterip "evet"
     * derse eski sürüm yazılır; hız gizli kalır ve yeni sürüm metni yine sorulur.
     */
    private static function tripVersion(array $kaynak): string
    {
        return ($kaynak['trip_summary_version'] ?? null) === self::TRIP_CONSENT_VERSION ? self::TRIP_CONSENT_VERSION : self::CONSENT_VERSION;
    }

    private const COLORS = ['#0E7C7B', '#F2724B', '#6C5CE7', '#E84393', '#00A8E8', '#F5A623', '#27AE60', '#8E44AD'];

    public static function register(Request $req): Response
    {
        RateLimiter::hit('register:' . $req->ip, 10, 3600);
        $b = $req->body;
        $name = V::str($b, 'name', 1, 60);
        $email = V::email($b);
        $password = (string) V::str($b, 'password', 8, 128);
        $ageGroup = V::oneOf($b, 'age_group', ['adult', 'minor'], 'adult');

        $consents = is_array($b['consents'] ?? null) ? $b['consents'] : [];
        if (($consents['kvkk_notice'] ?? false) !== true) {
            throw HttpException::badRequest('KVKK aydınlatma metnini okuduğunuzu onaylamalısınız.', ['field' => 'consents.kvkk_notice']);
        }
        if (($consents['location'] ?? false) !== true) {
            throw HttpException::badRequest('Konum verilerinizin çemberinizle paylaşılmasına açık rıza vermelisiniz.', ['field' => 'consents.location']);
        }
        if ($ageGroup === 'minor' && ($consents['guardian'] ?? false) !== true) {
            throw HttpException::badRequest('18 yaşından küçükler için veli/vasi onayı gereklidir.', ['field' => 'consents.guardian']);
        }

        if (Db::value('SELECT 1 FROM users WHERE email = ?', [$email])) {
            throw HttpException::conflict('email_taken', 'Bu e-posta adresiyle zaten bir hesap var.');
        }

        [$userId, $token] = Db::transaction(static function () use ($name, $email, $password, $ageGroup, $consents, $req, $b) {
            $userId = Db::insert('users', [
                'email' => $email,
                'password_hash' => password_hash($password, PASSWORD_DEFAULT),
                'name' => $name,
                'avatar_color' => self::COLORS[random_int(0, count(self::COLORS) - 1)],
                'age_group' => $ageGroup,
            ]);
            foreach (['kvkk_notice', 'location', 'guardian', 'push_abroad', 'trip_summary'] as $type) {
                if (array_key_exists($type, $consents)) {
                    Db::insert('consents', [
                        'user_id' => $userId,
                        'type' => $type,
                        'version' => $type === 'trip_summary' ? self::tripVersion($consents) : self::CONSENT_VERSION,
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
            throw new HttpException(401, 'invalid_credentials', 'E-posta veya şifre hatalı.');
        }
        if ($user['suspended_at'] !== null) {
            throw HttpException::suspended();
        }
        if (password_needs_rehash((string) $user['password_hash'], PASSWORD_DEFAULT)) {
            Db::run('UPDATE users SET password_hash = ? WHERE id = ?', [password_hash($password, PASSWORD_DEFAULT), $user['id']]);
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
        $user = Db::one('SELECT id, name FROM users WHERE email = ?', [$email]);
        if ($user !== null) {
            $code = str_pad((string) random_int(0, 999999), 6, '0', STR_PAD_LEFT);
            Db::run('UPDATE password_resets SET used_at = UTC_TIMESTAMP() WHERE user_id = ? AND used_at IS NULL', [$user['id']]);
            Db::insert('password_resets', [
                'user_id' => $user['id'],
                'code_hash' => hash('sha256', $code),
                'expires_at' => gmdate('Y-m-d H:i:s', time() + 1800),
            ]);
            Mailer::send(
                $email,
                'Ailem Nerede? şifre sıfırlama kodunuz',
                "Merhaba {$user['name']},\n\nŞifre sıfırlama kodunuz: $code\n\nKod 30 dakika geçerlidir. Bu isteği siz yapmadıysanız bu e-postayı yok sayabilirsiniz.\n\nAilem Nerede?"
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
            throw HttpException::badRequest('Kod geçersiz veya süresi dolmuş.');
        }
        if (!hash_equals((string) $row['code_hash'], hash('sha256', $code))) {
            Db::run('UPDATE password_resets SET attempts = attempts + 1 WHERE id = ?', [$row['id']]);
            throw HttpException::badRequest('Kod geçersiz veya süresi dolmuş.');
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
        foreach (['notify_battery_low', 'notify_trips'] as $k) {
            if (array_key_exists($k, $b)) {
                $fields[$k] = V::bool($b, $k) ? 1 : 0;
            }
        }
        if (array_key_exists('password', $b)) {
            self::sifreDenemesi(Auth::id());
            $current = (string) V::str($b, 'current_password', 1, 128);
            $hash = (string) Db::value('SELECT password_hash FROM users WHERE id = ?', [Auth::id()]);
            if (!password_verify($current, $hash)) {
                throw new HttpException(400, 'invalid_credentials', 'Mevcut şifre hatalı.');
            }
            $fields['password_hash'] = password_hash((string) V::str($b, 'password', 8, 128), PASSWORD_DEFAULT);
        }
        if ($fields !== []) {
            $uid = Auth::id();
            Db::transaction(static function () use ($fields, $uid) {
                $set = implode(', ', array_map(static fn ($k) => "$k = ?", array_keys($fields)));
                Db::run("UPDATE users SET $set WHERE id = ?", [...array_values($fields), $uid]);
                if (isset($fields['password_hash'])) {
                    // Şifre değişti: bu cihaz dışındaki oturumlar kapanır, o cihazlar bildirim almaz
                    $sid = (int) Auth::sessionId();
                    Db::run(
                        'UPDATE devices d JOIN sessions s ON s.device_id = d.id
                            SET d.push_token = NULL
                          WHERE s.user_id = ? AND s.id <> ?
                            AND d.id NOT IN (SELECT device_id FROM (SELECT device_id FROM sessions WHERE id = ? AND device_id IS NOT NULL) bu)',
                        [$uid, $sid, $sid]
                    );
                    Db::run('DELETE FROM sessions WHERE user_id = ? AND id <> ?', [$uid, $sid]);
                }
            });
        }
        return new Response(['user' => self::userOut(self::loadUser(Auth::id()))]);
    }

    /**
     * E-posta değiştirme 1. adım: yeni adrese 6 haneli kod (15 dk). Adres başka hesaptaysa yanıt
     * aynıdır (hesap varlığı sızmaz); o adrese kod değil bilgi gider, doğrulama genel hatayla biter.
     */
    public static function requestEmailChange(Request $req): Response
    {
        $uid = Auth::id();
        RateLimiter::hit('email-change:' . $uid, 5, 3600);
        RateLimiter::hit('email-change-ip:' . $req->ip, 20, 3600);
        $email = V::email($req->body);
        $current = (string) V::str($req->body, 'current_password', 1, 128);
        $u = self::loadUser($uid);
        if (!password_verify($current, (string) $u['password_hash'])) {
            throw new HttpException(400, 'invalid_credentials', 'Mevcut şifre hatalı.');
        }
        if (strcasecmp($email, (string) $u['email']) === 0) {
            throw HttpException::badRequest('Bu zaten e-posta adresin.', ['field' => 'email']);
        }
        Db::run('UPDATE email_changes SET used_at = UTC_TIMESTAMP() WHERE user_id = ? AND used_at IS NULL', [$uid]);
        $taken = Db::value('SELECT 1 FROM users WHERE email = ?', [$email]) !== null;
        if ($taken) {
            Mailer::send(
                $email,
                'Ailem Nerede? e-posta değişikliği',
                "Merhaba,\n\nBir Ailem Nerede? hesabının e-posta adresini bu adresle değiştirme isteği aldık. Bu adres zaten bir Ailem Nerede? hesabına kayıtlı olduğu için değişiklik yapılmadı.\n\nBu isteği siz yapmadıysanız bu e-postayı yok sayabilirsiniz.\n\nAilem Nerede?"
            );
        } else {
            $code = str_pad((string) random_int(0, 999999), 6, '0', STR_PAD_LEFT);
            Db::insert('email_changes', [
                'user_id' => $uid,
                'new_email' => $email,
                'code_hash' => hash('sha256', $code),
                'expires_at' => gmdate('Y-m-d H:i:s', time() + 900),
            ]);
            Mailer::send(
                $email,
                'Ailem Nerede? e-posta doğrulama kodunuz',
                "Merhaba {$u['name']},\n\nE-posta adresinizi değiştirmek için doğrulama kodunuz: $code\n\nKod 15 dakika geçerlidir. Bu isteği siz yapmadıysanız bu e-postayı yok sayabilirsiniz.\n\nAilem Nerede?"
            );
        }
        return new Response(['ok' => true]);
    }

    /** E-posta değiştirme 2. adım: kodla tamamlanır, eski adrese bilgi gider. */
    public static function verifyEmailChange(Request $req): Response
    {
        $uid = Auth::id();
        RateLimiter::hit('email-verify:' . $req->ip, 20, 3600);
        $code = (string) V::str($req->body, 'code', 6, 6);
        $genel = static fn () => HttpException::badRequest('Kod geçersiz veya süresi dolmuş.');
        $row = Db::one(
            'SELECT * FROM email_changes WHERE user_id = ? AND used_at IS NULL AND expires_at > UTC_TIMESTAMP()
              ORDER BY id DESC LIMIT 1',
            [$uid]
        );
        if ($row === null || (int) $row['attempts'] >= 5) {
            throw $genel();
        }
        if (!hash_equals((string) $row['code_hash'], hash('sha256', $code))) {
            Db::run('UPDATE email_changes SET attempts = attempts + 1 WHERE id = ?', [$row['id']]);
            throw $genel();
        }
        $old = (string) self::loadUser($uid)['email'];
        $new = (string) $row['new_email'];
        try {
            Db::transaction(static function () use ($row, $uid, $new, $genel) {
                Db::run('UPDATE email_changes SET used_at = UTC_TIMESTAMP() WHERE id = ?', [$row['id']]);
                if (Db::value('SELECT 1 FROM users WHERE email = ? AND id <> ?', [$new, $uid]) !== null) {
                    throw $genel(); // bu arada başka hesap almış
                }
                Db::run('UPDATE users SET email = ? WHERE id = ?', [$new, $uid]);
            });
        } catch (\PDOException $e) {
            if ($e->getCode() === '23000') {
                throw $genel(); // eşzamanlı kayıt: benzersiz anahtar
            }
            throw $e;
        }
        Mailer::send(
            $old,
            'Ailem Nerede? e-posta adresiniz değiştirildi',
            "Merhaba,\n\nAilem Nerede? hesabınızın e-posta adresi " . self::maskEmail($new) . " olarak değiştirildi. Bundan sonra giriş için yeni adresinizi kullanın.\n\nBu değişikliği siz yapmadıysanız hemen bizimle iletişime geçin"
                . (($destek = (string) Config::get('legal.contact_email', '')) !== '' ? ": $destek" : '.') . "\n\nAilem Nerede?"
        );
        return new Response(['user' => self::userOut(self::loadUser($uid))]);
    }

    /**
     * Oturum açıkken mevcut şifre denemesi (şifre değiştirme, hesap silme): çalınmış bir jetonla
     * şifre tahmin edilip diğer oturumlar kapatılamasın diye saatte 10 (test ortamında da).
     */
    private static function sifreDenemesi(int $uid): void
    {
        RateLimiter::hit('pw-check:' . $uid, 10, 3600, true);
    }

    /** "mehmet@alan.com" → "m***@alan.com" */
    private static function maskEmail(string $email): string
    {
        $at = strrpos($email, '@');
        return $at === false ? '***' : mb_substr($email, 0, 1) . '***' . substr($email, $at);
    }

    /**
     * Hesabı ve tüm kişisel verileri kalıcı olarak siler (KVKK m.7, App Store 5.1.1(v), Google Play).
     * Şifre doğrulaması istenir.
     */
    public static function deleteMe(Request $req): Response
    {
        $password = (string) V::str($req->body, 'password', 1, 128);
        $userId = Auth::id();
        self::sifreDenemesi($userId);
        $hash = (string) Db::value('SELECT password_hash FROM users WHERE id = ?', [$userId]);
        if (!password_verify($password, $hash)) {
            throw new HttpException(400, 'invalid_credentials', 'Şifre hatalı.');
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
            'photo' => ($foto = Db::value('SELECT data FROM user_photos WHERE user_id = ?', [$uid])) !== null
                ? ['format' => 'jpeg', 'base64' => base64_encode((string) $foto)]
                : null,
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
            throw HttpException::badRequest("'push_abroad' ya da 'trip_summary' alanı zorunludur.");
        }
        $out = [];
        foreach ($types as $type) {
            $out[$type] = V::bool($b, $type);
        }
        $tripVersion = self::tripVersion($b);
        Db::transaction(static function () use ($uid, $out, $req, $tripVersion): void {
            // Konum yüklemesiyle aynı kilit (LocationController::upload): yarışta yolculuk yeniden oluşmasın
            Db::one('SELECT id FROM users WHERE id = ? FOR UPDATE', [$uid]);
            foreach ($out as $type => $granted) {
                Db::insert('consents', [
                    'user_id' => $uid,
                    'type' => $type,
                    'version' => $type === 'trip_summary' ? $tripVersion : self::CONSENT_VERSION,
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
            // Eski metne verilmiş "evet" null döner (yeni metin sorulacak)
            'trip_summary' => self::consentState($uid, 'trip_summary'),
        ]]);
    }

    /**
     * Son kararı: true/false, hiç sorulmamışsa null. Yolculuk rızasında eski metin sürümüne verilmiş
     * "evet" de null sayılır: uygulama güncel metni bir kez sorar.
     */
    public static function consentState(int $userId, string $type): ?bool
    {
        $r = Db::one(
            'SELECT granted, version FROM consents WHERE user_id = ? AND type = ? ORDER BY id DESC LIMIT 1',
            [$userId, $type]
        );
        if ($r === null) {
            return null;
        }
        if ($type === 'trip_summary' && (int) $r['granted'] === 1 && $r['version'] !== self::TRIP_CONSENT_VERSION) {
            return null;
        }
        return (bool) $r['granted'];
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
            throw HttpException::badRequest('install_id UUID olmalıdır.');
        }
        $platform = V::oneOf($d, 'platform', ['android', 'ios', 'web']);
        $pushToken = V::str($d, 'push_token', 10, 512, false);
        if ($pushToken !== null && !preg_match('/^[\x21-\x7E]+$/', $pushToken)) {
            throw HttpException::badRequest('push_token geçersiz.');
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
        $u = Db::one('SELECT u.*, up.version AS photo_version FROM users u LEFT JOIN user_photos up ON up.user_id = u.id WHERE u.id = ?', [$id]);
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
            'photo_version' => isset($u['photo_version']) ? (int) $u['photo_version'] : null,
            'notify_battery_low' => (bool) ($u['notify_battery_low'] ?? true),
            'notify_trips' => (bool) ($u['notify_trips'] ?? true),
            'created_at' => Circles::iso((string) $u['created_at']),
        ];
    }
}
