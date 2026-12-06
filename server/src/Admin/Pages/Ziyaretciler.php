<?php
declare(strict_types=1);

namespace AilemNerede\Admin\Pages;

use AilemNerede\Admin\Stats;
use AilemNerede\Admin\View;

final class Ziyaretciler
{
    private const RANGES = ['bugun' => ['Bugün', 1], '7' => ['7 gün', 7], '30' => ['30 gün', 30], '90' => ['90 gün', 90]];

    public static function show(): void
    {
        $key = array_key_exists((string) ($_GET['aralik'] ?? ''), self::RANGES) ? (string) $_GET['aralik'] : '30';
        [, $days] = self::RANGES[$key];
        $from = Stats::since($days);
        $to = Stats::today();
        $v = Stats::visits($from, $to);
        $tops = [
            'Sayfalar' => Stats::top('path', $from, $to),
            'Gelinen siteler' => Stats::top('referrer_host', $from, $to),
            'Kampanya (utm_source)' => Stats::top('utm_source', $from, $to),
            'Cihaz türü' => Stats::top('device', $from, $to),
            'Tarayıcı' => Stats::top('browser', $from, $to),
            'İşletim sistemi' => Stats::top('os', $from, $to),
            'İmzalı botlar' => Stats::top('bot_name', $from, $to, 15, 'bot'),
        ];

        View::page('Ziyaretçiler', 'ziyaretciler', static function () use ($key, $v, $tops): void {
            echo '<h1>Ziyaretçiler</h1><nav class="aralik" aria-label="Tarih aralığı">';
            foreach (self::RANGES as $k => [$label]) {
                echo '<a href="/yonetim/ziyaretciler?aralik=' . $k . '"' . ($k === $key ? ' aria-current="page"' : '') . '>' . $label . '</a>';
            }
            echo '</nav>';
            $tile = static fn (string $label, string $k, int $n, string $note) => '<div class="kutucuk"><span class="etiket">' . $label . '</span><span class="deger" data-k="' . $k . '">' . View::n($n) . '</span><span class="not">' . $note . '</span></div>';
            echo '<div class="kutucuklar">'
                . $tile('Tekil ziyaretçi', 'tekil', $v['unique'], 'insan, günlük tekil toplamı')
                . $tile('Sayfa görüntüleme', 'goruntuleme', $v['views'], 'insan görüntülemeleri')
                . '</div>';
            echo '<div class="kaydir"><table class="tablo ayrim"><thead><tr><th>Sınıf</th><th class="sayi">Görüntüleme</th><th>Nasıl ayrılır</th></tr></thead><tbody>'
                . '<tr><th scope="row">' . self::swatch('#17A398') . 'İnsan</th><td class="sayi" data-k="insan">' . View::n($v['human']) . '</td><td>Tarayıcıda sayfa betiği çalıştı</td></tr>'
                . '<tr><th scope="row">' . self::swatch('#5B4BC4') . 'İmzalı bot</th><td class="sayi" data-k="bot">' . View::n($v['bot']) . '</td><td>Tarayıcı kimliği bilinen bir bota ait (Googlebot, curl…)</td></tr>'
                . '<tr><th scope="row">' . self::swatch('#C46A1C') . 'Olası bot</th><td class="sayi" data-k="olasi-bot">' . View::n($v['likely_bot']) . '</td><td>İmzasız, ama 30 dakika içinde betik çalışmadı</td></tr>'
                . '<tr><th scope="row">Bekleyen</th><td class="sayi" data-k="bekleyen">' . View::n($v['pending']) . '</td><td>Son 30 dakika; henüz sınıflanmadı, insana eklenmez</td></tr>'
                . '<tr><th scope="row">Toplam istek</th><td class="sayi" data-k="toplam">' . View::n($v['total']) . '</td><td></td></tr>'
                . '</tbody></table></div>';

            $labels = array_map([View::class, 'day'], array_keys($v['daily']));
            echo View::barChart('Günlük sayfa görüntüleme: insan ve botlar', [
                'insan' => ['label' => 'İnsan', 'color' => '#17A398', 'values' => array_values(array_column($v['daily'], 'insan'))],
                'imzali_bot' => ['label' => 'İmzalı bot', 'color' => '#5B4BC4', 'values' => array_values(array_column($v['daily'], 'imzali_bot'))],
                'olasi_bot' => ['label' => 'Olası bot', 'color' => '#C46A1C', 'values' => array_values(array_column($v['daily'], 'olasi_bot'))],
            ], $labels);

            echo '<div class="listeler">';
            foreach ($tops as $title => $rows) {
                echo '<section><h2>' . $title . '</h2>';
                if ($rows === []) {
                    echo '<p class="bos">Bu aralıkta kayıt yok.</p></section>';
                    continue;
                }
                $max = max(array_column($rows, 'n'));
                echo '<table class="tablo sirali"><tbody>';
                foreach ($rows as $r) {
                    $label = $title === 'Cihaz türü' ? (['mobil' => 'Telefon', 'tablet' => 'Tablet', 'masaustu' => 'Masaüstü', 'diger' => 'Diğer'][$r['deger']] ?? $r['deger']) : $r['deger'];
                    echo '<tr><td>' . View::e($label) . '<svg class="oran" viewBox="0 0 100 4" preserveAspectRatio="none" aria-hidden="true"><rect width="' . round($r['n'] / $max * 100, 1) . '" height="4" rx="2" fill="' . ($title === 'İmzalı botlar' ? '#5B4BC4' : '#17A398') . '"/></svg></td><td class="sayi">' . View::n($r['n']) . '</td></tr>';
                }
                echo '</tbody></table></section>';
            }
            echo '</div><p class="ipucu">Ziyaretçi sayımı çerezsizdir ve IP adresi saklanmaz: aynı gün içindeki ziyaretleri ayırt etmek için günlük değişen bir tuzla özet alınır, tuz gün bitince silinir. “Do Not Track” veya “Global Privacy Control” gönderen tarayıcılar hiç sayılmaz.</p>';
        });
    }

    private static function swatch(string $color): string
    {
        return '<svg class="renk" width="10" height="10" aria-hidden="true"><rect width="10" height="10" rx="2" fill="' . $color . '"/></svg>';
    }
}
