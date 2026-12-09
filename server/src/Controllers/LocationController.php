<?php
declare(strict_types=1);

namespace AilemNerede\Controllers;

use AilemNerede\Core\Auth;
use AilemNerede\Core\Config;
use AilemNerede\Core\Db;
use AilemNerede\Core\Dil;
use AilemNerede\Core\HttpException;
use AilemNerede\Core\RateLimiter;
use AilemNerede\Core\Request;
use AilemNerede\Core\Response;
use AilemNerede\Core\V;
use AilemNerede\Services\Circles;
use AilemNerede\Services\Events;
use AilemNerede\Services\Geo;
use AilemNerede\Services\Plans;
use AilemNerede\Services\SonKonum;
use AilemNerede\Services\Yolculuk;

final class LocationController
{
    public const MAX_BATCH = 200;
    public const BATTERY_LOW = 15;
    public const BATTERY_RESET = 25;
    /** Geofence kararı için kabul edilen en kötü doğruluk (m) */
    public const GEOFENCE_MAX_ACCURACY = 200.0;

    /**
     * Toplu konum yükleme. Uygulama çevrimdışıyken biriktirdiği noktaları da gönderir.
     * Gövde: { points: [{lat,lng,accuracy,speed,heading,altitude,recorded_at}], battery: {level, charging} }
     */
    public static function upload(Request $req): Response
    {
        $uid = Auth::id();
        // Araçtayken telefon ~5 sn'de bir gönderir
        RateLimiter::hit('loc:' . $uid, 720, 3600);
        $raw = $req->body['points'] ?? null;
        if (!is_array($raw) || $raw === [] || count($raw) > self::MAX_BATCH) {
            throw HttpException::badRequest(Dil::t('points 1-' . self::MAX_BATCH . ' öğe içermelidir.', 'points must contain 1-' . self::MAX_BATCH . ' items.'));
        }

        $battery = null;
        $charging = null;
        if (is_array($req->body['battery'] ?? null)) {
            $battery = V::int($req->body['battery'], 'level', 0, 100, false);
            $charging = isset($req->body['battery']['charging']) ? V::bool($req->body['battery'], 'charging') : null;
        }

        $now = time();
        $points = [];
        foreach ($raw as $p) {
            if (!is_array($p)) {
                throw HttpException::badRequest(Dil::t('Geçersiz nokta.', 'Invalid point.'));
            }
            $recorded = V::isoToUtc($p['recorded_at'] ?? null);
            $ts = strtotime(substr($recorded, 0, 19) . ' UTC');
            if ($ts < $now - 7 * 86400 || $ts > $now + 300) {
                continue; // çok eski veya gelecekteki noktalar yok sayılır
            }
            $points[] = [
                'lat' => (float) V::num($p, 'lat', -90, 90),
                'lng' => (float) V::num($p, 'lng', -180, 180),
                'accuracy' => V::num($p, 'accuracy', 0, 100000, false),
                'speed' => self::clampNullable(V::num($p, 'speed', -1, 200, false)),
                'heading' => self::clampNullable(V::num($p, 'heading', -1, 360, false)),
                'altitude' => V::num($p, 'altitude', -1000, 20000, false),
                // Geçersiz ya da bilinmeyen durum noktayı reddettirmez, yalnızca yok sayılır
                'activity' => SonKonum::aktivite($p['activity'] ?? null),
                'recorded_at' => $recorded,
                'ts' => $ts,
            ];
        }
        if ($points === []) {
            return new Response(['accepted' => 0, 'server_time' => gmdate('Y-m-d\TH:i:s\Z'), 'active_sos' => SafetyController::gelenler($uid)]);
        }
        usort($points, static fn ($a, $b) => strcmp($a['recorded_at'], $b['recorded_at']));

        Db::transaction(static function () use ($uid, $points, $battery, $charging) {
            // Kullanıcı satırı kilidi: rıza değişikliği (AuthController::updateConsents) ile aynı kullanıcının
            // yüklemeleri sırayla işlenir; geri alınan rızayla yolculuk yeniden oluşmaz. İlk okuma bu kilit
            // olduğu için işlemin sonraki okumaları rıza değişikliğinin sonucunu görür.
            Db::one('SELECT id FROM users WHERE id = ? FOR UPDATE', [$uid]);
            // 1) Geçmişe yaz (çoklu satır)
            $vals = [];
            $params = [];
            foreach ($points as $i => $p) {
                $isLast = $i === count($points) - 1;
                $vals[] = '(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)';
                array_push(
                    $params,
                    $uid, $p['lat'], $p['lng'], $p['accuracy'], $p['speed'], $p['heading'], $p['activity'], $p['altitude'],
                    $isLast ? $battery : null, $isLast && $charging !== null ? (int) $charging : null, $p['recorded_at']
                );
            }
            Db::run(
                'INSERT INTO locations (user_id, lat, lng, accuracy, speed, heading, activity, altitude, battery, charging, recorded_at) VALUES '
                . implode(', ', $vals),
                $params
            );

            // 2) Son konum: daha yeni ve haritadaki iyi konumu bozmayan en yeni nokta (SonKonum)
            $prev = Db::one('SELECT recorded_at, accuracy, battery_low_notified FROM last_locations WHERE user_id = ? FOR UPDATE', [$uid]);
            $onceki = $prev === null ? null : [
                'accuracy' => $prev['accuracy'] !== null ? (float) $prev['accuracy'] : null,
                'ts' => (int) strtotime(substr((string) $prev['recorded_at'], 0, 19) . ' UTC'),
            ];
            $secilen = null;
            for ($i = count($points) - 1; $i >= 0; $i--) {
                if (SonKonum::guncellensinMi($onceki, ['accuracy' => $points[$i]['accuracy'] !== null ? (float) $points[$i]['accuracy'] : null, 'ts' => $points[$i]['ts']])) {
                    $secilen = $points[$i];
                    break;
                }
            }
            if ($secilen !== null) {
                Db::run(
                    'INSERT INTO last_locations (user_id, lat, lng, accuracy, speed, heading, activity, battery, charging, recorded_at)
                     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                     ON DUPLICATE KEY UPDATE lat = VALUES(lat), lng = VALUES(lng), accuracy = VALUES(accuracy),
                        speed = VALUES(speed), heading = VALUES(heading), activity = VALUES(activity),
                        battery = COALESCE(VALUES(battery), battery), charging = COALESCE(VALUES(charging), charging),
                        recorded_at = VALUES(recorded_at)',
                    [$uid, $secilen['lat'], $secilen['lng'], $secilen['accuracy'], $secilen['speed'], $secilen['heading'], $secilen['activity'],
                        $battery, $charging !== null ? (int) $charging : null, $secilen['recorded_at']]
                );
            } elseif ($battery !== null) {
                // Konum değişmese de pil bilgisi tazelenir
                Db::run(
                    'UPDATE last_locations SET battery = ?, charging = COALESCE(?, charging) WHERE user_id = ?',
                    [$battery, $charging !== null ? (int) $charging : null, $uid]
                );
            }

            // 3) Düşük pil uyarısı (tek sefer; şarj olunca veya %25 üstüne çıkınca sıfırlanır)
            if ($battery !== null) {
                $notified = $prev !== null && (int) $prev['battery_low_notified'] === 1;
                if (!$notified && $battery <= self::BATTERY_LOW && $charging !== true) {
                    Db::run('UPDATE last_locations SET battery_low_notified = 1 WHERE user_id = ?', [$uid]);
                    foreach (Circles::ofUser($uid, true) as $c) {
                        Events::emit((int) $c['id'], $uid, 'battery_low', ['name' => Auth::user()['name'], 'battery' => $battery]);
                    }
                } elseif ($notified && ($battery >= self::BATTERY_RESET || $charging === true)) {
                    Db::run('UPDATE last_locations SET battery_low_notified = 0 WHERE user_id = ?', [$uid]);
                }
            }

            // 4) Yer giriş/çıkış (sunucu tarafı geofence)
            self::evaluatePlaces($uid, $points);

            // 5) Sürüş özeti: biten yolculuk çembere bildirilir
            self::evaluateTrips($uid, $points);
        });

        return new Response([
            'accepted' => count($points),
            'server_time' => gmdate('Y-m-d\TH:i:s\Z'),
            // Firebase'siz yedek: arka plan servisi çemberdeki etkin SOS'ları yerel bildirimle gösterir
            'active_sos' => SafetyController::gelenler($uid),
        ]);
    }

