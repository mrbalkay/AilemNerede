<?php
declare(strict_types=1);

namespace AilemNerede\Admin\Pages;

use AilemNerede\Admin\AdminAuth;
use AilemNerede\Admin\View;
use AilemNerede\Core\HttpException;

final class Giris
{
    public static function show(string $error = '', int $status = 200, string $username = ''): void
    {
        if ($error === '' && AdminAuth::current() !== null) {
            header('Location: /yonetim', true, 302);
            return;
        }
        $html = '<h1>Yönetim girişi</h1>'
            . ($error !== '' ? '<p class="bildiri hata" role="alert">' . View::e($error) . '</p>' : '')
            . '<form method="post" action="/yonetim/giris" class="form">'
            . '<input type="hidden" name="csrf" value="' . View::e(AdminAuth::loginCsrf()) . '">'
            . '<div class="alan"><label for="username">Kullanıcı adı</label><input id="username" name="username" type="text" value="' . View::e($username) . '" autocomplete="username" required' . ($username === '' ? ' autofocus' : '') . '></div>'
            . '<div class="alan"><label for="password">Şifre</label><input id="password" name="password" type="password" autocomplete="current-password" required></div>'
            . '<div class="alan"><label for="kod">Doğrulama kodu</label><input id="kod" name="kod" type="text" inputmode="numeric" autocomplete="one-time-code" pattern="[0-9 ]{6,7}"' . ($error !== '' && $username !== '' && AdminAuth::$lastError === 'kod' ? ' autofocus' : '') . ' aria-describedby="kod-ipucu"><p class="ipucu" id="kod-ipucu">İki aşamalı doğrulama açıksa kimlik doğrulayıcı uygulamadaki 6 haneli kod.</p></div>'
            . '<p><button class="dugme" type="submit">Giriş yap</button></p></form>';
        View::card('Giriş', $html, $status);
    }

    public static function post(): void
    {
        AdminAuth::checkLoginCsrf();
        $user = (string) ($_POST['username'] ?? '');
        try {
            $ok = AdminAuth::login($user, (string) ($_POST['password'] ?? ''), (string) ($_POST['kod'] ?? ''));
        } catch (HttpException $e) {
            if ($e->status === 429) {
                View::message('Çok fazla deneme', 'Çok fazla hatalı giriş denemesi yapıldı. 15 dakika sonra tekrar deneyin.', 429);
                return;
            }
            throw $e;
        }
        if ($ok) {
            header('Location: /yonetim', true, 302);
            return;
        }
        $msg = AdminAuth::$lastError === 'kod' ? 'Doğrulama kodu hatalı veya eksik.' : 'Kullanıcı adı veya şifre hatalı.';
        self::show($msg, 401, $user);
    }
}
