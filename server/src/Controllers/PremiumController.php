<?php
declare(strict_types=1);

namespace AilemNerede\Controllers;

use AilemNerede\Core\Auth;
use AilemNerede\Core\Db;
use AilemNerede\Core\HttpException;
use AilemNerede\Core\RateLimiter;
use AilemNerede\Core\Request;
use AilemNerede\Core\Response;
use AilemNerede\Core\V;
use AilemNerede\Services\Circles;
use AilemNerede\Services\Events;
use AilemNerede\Services\Features;
use AilemNerede\Services\Push;

/**
 * Tam paket altyapısı: sürüş raporları, kaza algılama, sohbet, abonelik.
 * Her uç nokta feature_flags ile korunur; bayrak kapalıyken 403 feature_disabled döner.
 */
final class PremiumController
{
    public static function features(Request $req): Response
    {
        $flags = [];
        foreach (Features::all() as $k => $f) {
            $flags[$k] = $f['enabled'];
        }
        return new Response([
            'flags' => (object) $flags,
            'premium' => ['active' => Features::userHasPremium(Auth::id())],
        ]);
    }

    // ---------- Sürüş raporları ----------

    public static function createTrip(Request $req): Response
    {
        Features::require('driving', Auth::id());
        $b = $req->body;
        $events = is_array($b['events'] ?? null) ? $b['events'] : [];
        $id = Db::transaction(static function () use ($b, $events) {
            $id = Db::insert('trips', [
                'user_id' => Auth::id(),
                'started_at' => substr(V::isoToUtc($b['started_at'] ?? null, 'started_at'), 0, 19),
                'ended_at' => substr(V::isoToUtc($b['ended_at'] ?? null, 'ended_at'), 0, 19),
                'start_lat' => V::num($b, 'start_lat', -90, 90, false),
                'start_lng' => V::num($b, 'start_lng', -180, 180, false),
                'end_lat' => V::num($b, 'end_lat', -90, 90, false),
                'end_lng' => V::num($b, 'end_lng', -180, 180, false),
                'distance_m' => V::int($b, 'distance_m', 0, 5_000_000),
                'max_speed_kmh' => V::num($b, 'max_speed_kmh', 0, 400, false),
                'avg_speed_kmh' => V::num($b, 'avg_speed_kmh', 0, 400, false),
                'hard_brakes' => V::int($b, 'hard_brakes', 0, 1000, false) ?? 0,
                'rapid_accels' => V::int($b, 'rapid_accels', 0, 1000, false) ?? 0,
                'speeding_events' => V::int($b, 'speeding_events', 0, 1000, false) ?? 0,
                'phone_usage_s' => V::int($b, 'phone_usage_s', 0, 86400, false) ?? 0,
                'score' => V::int($b, 'score', 0, 100, false),
            ]);
            foreach (array_slice($events, 0, 500) as $e) {
                if (!is_array($e)) {
                    continue;
                }
                Db::insert('drive_events', [
                    'trip_id' => $id,
                    'type' => V::oneOf($e, 'type', ['hard_brake', 'rapid_accel', 'speeding', 'phone_usage']),
                    'lat' => V::num($e, 'lat', -90, 90, false),
                    'lng' => V::num($e, 'lng', -180, 180, false),
                    'value' => V::num($e, 'value', -10000, 10000, false),
                    'occurred_at' => substr(V::isoToUtc($e['occurred_at'] ?? null, 'occurred_at'), 0, 19),
                ]);
            }
            return $id;
        });
        return new Response(['id' => $id], 201);
    }

    public static function trips(Request $req): Response
    {
        Features::require('driving', Auth::id());
        $cid = $req->intParam('id');
        $target = $req->intParam('uid');
        if (!Circles::canSeeLocation($cid, Auth::id(), $target)) {
            throw HttpException::forbidden();
        }
        $rows = Db::all('SELECT * FROM trips WHERE user_id = ? ORDER BY started_at DESC LIMIT 50', [$target]);
        return new Response(['trips' => $rows]);
    }

    // ---------- Kaza algılama ----------

    public static function crash(Request $req): Response
    {
        Features::require('crash_detection', Auth::id());
        $uid = Auth::id();
        RateLimiter::hit('crash:' . $uid, 5, 3600);
        $b = $req->body;
        $id = Db::insert('crash_events', [
            'user_id' => $uid,
            'lat' => V::num($b, 'lat', -90, 90, false),
            'lng' => V::num($b, 'lng', -180, 180, false),
            'g_force' => V::num($b, 'g_force', 0, 100, false),
            'speed_kmh' => V::num($b, 'speed_kmh', 0, 400, false),
            'status' => 'confirmed',
            'detected_at' => substr(V::isoToUtc($b['detected_at'] ?? gmdate('c'), 'detected_at'), 0, 19),
        ]);
        foreach (Circles::ofUser($uid) as $c) {
            Events::emit((int) $c['id'], $uid, 'crash_detected', [
                'name' => Auth::user()['name'], 'lat' => $b['lat'] ?? null, 'lng' => $b['lng'] ?? null,
            ], null, $id);
        }
        return new Response(['id' => $id], 201);
    }

