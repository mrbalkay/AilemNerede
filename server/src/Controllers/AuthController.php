<?php
declare(strict_types=1);

namespace AilemNerede\Controllers;

use AilemNerede\Core\Auth;
use AilemNerede\Core\Config;
use AilemNerede\Core\Db;
use AilemNerede\Core\Dil;
use AilemNerede\Core\HttpException;
use AilemNerede\Core\RateLimiter;
use AilemNerede\Core\Request;
use AilemNerede\Core\Response;
use AilemNerede\Core\V;
use AilemNerede\Services\Accounts;
use AilemNerede\Services\Circles;
use AilemNerede\Services\Kaza;
use AilemNerede\Services\Mailer;
use AilemNerede\Services\Push;

final class AuthController
{
    /** Aydınlatma metni / rıza metni sürümü. Metin değişince artırın. */
    public const CONSENT_VERSION = '2026-12-v3';

    /**
     * Yolculuk rızası metninin sürümü. v4: anlık hız ve gidiş yönü de kapsanır (v3 ve öncesi yalnızca
     * yolculuk özeti; v3, iki dilli sürümde bütün rızaların sürümüdür). Eski sürümde "evet"
     * diyenlere uygulama yeni metni bir kez sorar (/me'de trip_summary null döner); yanıtlayana kadar
     * hızları gizlidir, yolculuk özetleri eski rızayla sürer.
     */
    public const TRIP_CONSENT_VERSION = '2026-12-v4';

    /**
     * Kaza algılama rızası metninin sürümü (yolculuk rızasından bağımsız). Yalnızca bu sürüme verilmiş
     * "evet" kaza bildirimini açar; metin değişirse uygulamadaki sürümle birlikte yükseltilir.
     */
    public const CRASH_CONSENT_VERSION = '2026-12-v1';

    /**
     * Küçük güncelleme rızası (ota_abroad) metninin sürümü: uygulamanın hata düzeltmelerini almak için
     * Shorebird'e (ABD) sorması, yani yurt dışına aktarım (KVKK m.9, açık rıza m.5/1). Ayrı ve isteğe
     * bağlıdır, varsayılan kapalıdır; uygulama yalnızca son kararı "evet" ise Shorebird'e sorar.
     * CONSENT_VERSION'dan ayrıdır (o yükselirse eski yolculuk rızaları yeni sayılırdı, bkz. tripVersion).
     */
    public const OTA_CONSENT_VERSION = '2026-12-v1';

    /**
     * Ana ekrandaki bildirim (push_abroad) rızası sorusunun metin sürümü (uygulamada PushRizasiSorusu).
     * Kayıttaki ve Hesap ekranındaki metinden farklı olduğu için ayrı kaydedilir; metin değişirse
     * uygulamadaki sürümle birlikte yükseltilir.
     */
    public const PUSH_PROMPT_CONSENT_VERSION = '2026-12-push-v1';

    /** İsteğe bağlı, PUT /me/consents ile değiştirilebilen rızalar */
    private const OPTIONAL_CONSENTS = ['push_abroad', 'ota_abroad', 'trip_summary', Kaza::RIZA];

    /**
     * Gizlilik politikası, aydınlatma metni ve koşullar sayfalarında görünen metin sürümü.
     * Rıza kayıtlarının sürümünden ayrıdır: CONSENT_VERSION yükselirse eski uygulamaların
     * yolculuk rızası yeni sürüm sayılırdı (bkz. tripVersion).
     */
    public const TEXT_VERSION = '2026-12-v10';

    /**
     * Yolculuk rızasının kaydedilecek sürümü: yalnızca istemci güncel metni gösterdiğini
     * (trip_summary_version) bildirirse güncel sürüm. Eski uygulama eski metni gösterip "evet"
     * derse eski sürüm yazılır; hız gizli kalır ve yeni sürüm metni yine sorulur.
     */
    private static function tripVersion(array $kaynak): string
    {
        return ($kaynak['trip_summary_version'] ?? null) === self::TRIP_CONSENT_VERSION ? self::TRIP_CONSENT_VERSION : self::CONSENT_VERSION;
    }

