<?php
declare(strict_types=1);

namespace AilemNerede\Admin\Pages;

use AilemNerede\Admin\AdminAuth;
use AilemNerede\Admin\View;
use AilemNerede\Core\Db;
use AilemNerede\Services\Features;

final class Ozellikler
{
    public static function show(string $error = '', int $status = 200): void
    {
        $flags = Db::all('SELECT flag_key, enabled, premium_only, description, updated_at FROM feature_flags ORDER BY flag_key');
        View::page('Özellikler', 'ozellikler', static function () use ($flags, $error): void {
            echo '<h1>Özellikler</h1>' . View::flash();
            if ($error !== '') {
                echo '<p class="bildiri hata" role="alert">' . View::e($error) . '</p>';
            }
            echo '<p class="ipucu">Uygulama bayrakları her açılışta okur; değişiklik birkaç dakika içinde tüm kullanıcılara yansır.</p>';
            echo '<div class="kaydir"><table class="tablo"><thead><tr><th>Özellik</th><th>Açık</th><th>Yalnızca Pro</th><th>Son değişiklik</th><th></th></tr></thead><tbody>';
            foreach ($flags as $f) {
                $k = View::e($f['flag_key']);
                $form = 'f-' . $k;
                // Afet modu ve toplanma alanları herkese ücretsiz: "yalnızca Pro" kutusu yok
                $pro = in_array($f['flag_key'], Features::HEP_UCRETSIZ, true)
                    ? '<input type="hidden" name="premium_only" value="0" form="' . $form . '"><span class="ipucu">Herkese ücretsiz</span>'
                    : '<input type="hidden" name="premium_only" value="0" form="' . $form . '"><input type="checkbox" name="premium_only" value="1" form="' . $form . '" aria-label="' . $k . ' yalnızca Pro"' . ($f['premium_only'] ? ' checked' : '') . '>';
                echo '<tr><td><b>' . $k . '</b><br><span class="ipucu">' . View::e($f['description']) . '</span></td>'
                    . '<td><input type="hidden" name="enabled" value="0" form="' . $form . '"><input type="checkbox" name="enabled" value="1" form="' . $form . '" aria-label="' . $k . ' açık"' . ($f['enabled'] ? ' checked' : '') . '></td>'
                    . '<td>' . $pro . '</td>'
                    . '<td>' . View::dt($f['updated_at']) . '</td>'
                    . '<td><form id="' . $form . '" method="post" action="/yonetim/ozellikler">' . View::csrfField() . '<input type="hidden" name="flag" value="' . $k . '"><button class="dugme kucuk" type="submit">Kaydet</button></form></td></tr>';
            }
            echo '</tbody></table></div>';
        }, $status);
    }

    public static function post(): void
    {
        $flag = (string) ($_POST['flag'] ?? '');
        if (Db::value('SELECT 1 FROM feature_flags WHERE flag_key = ?', [$flag]) === null) {
            self::show('Böyle bir özellik yok.', 400);
            return;
        }
        // Aynı adlı gizli alan + onay kutusu: işaretliyse son değer "1"
        $enabled = self::lastValue('enabled');
        // Afet modu ve toplanma alanları ücretli pakete bağlanamaz
        $premium = in_array($flag, Features::HEP_UCRETSIZ, true) ? 0 : self::lastValue('premium_only');
        Db::run('UPDATE feature_flags SET enabled = ?, premium_only = ? WHERE flag_key = ?', [$enabled, $premium, $flag]);
        AdminAuth::audit('feature.update', $flag, ['enabled' => (bool) $enabled, 'premium_only' => (bool) $premium]);
        View::redirect('/yonetim/ozellikler?m=kaydedildi');
    }

    private static function lastValue(string $name): int
    {
        // Gizli "0" alanı ve aynı adlı onay kutusu: PHP son değeri alır
        return (string) ($_POST[$name] ?? '0') === '1' ? 1 : 0;
    }
}
