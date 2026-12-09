<?php
declare(strict_types=1);

namespace AilemNerede\Admin\Pages;

use AilemNerede\Admin\AdminAuth;
use AilemNerede\Admin\Totp;
use AilemNerede\Admin\View;
use AilemNerede\Core\Db;

final class Yoneticiler
{
    private const ACTIONS = [
        'giris' => 'Giriş', 'giris.basarisiz' => 'Hatalı giriş', 'cikis' => 'Çıkış', 'kurulum.yonetici' => 'Kurulumda yönetici oluşturuldu',
        'admin.create' => 'Yönetici eklendi', 'admin.disable' => 'Yönetici devre dışı', 'admin.enable' => 'Yönetici etkin',
        'admin.password' => 'Şifre değişti', 'admin.totp_on' => 'İki aşamalı doğrulama açıldı', 'admin.totp_off' => 'İki aşamalı doğrulama kapandı',
        'user.suspend' => 'Kullanıcı askıya alındı', 'user.unsuspend' => 'Kullanıcı askıdan çıktı', 'user.delete' => 'Kullanıcı silindi',
        'user.crash_beta_on' => 'Kaza algılama betası açıldı', 'user.crash_beta_off' => 'Kaza algılama betası kapatıldı',
        'feature.update' => 'Özellik değişti',
    ];

    /** @param array<string,string> $extra TOTP kurulum adımı için gizli anahtar */
    public static function show(string $error = '', int $status = 200, array $extra = []): void
    {
        $me = AdminAuth::require();
        $admins = Db::all('SELECT id, username, totp_secret IS NOT NULL AS totp, disabled, last_login_at, created_at FROM admin_users ORDER BY username');
        View::page('Yöneticiler', 'yoneticiler', static function () use ($me, $admins, $error, $extra): void {
            $csrf = View::csrfField();
            echo '<h1>Yöneticiler</h1>' . View::flash();
            if ($error !== '') {
                echo '<p class="bildiri hata" role="alert">' . View::e($error) . '</p>';
            }
            echo '<p><a href="/yonetim/gunluk">İşlem günlüğünü aç</a></p>';
            echo '<div class="kaydir"><table class="tablo"><thead><tr><th>Kullanıcı adı</th><th>İki aşamalı</th><th>Durum</th><th>Son giriş</th><th>Eklenme</th><th></th></tr></thead><tbody>';
            foreach ($admins as $a) {
                $self = (int) $a['id'] === $me['id'];
                $btn = '';
                if (!$self) {
                    $act = $a['disabled'] ? ['etkinlestir', 'Etkinleştir'] : ['devre-disi', 'Devre dışı bırak'];
                    $btn = '<form method="post" action="/yonetim/yoneticiler">' . $csrf . '<input type="hidden" name="islem" value="' . $act[0] . '"><input type="hidden" name="id" value="' . (int) $a['id'] . '"><button class="dugme kucuk ikincil" type="submit">' . $act[1] . '</button></form>';
                }
                echo '<tr><td>' . View::e($a['username']) . ($self ? ' <span class="durum">sen</span>' : '') . '</td>'
                    . '<td>' . ($a['totp'] ? '<span class="durum iyi">Açık</span>' : '<span class="durum orta">Kapalı</span>') . '</td>'
                    . '<td>' . ($a['disabled'] ? '<span class="durum kotu">Devre dışı</span>' : 'Etkin') . '</td>'
                    . '<td>' . View::dt($a['last_login_at']) . '</td><td>' . View::dt($a['created_at'], false) . '</td><td>' . $btn . '</td></tr>';
            }
            echo '</tbody></table></div><div class="ikili">';

            echo '<section><h2>Yönetici ekle</h2><form method="post" action="/yonetim/yoneticiler" class="form">' . $csrf . '<input type="hidden" name="islem" value="ekle">'
                . '<div class="alan"><label for="y-ad">Kullanıcı adı</label><input id="y-ad" name="username" type="text" required pattern="[A-Za-z0-9_.\-]{3,40}" autocomplete="off"></div>'
                . '<div class="alan"><label for="y-sifre">Geçici şifre</label><input id="y-sifre" name="password" type="password" required minlength="12" autocomplete="new-password"><p class="ipucu">En az 12 karakter. Yeni yönetici ilk girişte kendi şifresini ve iki aşamalı doğrulamayı ayarlamalı.</p></div>'
                . '<p><button class="dugme" type="submit">Yöneticiyi ekle</button></p></form></section>';

            echo '<section><h2>Şifremi değiştir</h2><form method="post" action="/yonetim/yoneticiler" class="form">' . $csrf . '<input type="hidden" name="islem" value="sifre">'
                . '<div class="alan"><label for="s-eski">Şu anki şifre</label><input id="s-eski" name="current" type="password" required autocomplete="current-password"></div>'
                . '<div class="alan"><label for="s-yeni">Yeni şifre</label><input id="s-yeni" name="password" type="password" required minlength="12" autocomplete="new-password"></div>'
                . '<div class="alan"><label for="s-yeni2">Yeni şifre (tekrar)</label><input id="s-yeni2" name="password2" type="password" required minlength="12" autocomplete="new-password"></div>'
                . '<p><button class="dugme ikincil" type="submit">Şifreyi değiştir</button></p></form>';

            echo '<h2>İki aşamalı doğrulama</h2>';
            if (isset($extra['secret'])) {
                echo '<form method="post" action="/yonetim/yoneticiler" class="form">' . $csrf . '<input type="hidden" name="islem" value="totp-onayla"><input type="hidden" name="secret" value="' . View::e($extra['secret']) . '">'
                    . '<p>Kimlik doğrulayıcı uygulamana bu gizli anahtarı ekle:</p><p class="gizli-anahtar"><code>' . View::e(trim(chunk_split($extra['secret'], 4, ' '))) . '</code></p>'
                    . '<details><summary>otpauth adresi</summary><p><code class="kirp">' . View::e(Totp::uri($extra['secret'], (string) $me['username'])) . '</code></p></details>'
                    . '<div class="alan"><label for="t-kod">Uygulamadaki 6 haneli kod</label><input id="t-kod" name="kod" type="text" inputmode="numeric" autocomplete="one-time-code" required autofocus></div>'
                    . '<p><button class="dugme" type="submit">Doğrula ve aç</button></p></form>';
            } elseif ($me['totp']) {
                echo '<form method="post" action="/yonetim/yoneticiler" class="form">' . $csrf . '<input type="hidden" name="islem" value="totp-kapat"><p>Açık. Kapatmak için şifreni gir.</p>'
                    . '<div class="alan"><label for="t-sifre">Şifre</label><input id="t-sifre" name="current" type="password" required autocomplete="current-password"></div>'
                    . '<p><button class="dugme ikincil" type="submit">Kapat</button></p></form>';
            } else {
                echo '<form method="post" action="/yonetim/yoneticiler">' . $csrf . '<input type="hidden" name="islem" value="totp-baslat"><p>Kapalı. Açman önerilir: şifren ele geçse bile panele girilemez.</p><p><button class="dugme" type="submit">İki aşamalı doğrulamayı aç</button></p></form>';
            }
            echo '</section></div>';
        }, $status);
    }

