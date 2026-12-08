<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Db;
use AilemNerede\Core\Dil;

/**
 * Çember akışına olay yazar ve ilgili üyelere bildirim gönderir.
 * Akış metni istek dilinde, bildirim ise her alıcının kayıtlı dilinde (users.lang) üretilir.
 */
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

        if ($push && self::text($type, $data, Dil::VARSAYILAN)[0] !== null) {
            // Her alıcıya kendi kayıtlı dilinde (users.lang): alıcılar dile göre gruplanır
            $to = self::bildirimAlicilari($type, $recipients ?? Circles::memberIds($circleId, $actorId));
            foreach (Push::byLang($to) as $lang => $ids) {
                [$title, $body, $channel] = self::text($type, $data, $lang);
                Push::toUsers($ids, (string) $title, $body, [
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

    /**
     * Olayın başlığı, metni ve bildirim kanalı. $lang verilmezse istek dili (komut satırında Türkçe).
     * @param array<string,mixed> $d @return array{0:?string,1:string,2:string}
     */
    public static function text(string $type, array $d, ?string $lang = null): array
    {
        $lang = Dil::gecerli($lang ?? Dil::kod());
        $t = static fn (string $tr, string $en): string => Dil::t($tr, $en, $lang);
        $who = (string) ($d['name'] ?? $t('Bir üye', 'A member'));
        $place = (string) ($d['place_name'] ?? '');
        $circle = (string) ($d['circle_name'] ?? $t('Çember', 'Circle'));
        $battery = (int) ($d['battery'] ?? 0);
        return match ($type) {
            'arrive' => ["📍 $place", $t("$who vardı.", "$who arrived."), 'alerts'],
            'leave' => ["📍 $place", $t("$who ayrıldı.", "$who left."), 'alerts'],
            'sos' => [
                $t("🚨 $who yardım istiyor!", "🚨 $who needs help!"),
                $t('SOS gönderdi. Konumunu görmek için dokunun.', 'Sent an SOS. Tap to see their location.'),
                'sos',
            ],
            'sos_resolved' => [
                $t('✅ SOS kapatıldı', '✅ SOS resolved'),
                $t("$who için SOS uyarısı kapatıldı.", "The SOS alert for $who has been resolved."),
                'sos',
            ],
            'sos_cancelled' => [
                $t('SOS iptal edildi', 'SOS cancelled'),
                $t("$who SOS uyarısını iptal etti.", "$who cancelled the SOS alert."),
                'sos',
            ],
            'battery_low' => [
                "🔋 $who",
                $t("Pil seviyesi %$battery. Telefon yakında kapanabilir.", "Battery at $battery%. The phone may turn off soon."),
                'alerts',
            ],
            'member_joined' => [$circle, $t("$who çembere katıldı.", "$who joined the circle."), 'alerts'],
            'member_left' => [$circle, $t("$who çemberden ayrıldı.", "$who left the circle."), 'alerts'],
            'sharing_paused' => ["$who", $t('Konum paylaşımını durdurdu.', 'Paused location sharing.'), 'alerts'],
            'sharing_resumed' => ["$who", $t('Konum paylaşımını yeniden açtı.', 'Turned location sharing back on.'), 'alerts'],
            'crash_detected' => [
                $t("🚑 $who kaza geçirmiş olabilir", "🚑 $who may have been in a crash"),
                $t('Hemen kontrol edin.', 'Check on them right away.'),
                'sos',
            ],
            'trip_completed' => ["🚗 $who", self::tripText($d, $lang), 'alerts'],
            default => [null, '', 'alerts'],
        };
    }

    /**
     * tr: "9,0 km yolu 10 dakikada tamamladı. En yüksek hız 90 km/sa."
     * en: "Completed a 9.0 km trip in 10 minutes. Top speed 90 km/h."
     * @param array<string,mixed> $d
     */
    private static function tripText(array $d, string $lang): string
    {
        $metre = ((int) ($d['distance_m'] ?? 0)) / 1000;
        $dk = max(1, (int) round(((int) ($d['duration_s'] ?? 0)) / 60));
        $saat = intdiv($dk, 60);
        $kalan = $dk % 60;
        $hiz = isset($d['max_speed_kmh']) ? (int) round((float) $d['max_speed_kmh']) : null;

        if ($lang === 'en') {
            $km = number_format($metre, 1, '.', ',');
            $dakika = static fn (int $n): string => $n === 1 ? '1 minute' : "$n minutes";
            $sure = $saat === 0
                ? $dakika($dk)
                : ($saat === 1 ? '1 hour' : "$saat hours") . ($kalan === 0 ? '' : ' ' . $dakika($kalan));
            return "Completed a $km km trip in $sure." . ($hiz !== null ? " Top speed $hiz km/h." : '');
        }

        $km = number_format($metre, 1, ',', '.');
        $sure = $saat === 0 ? "$dk dakikada" : ($kalan === 0 ? "$saat saatte" : "$saat saat $kalan dakikada");
        return "$km km yolu $sure tamamladı." . ($hiz !== null ? " En yüksek hız $hiz km/sa." : '');
    }

    /**
     * Akış satırı; başlık ve metin $lang dilinde, verilmezse istek dilinde.
     * @param array<string,mixed> $row @return array<string,mixed>
     */
    public static function format(array $row, ?string $lang = null): array
    {
        $data = $row['data'] !== null ? json_decode((string) $row['data'], true) : [];
        [$title, $body] = self::text((string) $row['type'], is_array($data) ? $data : [], $lang);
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
