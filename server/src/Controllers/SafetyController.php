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

/** SOS, "Ben iyiyim" ve çember akışı */
final class SafetyController
{
    /** Sade görünüm ve "Ben iyiyim" bayrağı */
    public const SADE_BAYRAK = 'sade_gorunum';
    /** Bu süre içindeki ikinci "Ben iyiyim" yeni olay ve bildirim üretmez (kişi ve çember başına, sn) */
    public const CHECKIN_ARALIK_SN = 60;
    /** Kişi ve çember başına saatte en çok bu kadar "Ben iyiyim" olayı */
    public const CHECKIN_SAATTE = 20;
    /**
     * Firebase'siz yedek bildirim: bundan eski (dakika) ve hâlâ kapatılmamış SOS'lar listelenmez. Telefonu
     * uzun süre kapalı kalan kişiye saatler önceki uyarı yeni bir alarm gibi çalmasın; uygulamanın gösterildi
     * kaydı (3 gün) bu süreden uzundur, aynı SOS yeniden çalmaz.
     */
    public const GELEN_SOS_DK = 120;

    /**
     * SOS gönder: kullanıcının üye olduğu tüm çemberlere acil bildirim ve konum gider.
     * Konum paylaşımı kapalı olsa bile SOS konumu iletilir (kullanıcının açık eylemi).
     */
    public static function sos(Request $req): Response
    {
        $uid = Auth::id();
        RateLimiter::hit('sos:' . $uid, 10, 600);
        $b = $req->body;
        $lat = V::num($b, 'lat', -90, 90, false);
        $lng = V::num($b, 'lng', -180, 180, false);
        $acc = V::num($b, 'accuracy', 0, 100000, false);
        $msg = V::str($b, 'message', 1, 200, false);

        $circles = Circles::ofUser($uid);
        if ($circles === []) {
            throw HttpException::conflict('no_circle', Dil::t('SOS göndermek için önce bir çembere katılın.', 'Join a circle first to send an SOS.'));
        }

        $id = Db::transaction(static function () use ($uid, $lat, $lng, $acc, $msg, $circles) {
            // Önceki aktif SOS varsa onu güncelle (art arda basma)
            $existing = Db::value("SELECT id FROM sos_alerts WHERE user_id = ? AND status = 'active' AND created_at > UTC_TIMESTAMP() - INTERVAL 30 MINUTE", [$uid]);
            if ($existing) {
                Db::run('UPDATE sos_alerts SET lat = COALESCE(?, lat), lng = COALESCE(?, lng), accuracy = COALESCE(?, accuracy) WHERE id = ?', [$lat, $lng, $acc, $existing]);
            }
            $id = $existing ? (int) $existing : Db::insert('sos_alerts', [
                'user_id' => $uid, 'lat' => $lat, 'lng' => $lng, 'accuracy' => $acc, 'message' => $msg,
            ]);
            $name = (string) Auth::user()['name'];
            foreach ($circles as $c) {
                Events::emit((int) $c['id'], $uid, 'sos', [
                    'name' => $name,
                    'lat' => $lat,
                    'lng' => $lng,
                    'message' => $msg,
                ], null, $id);
            }
            return $id;
        });

        return new Response(['sos' => self::load($id)], 201);
    }