    public static function post(): void
    {
        $me = AdminAuth::require();
        $action = (string) ($_POST['islem'] ?? '');
        $err = static function (string $m) {
            self::show($m, 400);
        };
        switch ($action) {
            case 'ekle':
                $u = strtolower(trim((string) ($_POST['username'] ?? '')));
                $p = (string) ($_POST['password'] ?? '');
                if (!preg_match('/^[a-z0-9_.-]{3,40}$/', $u)) {
                    $err('Kullanıcı adı 3-40 karakter olmalı; yalnızca harf (a-z), rakam, nokta, tire ve alt çizgi.');
                    return;
                }
                if (mb_strlen($p) < 12 || mb_strlen($p) > 200) {
                    $err('Şifre en az 12 karakter olmalı.');
                    return;
                }
                if (Db::value('SELECT 1 FROM admin_users WHERE username = ?', [$u]) !== null) {
                    $err('Bu kullanıcı adı zaten var.');
                    return;
                }
                Db::insert('admin_users', ['username' => $u, 'password_hash' => AdminAuth::hashPassword($p)]);
                AdminAuth::audit('admin.create', $u);
                View::redirect('/yonetim/yoneticiler?m=eklendi');
                return;
            case 'devre-disi':
            case 'etkinlestir':
                $id = (int) ($_POST['id'] ?? 0);
                $target = Db::one('SELECT id, username FROM admin_users WHERE id = ?', [$id]);
                if ($target === null || $id === $me['id']) {
                    $err('Kendi hesabını devre dışı bırakamazsın.');
                    return;
                }
                $off = $action === 'devre-disi';
                Db::run('UPDATE admin_users SET disabled = ? WHERE id = ?', [$off ? 1 : 0, $id]);
                if ($off) {
                    Db::run('DELETE FROM admin_sessions WHERE admin_id = ?', [$id]);
                }
                AdminAuth::audit($off ? 'admin.disable' : 'admin.enable', (string) $target['username']);
                View::redirect('/yonetim/yoneticiler?m=kaydedildi');
                return;
            case 'sifre':
                if (!self::checkCurrent($me['id'])) {
                    $err('Şu anki şifre hatalı.');
                    return;
                }
                $p = (string) ($_POST['password'] ?? '');
                if (mb_strlen($p) < 12 || mb_strlen($p) > 200) {
                    $err('Yeni şifre en az 12 karakter olmalı.');
                    return;
                }
                if ($p !== (string) ($_POST['password2'] ?? '')) {
                    $err('Yeni şifreler eşleşmiyor.');
                    return;
                }
                Db::run('UPDATE admin_users SET password_hash = ? WHERE id = ?', [AdminAuth::hashPassword($p), $me['id']]);
                AdminAuth::endOtherSessions((int) $me['id']);
                AdminAuth::audit('admin.password', (string) $me['username']);
                View::redirect('/yonetim/yoneticiler?m=sifre');
                return;
            case 'totp-baslat':
                self::show('', 200, ['secret' => Totp::generateSecret()]);
                return;
            case 'totp-onayla':
                $secret = (string) ($_POST['secret'] ?? '');
                $counter = preg_match('/^[A-Z2-7]{32}$/', $secret) ? Totp::match($secret, (string) ($_POST['kod'] ?? '')) : null;
                if ($counter === null) {
                    self::show('Kod doğrulanamadı. Uygulamadaki güncel kodu girin; telefonun saatinin doğru olduğundan emin olun.', 400, preg_match('/^[A-Z2-7]{32}$/', $secret) ? ['secret' => $secret] : []);
                    return;
                }
                Db::run('UPDATE admin_users SET totp_secret = ?, totp_last_counter = ? WHERE id = ?', [$secret, $counter, $me['id']]);
                AdminAuth::endOtherSessions((int) $me['id']);
                AdminAuth::audit('admin.totp_on', (string) $me['username']);
                View::redirect('/yonetim/yoneticiler?m=totp-acik');
                return;
            case 'totp-kapat':
                if (!self::checkCurrent($me['id'])) {
                    $err('Şifre hatalı.');
                    return;
                }
                Db::run('UPDATE admin_users SET totp_secret = NULL, totp_last_counter = NULL WHERE id = ?', [$me['id']]);
                AdminAuth::audit('admin.totp_off', (string) $me['username']);
                View::redirect('/yonetim/yoneticiler?m=totp-kapali');
                return;
        }
        $err('Bilinmeyen işlem.');
    }

