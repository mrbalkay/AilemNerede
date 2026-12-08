<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Db;

/** Çember akışına olay yazar ve ilgili üyelere bildirim gönderir. */
final class Events
{
    public const TYPES = [
        'arrive', 'leave', 'sos', 'sos_resolved', 'sos_cancelled', 'battery_low',
        'member_joined', 'member_left', 'place_created', 'sharing_paused', 'sharing_resumed',
        // tam paket
        'crash_detected', 'trip_completed',
    ];

    /**
     * @param array<string,mixed> $data
     * @param list<int>|null $recipients null → actor dışındaki tüm üyeler
     */
    public static function emit(
        int $circleId,
        ?int $actorId,
        string $type,
        array $data = [],
        ?int $placeId = null,
        ?int $refId = null,
        ?array $recipients = null,
        bool $push = true
    ): int {
        $id = Db::insert('events', [
            'circle_id' => $circleId,
            'actor_id' => $actorId,
            'type' => $type,
            'place_id' => $placeId,
            'ref_id' => $refId,
            'data' => $data === [] ? null : json_encode($data, JSON_UNESCAPED_UNICODE),
        ]);

        if ($push) {
            [$title, $body, $channel] = self::text($type, $data);
            if ($title !== null) {
                $to = self::bildirimAlicilari($type, $recipients ?? Circles::memberIds($circleId, $actorId));
                Push::toUsers($to, $title, $body, [
                    'type' => $type,
                    'event_id' => $id,
                    'circle_id' => $circleId,
                    'actor_id' => $actorId ?? 0,
                    'ref_id' => $refId ?? 0,
                ], $channel);
            }
        }
        return $id;
    }

    /**
     * Kişinin kapatabildiği bildirimler (düşük pil, yolculuk özeti) için alıcıları tercihe göre süzer.
     * @param list<int> $ids @return list<int>
     */
    public static function bildirimAlicilari(string $type, array $ids): array
    {
        $sutun = match ($type) {
            'battery_low' => 'notify_battery_low',
            'trip_completed' => 'notify_trips',
            default => null,
        };
        if ($sutun === null || $ids === []) {
            return array_values($ids);
        }
        $ids = array_values(array_map('intval', $ids));
        $yer = implode(',', array_fill(0, count($ids), '?'));
        $acik = array_map('intval', array_column(Db::all("SELECT id FROM users WHERE id IN ($yer) AND $sutun = 1", $ids), 'id'));
        return array_values(array_filter($ids, static fn ($id) => in_array($id, $acik, true)));
    }

    /** @param array<string,mixed> $d @return array{0:?string,1:string,2:string} */
    public static function text(string $type, array $d): array
    {
        $who = (string) ($d['name'] ?? 'Bir üye');
        $place = (string) ($d['place_name'] ?? '');
        return match ($type) {
            'arrive' => ["📍 $place", "$who vardı.", 'alerts'],
            'leave' => ["📍 $place", "$who ayrıldı.", 'alerts'],
            'sos' => ["🚨 $who yardım istiyor!", 'SOS gönderdi. Konumunu görmek için dokunun.', 'sos'],
            'sos_resolved' => ['✅ SOS kapatıldı', "$who için SOS uyarısı kapatıldı.", 'sos'],
            'sos_cancelled' => ['SOS iptal edildi', "$who SOS uyarısını iptal etti.", 'sos'],
            'battery_low' => ["🔋 $who", 'Pil seviyesi %' . (int) ($d['battery'] ?? 0) . '. Telefon yakında kapanabilir.', 'alerts'],
            'member_joined' => [(string) ($d['circle_name'] ?? 'Çember'), "$who çembere katıldı.", 'alerts'],
            'member_left' => [(string) ($d['circle_name'] ?? 'Çember'), "$who çemberden ayrıldı.", 'alerts'],
            'sharing_paused' => ["$who", 'Konum paylaşımını durdurdu.', 'alerts'],
            'sharing_resumed' => ["$who", 'Konum paylaşımını yeniden açtı.', 'alerts'],
            'crash_detected' => ["🚑 $who kaza geçirmiş olabilir", 'Hemen kontrol edin.', 'sos'],
            'trip_completed' => ["🚗 $who", self::tripText($d), 'alerts'],
            default => [null, '', 'alerts'],
        };
    }

    /** "9,0 km yolu 10 dakikada tamamladı. En yüksek hız 90 km/sa." */
    private static function tripText(array $d): string
    {
        $km = number_format(((int) ($d['distance_m'] ?? 0)) / 1000, 1, ',', '.');
        $dk = max(1, (int) round(((int) ($d['duration_s'] ?? 0)) / 60));
        $sure = $dk < 60 ? "$dk dakikada" : (intdiv($dk, 60) . ($dk % 60 === 0 ? ' saatte' : ' saat ' . ($dk % 60) . ' dakikada'));
        $metin = "$km km yolu $sure tamamladı.";
        if (isset($d['max_speed_kmh']) && $d['max_speed_kmh'] !== null) {
            $metin .= ' En yüksek hız ' . (int) round((float) $d['max_speed_kmh']) . ' km/sa.';
        }
        return $metin;
    }

    /** @param array<string,mixed> $row @return array<string,mixed> */
    public static function format(array $row): array
    {
        $data = $row['data'] !== null ? json_decode((string) $row['data'], true) : [];
        [$title, $body] = self::text((string) $row['type'], is_array($data) ? $data : []);
        return [
            'id' => (int) $row['id'],
            'circle_id' => (int) $row['circle_id'],
            'type' => $row['type'],
            'actor_id' => $row['actor_id'] !== null ? (int) $row['actor_id'] : null,
            'place_id' => $row['place_id'] !== null ? (int) $row['place_id'] : null,
            'ref_id' => $row['ref_id'] !== null ? (int) $row['ref_id'] : null,
            'data' => is_array($data) ? $data : new \stdClass(),
            'title' => $title,
            'body' => $body,
            'created_at' => Circles::iso((string) $row['created_at']),
        ];
    }
}
