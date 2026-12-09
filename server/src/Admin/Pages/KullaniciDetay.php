<?php
declare(strict_types=1);

namespace AilemNerede\Admin\Pages;

use AilemNerede\Admin\AdminAuth;
use AilemNerede\Admin\Stats;
use AilemNerede\Admin\View;
use AilemNerede\Core\Db;
use AilemNerede\Services\Accounts;

/**
 * Kullanıcı ayrıntısı: hesap, rızalar, cihazlar, çember üyelikleri, abonelikler.
 * Konum, yer, geçmiş ve sohbet bilinçli olarak yoktur.
 */
final class KullaniciDetay
{
    private const CONSENTS = [
        'kvkk_notice' => 'KVKK aydınlatma metni',
        'location' => 'Konum paylaşımı açık rızası',
        'push_abroad' => 'Bildirimlerin yurt dışı üzerinden iletilmesi',
        'ota_abroad' => 'Küçük güncellemelerin yurt dışından (Shorebird) alınması',
        'parental' => 'Veli onayı',
        'trip_summary' => 'Hız ve yolculuk özeti paylaşımı',
        'crash_detection' => 'Kaza algılama',
    ];

    public static function show(int $id, string $error = '', int $status = 200): void
    {
        $u = Db::one('SELECT id, name, email, age_group, locale, created_at, suspended_at, kaza_beta FROM users WHERE id = ?', [$id]);
        if ($u === null) {
            View::page('Kullanıcı bulunamadı', 'kullanicilar', static function (): void {
                echo '<h1>Kullanıcı bulunamadı</h1><p>Hesap silinmiş olabilir. <a href="/yonetim/kullanicilar">Kullanıcı listesine dön</a></p>';
            }, 404);
            return;
        }
        $consents = Db::all('SELECT type, version, granted, created_at FROM consents WHERE user_id = ? ORDER BY id DESC', [$id]);
        $devices = Db::all('SELECT platform, model, app_version, push_token IS NOT NULL AS bildirim, created_at, last_seen_at FROM devices WHERE user_id = ? ORDER BY last_seen_at DESC', [$id]);
        $circles = Db::all(
            'SELECT c.name, cm.role, cm.joined_at, (SELECT COUNT(*) FROM circle_members x WHERE x.circle_id = c.id) AS uye
               FROM circle_members cm JOIN circles c ON c.id = cm.circle_id WHERE cm.user_id = ? ORDER BY cm.joined_at',
            [$id]
        );
        $subs = Db::all('SELECT platform, product_id, status, expires_at, created_at FROM subscriptions WHERE user_id = ? ORDER BY id DESC', [$id]);
        $active30 = (int) Db::value('SELECT COUNT(*) FROM user_activity_days WHERE user_id = ? AND day >= ?', [$id, Stats::since(30)]);
        $pro = (bool) Db::value('SELECT ' . Stats::proSql('?'), [$id]);

        View::page((string) $u['name'], 'kullanicilar', static function () use ($u, $consents, $devices, $circles, $subs, $active30, $pro, $error): void {
            $id = (int) $u['id'];
            echo '<p class="geri"><a href="/yonetim/kullanicilar">Kullanıcılar</a></p>';
            echo '<h1>' . View::e($u['name']) . '</h1>' . View::flash();
            if ($error !== '') {
                echo '<p class="bildiri hata" role="alert">' . View::e($error) . '</p>';
            }
            echo '<dl class="bilgi">'
                . '<dt>E-posta</dt><dd>' . View::e($u['email']) . '</dd>'
                . '<dt>Durum</dt><dd>' . ($u['suspended_at'] !== null ? '<span class="durum kotu">Askıda</span> ' . View::dt($u['suspended_at']) . ' tarihinden beri' : '<span class="durum">Etkin</span>') . '</dd>'
                . '<dt>Yaş grubu</dt><dd>' . ($u['age_group'] === 'minor' ? '13-17 yaş (veli onaylı)' : 'Yetişkin') . '</dd>'
                . '<dt>Kayıt</dt><dd>' . View::dt($u['created_at']) . '</dd>'
                . '<dt>Son 30 günde aktif</dt><dd>' . View::n($active30) . ' gün</dd>'
                . '<dt>Pro</dt><dd>' . ($pro ? '<span class="durum iyi">Pro</span>' : 'Hayır') . '</dd>'
                . '<dt>Kaza algılama beta</dt><dd><span data-k="kaza-beta">' . ($u['kaza_beta'] ? 'Açık' : 'Kapalı') . '</span></dd></dl>';

            echo '<h2>Çember üyelikleri</h2>' . self::table(['Çember', 'Rol', 'Üye', 'Katılma'], array_map(static fn ($c) => [
                View::e($c['name']), $c['role'] === 'admin' ? 'Yönetici' : 'Üye', View::n($c['uye']), View::dt($c['joined_at'], false),
            ], $circles), 'Hiçbir çembere üye değil.');
            echo '<h2>Cihazlar</h2>' . self::table(['Platform', 'Model', 'Uygulama sürümü', 'Bildirim', 'İlk giriş', 'Son görülme'], array_map(static fn ($d) => [
                View::e(Kullanicilar::platforms((string) $d['platform'])), View::e($d['model'] ?? '—'), View::e($d['app_version'] ?? '—'),
                $d['bildirim'] ? 'Açık' : 'Kapalı', View::dt($d['created_at'], false), View::dt($d['last_seen_at']),
            ], $devices), 'Kayıtlı cihaz yok.');
            echo '<h2>Rızalar</h2>' . self::table(['Metin', 'Sürüm', 'Karar', 'Tarih'], array_map(static fn ($c) => [
                View::e(self::CONSENTS[$c['type']] ?? $c['type']), View::e($c['version']), $c['granted'] ? 'Verdi' : 'Geri aldı', View::dt($c['created_at']),
            ], $consents), 'Rıza kaydı yok.');
            echo '<h2>Abonelikler</h2>' . self::table(['Mağaza', 'Ürün', 'Durum', 'Bitiş', 'Başlangıç'], array_map(static fn ($s) => [
                $s['platform'] === 'apple' ? 'App Store' : 'Google Play', View::e($s['product_id']), View::e(Pro::STATUS[$s['status']] ?? $s['status']),
                View::dt($s['expires_at'], false), View::dt($s['created_at'], false),
            ], $subs), 'Abonelik satın almamış.');

            echo '<h2>İşlemler</h2><div class="islemler">';
            $csrf = View::csrfField();
            if ($u['suspended_at'] === null) {
                echo '<form method="post" action="/yonetim/kullanicilar/' . $id . '/askiya-al">' . $csrf
                    . '<p>Askıya alınan kullanıcının tüm oturumları kapanır, giriş yapamaz, bildirim almaz. Verileri silinmez.</p>'
                    . '<button class="dugme ikincil" type="submit">Askıya al</button></form>';
            } else {
                echo '<form method="post" action="/yonetim/kullanicilar/' . $id . '/askidan-cikar">' . $csrf
                    . '<p>Kullanıcı yeniden giriş yapabilir.</p><button class="dugme ikincil" type="submit">Askıdan çıkar</button></form>';
            }
            // Gold mağazada yokken kaza algılamayı denemek için; Pro açmaz. Kişi ayrıca uygulamada izin vermelidir.
            if ($u['kaza_beta']) {
                echo '<form method="post" action="/yonetim/kullanicilar/' . $id . '/kaza-beta-kapat">' . $csrf
                    . '<p>Kaza algılama beta erişimi açık. Kapatılırsa kişi Gold çemberde değilse kaza bildirimi gönderemez; kayıtları silinmez.</p>'
                    . '<button class="dugme ikincil" type="submit">Kaza algılama betasını kapat</button></form>';
            } else {
                echo '<form method="post" action="/yonetim/kullanicilar/' . $id . '/kaza-beta-ac">' . $csrf
                    . '<p>Kaza algılamayı Gold paket olmadan denemesi için beta erişimi verir. Özellik bayrağı açık olmalı ve kişi uygulamada izin vermelidir.</p>'
                    . '<button class="dugme ikincil" type="submit">Kaza algılama betasını aç</button></form>';
            }
            echo '<form method="post" action="/yonetim/kullanicilar/' . $id . '/sil" class="tehlike">' . $csrf
                . '<p>Hesap ve bağlı tüm veriler kalıcı olarak silinir; yönettiği çemberlerde yönetim başka üyeye geçer. Geri alınamaz.</p>'
                . '<div class="alan"><label for="onay">Onay için kullanıcının e-posta adresini yazın</label><input id="onay" name="onay" type="text" autocomplete="off" required></div>'
                . '<button class="dugme tehlikeli" type="submit">Hesabı sil</button></form></div>';
        }, $status);
    }

