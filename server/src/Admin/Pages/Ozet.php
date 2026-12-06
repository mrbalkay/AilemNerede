<?php
declare(strict_types=1);

namespace AilemNerede\Admin\Pages;

use AilemNerede\Admin\Stats;
use AilemNerede\Admin\View;

final class Ozet
{
    public static function show(): void
    {
        View::page('Özet', 'ozet', static function (): void {
            $t = Stats::totals();
            $today = Stats::today();
            $v = [];
            foreach ([1, 7, 30] as $d) {
                $v[$d] = Stats::visits(Stats::since($d), $today);
            }
            $row = static function (string $label, string $key, array $vals): string {
                $cells = '';
                foreach (['bugun' => 0, '7' => 1, '30' => 2] as $k => $i) {
                    $cells .= '<td class="sayi" data-k="' . $key . '-' . $k . '">' . View::n($vals[$i]) . '</td>';
                }
                return '<tr><th scope="row">' . $label . '</th>' . $cells . '</tr>';
            };
            echo '<h1>Özet</h1>';
            $cron = Stats::cronLastRun();
            if ($cron === null || strtotime($cron . ' UTC') < time() - 48 * 3600) {
                echo '<div class="bildiri hata" role="alert" data-k="cron-uyari"><p><strong>Gece temizlik görevi '
                    . ($cron === null ? 'hiç çalışmadı.' : 'son 48 saattir çalışmadı (son: ' . View::dt($cron) . ').')
                    . '</strong> Eski konum geçmişi ve ziyaret kayıtları silinmiyor; bu, gizlilik metnindeki sözlere aykırı. '
                    . 'Hestia &gt; Cron bölümüne şu satırı ekleyin:</p><pre class="kod">15 3 * * * php ' . View::e(AN_KOK) . '/cron/temizlik.php</pre></div>';
            }
            echo '<div class="kutucuklar">'
                . self::tile('Kullanıcı', $t['kullanici'], View::n($t['askida']) . ' askıda · ' . View::n($t['cocuk']) . ' 18 yaş altı', '/yonetim/kullanicilar')
                . self::tile('Çember', $t['cember'], 'aile grubu')
                . self::tile('Pro kullanıcı', $t['pro'], View::n($t['abonelik']) . ' etkin abonelik', '/yonetim/pro')
                . self::tile('Bugün tekil ziyaretçi', $v[1]['unique'], View::n($v[1]['views']) . ' sayfa görüntüleme', '/yonetim/ziyaretciler')
                . '</div>';
            echo '<h2>Dönemler</h2><div class="kaydir"><table class="tablo donem"><thead><tr><th></th><th class="sayi">Bugün</th><th class="sayi">Son 7 gün</th><th class="sayi">Son 30 gün</th></tr></thead><tbody>'
                . $row('Yeni kayıt', 'kayit', [Stats::signupCount(1), Stats::signupCount(7), Stats::signupCount(30)])
                . $row('Aktif kullanıcı', 'aktif', [Stats::activeUsers(1), Stats::activeUsers(7), Stats::activeUsers(30)])
                . $row('Site tekil ziyaretçi', 'tekil', [$v[1]['unique'], $v[7]['unique'], $v[30]['unique']])
                . $row('Sayfa görüntüleme', 'goruntuleme', [$v[1]['views'], $v[7]['views'], $v[30]['views']])
                . '</tbody></table></div>'
                . '<p class="ipucu">Aktif kullanıcı: o dönemde uygulamayı en az bir kez açan hesap. Günler Türkiye saatine göredir.</p>';

            $signups = Stats::signups(30);
            $labels = array_map([View::class, 'day'], array_keys($signups));
            echo '<div class="grafikler">'
                . View::barChart('Son 30 gün: yeni kayıt', ['kayit' => ['label' => 'Yeni kayıt', 'color' => '#17A398', 'values' => array_values($signups)]], $labels)
                . View::barChart('Son 30 gün: site tekil ziyaretçi', ['tekil' => ['label' => 'Tekil ziyaretçi', 'color' => '#17A398', 'values' => array_values(array_column($v[30]['daily'], 'tekil'))]], $labels)
                . '</div>';
        });
    }

    private static function tile(string $label, int $value, string $note, ?string $href = null): string
    {
        $inner = '<span class="etiket">' . $label . '</span><span class="deger">' . View::n($value) . '</span><span class="not">' . $note . '</span>';
        return $href !== null ? '<a class="kutucuk" href="' . $href . '">' . $inner . '</a>' : '<div class="kutucuk">' . $inner . '</div>';
    }
}
