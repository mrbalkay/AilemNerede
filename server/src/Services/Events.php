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
        'crash_detected', 'crash_cancelled', 'trip_completed',
        // afet modu (AFAD verisiyle ya da elle başlatılan "İyi misin?")
        'afet_soru', 'afet_durum', 'afet_basladi', 'afet_iyi', 'afet_yardim', 'afet_duzeltme', 'afet_bitti',
        // sade görünüm "Ben iyiyim" (konum verildiyse olay verisinde)
        'checkin',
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
                    // Olay zamanı (UTC): uygulama SOS'un aynı basışını iki yoldan (push, yedek) iki kez çalmaz
                    'created_at' => gmdate('Y-m-d\TH:i:s\Z'),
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
        if (str_starts_with($type, 'afet_')) {
            return self::afetText($type, $d, $lang);
        }
        return match ($type) {
            'arrive' => ["📍 $place", $t("$who vardı.", "$who arrived."), 'varis'],
            'leave' => ["📍 $place", $t("$who ayrıldı.", "$who left."), 'ayrilis'],
            'sos' => [
                $t("🚨 $who yardım istiyor!", "🚨 $who needs help!"),
                $t('SOS gönderdi. Konumunu görmek için dokunun.', 'Sent an SOS. Tap to see their location.'),
                'acil',
            ],
            'sos_resolved' => [
                $t('✅ SOS kapatıldı', '✅ SOS resolved'),
                $t("$who için SOS uyarısı kapatıldı.", "The SOS alert for $who has been resolved."),
                'uyari',
            ],
            'sos_cancelled' => [
                $t('SOS iptal edildi', 'SOS cancelled'),
                $t("$who SOS uyarısını iptal etti.", "$who cancelled the SOS alert."),
                'uyari',
            ],
            'battery_low' => [
                "🔋 $who",
                $t("Pil seviyesi %$battery. Telefon yakında kapanabilir.", "Battery at $battery%. The phone may turn off soon."),
                'uyari',
            ],
            'member_joined' => [$circle, $t("$who çembere katıldı.", "$who joined the circle."), 'uyari'],
            'member_left' => [$circle, $t("$who çemberden ayrıldı.", "$who left the circle."), 'uyari'],
            'sharing_paused' => ["$who", $t('Konum paylaşımını durdurdu.', 'Paused location sharing.'), 'uyari'],
            'sharing_resumed' => ["$who", $t('Konum paylaşımını yeniden açtı.', 'Turned location sharing back on.'), 'uyari'],
            // Kesin olmayan ifade: algılama yanılabilir; tetik türü (yanıt yok / yardım istedi) metne eklenir
            'crash_detected' => [
                $t("🚑 $who kaza geçirmiş olabilir", "🚑 $who may have been in a crash"),
                match ($d['trigger'] ?? null) {
                    'no_response' => $t('Yanıt vermedi. Hemen kontrol edin.', "They didn't respond. Check on them right away."),
                    'user_help' => $t('Yardım istedi. Hemen kontrol edin.', 'They asked for help. Check on them right away.'),
                    default => $t('Hemen kontrol edin.', 'Check on them right away.'),
                },
                'acil',
            ],
            // "Aslında iyiyim": kaza uyarısının geri alınması, acil değil
            'crash_cancelled' => [
                $t("✅ $who iyi olduğunu bildirdi", "✅ $who says they're OK"),
                $t('Kaza uyarısı yanlış alarmdı.', 'The crash alert was a false alarm.'),
                'uyari',
            ],
            'trip_completed' => ["🚗 $who", self::tripText($d, $lang), 'surus'],
            // Sıradan bildirim (acil değil). Konum olay verisinde saklansa da uygulamada "konumu gör" yok;
            // metin dokununca konum açılacağını vaat etmez.
            'checkin' => [$t("$who: Ben iyiyim", "$who: I'm OK"), '', 'uyari'],
            default => [null, '', 'uyari'],
        };
    }

    /**
     * Afet modu metinleri. Deneme kontrollerinde başlık (bildirim ve akış) "Deneme: " önekini alır.
     * Bildirimde yanıt notu yer almaz (sağlık verisi sayılabilir): yalnızca ad ve durum.
     * @param array<string,mixed> $d @return array{0:?string,1:string,2:string}
     */
    private static function afetText(string $type, array $d, string $lang): array
    {
        $t = static fn (string $tr, string $en): string => Dil::t($tr, $en, $lang);
        $who = (string) ($d['name'] ?? $t('Bir üye', 'A member'));
        $m = Afet::buyuklukMetni((float) ($d['magnitude'] ?? 0), $lang);
        $yer = (string) ($d['location'] ?? '');
        $n = (int) ($d['n'] ?? 0);
        [$title, $body, $channel] = match ($type) {
            'afet_soru' => [
                $t('İyi misin?', 'Are you OK?'),
                $t("Yakınında $m büyüklüğünde deprem oldu (AFAD). Ailene durumunu bildir.", "A magnitude $m earthquake occurred near you (AFAD). Let your family know how you are."),
                'acil',
            ],
            'afet_durum' => [
                $t(trim("$yer $m deprem"), $yer !== '' ? "M$m earthquake: $yer" : "M$m earthquake"),
                $t(
                    "Ailenden $n kişi etki alanında. Durumlarını gör.",
                    ($n === 1 ? '1 family member is' : "$n family members are") . ' in the affected area. See how they are.'
                ),
                'uyari',
            ],
            'afet_basladi' => [
                $t("$who ailene 'İyi misin?' diye soruyor", "$who is asking your family \"Are you OK?\""),
                $t('Durumunu bildir.', 'Let them know how you are.'),
                'acil',
            ],
            'afet_iyi' => [
                $t("✅ $who iyi olduğunu bildirdi", "✅ $who says they're OK"),
                $t('Ailenin durumunu afet ekranında gör.', "See your family's status on the disaster screen."),
                'uyari',
            ],
            'afet_yardim' => [
                $t("🆘 $who yardım istiyor", "🆘 $who needs help"),
                $t('Afet ekranında konumunu gör.', 'See their location on the disaster screen.'),
                'acil',
            ],
            'afet_duzeltme' => [
                $t('Deprem bilgisi güncellendi', 'Earthquake information updated'),
                $t(
                    "AFAD depremin büyüklüğünü $m olarak güncelledi. Afet modu kapatıldı.",
                    "AFAD updated the earthquake's magnitude to $m. Disaster mode has been turned off."
                ),
                'uyari',
            ],
            // Akışa yazılır, bildirim gönderilmez
            'afet_bitti' => [
                $t("$who afet modunu bitirdi", "$who ended disaster mode"),
                '',
                'uyari',
            ],
            default => [null, '', 'uyari'],
        };
        if ($title !== null && !empty($d['is_test'])) {
            $title = $t('Deneme: ', 'Test: ') . $title;
        }
        return [$title, $body, $channel];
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
