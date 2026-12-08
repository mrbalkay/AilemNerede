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
use AilemNerede\Services\Afad;
use AilemNerede\Services\Afet;
use AilemNerede\Services\Circles;
use AilemNerede\Services\Events;
use AilemNerede\Services\Features;
use AilemNerede\Services\ToplanmaAlanlari;

/**
 * Afet modu ("İyi misin?"), aile buluşma noktaları, toplanma alanları ve son depremler.
 * Afet modu herkese ücretsizdir; afet_modu bayrağıyla açılır (eski uygulamalar yeni bildirim türlerini tanımaz).
 * Uç noktalar yalnızca bayrağın açık olmasına bakar (bkz. acikOlmali): "yalnızca Pro" hiçbir zaman uygulanmaz.
 */
final class AfetController
{
    /** GET /circles/{id}/disaster: çemberin etkin kontrolü (yoksa ya da bayrak kapalıysa null) */
    public static function show(Request $req): Response
    {
        $cid = $req->intParam('id');
        Circles::requireMember($cid, Auth::id());
        return new Response(['disaster' => Afet::cemberinKontrolu($cid, Auth::id())]);
    }

    /**
     * POST /circles/{id}/disaster {test?: bool}: elle başlatma. Etkin kontrol varsa onu 200 ile döndürür;
     * yoksa çemberdeki herkese (başlatan dahil) sorulur, başlatan dışındakilere afet_basladi gider.
     */
    public static function start(Request $req): Response
    {
        $uid = Auth::id();
        self::acikOlmali();
        $cid = $req->intParam('id');
        Circles::requireMember($cid, $uid);
        $deneme = V::bool($req->body, 'test', false);
        $etkin = Afet::etkinKontrol($cid);
        if ($etkin === null || ((int) $etkin['is_test'] === 1 && !$deneme)) {
            RateLimiter::hit('afet-baslat:' . $uid, Afet::ELLE_SAATTE, 3600);
        }
        [$kid, $yeni] = Afet::elleBaslat($cid, $uid, (string) Auth::user()['name'], $deneme);
        return new Response(['disaster' => self::nesne($kid)], $yeni ? 201 : 200);
    }

    /** POST /disaster/{did}/respond {status: safe|help, note?, lat?, lng?, accuracy?} */
    public static function respond(Request $req): Response
    {
        $uid = Auth::id();
        self::acikOlmali();
        $k = self::kontrol($req->intParam('did'), $uid);
        self::etkinOlmali($k);
        RateLimiter::hit('afet-yanit:' . $uid, 60, 3600);
        $b = $req->body;
        $durum = V::oneOf($b, 'status', ['safe', 'help']);
        $not = V::str($b, 'note', 1, Afet::NOT_MAX, false);
        $lat = V::num($b, 'lat', -90, 90, false);
        $lng = V::num($b, 'lng', -180, 180, false);
        if (($lat === null) !== ($lng === null)) {
            throw HttpException::badRequest(Dil::t("'lat' ve 'lng' birlikte gönderilmelidir.", "'lat' and 'lng' must be sent together."), ['field' => $lat === null ? 'lat' : 'lng']);
        }
        $acc = $lat !== null ? V::num($b, 'accuracy', 0, 100000, false) : null;
        Afet::yanitla($k, $uid, (string) Auth::user()['name'], $durum, $not, $lat, $lng, $acc);
        return new Response(['disaster' => self::nesne((int) $k['id'])]);
    }

    /** POST /disaster/{did}/end: herhangi bir üye bitirir; akışa afet_bitti yazılır, bildirim gitmez */
    public static function end(Request $req): Response
    {
        $uid = Auth::id();
        self::acikOlmali();
        $k = self::kontrol($req->intParam('did'), $uid);
        if ($k['ended_at'] === null) {
            Afet::kapat((int) $k['id'], $uid);
            Events::emit((int) $k['circle_id'], $uid, 'afet_bitti', [
                'name' => Auth::user()['name'],
                'is_test' => (int) $k['is_test'] === 1,
            ], null, (int) $k['id'], null, false);
        }
        return new Response(['disaster' => self::nesne((int) $k['id'])]);
    }

    // ---------------------------------------------------------------- buluşma noktaları

