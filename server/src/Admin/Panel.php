<?php
declare(strict_types=1);

namespace AilemNerede\Admin;

use AilemNerede\Admin\Pages\Giris;

/** /yonetim altındaki istekleri dağıtır. Yöneticiler hiçbir sayfada kullanıcı konumu veya geçmişi göremez. */
final class Panel
{
    public static function dispatch(string $method, string $path): void
    {
        // Sayfa yarıda hata verirse yarım çıktı gönderilmesin
        ob_start();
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
        } catch (\Throwable $e) {
            error_log('Yönetim paneli: ' . $e->getMessage() . ' @ ' . $e->getFile() . ':' . $e->getLine());
            while (ob_get_level() > 1) {
                ob_end_clean();
            }
            ob_clean();
            View::message('Beklenmeyen bir hata oluştu', 'İşlem tamamlanamadı. Ayrıntı sunucu hata günlüğüne yazıldı. Sorun sürerse veritabanı bağlantısını ve son yayını denetleyin.', 500);
        }
        ob_end_flush();
    }

    private static function route(string $method, string $sub): void
    {
        $get = $method === 'GET';
        if ($get && $sub === '/') {
            Pages\Ozet::show();
        } elseif ($get && $sub === '/kullanicilar') {
            Pages\Kullanicilar::show();
        } elseif ($get && preg_match('#^/kullanicilar/(\d+)$#', $sub, $m)) {
            Pages\KullaniciDetay::show((int) $m[1]);
        } elseif (!$get && preg_match('#^/kullanicilar/(\d+)/(askiya-al|askidan-cikar|sil|kaza-beta-ac|kaza-beta-kapat)$#', $sub, $m)) {
            Pages\KullaniciDetay::post((int) $m[1], $m[2]);
        } elseif ($get && $sub === '/pro') {
            Pages\Pro::show();
        } elseif ($sub === '/sigorta') {
            $get ? Pages\Sigorta::show() : Pages\Sigorta::post();
        } elseif ($get && $sub === '/ziyaretciler') {
            Pages\Ziyaretciler::show();
        } elseif ($sub === '/ozellikler') {
            $get ? Pages\Ozellikler::show() : Pages\Ozellikler::post();
        } elseif ($sub === '/yoneticiler') {
            $get ? Pages\Yoneticiler::show() : Pages\Yoneticiler::post();
        } elseif ($get && $sub === '/gunluk') {
            Pages\Yoneticiler::gunluk();
        } else {
            View::page('Sayfa bulunamadı', '', static function (): void {
                echo '<h1>Sayfa bulunamadı</h1><p>Bu yönetim sayfası yok. <a href="/yonetim">Özete dön</a></p>';
            }, 404);
        }
    }
}
