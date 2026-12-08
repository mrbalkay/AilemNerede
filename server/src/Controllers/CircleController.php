<?php
declare(strict_types=1);

namespace AilemNerede\Controllers;

use AilemNerede\Core\Auth;
use AilemNerede\Core\Db;
use AilemNerede\Core\Dil;
use AilemNerede\Core\HttpException;
use AilemNerede\Core\RateLimiter;
use AilemNerede\Core\Request;
use AilemNerede\Core\Response;
use AilemNerede\Core\V;
use AilemNerede\Services\Circles;
use AilemNerede\Services\Events;
use AilemNerede\Services\Features;
use AilemNerede\Services\Plans;
use AilemNerede\Services\Push;

final class CircleController
{
    public const MAX_MEMBERS = 20;
    public const MAX_CIRCLES_PER_USER = 10;

    public static function index(Request $req): Response
    {
        $rows = Db::all(
            'SELECT c.id, c.name, cm.role, cm.sharing_enabled,
                    (SELECT COUNT(*) FROM circle_members x WHERE x.circle_id = c.id) AS member_count
               FROM circle_members cm JOIN circles c ON c.id = cm.circle_id
              WHERE cm.user_id = ? ORDER BY cm.joined_at',
            [Auth::id()]
        );
        return new Response(['circles' => array_map(static fn ($r) => [
            'id' => (int) $r['id'],
            'name' => $r['name'],
            'role' => $r['role'],
            'sharing_enabled' => (bool) $r['sharing_enabled'],
            'member_count' => (int) $r['member_count'],
        ], $rows)]);
    }

    public static function create(Request $req): Response
    {
        $name = (string) V::str($req->body, 'name', 1, 60);
        $uid = Auth::id();
        RateLimiter::hit('circle-create:' . $uid, 10, 86400);
        if ((int) Db::value('SELECT COUNT(*) FROM circle_members WHERE user_id = ?', [$uid]) >= self::MAX_CIRCLES_PER_USER) {
            throw HttpException::conflict('too_many_circles', Dil::t('En fazla ' . self::MAX_CIRCLES_PER_USER . ' çembere üye olabilirsiniz.', 'You can be a member of up to ' . self::MAX_CIRCLES_PER_USER . ' circles.'));
        }
        $id = Db::transaction(static function () use ($name, $uid) {
            $id = Db::insert('circles', ['name' => $name, 'created_by' => $uid]);
            Db::insert('circle_members', ['circle_id' => $id, 'user_id' => $uid, 'role' => 'admin']);
            Circles::newInvite($id);
            return $id;
        });
        return new Response(self::detail($id, $uid), 201);
    }

    public static function show(Request $req): Response
    {
        $id = $req->intParam('id');
        Circles::requireMember($id, Auth::id());
        return new Response(self::detail($id, Auth::id()));
    }

    public static function update(Request $req): Response
    {
        $id = $req->intParam('id');
        Circles::requireAdmin($id, Auth::id());
        $name = (string) V::str($req->body, 'name', 1, 60);
        Db::run('UPDATE circles SET name = ? WHERE id = ?', [$name, $id]);
        return new Response(self::detail($id, Auth::id()));
    }

    public static function regenerateInvite(Request $req): Response
    {
        $id = $req->intParam('id');
        Circles::requireAdmin($id, Auth::id());
        return new Response(Circles::newInvite($id));
    }

    public static function join(Request $req): Response
    {
        $uid = Auth::id();
        RateLimiter::hit('join:' . $uid, 10, 3600);
        RateLimiter::hit('join-ip:' . $req->ip, 30, 3600);
        $code = strtoupper(preg_replace('/[\s-]/', '', (string) V::str($req->body, 'code', 6, 8)) ?? '');

        $circle = Db::one('SELECT * FROM circles WHERE invite_code = ?', [$code]);
        if ($circle === null || strtotime($circle['invite_expires_at'] . ' UTC') < time()) {
            throw new HttpException(404, 'invalid_code', Dil::t(
                'Davet kodu geçersiz veya süresi dolmuş. Çember yöneticisinden yeni kod isteyin.',
                'This invite code is invalid or has expired. Ask the circle admin for a new one.'
            ));
        }
        $cid = (int) $circle['id'];
        if (Db::value('SELECT 1 FROM circle_members WHERE circle_id = ? AND user_id = ?', [$cid, $uid])) {
            return new Response(self::detail($cid, $uid));
        }
        if ((int) Db::value('SELECT COUNT(*) FROM circle_members WHERE circle_id = ?', [$cid]) >= self::MAX_MEMBERS) {
            throw HttpException::conflict('circle_full', Dil::t('Bu çember dolu (en fazla ' . self::MAX_MEMBERS . ' üye).', 'This circle is full (up to ' . self::MAX_MEMBERS . ' members).'));
        }
        if ((int) Db::value('SELECT COUNT(*) FROM circle_members WHERE user_id = ?', [$uid]) >= self::MAX_CIRCLES_PER_USER) {
            throw HttpException::conflict('too_many_circles', Dil::t('En fazla ' . self::MAX_CIRCLES_PER_USER . ' çembere üye olabilirsiniz.', 'You can be a member of up to ' . self::MAX_CIRCLES_PER_USER . ' circles.'));
        }
        Db::insert('circle_members', ['circle_id' => $cid, 'user_id' => $uid, 'role' => 'member']);
        $u = Auth::user();
        Events::emit($cid, $uid, 'member_joined', ['name' => $u['name'], 'circle_name' => $circle['name']]);
        return new Response(self::detail($cid, $uid), 201);
    }