    public static function meetingPoints(Request $req): Response
    {
        self::acikOlmali();
        $cid = $req->intParam('id');
        Circles::requireMember($cid, Auth::id());
        $rows = Db::all('SELECT * FROM meeting_points WHERE circle_id = ? ORDER BY id', [$cid]);
        return new Response(['meeting_points' => array_map([self::class, 'bulusmaOut'], $rows)]);
    }

    public static function createMeetingPoint(Request $req): Response
    {
        $uid = Auth::id();
        self::acikOlmali();
        $cid = $req->intParam('id');
        Circles::requireMember($cid, $uid);
        $b = $req->body;
        $satir = [
            'circle_id' => $cid,
            'name' => V::str($b, 'name', 1, 60),
            'lat' => V::num($b, 'lat', -90, 90),
            'lng' => V::num($b, 'lng', -180, 180),
            'note' => V::str($b, 'note', 1, 200, false),
            'created_by' => $uid,
        ];
        $id = Db::transaction(static function () use ($cid, $satir): int {
            // Aynı anda iki ekleme sınırı aşmasın
            Db::one('SELECT id FROM circles WHERE id = ? FOR UPDATE', [$cid]);
            if ((int) Db::value('SELECT COUNT(*) FROM meeting_points WHERE circle_id = ?', [$cid]) >= Afet::MAX_BULUSMA) {
                throw HttpException::conflict('too_many_meeting_points', Dil::t(
                    'Bir çemberde en fazla ' . Afet::MAX_BULUSMA . ' buluşma noktası tanımlanabilir.',
                    'A circle can have up to ' . Afet::MAX_BULUSMA . ' meeting points.'
                ));
            }
            return Db::insert('meeting_points', $satir);
        });
        return new Response(['meeting_point' => self::bulusmaOut(self::bulusmaYukle($id))], 201);
    }

    public static function updateMeetingPoint(Request $req): Response
    {
        $p = self::bulusma($req->intParam('mid'));
        $b = $req->body;
        $alanlar = [];
        if (array_key_exists('name', $b)) {
            $alanlar['name'] = V::str($b, 'name', 1, 60);
        }
        if (array_key_exists('lat', $b) || array_key_exists('lng', $b)) {
            $alanlar['lat'] = V::num($b, 'lat', -90, 90);
            $alanlar['lng'] = V::num($b, 'lng', -180, 180);
        }
        if (array_key_exists('note', $b)) {
            $alanlar['note'] = V::str($b, 'note', 1, 200, false);
        }
        if ($alanlar !== []) {
            $set = implode(', ', array_map(static fn ($k) => "$k = ?", array_keys($alanlar)));
            Db::run("UPDATE meeting_points SET $set WHERE id = ?", [...array_values($alanlar), $p['id']]);
        }
        return new Response(['meeting_point' => self::bulusmaOut(self::bulusmaYukle((int) $p['id']))]);
    }

    public static function deleteMeetingPoint(Request $req): Response
    {
        $p = self::bulusma($req->intParam('mid'));
        Db::run('DELETE FROM meeting_points WHERE id = ?', [$p['id']]);
        return new Response([], 204);
    }

    // ---------------------------------------------------------------- toplanma alanları ve depremler

    /**
     * GET /assembly-areas?lat=&lng=&limit=3: 10 km içinde en yakın alanlar. coverage: 10 km içinde kayıt var mı.
     * toplanma_alanlari bayrağı kapalıysa boş liste.
     */
    public static function assemblyAreas(Request $req): Response
    {
        $q = $req->query;
        $lat = self::sorguSayisi($q, 'lat', -90, 90);
        $lng = self::sorguSayisi($q, 'lng', -180, 180);
        $limit = isset($q['limit']) && $q['limit'] !== '' ? (int) self::sorguSayisi($q, 'limit', 1, 10) : 3;
        if (!(Features::all()['toplanma_alanlari']['enabled'] ?? false)) {
            return new Response(['areas' => [], 'coverage' => false]);
        }
        $alanlar = ToplanmaAlanlari::enYakin($lat, $lng, $limit);
        return new Response(['areas' => $alanlar, 'coverage' => $alanlar !== []]);
    }

