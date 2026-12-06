<?php
declare(strict_types=1);

namespace AilemNerede\Admin\Pages;

use AilemNerede\Admin\Stats;
use AilemNerede\Admin\View;
use AilemNerede\Core\Db;

final class Pro
{
    public const STATUS = [
        'pending_verification' => 'Doğrulama bekliyor',
        'active' => 'Etkin',
        'grace' => 'Ek süre',
        'expired' => 'Süresi doldu',
        'cancelled' => 'İptal',
        'refunded' => 'İade',
    ];

    public static function show(): void
    {
        $byStatus = [];
        foreach (Db::all('SELECT status, COUNT(*) AS n FROM subscriptions GROUP BY status') as $r) {
            $byStatus[(string) $r['status']] = (int) $r['n'];
        }
        $active = "status IN ('active','grace') AND (expires_at IS NULL OR expires_at > UTC_TIMESTAMP())";
        $byPlatform = Db::all("SELECT platform, COUNT(*) AS n FROM subscriptions WHERE $active GROUP BY platform");
        $byProduct = Db::all("SELECT product_id, COUNT(*) AS n FROM subscriptions WHERE $active GROUP BY product_id ORDER BY n DESC");
        $t = Stats::totals();
        $mau = Stats::activeUsers(30);
        $list = Db::all(
            'SELECT s.user_id, u.name, u.email, s.platform, s.product_id, s.status, s.expires_at, s.created_at,
                    (SELECT COUNT(*) FROM circle_members x WHERE x.circle_id = s.circle_id) AS uye
               FROM subscriptions s JOIN users u ON u.id = s.user_id ORDER BY s.id DESC LIMIT 200'
        );

        View::page('Pro', 'pro', static function () use ($byStatus, $byPlatform, $byProduct, $t, $mau, $list): void {
            echo '<h1>Pro</h1>';
            $rate = $mau > 0 ? number_format($t['pro'] / $mau * 100, 1, ',', '.') . ' %' : '—';
            echo '<div class="kutucuklar">'
                . '<div class="kutucuk"><span class="etiket">Pro kullanıcı</span><span class="deger" data-k="pro">' . View::n($t['pro']) . '</span><span class="not">Pro çemberlerin tüm üyeleri</span></div>'
                . '<div class="kutucuk"><span class="etiket">Etkin abonelik</span><span class="deger">' . View::n($t['abonelik']) . '</span><span class="not">ek süredekiler dahil</span></div>'
                . '<div class="kutucuk"><span class="etiket">Dönüşüm</span><span class="deger">' . $rate . '</span><span class="not">Pro kullanıcı / son 30 gün aktif (' . View::n($mau) . ')</span></div>'
                . '</div>';
            echo '<div class="ikili"><section><h2>Durumlara göre</h2><table class="tablo"><tbody>';
            foreach (self::STATUS as $k => $l) {
                echo '<tr><th scope="row">' . $l . '</th><td class="sayi">' . View::n($byStatus[$k] ?? 0) . '</td></tr>';
            }
            echo '</tbody></table></section><section><h2>Mağaza (etkin)</h2><table class="tablo"><tbody>';
            foreach (['apple' => 'App Store', 'google' => 'Google Play'] as $k => $l) {
                $n = 0;
                foreach ($byPlatform as $r) {
                    if ($r['platform'] === $k) {
                        $n = (int) $r['n'];
                    }
                }
                echo '<tr><th scope="row">' . $l . '</th><td class="sayi">' . View::n($n) . '</td></tr>';
            }
            echo '</tbody></table><h2>Ürün (etkin)</h2>';
            if ($byProduct === []) {
                echo '<p class="bos">Etkin abonelik yok.</p>';
            } else {
                echo '<table class="tablo"><tbody>';
                foreach ($byProduct as $r) {
                    echo '<tr><th scope="row">' . View::e($r['product_id']) . '</th><td class="sayi">' . View::n($r['n']) . '</td></tr>';
                }
                echo '</tbody></table>';
            }
            echo '</section></div><h2>Son abonelikler</h2>';
            if ($list === []) {
                echo '<p class="bos">Henüz abonelik satın alınmadı. Satın alma ekranı “Özellikler” sayfasındaki <b>premium</b> bayrağıyla açılır.</p>';
                return;
            }
            echo '<div class="kaydir"><table class="tablo"><thead><tr><th>Satın alan</th><th>E-posta</th><th>Mağaza</th><th>Ürün</th><th>Durum</th><th class="sayi">Çember üyesi</th><th>Başlangıç</th><th>Bitiş</th></tr></thead><tbody>';
            foreach ($list as $r) {
                echo '<tr><td><a href="/yonetim/kullanicilar/' . (int) $r['user_id'] . '">' . View::e($r['name']) . '</a></td><td>' . View::e($r['email']) . '</td>'
                    . '<td>' . ($r['platform'] === 'apple' ? 'App Store' : 'Google Play') . '</td><td>' . View::e($r['product_id']) . '</td>'
                    . '<td>' . View::e(self::STATUS[$r['status']] ?? $r['status']) . '</td><td class="sayi">' . View::n($r['uye']) . '</td>'
                    . '<td>' . View::dt($r['created_at'], false) . '</td><td>' . View::dt($r['expires_at'], false) . '</td></tr>';
            }
            echo '</tbody></table></div>';
        });
    }
}
