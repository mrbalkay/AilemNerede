<?php
declare(strict_types=1);

namespace AilemNerede\Controllers;

use AilemNerede\Core\Auth;
use AilemNerede\Core\Db;
use AilemNerede\Core\Dil;
use AilemNerede\Core\HttpException;
use AilemNerede\Core\Request;
use AilemNerede\Core\Response;
use AilemNerede\Core\V;
use AilemNerede\Services\Circles;
use AilemNerede\Services\Events;
use AilemNerede\Services\Plans;

final class PlaceController
{
    /** Ücretsiz paketteki sınır; Pro'da Plans::PRO_MAX_PLACES */
    public const MAX_PLACES = Plans::FREE_MAX_PLACES;
    public const ICONS = ['home', 'school', 'work', 'gym', 'shop', 'family', 'park', 'hospital', 'pin'];

    public static function index(Request $req): Response
    {
        $cid = $req->intParam('id');
        Circles::requireMember($cid, Auth::id());
        $rows = Db::all(
            'SELECT p.*, s.notify_arrive, s.notify_leave FROM places p
               LEFT JOIN place_alert_settings s ON s.place_id = p.id AND s.user_id = ?
              WHERE p.circle_id = ? ORDER BY p.name',
            [Auth::id(), $cid]
        );
        return new Response(['places' => array_map([self::class, 'out'], $rows)]);
    }

    public static function create(Request $req): Response
    {
        $cid = $req->intParam('id');
        Circles::requireMember($cid, Auth::id());
        $max = Plans::maxPlaces($cid);
        if ((int) Db::value('SELECT COUNT(*) FROM places WHERE circle_id = ?', [$cid]) >= $max) {
            throw HttpException::conflict('too_many_places', Dil::t("Bir çemberde en fazla $max yer tanımlanabilir.", "A circle can have up to $max places.")
                . ($max < Plans::PRO_MAX_PLACES ? Dil::t(' Pro pakette ' . Plans::PRO_MAX_PLACES . ' yer.', ' Pro allows ' . Plans::PRO_MAX_PLACES . '.') : ''));
        }
        $b = $req->body;
        $id = Db::insert('places', [
            'circle_id' => $cid,
            'name' => V::str($b, 'name', 1, 60),
            'icon' => V::oneOf($b, 'icon', self::ICONS, 'pin'),
            'lat' => V::num($b, 'lat', -90, 90),
            'lng' => V::num($b, 'lng', -180, 180),
            'radius_m' => V::int($b, 'radius_m', 50, 2000, false) ?? 150,
            'created_by' => Auth::id(),
        ]);
        Events::emit($cid, Auth::id(), 'place_created', ['name' => Auth::user()['name'], 'place_name' => $b['name']], $id, null, null, false);
        return new Response(['place' => self::load($id)], 201);
    }

    public static function update(Request $req): Response
    {
        $place = self::requirePlace($req->intParam('pid'));
        $b = $req->body;
        $fields = [];
        if (array_key_exists('name', $b)) {
            $fields['name'] = V::str($b, 'name', 1, 60);
        }
        if (array_key_exists('icon', $b)) {
            $fields['icon'] = V::oneOf($b, 'icon', self::ICONS);
        }
        if (array_key_exists('lat', $b) || array_key_exists('lng', $b)) {
            $fields['lat'] = V::num($b, 'lat', -90, 90);
            $fields['lng'] = V::num($b, 'lng', -180, 180);
        }
        if (array_key_exists('radius_m', $b)) {
            $fields['radius_m'] = V::int($b, 'radius_m', 50, 2000);
        }
        if ($fields !== []) {
            $set = implode(', ', array_map(static fn ($k) => "$k = ?", array_keys($fields)));
            Db::run("UPDATE places SET $set WHERE id = ?", [...array_values($fields), $place['id']]);
            if (isset($fields['lat']) || isset($fields['radius_m'])) {
                // Konum/yarıçap değişince giriş durumunu sıfırla; sonraki konumda yeniden hesaplanır
                Db::run('DELETE FROM place_presence WHERE place_id = ?', [$place['id']]);
            }
        }
        return new Response(['place' => self::load((int) $place['id'])]);
    }

    public static function delete(Request $req): Response
    {
        $place = self::requirePlace($req->intParam('pid'));
        Db::run('DELETE FROM places WHERE id = ?', [$place['id']]);
        return new Response([], 204);
    }

    /** Kişisel bildirim tercihi: bu yer için varış/ayrılış bildirimi al */
    public static function alerts(Request $req): Response
    {
        $place = self::requirePlace($req->intParam('pid'));
        $arrive = V::bool($req->body, 'notify_arrive');
        $leave = V::bool($req->body, 'notify_leave');
        Db::run(
            'INSERT INTO place_alert_settings (place_id, user_id, notify_arrive, notify_leave) VALUES (?, ?, ?, ?)
             ON DUPLICATE KEY UPDATE notify_arrive = VALUES(notify_arrive), notify_leave = VALUES(notify_leave)',
            [$place['id'], Auth::id(), (int) $arrive, (int) $leave]
        );
        return new Response(['place' => self::load((int) $place['id'])]);
    }

    /** @return array<string,mixed> */
    private static function requirePlace(int $pid): array
    {
        $p = Db::one('SELECT * FROM places WHERE id = ?', [$pid]);
        if ($p === null) {
            throw HttpException::notFound(Dil::t('Yer bulunamadı.', 'Place not found.'));
        }
        Circles::requireMember((int) $p['circle_id'], Auth::id());
        return $p;
    }

    /** @return array<string,mixed> */
    private static function load(int $id): array
    {
        $row = Db::one(
            'SELECT p.*, s.notify_arrive, s.notify_leave FROM places p
               LEFT JOIN place_alert_settings s ON s.place_id = p.id AND s.user_id = ?
              WHERE p.id = ?',
            [Auth::id(), $id]
        );
        return self::out($row ?? []);
    }

    /** @param array<string,mixed> $r @return array<string,mixed> */
    public static function out(array $r): array
    {
        return [
            'id' => (int) $r['id'],
            'circle_id' => (int) $r['circle_id'],
            'name' => $r['name'],
            'icon' => $r['icon'],
            'lat' => (float) $r['lat'],
            'lng' => (float) $r['lng'],
            'radius_m' => (int) $r['radius_m'],
            'notify_arrive' => $r['notify_arrive'] === null ? true : (bool) $r['notify_arrive'],
            'notify_leave' => $r['notify_leave'] === null ? true : (bool) $r['notify_leave'],
            'created_at' => Circles::iso((string) $r['created_at']),
        ];
    }
}