    /** GET /earthquakes?min=3&limit=50: son 7 gün, en fazla 100, yeniden eskiye */
    public static function earthquakes(Request $req): Response
    {
        self::acikOlmali();
        $q = $req->query;
        $min = isset($q['min']) && $q['min'] !== '' ? self::sorguSayisi($q, 'min', 0, 10) : 3.0;
        $limit = isset($q['limit']) && $q['limit'] !== '' ? (int) self::sorguSayisi($q, 'limit', 1, 100) : 50;
        $rows = Db::all(
            "SELECT * FROM earthquakes WHERE source = 'afad' AND occurred_at > UTC_TIMESTAMP() - INTERVAL 7 DAY AND magnitude >= ?
              ORDER BY occurred_at DESC, id DESC LIMIT $limit",
            [round($min, 1)]
        );
        return new Response([
            'earthquakes' => array_map([Afet::class, 'depremOut'], $rows),
            'attribution' => Afad::ATIF,
        ]);
    }

    // ---------------------------------------------------------------- yardımcılar

    /**
     * Afet modu kapalıysa 403 feature_disabled. Ücretli pakete bakılmaz: soruyu alan herkes yanıt verebilmeli
     * (cron ve Afet::acikMi de yalnızca enabled değerine bakar).
     */
    private static function acikOlmali(): void
    {
        if (!Afet::acikMi()) {
            throw HttpException::featureDisabled(Afet::BAYRAK);
        }
    }

    /** @return array<string,mixed> kontrol; kişi o çemberin üyesi değilse 404 */
    private static function kontrol(int $did, int $uid): array
    {
        $k = Db::one('SELECT * FROM disaster_checks WHERE id = ?', [$did]);
        if ($k === null || Db::value('SELECT 1 FROM circle_members WHERE circle_id = ? AND user_id = ?', [$k['circle_id'], $uid]) === null) {
            throw HttpException::notFound(Dil::t('Afet kaydı bulunamadı.', 'Disaster check not found.'));
        }
        return $k;
    }

    /** @param array<string,mixed> $k */
    private static function etkinOlmali(array $k): void
    {
        $etkin = $k['ended_at'] === null && strtotime($k['created_at'] . ' UTC') > time() - Afet::ETKIN_SAAT * 3600;
        if (!$etkin) {
            throw HttpException::conflict('disaster_ended', Dil::t('Afet modu bitmiş.', 'Disaster mode has ended.'));
        }
    }

    /** @return array<string,mixed> */
    private static function nesne(int $kid): array
    {
        $k = Db::one('SELECT * FROM disaster_checks WHERE id = ?', [$kid]);
        return Afet::nesne($k ?? [], Auth::id());
    }

    /** @return array<string,mixed> buluşma noktası; kişi üye değilse 404 */
    private static function bulusma(int $mid): array
    {
        self::acikOlmali();
        $p = Db::one('SELECT * FROM meeting_points WHERE id = ?', [$mid]);
        if ($p === null || Db::value('SELECT 1 FROM circle_members WHERE circle_id = ? AND user_id = ?', [$p['circle_id'], Auth::id()]) === null) {
            throw HttpException::notFound(Dil::t('Buluşma noktası bulunamadı.', 'Meeting point not found.'));
        }
        return $p;
    }

    /** @return array<string,mixed> */
    private static function bulusmaYukle(int $id): array
    {
        return Db::one('SELECT * FROM meeting_points WHERE id = ?', [$id]) ?? [];
    }

    /** @param array<string,mixed> $r @return array<string,mixed> */
    public static function bulusmaOut(array $r): array
    {
        return [
            'id' => (int) $r['id'],
            'circle_id' => (int) $r['circle_id'],
            'name' => $r['name'],
            'lat' => (float) $r['lat'],
            'lng' => (float) $r['lng'],
            'note' => $r['note'],
            'created_by' => $r['created_by'] !== null ? (int) $r['created_by'] : null,
            'created_at' => Circles::iso((string) $r['created_at']),
        ];
    }

    /** @param array<string,string> $q */
    private static function sorguSayisi(array $q, string $key, float $min, float $max): float
    {
        $v = $q[$key] ?? '';
        if (!is_numeric($v) || (float) $v < $min || (float) $v > $max) {
            throw HttpException::badRequest(Dil::t("'$key' geçersiz.", "'$key' is invalid."), ['field' => $key]);
        }
        return (float) $v;
    }
}