    /**
     * Bildirim (push_abroad) rızasının kaydedilecek sürümü: uygulama ana ekrandaki ayrı rıza sorusunun
     * metnini gösterdiyse (push_abroad_version) o metnin sürümü, yoksa (kayıt, Hesap anahtarı, eski
     * uygulama) genel sürüm. Hangi metne "evet" dendiği rıza kaydından ayırt edilebilsin diye; rızanın
     * geçerliliği sürüme bağlı değildir.
     */
    private static function pushVersion(array $kaynak): string
    {
        return ($kaynak['push_abroad_version'] ?? null) === self::PUSH_PROMPT_CONSENT_VERSION ? self::PUSH_PROMPT_CONSENT_VERSION : self::CONSENT_VERSION;
    }

    /** Kaza algılama rızasının kaydedilecek sürümü: istemci güncel metni gösterdiğini bildirmezse eski sayılır */
    private static function crashVersion(array $kaynak): string
    {
        return ($kaynak['crash_detection_version'] ?? null) === self::CRASH_CONSENT_VERSION ? self::CRASH_CONSENT_VERSION : self::CONSENT_VERSION;
    }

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
            foreach (['kvkk_notice', 'location', 'guardian', 'age_13_plus', 'push_abroad', 'ota_abroad', 'trip_summary'] as $type) {
                if (array_key_exists($type, $consents)) {
                    Db::insert('consents', [
                        'user_id' => $userId,
                        'type' => $type,
                        'version' => match ($type) {
                            'trip_summary' => self::tripVersion($consents),
                            'ota_abroad' => self::OTA_CONSENT_VERSION,
                            default => self::CONSENT_VERSION,
                        },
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
                // Küçük güncellemeler (Shorebird, ABD): yalnızca true iken uygulama Shorebird'e sorar
                'ota_abroad' => self::hasConsent(Auth::id(), 'ota_abroad'),
                // null: hiç sorulmamış (eski hesaplar); uygulama bir kez sorar
                'trip_summary' => self::consentState(Auth::id(), 'trip_summary'),
                // null: sorulmamış ya da eski metne verilmiş; uygun olana (GET /features > crash_detection) uygulama sorar
                'crash_detection' => self::consentState(Auth::id(), Kaza::RIZA),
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
                throw new HttpException(400, 'invalid_credentials', Dil::t('Mevcut şifre hatalı.', 'Your current password is incorrect.'));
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
            throw new HttpException(400, 'invalid_credentials', Dil::t('Mevcut şifre hatalı.', 'Your current password is incorrect.'));
        }
        if (strcasecmp($email, (string) $u['email']) === 0) {
            throw HttpException::badRequest(Dil::t('Bu zaten e-posta adresin.', 'This is already your email address.'), ['field' => 'email']);
        }
        Db::run('UPDATE email_changes SET used_at = UTC_TIMESTAMP() WHERE user_id = ? AND used_at IS NULL', [$uid]);
        $taken = Db::value('SELECT 1 FROM users WHERE email = ?', [$email]) !== null;
        if ($taken) {
            Mailer::send(
                $email,
                Dil::t('Ailem Nerede? e-posta değişikliği', 'Ailem Nerede? email change'),
                Dil::t(
                    "Merhaba,\n\nBir Ailem Nerede? hesabının e-posta adresini bu adresle değiştirme isteği aldık. Bu adres zaten bir Ailem Nerede? hesabına kayıtlı olduğu için değişiklik yapılmadı.\n\nBu isteği siz yapmadıysanız bu e-postayı yok sayabilirsiniz.\n\nAilem Nerede?",
                    "Hi,\n\nWe received a request to change the email address of an Ailem Nerede? account to this address. Because this address is already registered to an Ailem Nerede? account, nothing was changed.\n\nIf you didn't make this request, you can safely ignore this email.\n\nAilem Nerede?"
                )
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
                Dil::t('Ailem Nerede? e-posta doğrulama kodunuz', 'Your Ailem Nerede? email verification code'),
                Dil::t(
                    "Merhaba {$u['name']},\n\nE-posta adresinizi değiştirmek için doğrulama kodunuz: $code\n\nKod 15 dakika geçerlidir. Bu isteği siz yapmadıysanız bu e-postayı yok sayabilirsiniz.\n\nAilem Nerede?",
                    "Hi {$u['name']},\n\nYour verification code for changing your email address: $code\n\nThe code is valid for 15 minutes. If you didn't request this, you can safely ignore this email.\n\nAilem Nerede?"
                )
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
        $genel = static fn () => HttpException::badRequest(Dil::t('Kod geçersiz veya süresi dolmuş.', 'The code is invalid or has expired.'));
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
        $kullanici = self::loadUser($uid);
        $old = (string) $kullanici['email'];
        // Uyarı, isteği yapan cihazın değil hesabın kayıtlı dilinde gider
        $lang = Dil::gecerli($kullanici['lang'] ?? null);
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
        $maske = self::maskEmail($new);
        $destek = (string) Config::get('legal.contact_email', '');
        $iletisim = $destek !== '' ? ": $destek" : '.';
        Mailer::send(
            $old,
            Dil::t('Ailem Nerede? e-posta adresiniz değiştirildi', 'Your Ailem Nerede? email address was changed', $lang),
            Dil::t(
                "Merhaba,\n\nAilem Nerede? hesabınızın e-posta adresi $maske olarak değiştirildi. Bundan sonra giriş için yeni adresinizi kullanın.\n\nBu değişikliği siz yapmadıysanız hemen bizimle iletişime geçin$iletisim\n\nAilem Nerede?",
                "Hi,\n\nThe email address of your Ailem Nerede? account was changed to $maske. Use your new address to sign in from now on.\n\nIf you didn't make this change, contact us right away$iletisim\n\nAilem Nerede?",
                $lang
            )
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
            // Afet modu yanıtları (30 gün saklanır)
            'disaster_responses' => Db::all(
                'SELECT c.circle_id, c.`trigger`, c.is_test, c.created_at AS check_created_at, r.asked, r.status, r.note, r.lat, r.lng, r.accuracy, r.responded_at
                   FROM disaster_responses r JOIN disaster_checks c ON c.id = r.check_id WHERE r.user_id = ? ORDER BY c.id',
                [$uid]
            ),
            // Kaza algılama (90 gün saklanır). Ham sensör verisi telefondan çıkmaz; burada yalnızca gönderilenler.
            'crash_events' => Db::all(
                'SELECT lat, lng, g_force, speed_kmh, `trigger`, status, detected_at, created_at, updated_at FROM crash_events WHERE user_id = ? ORDER BY id',
                [$uid]
            ),
            'trips' => Db::all(
                'SELECT started_at, ended_at, start_lat, start_lng, end_lat, end_lng, distance_m, max_speed_kmh, avg_speed_kmh FROM trips WHERE user_id = ? ORDER BY started_at',
                [$uid]
            ),
            // Ödeme bilgisi mağazada kalır; burada yalnızca ürün, durum ve bitiş tarihi
            'subscriptions' => Db::all(
                'SELECT circle_id, platform, product_id, tier, status, expires_at, auto_renew, created_at FROM subscriptions WHERE user_id = ?',
                [$uid]
            ),
            'insurance_requests' => Db::all(
                'SELECT type, phone, note, status, emailed_at, created_at FROM insurance_requests WHERE user_id = ? ORDER BY id',
                [$uid]
            ),
            'gold_interest' => Db::value('SELECT created_at FROM gold_interest WHERE user_id = ?', [$uid]),
        ]);
    }

    /**
     * İsteğe bağlı rızaların güncellenmesi; istekte en az biri bulunmalıdır.
     * push_abroad: bildirimlerin Firebase (Google, ABD) üzerinden iletilmesi için yurt dışına aktarım
     * rızası (KVKK m.9). Geri alınırsa tüm cihaz bildirim jetonları silinir. push_abroad_version: gösterilen
     * metnin sürümü (bkz. pushVersion).
     * ota_abroad: küçük güncellemeler için uygulamanın Shorebird'e (Code Town, Inc., ABD) sorması, yani
     * yurt dışına aktarım rızası (KVKK m.9). Sunucuda saklanan bir veri yoktur; uygulama rıza geri
     * alınınca Shorebird'e sormayı hemen bırakır.
     * trip_summary: biten yolculukların özetinin (mesafe, süre, hız) çemberlerle paylaşılması. Geri
     * alınırsa saklanan yolculuklar, yarım yolculuk durumu ve akıştaki özetler silinir.
     * crash_detection: kaza algılama (crash_detection_version ile güncel metin sürümü). Geri alınırsa
     * kişinin kaza kayıtları ve akıştaki kaza olayları silinir; uygulama algılamayı durdurur.
     */
    public static function updateConsents(Request $req): Response
    {
        $uid = Auth::id();
        $b = $req->body;
        $types = array_values(array_filter(self::OPTIONAL_CONSENTS, static fn ($t) => array_key_exists($t, $b)));
        if ($types === []) {
            throw HttpException::badRequest(Dil::t(
                "'push_abroad', 'ota_abroad', 'trip_summary' ya da 'crash_detection' alanı zorunludur.",
                "'push_abroad', 'ota_abroad', 'trip_summary' or 'crash_detection' is required."
            ));
        }
        $out = [];
        foreach ($types as $type) {
            $out[$type] = V::bool($b, $type);
        }
        $versions = [
            'trip_summary' => self::tripVersion($b),
            Kaza::RIZA => self::crashVersion($b),
            'ota_abroad' => self::OTA_CONSENT_VERSION,
            'push_abroad' => self::pushVersion($b),
        ];
        Db::transaction(static function () use ($uid, $out, $req, $versions): void {
            // Konum yüklemesiyle aynı kilit (LocationController::upload): yarışta yolculuk yeniden oluşmasın
            Db::one('SELECT id FROM users WHERE id = ? FOR UPDATE', [$uid]);
            foreach ($out as $type => $granted) {
                Db::insert('consents', [
                    'user_id' => $uid,
                    'type' => $type,
                    'version' => $versions[$type] ?? self::CONSENT_VERSION,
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
            if (($out[Kaza::RIZA] ?? true) === false) {
                Db::run('DELETE FROM crash_events WHERE user_id = ?', [$uid]);
                Db::run("DELETE FROM events WHERE actor_id = ? AND type IN ('crash_detected', 'crash_cancelled')", [$uid]);
            }
        });
        return new Response(['consents' => [
            'push_abroad' => array_key_exists('push_abroad', $out) ? $out['push_abroad'] : self::hasConsent($uid, 'push_abroad'),
            'ota_abroad' => array_key_exists('ota_abroad', $out) ? $out['ota_abroad'] : self::hasConsent($uid, 'ota_abroad'),
            // Eski metne verilmiş "evet" null döner (yeni metin sorulacak)
            'trip_summary' => self::consentState($uid, 'trip_summary'),
            'crash_detection' => self::consentState($uid, Kaza::RIZA),
        ]]);
    }

    /**
     * Son kararı: true/false, hiç sorulmamışsa null. Yolculuk rızasında eski metin sürümüne verilmiş
     * "evet" de null sayılır: uygulama güncel metni bir kez sorar. Kaza algılama rızasında da aynı.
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
        if ($type === Kaza::RIZA && (int) $r['granted'] === 1 && $r['version'] !== self::CRASH_CONSENT_VERSION) {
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

    /**
     * Bildirim denemesi: kişinin kendi (web dışı, jetonlu) cihazlarına hemen (yanıttan önce) bir deneme
     * bildirimi gönderir ve her cihazın sonucunu döner (platform, sürüm, isteği yapan cihaz mı, FCM durumu
     * ve hata kodu; jeton dönmez). current_has_token: isteği yapan cihazın jetonu sunucuda var mı.
     * push_abroad rızası yoksa gönderilmez, yalnızca sayılar döner. Geçersiz jetonlar silinir.
     * 10 dakikada 5 deneme.
     */
    public static function pushTest(Request $req): Response
    {
        $uid = Auth::id();
        self::pushTestSiniri($uid);
        $riza = self::hasConsent($uid, 'push_abroad');
        [$baslik, $metin] = self::pushTestMetni();
        $sonuc = Push::denemeGonder($uid, $baslik, $metin, $riza, Auth::deviceId());
        return new Response([
            'fcm_enabled' => $sonuc['fcm_enabled'],
            'consent' => $riza,
            'devices' => $sonuc['devices'],
            'with_token' => $sonuc['with_token'],
            'current_has_token' => $sonuc['current_has_token'],
            'results' => $sonuc['results'],
        ]);
    }

    /**
     * Bildirim denemesinin hız sınırı: kişi başına 10 dakikada 5. $her: test ortamında da uygula
     * (RateLimiter test ortamında yalnızca "test:" kovalarını uygular; sınır testi bununla sınanır).
     */
    public static function pushTestSiniri(int $uid, bool $her = false): void
    {
        RateLimiter::hit('push-test:' . $uid, 5, 600, $her);
    }

    /** @return array{0:string,1:string} deneme bildiriminin başlığı ve metni, istek dilinde */
    public static function pushTestMetni(): array
    {
        return [
            Dil::t('🔔 Deneme bildirimi', '🔔 Test notification'),
            Dil::t('Bildirimler bu telefona ulaşıyor.', 'Notifications are reaching this phone.'),
        ];
    }

    /**
     * Cihaz kaydı. Yanıtta push_token_saved: istekte push_token varsa ve cihaz satırına yazıldıysa true,
     * yazılmadıysa (push_abroad rızası yok) false; istekte jeton yoksa null. Uygulama false görünce push'u
     * çalışıyor saymaz (SOS yedek denetimi açık kalır). Eski sunucular alanı göndermez.
     */
    public static function registerDevice(Request $req): Response
    {
        $b = $req->body;
        $jetonSaklandi = null;
        $deviceId = self::upsertDevice(Auth::id(), $b, $jetonSaklandi);
        if ($deviceId !== null && Auth::sessionId() !== null) {
            Db::run('UPDATE sessions SET device_id = ? WHERE id = ?', [$deviceId, Auth::sessionId()]);
        }
        // Kaydedilen kanal şeması: uygulama eski bildirim kanallarını ancak sunucu bunu onaylayınca siler
        $sema = null;
        if ($deviceId !== null) {
            try {
                $v = Db::value('SELECT channel_schema FROM devices WHERE id = ?', [$deviceId]);
                $sema = $v === null || $v === false ? null : (int) $v;
            } catch (\PDOException $e) {
                if (!Accounts::sutunYok($e)) {
                    throw $e;
                }
            }
        }
        return new Response(['ok' => true, 'device_id' => $deviceId, 'channel_schema' => $sema, 'push_token_saved' => $jetonSaklandi]);
    }

    /**
     * @param array<string,mixed>|null $d
     * @param ?bool $jetonSaklandi istekte push_token varsa saklanıp saklanmadığı, yoksa null
     */
    private static function upsertDevice(int $userId, ?array $d, ?bool &$jetonSaklandi = null): ?int
    {
        $jetonSaklandi = null;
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
        $jetonVardi = $pushToken !== null;
        if ($pushToken !== null && !self::hasConsent($userId, 'push_abroad')) {
            $pushToken = null; // yurt dışı aktarım rızası yoksa bildirim jetonu saklanmaz
        }
        $appVersion = V::str($d, 'app_version', 1, 20, false);
        $model = V::str($d, 'model', 1, 80, false);
        $kanalSemasi = V::int($d, 'channel_schema', 1, 255, false);

        if ($pushToken !== null) {
            // Aynı jeton başka bir hesapta kalmışsa (cihazda hesap değişimi) temizle
            Db::run('UPDATE devices SET push_token = NULL WHERE push_token = ? AND NOT (user_id = ? AND install_id = ?)', [$pushToken, $userId, $installId]);
        }
        $ekle = 'INSERT INTO devices (user_id, install_id, platform, push_token, app_version, %s model)
             VALUES (?, ?, ?, ?, ?, %s ?)
             ON DUPLICATE KEY UPDATE platform = VALUES(platform),
                push_token = COALESCE(VALUES(push_token), push_token),
                %s
                app_version = COALESCE(VALUES(app_version), app_version),
                model = COALESCE(VALUES(model), model),
                last_seen_at = UTC_TIMESTAMP()';
        try {
            // channel_schema: sürüm bildiren kayıt (gerçek uygulama) şemayı yazar; bildirmeyen eski uygulamadır
            Db::run(
                sprintf($ekle, 'channel_schema,', '?,', 'channel_schema = IF(VALUES(app_version) IS NULL AND VALUES(channel_schema) IS NULL, channel_schema, VALUES(channel_schema)),'),
                [$userId, $installId, $platform, $pushToken, $appVersion, $kanalSemasi, $model]
            );
        } catch (\PDOException $e) {
            // Migration eksik: giriş ve cihaz kaydı şemasız sürer
            if (!Accounts::sutunYok($e)) {
                throw $e;
            }
            Accounts::migrationUyarisi('devices.channel_schema');
            Db::run(sprintf($ekle, '', '', ''), [$userId, $installId, $platform, $pushToken, $appVersion, $model]);
        }
        // Yazma başarılı: istekteki jeton ancak rıza süzgecinden geçtiyse satırdadır
        if ($jetonVardi) {
            $jetonSaklandi = $pushToken !== null;
        }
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
            'lang' => Dil::gecerli($u['lang'] ?? null),
            'created_at' => Circles::iso((string) $u['created_at']),
        ];
    }
}