    /** @param list<array<string,mixed>> $points kronolojik sıralı */
    private static function evaluatePlaces(int $uid, array $points): void
    {
        $places = Db::all(
            'SELECT p.*, c.name AS circle_name, pp.inside
               FROM circle_members cm
               JOIN places p ON p.circle_id = cm.circle_id
               JOIN circles c ON c.id = cm.circle_id
               LEFT JOIN place_presence pp ON pp.place_id = p.id AND pp.user_id = cm.user_id
              WHERE cm.user_id = ? AND cm.sharing_enabled = 1',
            [$uid]
        );
        if ($places === []) {
            return;
        }
        $usable = array_values(array_filter(
            $points,
            static fn ($p) => $p['accuracy'] === null || $p['accuracy'] <= self::GEOFENCE_MAX_ACCURACY
        ));
        if ($usable === []) {
            return;
        }
        // Eski (gecikmeli gelen) toplu noktalar sahte bildirim üretmesin: son 30 dk
        $recent = array_values(array_filter($usable, static fn ($p) => $p['ts'] >= time() - 1800));
        if ($recent === []) {
            return;
        }
        $name = (string) Auth::user()['name'];

        foreach ($places as $place) {
            $was = $place['inside'] === null ? null : (bool) $place['inside'];
            $state = $was;
            $changedAt = null;
            foreach ($recent as $p) {
                $d = Geo::distance((float) $place['lat'], (float) $place['lng'], $p['lat'], $p['lng']);
                $decision = Geo::insideDecision($d, (float) $place['radius_m'], $p['accuracy'], $state);
                if ($decision !== null && $decision !== $state) {
                    $state = $decision;
                    $changedAt = $p['recorded_at'];
                }
            }
            if ($state === null || $state === $was) {
                continue;
            }
            Db::run(
                'INSERT INTO place_presence (place_id, user_id, inside, changed_at) VALUES (?, ?, ?, ?)
                 ON DUPLICATE KEY UPDATE inside = VALUES(inside), changed_at = VALUES(changed_at)',
                [$place['id'], $uid, $state ? 1 : 0, substr((string) $changedAt, 0, 19)]
            );
            // İlk tespit (önceki durum bilinmiyor) bildirim üretmez, yalnızca durumu kaydeder
            if ($was === null) {
                continue;
            }
            $type = $state ? 'arrive' : 'leave';
            $recipients = self::alertRecipients((int) $place['id'], (int) $place['circle_id'], $uid, $type);
            Events::emit(
                (int) $place['circle_id'],
                $uid,
                $type,
                ['name' => $name, 'place_name' => $place['name'], 'at' => Circles::iso((string) $changedAt)],
                (int) $place['id'],
                null,
                $recipients
            );
        }
    }

