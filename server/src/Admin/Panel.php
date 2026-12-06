<?php
declare(strict_types=1);

namespace AilemNerede\Admin;

use AilemNerede\Admin\Pages\Giris;

/** /yonetim altındaki istekleri dağıtır. Yöneticiler hiçbir sayfada kullanıcı konumu veya geçmişi göremez. */
final class Panel
{
    public static function dispatch(string $method, string $path): void
    {
        try {
            AdminAuth::guardIp();
            $sub = '/' . trim(substr($path, strlen('/yonetim')), '/');
            if ($sub === '/giris') {
                $method === 'POST' ? Giris::post() : Giris::show();
                return;
            }
            AdminAuth::require();
            if ($method === 'POST') {
                AdminAuth::checkCsrf();
            }
            if ($sub === '/cikis' && $method === 'POST') {
                AdminAuth::logout();
                header('Location: /yonetim/giris', true, 302);
                return;
            }
            self::route($method, $sub);
        } catch (Halt) {
            // yanıt gönderildi
        }
    }

    private static function route(string $method, string $sub): void
    {
        if ($sub === '/' && $method === 'GET') {
            View::page('Özet', 'ozet', static function (): void {
                echo '<h1>Özet</h1>';
            });
            return;
        }
        View::page('Sayfa bulunamadı', '', static function (): void {
            echo '<h1>Sayfa bulunamadı</h1><p>Bu yönetim sayfası yok.</p>';
        }, 404);
    }
}
