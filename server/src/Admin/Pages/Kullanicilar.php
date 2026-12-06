<?php
declare(strict_types=1);

namespace AilemNerede\Admin\Pages;

use AilemNerede\Admin\Stats;
use AilemNerede\Admin\View;
use AilemNerede\Core\Db;

/** Kullanıcı listesi. Konum, yer, geçmiş ve sohbet verisi sorgulanmaz. */
final class Kullanicilar
{
    private const PER_PAGE = 50;
    private const FILTERS = ['' => 'Tümü', 'pro' => 'Pro', 'askida' => 'Askıda', 'cocuk' => '18 yaş altı', 'android' => 'Android', 'ios' => 'iOS', 'web' => 'Web'];
    private const SORTS = ['yeni' => 'En yeni', 'eski' => 'En eski', 'ad' => 'Ada göre', 'son' => 'Son görülme'];

    public static function show(): void
    {
        $q = trim((string) ($_GET['q'] ?? ''));
        $filter = array_key_exists((string) ($_GET['filtre'] ?? ''), self::FILTERS) ? (string) ($_GET['filtre'] ?? '') : '';
        $sort = array_key_exists((string) ($_GET['sira'] ?? ''), self::SORTS) ? (string) $_GET['sira'] : 'yeni';
        $page = max(1, (int) ($_GET['sayfa'] ?? 1));

        $where = [];
        $params = [];
        if ($q !== '') {
            $like = '%' . addcslashes($q, '%_\\') . '%';
            // utf8mb4_unicode_ci: Türkçe harflerde büyük/küçük duyarsız
            $where[] = '(u.name LIKE ? OR u.email LIKE ?)';
            $params[] = $like;
            $params[] = '%' . addcslashes(mb_strtolower($q), '%_\\') . '%';
        }
        $where[] = match ($filter) {
            'pro' => Stats::proSql(),
            'askida' => 'u.suspended_at IS NOT NULL',
            'cocuk' => "u.age_group = 'minor'",
            'android', 'ios', 'web' => "EXISTS (SELECT 1 FROM devices fd WHERE fd.user_id = u.id AND fd.platform = '$filter')",
            default => '1',
        };
        $whereSql = implode(' AND ', $where);
        $order = match ($sort) {
            'eski' => 'u.id ASC',
            'ad' => 'u.name ASC, u.id ASC',
            'son' => 'son_gorulme IS NULL, son_gorulme DESC, u.id DESC',
            default => 'u.id DESC',
        };
        $total = (int) Db::value("SELECT COUNT(*) FROM users u WHERE $whereSql", $params);
        $pages = max(1, (int) ceil($total / self::PER_PAGE));
        $page = min($page, $pages);
        $rows = Db::all(
            "SELECT u.id, u.name, u.email, u.created_at, u.age_group, u.suspended_at,
                    (SELECT MAX(d.last_seen_at) FROM devices d WHERE d.user_id = u.id) AS son_gorulme,
                    (SELECT GROUP_CONCAT(DISTINCT d.platform ORDER BY d.platform SEPARATOR ', ') FROM devices d WHERE d.user_id = u.id) AS platformlar,
                    (SELECT COUNT(*) FROM circle_members cm WHERE cm.user_id = u.id) AS cemberler,
                    " . Stats::proSql() . " AS pro
               FROM users u WHERE $whereSql ORDER BY $order LIMIT " . self::PER_PAGE . ' OFFSET ' . (($page - 1) * self::PER_PAGE),
            $params
        );

        View::page('Kullanıcılar', 'kullanicilar', static function () use ($q, $filter, $sort, $page, $pages, $total, $rows): void {
            $opts = static fn (array $list, string $cur) => implode('', array_map(
                static fn ($k, $l) => '<option value="' . View::e($k) . '"' . ((string) $k === $cur ? ' selected' : '') . '>' . View::e($l) . '</option>',
                array_keys($list),
                $list
            ));
            echo '<h1>Kullanıcılar</h1>' . View::flash();
            echo '<form class="suzgec" method="get" action="/yonetim/kullanicilar" role="search">'
                . '<div class="alan"><label for="q">Ara</label><input id="q" type="search" name="q" value="' . View::e($q) . '" placeholder="Ad veya e-posta"></div>'
                . '<div class="alan"><label for="filtre">Süzgeç</label><select id="filtre" name="filtre">' . $opts(self::FILTERS, $filter) . '</select></div>'
                . '<div class="alan"><label for="sira">Sıralama</label><select id="sira" name="sira">' . $opts(self::SORTS, $sort) . '</select></div>'
                . '<button class="dugme kucuk" type="submit">Uygula</button></form>';
            echo '<p class="ipucu">' . View::n($total) . ' kullanıcı. Kullanıcıların konumları, yerleri ve geçmişi yönetim panelinde gösterilmez.</p>';
            if ($rows === []) {
                echo '<p class="bos">Bu aramaya uyan kullanıcı yok. Süzgeci “Tümü” yapıp tekrar deneyin.</p>';
                return;
            }
            echo '<div class="kaydir"><table class="tablo"><thead><tr><th>Ad</th><th>E-posta</th><th>Kayıt</th><th>Son görülme</th><th>Cihaz</th><th class="sayi">Çember</th><th>Pro</th><th>Durum</th></tr></thead><tbody>';
            foreach ($rows as $r) {
                echo '<tr><td><a href="/yonetim/kullanicilar/' . (int) $r['id'] . '">' . View::e($r['name']) . '</a>' . ($r['age_group'] === 'minor' ? ' <span class="durum">18-</span>' : '') . '</td>'
                    . '<td>' . View::e($r['email']) . '</td><td>' . View::dt($r['created_at'], false) . '</td><td>' . View::dt($r['son_gorulme']) . '</td>'
                    . '<td>' . View::e(self::platforms((string) $r['platformlar'])) . '</td><td class="sayi">' . View::n($r['cemberler']) . '</td>'
                    . '<td>' . ($r['pro'] ? '<span class="durum iyi">Pro</span>' : '') . '</td>'
                    . '<td>' . ($r['suspended_at'] !== null ? '<span class="durum kotu">Askıda</span>' : '<span class="durum">Etkin</span>') . '</td></tr>';
            }
            echo '</tbody></table></div>';
            if ($pages > 1) {
                $link = static fn (int $p) => '/yonetim/kullanicilar?' . http_build_query(['q' => $q, 'filtre' => $filter, 'sira' => $sort, 'sayfa' => $p]);
                echo '<nav class="sayfalama" aria-label="Sayfalar">'
                    . ($page > 1 ? '<a href="' . View::e($link($page - 1)) . '">Önceki</a>' : '')
                    . '<span>Sayfa ' . $page . ' / ' . $pages . '</span>'
                    . ($page < $pages ? '<a href="' . View::e($link($page + 1)) . '">Sonraki</a>' : '') . '</nav>';
            }
        });
    }

    public static function platforms(string $p): string
    {
        return $p === '' ? '—' : strtr($p, ['android' => 'Android', 'ios' => 'iOS', 'web' => 'Web']);
    }
}