    /** Biten yolculuğu bildirmek için en geç (sn): gecikmeli gelen eski noktalar bildirim üretmez, akışa yazılır */
    public const TRIP_PUSH_MAX_AGE = 1800;

    /** @param list<array<string,mixed>> $points kronolojik sıralı */
    private static function evaluateTrips(int $uid, array $points): void
    {
        // Yolculuk özeti ayrı, isteğe bağlı açık rızaya bağlıdır: rıza yoksa yolculuk izlenmez bile.
        // Rızadan önce kalmış yarım yolculuk durumu da silinir (rıza verilince yayımlanmasın).
        $riza = Db::value(
            "SELECT granted FROM consents WHERE user_id = ? AND type = 'trip_summary' ORDER BY id DESC LIMIT 1 LOCK IN SHARE MODE",
            [$uid]
        );
        if (!$riza) {
            Db::run('DELETE FROM trip_progress WHERE user_id = ?', [$uid]);
            return;
        }
        $row = Db::one('SELECT state FROM trip_progress WHERE user_id = ? FOR UPDATE', [$uid]);
        $state = $row !== null ? json_decode((string) $row['state'], true) : null;
        [$state, $done] = Yolculuk::ilerlet(is_array($state) ? $state : null, $points);
        Db::run(
            'INSERT INTO trip_progress (user_id, state) VALUES (?, ?) ON DUPLICATE KEY UPDATE state = VALUES(state)',
            [$uid, json_encode($state)]
        );
        if ($done === []) {
            return;
        }
        // Paylaşım hiçbir çemberde açık değilse özetin amacı yok: saklanmaz, bildirilmez
        $circles = Circles::ofUser($uid, true);
        if ($circles === []) {
            return;
        }
        $name = (string) Auth::user()['name'];
        foreach ($done as $t) {
            $tripId = Db::insert('trips', [
                'user_id' => $uid,
                'started_at' => gmdate('Y-m-d H:i:s', $t['bas_ts']),
                'ended_at' => gmdate('Y-m-d H:i:s', $t['bit_ts']),
                'start_lat' => $t['bas_lat'],
                'start_lng' => $t['bas_lng'],
                'end_lat' => $t['bit_lat'],
                'end_lng' => $t['bit_lng'],
                'distance_m' => (int) $t['mesafe_m'],
                'max_speed_kmh' => $t['en_hiz_kmh'],
                'avg_speed_kmh' => $t['ort_kmh'],
            ]);
            // Bildirimde konum yok: yalnızca ad, mesafe, süre ve en yüksek hız
            $data = [
                'name' => $name,
                'distance_m' => (int) $t['mesafe_m'],
                'duration_s' => (int) $t['sure_s'],
                'max_speed_kmh' => $t['en_hiz_kmh'],
                'ended_at' => gmdate('Y-m-d\TH:i:s\Z', $t['bit_ts']),
            ];
            $fresh = $t['bit_ts'] >= time() - self::TRIP_PUSH_MAX_AGE;
            foreach ($circles as $c) {
                Events::emit((int) $c['id'], $uid, 'trip_completed', $data, null, $tripId, null, $fresh);
            }
        }
    }