    /**
     * POST /circles/{id}/checkin {lat?, lng?, accuracy?}: sade görünümdeki "İyiyim" düğmesi. Akışa checkin yazılır,
     * çemberdeki diğer herkese sıradan (acil olmayan) bildirim gider; konum verildiyse olay verisinde saklanır.
     * Bu çemberde konum paylaşımı kapalıysa konum yazılmaz (SOS'un aksine; "İyiyim" paylaşım ayarını aşmaz).
     * 60 sn içindeki ikinci basış 200 {duplicate: true} döner (uygulama yine "iletildi" der); saatte 20'den fazlası 429.
     */
    public static function checkin(Request $req): Response
    {
        $uid = Auth::id();
        Features::require(self::SADE_BAYRAK, $uid);
        $cid = $req->intParam('id');
        $uye = Circles::requireMember($cid, $uid);
        $b = $req->body;
        $lat = V::num($b, 'lat', -90, 90, false);
        $lng = V::num($b, 'lng', -180, 180, false);
        if (($lat === null) !== ($lng === null)) {
            throw HttpException::badRequest(Dil::t("'lat' ve 'lng' birlikte gönderilmelidir.", "'lat' and 'lng' must be sent together."), ['field' => $lat === null ? 'lat' : 'lng']);
        }
        $acc = $lat !== null ? V::num($b, 'accuracy', 0, 100000, false) : null;
        $data = ['name' => (string) Auth::user()['name']];
        if ($lat !== null && (int) $uye['sharing_enabled'] === 1) {
            $data += ['lat' => $lat, 'lng' => $lng, 'accuracy' => $acc];
        }

        [$row, $yinelenen] = Db::transaction(static function () use ($cid, $uid, $data): array {
            // Aynı anda iki basış iki olay üretmesin: kişinin üyelik satırı kilitlenir
            Db::one('SELECT user_id FROM circle_members WHERE circle_id = ? AND user_id = ? FOR UPDATE', [$cid, $uid]);
            $son = Db::one(
                "SELECT * FROM events WHERE circle_id = ? AND actor_id = ? AND type = 'checkin'
                   AND created_at > UTC_TIMESTAMP() - INTERVAL ? SECOND ORDER BY id DESC LIMIT 1",
                [$cid, $uid, self::CHECKIN_ARALIK_SN]
            );
            if ($son !== null) {
                return [$son, true];
            }
            $saatte = (int) Db::value(
                "SELECT COUNT(*) FROM events WHERE circle_id = ? AND actor_id = ? AND type = 'checkin'
                   AND created_at > UTC_TIMESTAMP() - INTERVAL 1 HOUR",
                [$cid, $uid]
            );
            if ($saatte >= self::CHECKIN_SAATTE) {
                throw HttpException::tooMany();
            }
            $id = Events::emit($cid, $uid, 'checkin', $data);
            return [Db::one('SELECT * FROM events WHERE id = ?', [$id]), false];
        });

        return new Response(['duplicate' => $yinelenen, 'event' => Events::format($row)], $yinelenen ? 200 : 201);
    }

    public static function active(Request $req): Response
    {
        $uid = Auth::id();
        $rows = Db::all(
            "SELECT DISTINCT s.*, u.name FROM sos_alerts s
               JOIN users u ON u.id = s.user_id
               JOIN circle_members them ON them.user_id = s.user_id
               JOIN circle_members me ON me.circle_id = them.circle_id AND me.user_id = ?
              WHERE s.status = 'active' ORDER BY s.id DESC",
            [$uid]
        );
        return new Response(['alerts' => array_map([self::class, 'out'], $rows)]);
    }

    /**
     * GET /sos/incoming: kişinin çemberlerindeki BAŞKALARININ etkin SOS'ları (bildirim için gereken kadar).
     * Push (Firebase) kurulu olmasa ya da yurt dışı aktarım rızası verilmemiş olsa da Android arka plan
     * servisi bununla dakikada bir yoklar; konum yükleme yanıtı da aynı listeyi taşır.
     */
    public static function incoming(Request $req): Response
    {
        $uid = Auth::id();
        // Servis dakikada bir sorar; aynı kişinin birkaç cihazına yer kalsın
        RateLimiter::hit('sos-gelen:' . $uid, 300, 3600);
        return new Response(['active_sos' => self::gelenler($uid), 'server_time' => gmdate('Y-m-d\TH:i:s\Z')]);
    }