    /** Çemberden ayrılma (kendi) veya üye çıkarma (yönetici) */
    public static function removeMember(Request $req): Response
    {
        $cid = $req->intParam('id');
        $target = $req->intParam('uid');
        $me = Auth::id();
        $myMembership = Circles::requireMember($cid, $me);
        if ($target !== $me && $myMembership['role'] !== 'admin') {
            throw HttpException::forbidden(Dil::t('Üyeleri yalnızca çember yöneticisi çıkarabilir.', 'Only a circle admin can remove members.'));
        }
        $targetUser = Db::one(
            'SELECT u.name FROM circle_members cm JOIN users u ON u.id = cm.user_id WHERE cm.circle_id = ? AND cm.user_id = ?',
            [$cid, $target]
        );
        if ($targetUser === null) {
            throw HttpException::notFound(Dil::t('Üye bulunamadı.', 'Member not found.'));
        }
        Db::transaction(static function () use ($cid, $target, $targetUser, $myMembership) {
            Circles::removeMember($cid, $target);
            if (Db::value('SELECT 1 FROM circles WHERE id = ?', [$cid])) {
                Events::emit($cid, null, 'member_left', ['name' => $targetUser['name'], 'circle_name' => $myMembership['circle_name']]);
            }
        });
        return new Response([], 204);
    }

    public static function updateMember(Request $req): Response
    {
        $cid = $req->intParam('id');
        $target = $req->intParam('uid');
        Circles::requireAdmin($cid, Auth::id());
        Circles::requireMember($cid, $target);
        $role = V::oneOf($req->body, 'role', ['admin', 'member']);
        if ($role === 'member') {
            $admins = (int) Db::value("SELECT COUNT(*) FROM circle_members WHERE circle_id = ? AND role = 'admin'", [$cid]);
            $isAdmin = Db::value("SELECT 1 FROM circle_members WHERE circle_id = ? AND user_id = ? AND role = 'admin'", [$cid, $target]);
            if ($isAdmin && $admins <= 1) {
                throw HttpException::conflict('last_admin', Dil::t('Çemberde en az bir yönetici kalmalıdır.', 'A circle needs at least one admin.'));
            }
        }
        Db::run('UPDATE circle_members SET role = ? WHERE circle_id = ? AND user_id = ?', [$role, $cid, $target]);
        return new Response(self::detail($cid, Auth::id()));
    }

    /** Kişinin bu çemberle konum paylaşımını aç/kapat. Diğer üyeler bilgilendirilir (şeffaflık). */
    public static function setSharing(Request $req): Response
    {
        $cid = $req->intParam('id');
        $uid = Auth::id();
        $m = Circles::requireMember($cid, $uid);
        $enabled = V::bool($req->body, 'enabled');
        if ((bool) $m['sharing_enabled'] !== $enabled) {
            Db::run('UPDATE circle_members SET sharing_enabled = ? WHERE circle_id = ? AND user_id = ?', [$enabled ? 1 : 0, $cid, $uid]);
            Events::emit($cid, $uid, $enabled ? 'sharing_resumed' : 'sharing_paused', ['name' => Auth::user()['name']]);
        }
        return new Response(['sharing_enabled' => $enabled]);
    }

    /** "Konumunu güncelle" isteği: hedef cihaza sessiz push gider, uygulama yeni konum gönderir. */
    public static function ping(Request $req): Response
    {
        $cid = $req->intParam('id');
        $target = $req->intParam('uid');
        $me = Auth::id();
        Circles::requireMember($cid, $me);
        if (!Circles::canSeeLocation($cid, $me, $target)) {
            throw HttpException::forbidden(Dil::t('Bu üye konum paylaşımını kapattı.', 'This member has turned off location sharing.'));
        }
        RateLimiter::hit("ping:$me:$target", 2, 60);
        Push::toUsers([$target], '', '', ['type' => 'location_request', 'circle_id' => $cid, 'from' => $me], 'silent', true);
        return new Response(['ok' => true]);
    }

