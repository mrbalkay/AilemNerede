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
use AilemNerede\Services\Abonelik;
use AilemNerede\Services\Circles;
use AilemNerede\Services\Events;
use AilemNerede\Services\Features;
use AilemNerede\Services\Kaza;
use AilemNerede\Services\Magaza;
use AilemNerede\Services\Plans;
use AilemNerede\Services\Push;
use AilemNerede\Services\Sigorta;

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
        $uid = Auth::id();
        return new Response([
            'flags' => (object) $flags,
            // own: kişinin kendi etkin aboneliği hangi çemberde (ikinci bir abonelik yerine taşınsın diye)
            'premium' => ['active' => Plans::userIsPro($uid), 'own' => Plans::ownSubscription($uid)],
            'store' => [
                // Eski uygulamalar bu listedeki her ürünü Pro kartında satar: yalnızca Pro ürünleri
                'products' => array_values(array_keys(array_filter(Magaza::products(), static fn ($t) => $t === Plans::PRO))),
                // Ürünler ve paketleri; Gold ürünleri yalnızca Gold satıştayken (gold_sale ve crash_detection açık)
                'items' => Magaza::satistakiUrunler(Magaza::goldSatista()),
            ],
            'gold' => ['interested' => (bool) Db::value('SELECT 1 FROM gold_interest WHERE user_id = ?', [$uid])],
            'insurance' => Sigorta::config(),
            // Kaza algılama: uygunluk (bayrak + Gold ya da beta), rıza durumu ve güncel rıza sürümü
            'crash_detection' => Kaza::durum($uid),
        ]);
    }

    // ---------- Sürüş raporları ----------

    /** Cihazın ölçtüğü ayrıntılı yolculuk (güvenli sürüş puanı, Gold yakında). Sürüş raporu bunu kullanmaz. */
    public static function createTrip(Request $req): Response
    {
        Features::require('driving_score', Auth::id());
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

    /**
     * Sürüş raporu (Pro): üyenin çemberin saklama süresi içindeki yolculukları ve özeti.
     * Yolculuklar yalnızca kişinin yolculuk özeti rızasıyla oluşur; hız güncel rıza sürümü ister.
     */
    public static function trips(Request $req): Response
    {
        $cid = $req->intParam('id');
        $target = $req->intParam('uid');
        $me = Auth::id();
        Circles::requireMember($cid, $me);
        Circles::requireMember($cid, $target);
        if (!(Features::all()['driving']['enabled'] ?? false)) {
            throw HttpException::featureDisabled('driving');
        }
        if (!Plans::isPro($cid)) {
            throw new HttpException(402, 'plan_required', Dil::t('Sürüş raporu Pro pakette.', 'Driving reports are part of Pro.'), ['plan' => Plans::PRO]);
        }
        if (!Circles::canSeeLocation($cid, $me, $target)) {
            throw HttpException::forbidden(Dil::t('Bu üye konum paylaşımını kapattı.', 'This member has turned off location sharing.'));
        }
        $days = Plans::historyDays($cid);
        $consent = $target === $me || Circles::hizGorunur($target);
        $rows = $consent ? Db::all(
            'SELECT id, started_at, ended_at, start_lat, start_lng, end_lat, end_lng, distance_m, max_speed_kmh, avg_speed_kmh
               FROM trips WHERE user_id = ? AND started_at >= UTC_TIMESTAMP() - INTERVAL ? DAY ORDER BY started_at DESC LIMIT 300',
            [$target, $days]
        ) : [];
        $toplamM = 0;
        $toplamS = 0;
        $enHiz = null;
        $trips = [];
        foreach ($rows as $r) {
            $sure = max(0, strtotime($r['ended_at'] . ' UTC') - strtotime($r['started_at'] . ' UTC'));
            $toplamM += (int) $r['distance_m'];
            $toplamS += $sure;
            if ($r['max_speed_kmh'] !== null) {
                $enHiz = max($enHiz ?? 0.0, (float) $r['max_speed_kmh']);
            }
            $trips[] = [
                'id' => (int) $r['id'],
                'started_at' => Circles::iso((string) $r['started_at']),
                'ended_at' => Circles::iso((string) $r['ended_at']),
                'duration_s' => $sure,
                'distance_m' => (int) $r['distance_m'],
                'max_speed_kmh' => $r['max_speed_kmh'] !== null ? round((float) $r['max_speed_kmh'], 1) : null,
                'avg_speed_kmh' => $r['avg_speed_kmh'] !== null ? round((float) $r['avg_speed_kmh'], 1) : null,
                'start' => $r['start_lat'] !== null ? ['lat' => (float) $r['start_lat'], 'lng' => (float) $r['start_lng']] : null,
                'end' => $r['end_lat'] !== null ? ['lat' => (float) $r['end_lat'], 'lng' => (float) $r['end_lng']] : null,
            ];
        }
        return new Response([
            'days' => $days,
            'consent' => $consent,
            'summary' => [
                'trips' => count($trips),
                'distance_m' => $toplamM,
                'duration_s' => $toplamS,
                'max_speed_kmh' => $enHiz !== null ? round($enHiz, 1) : null,
            ],
            'trips' => $trips,
        ]);
    }

    // ---------- Kaza algılama ----------

    /**
     * Telefon kazayı doğruladıktan sonra kişi "Yardım çağır" dediğinde (user_help) ya da geri sayıma
     * yanıt vermediğinde (no_response) gelir; bütün çemberlere crash_detected gider (SOS gibi, paylaşımdan
     * bağımsız, konum eklenir). Aynı kişiden 30 dk içinde gelen ikincisi yeni olay açmaz: açık kaydı günceller.
     * Ham sensör verisi gelmez; yalnızca zaman, konum, tepe g, hız ve tetik türü.
     */
    public static function crash(Request $req): Response
    {
        $uid = Auth::id();
        Kaza::erisimGerekli($uid);
        RateLimiter::hit('crash:' . $uid, 30, 3600);
        $b = $req->body;
        $alanlar = [
            'lat' => V::num($b, 'lat', -90, 90, false),
            'lng' => V::num($b, 'lng', -180, 180, false),
            'g_force' => V::num($b, 'g_force', 0, 100, false),
            'speed_kmh' => V::num($b, 'speed_kmh', 0, 400, false),
        ];
        if (($alanlar['lat'] === null) !== ($alanlar['lng'] === null)) {
            throw HttpException::badRequest(Dil::t("'lat' ve 'lng' birlikte gönderilmelidir.", "'lat' and 'lng' must be sent together."), ['field' => $alanlar['lat'] === null ? 'lat' : 'lng']);
        }
        $trigger = V::oneOf($b, 'trigger', ['no_response', 'user_help']);
        $detected = substr(V::isoToUtc($b['detected_at'] ?? gmdate('c'), 'detected_at'), 0, 19);

        [$id, $yeni] = Db::transaction(static function () use ($uid, $alanlar, $trigger, $detected): array {
            // Aynı anda gelen iki istek iki olay açmasın
            Db::one('SELECT id FROM users WHERE id = ? FOR UPDATE', [$uid]);
            $acik = Db::value(
                "SELECT id FROM crash_events WHERE user_id = ? AND status = 'confirmed' AND created_at > UTC_TIMESTAMP() - INTERVAL " . Kaza::TEKRAR_DK . ' MINUTE ORDER BY id DESC LIMIT 1',
                [$uid]
            );
            if ($acik !== null) {
                // Konum ve ölçümler yenisiyle güncellenir; kişi bir kez "yardım" dediyse tetik geri dönmez
                $set = array_filter($alanlar, static fn ($v) => $v !== null);
                $sql = implode('', array_map(static fn ($k) => ", $k = ?", array_keys($set)));
                Db::run(
                    "UPDATE crash_events SET `trigger` = IF(`trigger` = 'user_help', 'user_help', ?)$sql WHERE id = ?",
                    array_merge([$trigger], array_values($set), [(int) $acik])
                );
                return [(int) $acik, false];
            }
            $sonSaat = (int) Db::value('SELECT COUNT(*) FROM crash_events WHERE user_id = ? AND created_at > UTC_TIMESTAMP() - INTERVAL 1 HOUR', [$uid]);
            if ($sonSaat >= Kaza::SAATLIK_SINIR) {
                throw HttpException::tooMany();
            }
            // `trigger` MySQL'de ayrılmış sözcük: Db::insert sütun adlarını tırnaklamadığı için açık SQL
            Db::run(
                "INSERT INTO crash_events (user_id, lat, lng, g_force, speed_kmh, `trigger`, status, detected_at) VALUES (?, ?, ?, ?, ?, ?, 'confirmed', ?)",
                [$uid, $alanlar['lat'], $alanlar['lng'], $alanlar['g_force'], $alanlar['speed_kmh'], $trigger, $detected]
            );
            return [(int) Db::pdo()->lastInsertId(), true];
        });
        if (!$yeni) {
            return new Response(['id' => $id, 'duplicate' => true]);
        }
        foreach (Circles::ofUser($uid) as $c) {
            Events::emit((int) $c['id'], $uid, 'crash_detected', [
                'name' => Auth::user()['name'], 'lat' => $alanlar['lat'], 'lng' => $alanlar['lng'], 'trigger' => $trigger,
            ], null, $id);
        }
        return new Response(['id' => $id, 'duplicate' => false], 201);
    }

    /**
     * Kişinin kendi kaza kaydının durumu. false_alarm ("Aslında iyiyim"): uyarının gittiği çemberlere
     * crash_cancelled gider; son durumdur, geri alınamaz (responded → 409) ve aynı kayıt için bir çembere
     * crash_cancelled bir kez gider. Böylece durumu ileri geri çevirerek çembere bildirim yağdırılamaz.
     * responded: sessizce kaydedilir. Paket ya da bayrak sonradan kapansa da kişi yanlış alarmı geri
     * alabilsin diye yalnızca kaydın sahibi olmak aranır; kötüye kullanıma karşı hız sınırı vardır.
     */
    public static function crashStatus(Request $req): Response
    {
        $id = $req->intParam('cid');
        $uid = Auth::id();
        RateLimiter::hit('crash-status:' . $uid, 30, 3600);
        $status = V::oneOf($req->body, 'status', ['false_alarm', 'responded']);
        $once = Db::transaction(static function () use ($id, $uid, $status): string {
            $r = Db::one('SELECT status FROM crash_events WHERE id = ? AND user_id = ? FOR UPDATE', [$id, $uid]);
            if ($r === null) {
                throw HttpException::notFound();
            }
            $once = (string) $r['status'];
            if ($once === 'false_alarm' && $status !== 'false_alarm') {
                throw HttpException::conflict('crash_closed', Dil::t(
                    'Bu kayıt yanlış alarm olarak kapatıldı; durumu değiştirilemez.',
                    'This record was closed as a false alarm; its status cannot be changed.'
                ));
            }
            if ($once !== $status) {
                Db::run('UPDATE crash_events SET status = ? WHERE id = ?', [$status, $id]);
            }
            return $once;
        });
        if ($status === 'false_alarm' && $once !== 'false_alarm') {
            $uyarilan = array_map('intval', array_column(Db::all(
                "SELECT DISTINCT circle_id FROM events WHERE type = 'crash_detected' AND actor_id = ? AND ref_id = ?",
                [$uid, $id]
            ), 'circle_id'));
            // Durum bir yoldan geri dönmüş olsa da aynı kayıt için bir çembere ikinci crash_cancelled gitmez
            $iptalEdilen = array_map('intval', array_column(Db::all(
                "SELECT DISTINCT circle_id FROM events WHERE type = 'crash_cancelled' AND actor_id = ? AND ref_id = ?",
                [$uid, $id]
            ), 'circle_id'));
            foreach (Circles::ofUser($uid) as $c) {
                if (in_array((int) $c['id'], $uyarilan, true) && !in_array((int) $c['id'], $iptalEdilen, true)) {
                    Events::emit((int) $c['id'], $uid, 'crash_cancelled', ['name' => Auth::user()['name']], null, $id);
                }
            }
        }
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
     * Mağaza satın alımını doğrular ve çembere bağlar. Pro, mağaza doğrulamadan açılmaz.
     * Apple: transaction_id; Google: purchase_token. move=false: uygulamanın kendiliğinden ilettiği
     * yenileme; abonelik bağlı olduğu çemberde kalır.
     */
    public static function verifySubscription(Request $req): Response
    {
        Features::require('premium', Auth::id());
        $uid = Auth::id();
        RateLimiter::hit('subs:' . $uid, 30, 3600);
        $b = $req->body;
        $cid = (int) V::int($b, 'circle_id', 1, PHP_INT_MAX);
        Circles::requireMember($cid, $uid);
        $platform = V::oneOf($b, 'platform', ['apple', 'google']);
        $ref = $platform === 'apple'
            ? (string) V::str($b, 'transaction_id', 1, 64)
            : (string) V::str($b, 'purchase_token', 10, 4096);

        // Gold kapısı mağazada onaylamadan önce: Google'da onaylanmayan satın alım iade edilir, ücret kalmaz
        $v = Magaza::verify($platform, $ref, false);
        if (!Abonelik::goldIzinli($v, $platform, $uid)) {
            throw HttpException::featureDisabled(Magaza::GOLD_SATIS_BAYRAGI);
        }
        Magaza::onayla($platform, $ref, $v);
        $id = Abonelik::save($v, $platform, $uid, $cid, V::bool($b, 'move', true));
        Plans::reset();
        $row = (array) Db::one('SELECT * FROM subscriptions WHERE id = ?', [$id]);
        return new Response([
            'subscription' => Abonelik::out($row),
            'plan' => Plans::out((int) $row['circle_id']),
        ]);
    }

    public static function subscriptionStatus(Request $req): Response
    {
        $uid = Auth::id();
        $rows = Db::all(
            'SELECT s.* FROM subscriptions s JOIN circle_members cm ON cm.circle_id = s.circle_id
              WHERE cm.user_id = ? ORDER BY s.id DESC',
            [$uid]
        );
        $plans = [];
        foreach (Circles::ofUser($uid) as $c) {
            $plans[(string) $c['id']] = Plans::out((int) $c['id']);
        }
        return new Response([
            'premium' => Plans::userIsPro($uid),
            // Yalnızca kişinin kendi satın aldıkları ayrıntılı; diğerlerinde yalnızca paket ve durum
            'subscriptions' => array_map(static function ($r) use ($uid) {
                $mine = (int) $r['user_id'] === $uid;
                $o = Abonelik::out($r) + ['mine' => $mine];
                return $mine ? $o : array_intersect_key($o, array_flip(['id', 'circle_id', 'tier', 'status', 'mine']));
            }, $rows),
            'plans' => (object) $plans,
        ]);
    }

    /**
     * App Store Server Notifications V2. İçeriğe güvenilmez: yalnızca hangi aboneliğin
     * yeniden sorulacağını söyler, gerçek durum App Store Server API'den okunur.
     */
    public static function appleWebhook(Request $req): Response
    {
        $payload = Magaza::jwsPayload((string) ($req->body['signedPayload'] ?? ''));
        if ($payload === null) {
            throw HttpException::badRequest('signedPayload');
        }
        $info = Magaza::jwsPayload((string) ($payload['data']['signedTransactionInfo'] ?? ''));
        $orig = (string) ($info['originalTransactionId'] ?? '');
        $sub = $orig !== '' ? Abonelik::byAppleOriginal($orig) : null;
        return new Response(['ok' => true, 'refreshed' => self::webhookRefresh($req, $sub)]);
    }

    /**
     * Google Play gerçek zamanlı geliştirici bildirimleri (Pub/Sub push).
     * config store.google.rtdn_token ayarlıysa adres ?token=... ile çağrılmalıdır.
     */
    public static function googleWebhook(Request $req): Response
    {
        $secret = (string) Config::get('store.google.rtdn_token', '');
        if ($secret !== '' && !hash_equals($secret, (string) ($req->query['token'] ?? ''))) {
            throw HttpException::forbidden();
        }
        $data = json_decode((string) base64_decode((string) ($req->body['message']['data'] ?? ''), true), true);
        if (!is_array($data)) {
            throw HttpException::badRequest('message.data');
        }
        $token = (string) ($data['subscriptionNotification']['purchaseToken'] ?? '');
        $sub = $token !== '' ? Abonelik::byGoogleToken($token) : null;
        if ($sub === null && $token !== '') {
            return new Response(['ok' => true, 'refreshed' => self::googleLinked($req, $token, $secret !== '')]);
        }
        return new Response(['ok' => true, 'refreshed' => self::webhookRefresh($req, $sub)]);
    }

    /**
     * Google Play'de abonelik bittikten sonra yeniden abone olunca yeni bir satın alma jetonu doğar;
     * mağaza onu linkedPurchaseToken ile eski jetona bağlar. Eski jeton bizde kayıtlıysa yeni abonelik
     * aynı kişiye ve çembere bağlanır. Bilinmeyen jeton mağazaya sorulduğu için bu yol yalnızca
     * bildirim adresi gizli anahtarla korunuyorsa (ya da test ortamında) çalışır.
     */
    private static function googleLinked(Request $req, string $token, bool $guarded): ?string
    {
        if (!$guarded && Config::get('app.env') !== 'test') {
            return null;
        }
        RateLimiter::hit('store-webhook:' . $req->ip, 300, 60);
        try {
            $v = Magaza::verify('google', $token, false);
        } catch (HttpException) {
            return null;
        }
        $old = ($v['linked_token'] ?? null) !== null ? Abonelik::byGoogleToken((string) $v['linked_token']) : null;
        // Gold satışta değilken Pro'dan Gold'a geçiş kaydedilmez ve onaylanmaz (verify ile aynı kapı)
        if ($old === null || $old['circle_id'] === null || !Abonelik::goldIzinli($v, 'google', (int) $old['user_id'])) {
            return null;
        }
        Magaza::onayla('google', $token, $v);
        try {
            Abonelik::save($v, 'google', (int) $old['user_id'], (int) $old['circle_id'], false);
        } catch (HttpException) {
            return null;
        }
        Plans::reset();
        return $v['status'];
    }

    /**
     * Bildirimler kimlik doğrulamasızdır: biri aynı kimlikle art arda gönderip mağaza API kotasını
     * tüketmesin diye IP başına sınır konur ve son bir dakikada sorulmuş abonelik yeniden sorulmaz.
     *
     * @param array<string,mixed>|null $sub
     */
    private static function webhookRefresh(Request $req, ?array $sub): ?string
    {
        RateLimiter::hit('store-webhook:' . $req->ip, 300, 60);
        if ($sub === null) {
            return null;
        }
        $son = $sub['last_checked_at'] !== null ? strtotime($sub['last_checked_at'] . ' UTC') : 0;
        if ($son > time() - 60) {
            return null;
        }
        return Abonelik::refresh($sub);
    }
}
