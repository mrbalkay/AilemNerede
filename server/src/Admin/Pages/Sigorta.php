<?php
declare(strict_types=1);

namespace AilemNerede\Admin\Pages;

use AilemNerede\Admin\AdminAuth;
use AilemNerede\Admin\View;
use AilemNerede\Core\Db;
use AilemNerede\Services\Sigorta as S;

/** Gold ön gösterimi: sigorta teklif talepleri ve "Gold çıkınca haber ver" sayısı. */
final class Sigorta
{
    public const STATUS = ['new' => 'Yeni', 'contacted' => 'Arandı', 'closed' => 'Kapandı'];

    public static function show(): void
    {
        $byStatus = [];
        foreach (Db::all('SELECT status, COUNT(*) AS n FROM insurance_requests GROUP BY status') as $r) {
            $byStatus[(string) $r['status']] = (int) $r['n'];
        }
        $interest = (int) Db::value('SELECT COUNT(*) FROM gold_interest');
        $list = Db::all(
            'SELECT r.id, r.user_id, u.name, u.email, r.type, r.phone, r.note, r.lang, r.status, r.emailed_at, r.created_at
               FROM insurance_requests r JOIN users u ON u.id = r.user_id ORDER BY r.id DESC LIMIT 300'
        );
        $on = S::available();

        View::page('Sigorta', 'sigorta', static function () use ($byStatus, $interest, $list, $on): void {
            echo '<h1>Sigorta (Gold ön gösterimi)</h1>' . View::flash();
            if (!$on) {
                echo '<p class="bildiri hata" role="status">Teklif talebi kapalı: “Özellikler” sayfasında <b>gold_preview</b> ve <b>insurance_requests</b> açık olmalı, '
                    . 'config.php’de <b>insurance.agency_name</b> ve <b>insurance.agency_email</b> dolu olmalı. Kapalıyken uygulama “yakında” der.</p>';
            } else {
                echo '<p class="ipucu">Talepler <b>' . View::e(S::agencyEmail()) . '</b> adresine e-postayla da gider. Talepte konum, geçmiş ya da sürüş verisi yoktur.</p>';
            }
            echo '<div class="kutucuklar">'
                . '<div class="kutucuk"><span class="etiket">Yeni talep</span><span class="deger">' . View::n($byStatus['new'] ?? 0) . '</span></div>'
                . '<div class="kutucuk"><span class="etiket">Toplam talep</span><span class="deger">' . View::n(array_sum($byStatus)) . '</span><span class="not">son 2 yıl</span></div>'
                . '<div class="kutucuk"><span class="etiket">Gold bekleyen</span><span class="deger">' . View::n($interest) . '</span><span class="not">“Gold çıkınca haber ver” diyenler</span></div>'
                . '</div><h2>Talepler</h2>';
            if ($list === []) {
                echo '<p class="bos">Henüz talep yok.</p>';
                return;
            }
            echo '<div class="kaydir"><table class="tablo"><thead><tr><th>No</th><th>Tarih</th><th>Kişi</th><th>Tür</th><th>Telefon</th><th>Not</th><th>E-posta</th><th>Durum</th></tr></thead><tbody>';
            foreach ($list as $r) {
                $id = (int) $r['id'];
                $sec = '';
                foreach (self::STATUS as $k => $l) {
                    $sec .= '<option value="' . $k . '"' . ($r['status'] === $k ? ' selected' : '') . '>' . $l . '</option>';
                }
                echo '<tr><td>' . $id . '</td><td>' . View::dt($r['created_at']) . '</td>'
                    . '<td><a href="/yonetim/kullanicilar/' . (int) $r['user_id'] . '">' . View::e($r['name']) . '</a><br><span class="ipucu">' . View::e($r['email']) . ($r['lang'] === 'en' ? ' · EN' : '') . '</span></td>'
                    . '<td>' . View::e(S::NAMES[$r['type']][0] ?? $r['type']) . '</td><td>' . View::e($r['phone']) . '</td>'
                    . '<td>' . nl2br(View::e($r['note'] ?? '')) . '</td>'
                    . '<td>' . ($r['emailed_at'] !== null ? 'gönderildi' : '<b>gönderilemedi</b>') . '</td>'
                    . '<td><form method="post" action="/yonetim/sigorta">' . View::csrfField()
                    . '<input type="hidden" name="id" value="' . $id . '"><select name="status" aria-label="Talep ' . $id . ' durumu">' . $sec . '</select> '
                    . '<button class="dugme kucuk" type="submit">Kaydet</button></form></td></tr>';
            }
            echo '</tbody></table></div>';
        });
    }

    public static function post(): void
    {
        $id = (int) ($_POST['id'] ?? 0);
        $status = (string) ($_POST['status'] ?? '');
        if (!isset(self::STATUS[$status]) || Db::value('SELECT 1 FROM insurance_requests WHERE id = ?', [$id]) === null) {
            View::message('Kaydedilemedi', 'Talep ya da durum geçersiz.', 400);
            return;
        }
        Db::run('UPDATE insurance_requests SET status = ? WHERE id = ?', [$status, $id]);
        AdminAuth::audit('insurance.status', (string) $id, ['status' => $status]);
        View::redirect('/yonetim/sigorta?m=kaydedildi');
    }
}