    public static function post(int $id, string $action): void
    {
        $u = Db::one('SELECT id, email FROM users WHERE id = ?', [$id]);
        if ($u === null) {
            self::show($id);
            return;
        }
        $target = "user:$id";
        switch ($action) {
            case 'askiya-al':
                Accounts::suspend($id);
                AdminAuth::audit('user.suspend', $target);
                View::redirect("/yonetim/kullanicilar/$id?m=askiya-alindi");
                return;
            case 'askidan-cikar':
                Accounts::unsuspend($id);
                AdminAuth::audit('user.unsuspend', $target);
                View::redirect("/yonetim/kullanicilar/$id?m=askidan-cikti");
                return;
            case 'kaza-beta-ac':
            case 'kaza-beta-kapat':
                $ac = $action === 'kaza-beta-ac';
                Db::run('UPDATE users SET kaza_beta = ? WHERE id = ?', [$ac ? 1 : 0, $id]);
                AdminAuth::audit($ac ? 'user.crash_beta_on' : 'user.crash_beta_off', $target);
                View::redirect("/yonetim/kullanicilar/$id?m=" . ($ac ? 'kaza-beta-acik' : 'kaza-beta-kapali'));
                return;
            case 'sil':
                if (mb_strtolower(trim((string) ($_POST['onay'] ?? ''))) !== mb_strtolower((string) $u['email'])) {
                    self::show($id, 'Onay metni kullanıcının e-posta adresiyle eşleşmiyor; hesap silinmedi.', 400);
                    return;
                }
                Accounts::delete($id);
                AdminAuth::audit('user.delete', $target); // silinen kişinin e-postası günlükte tutulmaz (KVKK)
                View::redirect('/yonetim/kullanicilar?m=silindi');
                return;
        }
        self::show($id);
    }

    /** @param list<string> $head @param list<list<string>> $rows hücreler önceden kaçışlanmış */
    private static function table(array $head, array $rows, string $empty): string
    {
        if ($rows === []) {
            return '<p class="bos">' . $empty . '</p>';
        }
        return '<div class="kaydir"><table class="tablo"><thead><tr>' . implode('', array_map(static fn ($h) => "<th>$h</th>", $head)) . '</tr></thead><tbody>'
            . implode('', array_map(static fn ($r) => '<tr><td>' . implode('</td><td>', $r) . '</td></tr>', $rows)) . '</tbody></table></div>';
    }
}