    public static function gunluk(): void
    {
        $rows = Db::all(
            'SELECT a.created_at, a.action, a.target, a.details, a.ip, u.username
               FROM admin_audit a LEFT JOIN admin_users u ON u.id = a.admin_id ORDER BY a.id DESC LIMIT 300'
        );
        View::page('İşlem günlüğü', 'yoneticiler', static function () use ($rows): void {
            echo '<p class="geri"><a href="/yonetim/yoneticiler">Yöneticiler</a></p><h1>İşlem günlüğü</h1><p class="ipucu">Son 300 kayıt. Yönetici işlemleri ve girişler burada tutulur.</p>';
            echo '<div class="kaydir"><table class="tablo"><thead><tr><th>Zaman</th><th>Yönetici</th><th>İşlem</th><th>Hedef</th><th>Ayrıntı</th><th>IP</th></tr></thead><tbody>';
            foreach ($rows as $r) {
                echo '<tr><td>' . View::dt($r['created_at']) . '</td><td>' . View::e($r['username'] ?? '—') . '</td>'
                    . '<td>' . View::e(self::ACTIONS[$r['action']] ?? $r['action']) . ' <code>' . View::e($r['action']) . '</code></td>'
                    . '<td>' . View::e($r['target'] ?? '') . '</td><td><code class="kirp">' . View::e($r['details'] ?? '') . '</code></td><td>' . View::e($r['ip']) . '</td></tr>';
            }
            echo '</tbody></table></div>';
        });
    }

    private static function checkCurrent(int $id): bool
    {
        $hash = (string) Db::value('SELECT password_hash FROM admin_users WHERE id = ?', [$id]);
        return password_verify((string) ($_POST['current'] ?? ''), $hash);
    }
}