    public static function crashStatus(Request $req): Response
    {
        Features::require('crash_detection', Auth::id());
        $id = $req->intParam('cid');
        $status = V::oneOf($req->body, 'status', ['false_alarm', 'responded']);
        Db::run('UPDATE crash_events SET status = ? WHERE id = ? AND user_id = ?', [$status, $id, Auth::id()]);
        return new Response(['ok' => true]);
    }

    // ---------- Çember sohbeti ----------

    public static function messages(Request $req): Response
    {
        Features::require('chat', Auth::id());
        $cid = $req->intParam('id');
        Circles::requireMember($cid, Auth::id());
        $after = $req->query['after_id'] ?? null;
        if ($after !== null && ctype_digit($after)) {
            $rows = Db::all('SELECT m.id, m.sender_id, u.name AS sender_name, m.body, m.created_at FROM messages m JOIN users u ON u.id = m.sender_id
                              WHERE m.circle_id = ? AND m.id > ? AND m.deleted_at IS NULL ORDER BY m.id ASC LIMIT 100', [$cid, (int) $after]);
        } else {
            $rows = array_reverse(Db::all('SELECT m.id, m.sender_id, u.name AS sender_name, m.body, m.created_at FROM messages m JOIN users u ON u.id = m.sender_id
                              WHERE m.circle_id = ? AND m.deleted_at IS NULL ORDER BY m.id DESC LIMIT 50', [$cid]));
        }
        if ($rows !== []) {
            $last = (int) $rows[count($rows) - 1]['id'];
            Db::run('INSERT INTO message_reads (circle_id, user_id, last_read_id) VALUES (?, ?, ?)
                     ON DUPLICATE KEY UPDATE last_read_id = GREATEST(last_read_id, VALUES(last_read_id))', [$cid, Auth::id(), $last]);
        }
        return new Response(['messages' => array_map(static fn ($r) => [
            'id' => (int) $r['id'],
            'sender_id' => (int) $r['sender_id'],
            'sender_name' => $r['sender_name'],
            'body' => $r['body'],
            'created_at' => Circles::iso((string) $r['created_at']),
        ], $rows)]);
    }

    public static function sendMessage(Request $req): Response
    {
        Features::require('chat', Auth::id());
        $cid = $req->intParam('id');
        $uid = Auth::id();
        Circles::requireMember($cid, $uid);
        RateLimiter::hit('chat:' . $uid, 60, 60);
        $body = (string) V::str($req->body, 'body', 1, 2000);
        $id = Db::insert('messages', ['circle_id' => $cid, 'sender_id' => $uid, 'body' => $body]);
        $name = (string) Auth::user()['name'];
        Push::toUsers(Circles::memberIds($cid, $uid), "💬 $name", mb_substr($body, 0, 120), [
            'type' => 'chat', 'circle_id' => $cid, 'message_id' => $id,
        ], 'chat');
        return new Response(['id' => $id], 201);
    }

    // ---------- Abonelik ----------

    /**
     * Mağaza makbuzunu kaydeder. Gerçek doğrulama (App Store Server API / Google Play Developer API)
     * docs/TAM-PAKET.md içinde anlatılan adımlarla eklenecek; o zamana kadar 'pending_verification' kalır.
     */
    public static function verifySubscription(Request $req): Response
    {
        Features::require('premium', Auth::id());
        $b = $req->body;
        $cid = V::int($b, 'circle_id', 1, PHP_INT_MAX);
        Circles::requireMember((int) $cid, Auth::id());
        $id = Db::insert('subscriptions', [
            'user_id' => Auth::id(),
            'circle_id' => $cid,
            'platform' => V::oneOf($b, 'platform', ['apple', 'google']),
            'product_id' => V::str($b, 'product_id', 1, 120),
            'original_transaction_id' => V::str($b, 'transaction_id', 1, 190, false),
            'receipt' => V::str($b, 'receipt', 1, 200000),
            'status' => 'pending_verification',
        ]);
        return new Response(['id' => $id, 'status' => 'pending_verification'], 202);
    }

    public static function subscriptionStatus(Request $req): Response
    {
        $rows = Db::all(
            'SELECT s.id, s.circle_id, s.platform, s.product_id, s.status, s.expires_at FROM subscriptions s
               JOIN circle_members cm ON cm.circle_id = s.circle_id WHERE cm.user_id = ? ORDER BY s.id DESC',
            [Auth::id()]
        );
        return new Response(['premium' => Features::userHasPremium(Auth::id()), 'subscriptions' => $rows]);
    }
}