    /** @return array<string,mixed> */
    public static function detail(int $cid, int $viewerId): array
    {
        $c = Db::one('SELECT * FROM circles WHERE id = ?', [$cid]);
        if ($c === null) {
            throw HttpException::notFound(Dil::t('Çember bulunamadı.', 'Circle not found.'));
        }
        $rows = Db::all(
            "SELECT u.id, u.name, u.avatar_color, up.version AS photo_version, cm.role, cm.sharing_enabled, cm.joined_at,
                    ll.lat, ll.lng, ll.accuracy, ll.speed, ll.heading, ll.activity, ll.battery, ll.charging, ll.recorded_at,
                    (SELECT p.id FROM place_presence pp JOIN places p ON p.id = pp.place_id
                      WHERE pp.user_id = u.id AND pp.inside = 1 AND p.circle_id = cm.circle_id
                      ORDER BY pp.changed_at DESC LIMIT 1) AS place_id,
                    (SELECT pp.changed_at FROM place_presence pp JOIN places p ON p.id = pp.place_id
                      WHERE pp.user_id = u.id AND pp.inside = 1 AND p.circle_id = cm.circle_id
                      ORDER BY pp.changed_at DESC LIMIT 1) AS place_since,
                    (SELECT s.id FROM sos_alerts s WHERE s.user_id = u.id AND s.status = 'active'
                      ORDER BY s.id DESC LIMIT 1) AS sos_id
               FROM circle_members cm
               JOIN users u ON u.id = cm.user_id
               LEFT JOIN user_photos up ON up.user_id = u.id
               LEFT JOIN last_locations ll ON ll.user_id = u.id
              WHERE cm.circle_id = ?
              ORDER BY (u.id = ?) DESC, cm.joined_at",
            [$cid, $viewerId]
        );
        $placeNames = [];
        foreach (Db::all('SELECT id, name, icon FROM places WHERE circle_id = ?', [$cid]) as $p) {
            $placeNames[(int) $p['id']] = ['id' => (int) $p['id'], 'name' => $p['name'], 'icon' => $p['icon']];
        }

        $hareketAcik = Features::all()['activity_status']['enabled'] ?? false;
        $members = [];
        foreach ($rows as $r) {
            $uid = (int) $r['id'];
            $visible = $uid === $viewerId || (int) $r['sharing_enabled'] === 1;
            $hasLoc = $visible && $r['lat'] !== null;
            // Anlık hız ve yön yalnızca güncel yolculuk rızasıyla (kişi kendininkini her zaman görür)
            $hiz = $hasLoc && ($uid === $viewerId || Circles::hizGorunur($uid));
            $members[] = [
                'id' => $uid,
                'name' => $r['name'],
                'avatar_color' => $r['avatar_color'],
                'photo_version' => $r['photo_version'] !== null ? (int) $r['photo_version'] : null,
                'role' => $r['role'],
                'is_me' => $uid === $viewerId,
                'sharing_enabled' => (bool) $r['sharing_enabled'],
                'joined_at' => Circles::iso((string) $r['joined_at']),
                'location' => $hasLoc ? [
                    'lat' => (float) $r['lat'],
                    'lng' => (float) $r['lng'],
                    'accuracy' => $r['accuracy'] !== null ? (float) $r['accuracy'] : null,
                    'speed' => $hiz && $r['speed'] !== null ? (float) $r['speed'] : null,
                    'heading' => $hiz && $r['heading'] !== null ? (float) $r['heading'] : null,
                    ...($hareketAcik ? ['activity' => $r['activity']] : []),
                    'recorded_at' => Circles::iso((string) $r['recorded_at']),
                ] : null,
                'battery' => $hasLoc && $r['battery'] !== null ? [
                    'level' => (int) $r['battery'],
                    'charging' => (bool) $r['charging'],
                ] : null,
                'place' => $visible && $r['place_id'] !== null && isset($placeNames[(int) $r['place_id']])
                    ? $placeNames[(int) $r['place_id']] + ['since' => Circles::iso((string) $r['place_since'])]
                    : null,
                // SOS, paylaşım kapalı olsa bile görünür: kişi bilerek yardım istemiştir
                'sos_id' => $r['sos_id'] !== null ? (int) $r['sos_id'] : null,
            ];
        }

        $me = null;
        foreach ($members as $m) {
            if ($m['is_me']) {
                $me = $m;
            }
        }
        $expired = $c['invite_expires_at'] === null || strtotime($c['invite_expires_at'] . ' UTC') < time();

        return [
            'circle' => [
                'id' => $cid,
                'name' => $c['name'],
                'my_role' => $me['role'] ?? 'member',
                'my_sharing_enabled' => $me['sharing_enabled'] ?? true,
                'invite' => $expired ? null : [
                    'code' => $c['invite_code'],
                    'expires_at' => Circles::iso((string) $c['invite_expires_at']),
                    'url' => rtrim((string) \AilemNerede\Core\Config::get('app.base_url'), '/') . '/davet/' . $c['invite_code'],
                ],
                'created_at' => Circles::iso((string) $c['created_at']),
                // Paket: bütün çemberi kapsar (Pro: 90 gün geçmiş, 100 yer, sürüş raporu)
                'plan' => Plans::out($cid),
            ],
            'members' => $members,
            // Afet modu: etkin "İyi misin?" kontrolü (yoksa ya da afet_modu kapalıysa null)
            'disaster' => \AilemNerede\Services\Afet::cemberinKontrolu($cid, $viewerId),
            'server_time' => gmdate('Y-m-d\TH:i:s\Z'),
        ];
    }
}