    /**
     * Kişinin üye olduğu çemberlerdeki diğer üyelerin son [GELEN_SOS_DK] dakikada açılmış etkin SOS'ları.
     * Konum, ileti ya da geçmiş içermez: kimlik, gönderen, ad, ortak çember (dokununca açılacak), açılış ve
     * son basış zamanı (pressed_at: aynı etkin SOS'a yeniden basılınca ilerler, uygulama yeniden çalar).
     * Çemberden ayrılan kişi (üyelik satırı silinir) ne görür ne görünür.
     * @return list<array{id:int,user_id:int,name:string,circle_id:int,created_at:?string,pressed_at:?string}>
     */
    public static function gelenler(int $uid): array
    {
        $rows = Db::all(
            'SELECT s.id, s.user_id, u.name, MIN(me.circle_id) AS circle_id, s.created_at,
                    (SELECT MAX(ev.created_at) FROM events ev
                      WHERE ev.actor_id = s.user_id AND ev.created_at >= s.created_at AND ev.type = \'sos\' AND ev.ref_id = s.id) AS pressed_at
               FROM circle_members me
               JOIN circle_members them ON them.circle_id = me.circle_id AND them.user_id <> me.user_id
               JOIN sos_alerts s ON s.user_id = them.user_id
               JOIN users u ON u.id = s.user_id
              WHERE me.user_id = ? AND s.status = \'active\' AND s.created_at > UTC_TIMESTAMP() - INTERVAL ' . self::GELEN_SOS_DK . ' MINUTE
              GROUP BY s.id, s.user_id, u.name, s.created_at
              ORDER BY s.id',
            [$uid]
        );
        return array_map(static fn (array $r): array => [
            'id' => (int) $r['id'],
            'user_id' => (int) $r['user_id'],
            'name' => (string) $r['name'],
            'circle_id' => (int) $r['circle_id'],
            'created_at' => Circles::iso((string) $r['created_at']),
            // Olay yazılamamışsa (olmamalı) açılış zamanı
            'pressed_at' => Circles::iso((string) ($r['pressed_at'] ?? $r['created_at'])),
        ], $rows);
    }

    /** SOS'u sahibi iptal eder ya da çemberden biri "ilgilendim" diye kapatır */
    public static function resolve(Request $req): Response
    {
        $id = $req->intParam('sid');
        $uid = Auth::id();
        $sos = Db::one('SELECT s.*, u.name FROM sos_alerts s JOIN users u ON u.id = s.user_id WHERE s.id = ?', [$id]);
        if ($sos === null) {
            throw HttpException::notFound();
        }
        $owner = (int) $sos['user_id'];
        if ($owner !== $uid) {
            $shared = Db::value(
                'SELECT 1 FROM circle_members a JOIN circle_members b ON a.circle_id = b.circle_id WHERE a.user_id = ? AND b.user_id = ? LIMIT 1',
                [$uid, $owner]
            );
            if (!$shared) {
                throw HttpException::notFound();
            }
        }
        if ($sos['status'] !== 'active') {
            return new Response(['sos' => self::load($id)]);
        }
        $status = $owner === $uid ? 'cancelled' : 'resolved';
        Db::run('UPDATE sos_alerts SET status = ?, resolved_at = UTC_TIMESTAMP(), resolved_by = ? WHERE id = ?', [$status, $uid, $id]);
        foreach (Circles::ofUser($owner) as $c) {
            Events::emit((int) $c['id'], $uid, $status === 'cancelled' ? 'sos_cancelled' : 'sos_resolved', [
                'name' => $sos['name'],
                'by' => Auth::user()['name'],
            ], null, $id, Circles::memberIds((int) $c['id'], $uid));
        }
        return new Response(['sos' => self::load($id)]);
    }

    /** Çember akışı. ?after_id= ile yalnızca yeni olaylar (yoklama), yoksa en yeni 50. */
    public static function events(Request $req): Response
    {
        $cid = $req->intParam('id');
        Circles::requireMember($cid, Auth::id());
        $limit = min(100, max(1, (int) ($req->query['limit'] ?? 50)));
        $after = $req->query['after_id'] ?? null;
        $before = $req->query['before_id'] ?? null;

        if ($after !== null && ctype_digit($after)) {
            $rows = Db::all("SELECT * FROM events WHERE circle_id = ? AND id > ? ORDER BY id ASC LIMIT $limit", [$cid, (int) $after]);
        } elseif ($before !== null && ctype_digit($before)) {
            $rows = Db::all("SELECT * FROM events WHERE circle_id = ? AND id < ? ORDER BY id DESC LIMIT $limit", [$cid, (int) $before]);
        } else {
            $rows = Db::all("SELECT * FROM events WHERE circle_id = ? ORDER BY id DESC LIMIT $limit", [$cid]);
        }
        return new Response(['events' => array_map([Events::class, 'format'], $rows)]);
    }

    /** @return array<string,mixed> */
    private static function load(int $id): array
    {
        $row = Db::one('SELECT s.*, u.name FROM sos_alerts s JOIN users u ON u.id = s.user_id WHERE s.id = ?', [$id]);
        return self::out($row ?? []);
    }

    /** @param array<string,mixed> $r @return array<string,mixed> */
    private static function out(array $r): array
    {
        return [
            'id' => (int) $r['id'],
            'user_id' => (int) $r['user_id'],
            'name' => $r['name'],
            'lat' => $r['lat'] !== null ? (float) $r['lat'] : null,
            'lng' => $r['lng'] !== null ? (float) $r['lng'] : null,
            'accuracy' => $r['accuracy'] !== null ? (float) $r['accuracy'] : null,
            'message' => $r['message'],
            'status' => $r['status'],
            'created_at' => Circles::iso((string) $r['created_at']),
            'resolved_at' => Circles::iso($r['resolved_at'] !== null ? (string) $r['resolved_at'] : null),
        ];
    }
}