    /** @return list<int> */
    private static function alertRecipients(int $placeId, int $circleId, int $actorId, string $type): array
    {
        $col = $type === 'arrive' ? 'notify_arrive' : 'notify_leave';
        $rows = Db::all(
            "SELECT cm.user_id FROM circle_members cm
               LEFT JOIN place_alert_settings s ON s.place_id = ? AND s.user_id = cm.user_id
              WHERE cm.circle_id = ? AND cm.user_id <> ? AND COALESCE(s.$col, 1) = 1",
            [$placeId, $circleId, $actorId]
        );
        return array_map('intval', array_column($rows, 'user_id'));
    }

    /**
     * Günlük konum geçmişi. ?date=YYYY-MM-DD (Türkiye saatine göre gün).
     * Yalnızca aynı çemberdeki ve paylaşımı açık üyeler görülebilir.
     */
    public static function history(Request $req): Response
    {
        $cid = $req->intParam('id');
        $target = $req->intParam('uid');
        $me = Auth::id();
        Circles::requireMember($cid, $me);
        Circles::requireMember($cid, $target);
        if (!Circles::canSeeLocation($cid, $me, $target)) {
            throw HttpException::forbidden(Dil::t('Bu üye konum paylaşımını kapattı.', 'This member has turned off location sharing.'));
        }

        $tz = new \DateTimeZone((string) Config::get('app.timezone', 'Europe/Istanbul'));
        $dateStr = $req->query['date'] ?? (new \DateTimeImmutable('now', $tz))->format('Y-m-d');
        $day = \DateTimeImmutable::createFromFormat('!Y-m-d', $dateStr, $tz);
        if ($day === false) {
            throw HttpException::badRequest(Dil::t('date YYYY-MM-DD olmalıdır.', 'date must be in YYYY-MM-DD format.'));
        }
        $days = Plans::historyDays($cid);
        $oldest = (new \DateTimeImmutable('now', $tz))->setTime(0, 0)->modify("-$days days");
        if ($day < $oldest) {
            return new Response(['date' => $dateStr, 'points' => [], 'events' => [], 'retention_days' => $days]);
        }
        $utc = new \DateTimeZone('UTC');
        $from = $day->setTimezone($utc)->format('Y-m-d H:i:s');
        $to = $day->modify('+1 day')->setTimezone($utc)->format('Y-m-d H:i:s');

        $rows = Db::all(
            'SELECT lat, lng, accuracy, speed, activity, battery, recorded_at FROM locations
              WHERE user_id = ? AND recorded_at >= ? AND recorded_at < ?
              ORDER BY recorded_at',
            [$target, $from, $to]
        );
        $rows = array_values(array_filter($rows, static fn ($r) => $r['accuracy'] === null || (float) $r['accuracy'] <= 500));
        $rows = Geo::thin($rows, 1500);

        $events = Db::all(
            "SELECT * FROM events WHERE circle_id = ? AND actor_id = ? AND type IN ('arrive','leave','sos','battery_low','trip_completed')
               AND created_at >= ? AND created_at < ? ORDER BY id",
            [$cid, $target, $from, $to]
        );

        // Hız yalnızca güncel yolculuk rızasıyla (kişi kendininkini her zaman görür)
        $hiz = $target === $me || Circles::hizGorunur($target);

        return new Response([
            'date' => $dateStr,
            'retention_days' => $days,
            'points' => array_map(static fn ($r) => [
                'lat' => (float) $r['lat'],
                'lng' => (float) $r['lng'],
                'accuracy' => $r['accuracy'] !== null ? (float) $r['accuracy'] : null,
                'speed' => $hiz && $r['speed'] !== null ? (float) $r['speed'] : null,
                'activity' => $r['activity'],
                'battery' => $r['battery'] !== null ? (int) $r['battery'] : null,
                'recorded_at' => Circles::iso((string) $r['recorded_at']),
            ], $rows),
            'events' => array_map([Events::class, 'format'], $events),
        ]);
    }

    private static function clampNullable(?float $v): ?float
    {
        return $v === null || $v < 0 ? null : $v;
    }
}
