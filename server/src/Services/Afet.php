<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Config;
use AilemNerede\Core\Db;
use AilemNerede\Core\Dil;

/**
 * Afet modu ("İyi misin?"). AFAD'ın resmî deprem verisi gelince son konumu depremin etki alanında olan
 * üyelere soru gider, çemberin geri kalanı yanıtları izler; herhangi bir üye de elle başlatabilir.
 * Bu bir erken uyarı sistemi değildir: yalnızca AFAD'ın yayımladığı, gerçekleşmiş depremlere tepki verir.
 *
 * Tasarım: docs/superpowers/specs/2026-12-08-afet-modu-design.md
 */
final class Afet
{
    public const BAYRAK = 'afet_modu';
    /** Olay ilk görüldüğünde bundan eskiyse kontrol açılmaz (sn) */
    public const TAZELIK_SN = 1800;
    /** AFAD düzeltmesi (büyüklük düştü/büyüdü) bu yaştan genç kontrollere uygulanır (sn) */
    public const DUZELTME_SN = 7200;
    /** Kontrol bu kadar saat sonra kendiliğinden etkinliğini yitirir */
    public const ETKIN_SAAT = 24;
    public const NOT_MAX = 140;
    public const MAX_BULUSMA = 3;
    /** Elle başlatma: kişi başı saatte */
    public const ELLE_SAATTE = 3;

    /** SQL koşulu: kontrol etkin mi (tablo adı/takma adı ile) */
    public static function etkinSql(string $t = 'disaster_checks'): string
    {
        return "$t.ended_at IS NULL AND $t.created_at > UTC_TIMESTAMP() - INTERVAL " . self::ETKIN_SAAT . ' HOUR';
    }

    public static function acikMi(): bool
    {
        return (bool) (Features::all()[self::BAYRAK]['enabled'] ?? false);
    }

    /**
     * Büyüklüğe göre etki yarıçapı (km); eşiğin altındaysa null (deprem yalnızca listelenir).
     * Eşik config > disaster.min_magnitude ile yükseltilebilir (4,5'in altına inmez).
     */
    public static function etkiYaricapiKm(float $m, ?float $esik = null): ?int
    {
        $m = round($m, 1);
        $esik = round(max(4.5, $esik ?? (float) Config::get('disaster.min_magnitude', 4.5)), 1);
        if ($m < $esik) {
            return null;
        }
        return match (true) {
            $m >= 7.0 => 400,
            $m >= 6.0 => 200,
            $m >= 5.5 => 120,
            $m >= 5.0 => 80,
            default => 50,
        };
    }

    /** İki nokta arası mesafe (km), haversine */
    public static function mesafeKm(float $lat1, float $lng1, float $lat2, float $lng2): float
    {
        return Geo::distance($lat1, $lng1, $lat2, $lng2) / 1000;
    }

    /** Deprem kontrol açılacak kadar yeni mi (30 dakika kuralı) */
    public static function tazeMi(int $olayTs, int $simdi): bool
    {
        return $simdi - $olayTs <= self::TAZELIK_SN;
    }

    /** Büyüklüğün dile göre yazımı: tr "5,2", en "5.2" */
    public static function buyuklukMetni(float $m, string $lang): string
    {
        return number_format($m, 1, $lang === 'en' ? '.' : ',', '');
    }

    // ---------------------------------------------------------------- deprem kaydı ve işleme

    /**
     * AFAD olayını kaydeder ya da günceller.
     * @param array<string,mixed> $o Afad::ayristir çıktısındaki bir olay
     * İşlenme durumu ayrıca tutulur (processed_magnitude, bkz. depremIsle): kayıttan sonra işleme hata
     * verirse veri "ayni" gelse de islenmeli true döner ve sonraki tur depremi yeniden işler.
     * @return array{id:int,durum:string,eski_buyukluk:?float,islenmeli:bool} durum: 'yeni' | 'buyukluk' (büyüklük değişti) | 'guncellendi' | 'ayni'
     */
    public static function depremKaydet(array $o): array
    {
        $eski = Db::one("SELECT * FROM earthquakes WHERE source = 'afad' AND source_event_id = ?", [$o['event_id']]);
        $alanlar = [
            'occurred_at' => $o['occurred_at'],
            'lat' => $o['lat'],
            'lng' => $o['lng'],
            'depth_km' => $o['depth_km'],
            'magnitude' => $o['magnitude'],
            'mag_type' => $o['mag_type'],
            'location' => $o['location'],
            'province' => $o['province'],
            'district' => $o['district'],
        ];
        if ($eski === null) {
            try {
                $id = Db::insert('earthquakes', ['source' => 'afad', 'source_event_id' => $o['event_id']] + $alanlar);
                return ['id' => $id, 'durum' => 'yeni', 'eski_buyukluk' => null, 'islenmeli' => true];
            } catch (\PDOException $e) {
                // Aynı anda çalışan ikinci tur aynı olayı yazdıysa güncelleme olarak devam edilir
                if ($e->getCode() !== '23000') {
                    throw $e;
                }
                $eski = Db::one("SELECT * FROM earthquakes WHERE source = 'afad' AND source_event_id = ?", [$o['event_id']]);
                if ($eski === null) {
                    throw $e;
                }
            }
        }
        $id = (int) $eski['id'];
        $eskiM = (float) $eski['magnitude'];
        $islenen = $eski['processed_magnitude'] ?? null;
        $islenmeli = $islenen === null || abs((float) $islenen - (float) $o['magnitude']) >= 0.05;
        $degisti = false;
        foreach ($alanlar as $k => $v) {
            $e = $eski[$k];
            $ayni = match ($k) {
                'lat', 'lng', 'depth_km', 'magnitude' => ($e === null && $v === null)
                    || ($e !== null && $v !== null && abs((float) $e - (float) $v) < 0.00001),
                default => (string) ($e ?? '') === (string) ($v ?? ''),
            };
            if (!$ayni) {
                $degisti = true;
                break;
            }
        }
        if (!$degisti) {
            return ['id' => $id, 'durum' => 'ayni', 'eski_buyukluk' => $eskiM, 'islenmeli' => $islenmeli];
        }
        $set = implode(', ', array_map(static fn ($k) => "$k = ?", array_keys($alanlar)));
        Db::run("UPDATE earthquakes SET $set WHERE id = ?", [...array_values($alanlar), $id]);
        $buyukluk = abs($eskiM - (float) $o['magnitude']) >= 0.05;
        return [
            'id' => $id,
            'durum' => $buyukluk ? 'buyukluk' : 'guncellendi',
            'eski_buyukluk' => $eskiM,
            'islenmeli' => $buyukluk || $islenmeli,
        ];
    }

    /**
     * Kayıtlı depremi işler (bkz. isle). Başarıyla bitince işlenen büyüklük kaydedilir (processed_magnitude);
     * hata verirse deprem işlenmemiş kalır ve cron sonraki turda yeniden işler. Yeniden işlemek güvenlidir:
     * kontrolü açılmış çemberler atlanır, daha önce sorulana yeniden soru gitmez.
     * Bayrak kapalıyken de işlenmiş sayılır (bayrak sonradan açılınca eski depremler için kontrol açılmaz).
     * @return array<string,mixed> rapor
     */
    public static function depremIsle(int $earthquakeId, ?int $simdi = null, bool $deneme = false): array
    {
        $eq = Db::one('SELECT * FROM earthquakes WHERE id = ?', [$earthquakeId]);
        if ($eq === null) {
            return ['not' => 'deprem bulunamadı'];
        }
        $rapor = self::isle($eq, $simdi, $deneme);
        if (!$deneme) {
            Db::run('UPDATE earthquakes SET processed_magnitude = ? WHERE id = ?', [$eq['magnitude'], $earthquakeId]);
        }
        return $rapor;
    }

    /**
     * Depremin çemberlere etkisi:
     *  - Büyüklük eşiğin altına düştüyse (AFAD düzeltmesi) bu depremden açılmış, 2 saatten genç etkin
     *    kontroller kapanır ve çemberin tüm üyelerine afet_duzeltme gider.
     *  - Yarıçap büyüdüyse bu depremin etkin kontrollerinde yeni etki alanına giren üyelere de sorulur.
     *  - Etki alanında en az bir paylaşan üyesi olan her çemberde: etkin kontrol yoksa açılır; varsa ve yeni
     *    deprem onunkinden büyükse eskisi kapatılıp yenisi açılır; değilse dokunulmaz (artçılar yeni soru
     *    doğurmaz). Olay 30 dakikadan eskiyse kontrol açılmaz.
     *  - "İyi misin?" (afet_soru) kişi başı bir kez gider; diğer üyelere çember başına afet_durum.
     * $deneme: hiçbir şey yazılmaz ve gönderilmez, yalnızca ne yapılacağı raporlanır. $eq['id'] null
     * olabilir (henüz kaydedilmemiş olay, yalnızca deneme modunda).
     * @param array<string,mixed> $eq earthquakes satırı
     * @return array<string,mixed>
     */
    public static function isle(array $eq, ?int $simdi = null, bool $deneme = false): array
    {
        $simdi ??= time();
        $eqId = isset($eq['id']) ? (int) $eq['id'] : null;
        $m = round((float) $eq['magnitude'], 1);
        $yaricap = self::etkiYaricapiKm($m);
        $rapor = [
            'deprem' => (string) ($eq['source_event_id'] ?? ''),
            'buyukluk' => $m,
            'yaricap_km' => $yaricap,
            'acilan' => [],
            'degistirilen' => [],
            'dokunulmayan' => [],
            'genisletilen' => [],
            'kapatilan' => [],
            'sorulan' => [],
            'not' => null,
        ];
        if (!self::acikMi()) {
            $rapor['not'] = 'afet_modu bayrağı kapalı: kontrol açılmadı';
            return $rapor;
        }

        // Bu depremden açılmış kontroller (bitirilmiş olanlar da: aynı depremden ikinci kontrol açılmaz)
        $buDepremin = $eqId !== null
            ? Db::all('SELECT * FROM disaster_checks WHERE earthquake_id = ? ORDER BY id', [$eqId])
            : [];
        $etkinler = array_values(array_filter($buDepremin, static fn ($c) => $c['ended_at'] === null
            && strtotime($c['created_at'] . ' UTC') > $simdi - self::ETKIN_SAAT * 3600));
        $dahaOnceSorulan = $eqId !== null ? array_map('intval', array_column(Db::all(
            'SELECT DISTINCT r.user_id FROM disaster_responses r JOIN disaster_checks c ON c.id = r.check_id
              WHERE c.earthquake_id = ? AND r.asked = 1',
            [$eqId]
        ), 'user_id')) : [];

        // AFAD düzeltmesi: büyüklük eşiğin altına düştü
        if ($yaricap === null) {
            $bildirilen = [];
            foreach ($etkinler as $c) {
                if ($simdi - strtotime($c['created_at'] . ' UTC') > self::DUZELTME_SN) {
                    continue;
                }
                $cid = (int) $c['circle_id'];
                $rapor['kapatilan'][] = $cid;
                if (!$deneme) {
                    self::kapat((int) $c['id'], null);
                    // Birden çok çemberdeki kişiye bir kez
                    $alicilar = array_values(array_diff(Circles::memberIds($cid), $bildirilen));
                    $bildirilen = [...$bildirilen, ...$alicilar];
                    Events::emit($cid, null, 'afet_duzeltme', [
                        'magnitude' => $m,
                        'location' => (string) $eq['location'],
                    ], null, (int) $c['id'], $alicilar);
                }
            }
            $rapor['not'] = 'büyüklük eşiğin altında';
            return $rapor;
        }

        $hedef = self::etkiAlanindakiler((float) $eq['lat'], (float) $eq['lng'], $yaricap);
        /** @var array<int,array{0:int,1:int}> $sorulacak kullanıcı => [çember, kontrol] (kişi başı bir kez) */
        $sorulacak = [];

        // Yarıçap büyüdü: bu depremin etkin kontrollerinde yeni etki alanına girenlere de sorulur
        foreach ($etkinler as $c) {
            $cid = (int) $c['circle_id'];
            $kid = (int) $c['id'];
            if ($yaricap <= (int) $c['radius_km'] || $simdi - strtotime($c['created_at'] . ' UTC') > self::DUZELTME_SN) {
                continue;
            }
            $sorulmus = array_map('intval', array_column(
                Db::all('SELECT user_id FROM disaster_responses WHERE check_id = ? AND asked = 1', [$kid]),
                'user_id'
            ));
            $yeni = array_values(array_diff(array_keys($hedef[$cid] ?? []), $sorulmus));
            $rapor['genisletilen'][] = $cid;
            if (!$deneme) {
                Db::run('UPDATE disaster_checks SET radius_km = ? WHERE id = ?', [$yaricap, $kid]);
                foreach ($yeni as $u) {
                    Db::run(
                        'INSERT INTO disaster_responses (check_id, user_id, asked) VALUES (?, ?, 1)
                         ON DUPLICATE KEY UPDATE asked = 1',
                        [$kid, $u]
                    );
                }
            }
            foreach ($yeni as $u) {
                $sorulacak[$u] ??= [$cid, $kid];
            }
        }

        // Yeni kontroller
        $durumlar = [];
        $islenmis = array_fill_keys(array_map(static fn ($c) => (int) $c['circle_id'], $buDepremin), true);
        $olayTs = (int) strtotime($eq['occurred_at'] . ' UTC');
        $taze = self::tazeMi($olayTs, $simdi);
        if (!$taze && $hedef !== []) {
            $rapor['not'] = 'deprem 30 dakikadan eski: yeni kontrol açılmadı';
        }
        foreach ($taze ? $hedef : [] as $cid => $uyeler) {
            if (isset($islenmis[$cid])) {
                continue;
            }
            $sorulanlar = array_keys($uyeler);
            // Karar ve açma çember satırı kilitliyken: aynı anda elle başlatma ikinci bir etkin kontrol açmasın
            [$karar, $kid] = $deneme
                ? [self::depremKarari($m, self::etkinKontrol($cid)), 0]
                : Db::transaction(static function () use ($cid, $eqId, $m, $yaricap, $sorulanlar): array {
                    self::cemberiKilitle($cid);
                    $etkin = self::etkinKontrol($cid);
                    $karar = self::depremKarari($m, $etkin);
                    if ($karar === 'dokunulmayan') {
                        return [$karar, 0];
                    }
                    if ($etkin !== null) {
                        self::kapat((int) $etkin['id'], null);
                    }
                    return [$karar, self::kontrolAc($cid, 'earthquake', $eqId, null, $yaricap, false, $sorulanlar)];
                });
            $rapor[$karar][] = $cid;
            if ($karar === 'dokunulmayan') {
                continue;
            }
            if (!$deneme) {
                $durumlar[] = [$cid, $kid, $sorulanlar];
            }
            foreach ($sorulanlar as $u) {
                $sorulacak[$u] ??= [$cid, $kid];
            }
        }

        // Çember başına afet_durum: etki alanındaki üye sayısıyla, soru gitmeyen üyelere (başka çemberinden
        // "İyi misin?" alan kişiye ayrıca gitmez)
        $hepsiSorulan = array_keys($sorulacak);
        foreach ($durumlar as [$cid, $kid, $sorulanlar]) {
            Events::emit($cid, null, 'afet_durum', [
                'magnitude' => $m,
                'location' => (string) $eq['location'],
                'n' => count($sorulanlar),
            ], null, $kid, array_values(array_diff(Circles::memberIds($cid), $hepsiSorulan)));
        }

        // "İyi misin?": kişi başı bir kez (birden çok çemberde olsa da, bu depremden daha önce sorulmadıysa)
        foreach ($dahaOnceSorulan as $u) {
            unset($sorulacak[$u]);
        }
        ksort($sorulacak);
        $rapor['sorulan'] = array_keys($sorulacak);
        if (!$deneme && $sorulacak !== []) {
            $gruplar = [];
            foreach ($sorulacak as $u => [$cid, $kid]) {
                $gruplar["$cid:$kid"][] = $u;
            }
            foreach ($gruplar as $anahtar => $kisiler) {
                [$cid, $kid] = array_map('intval', explode(':', $anahtar));
                self::bildir('afet_soru', ['magnitude' => $m, 'location' => (string) $eq['location']], $kisiler, $cid, $kid);
            }
        }
        return $rapor;
    }

    /**
     * Etki alanında üyesi olan çember için karar: etkin kontrol yoksa 'acilan'; yeni deprem etkin kontrolden
     * büyükse 'degistirilen' (eskisi kapatılıp yenisi açılır); değilse 'dokunulmayan'.
     * @param array<string,mixed>|null $etkin
     */
    private static function depremKarari(float $m, ?array $etkin): string
    {
        if ($etkin === null) {
            return 'acilan';
        }
        return self::dahaBuyukMu($m, $etkin) ? 'degistirilen' : 'dokunulmayan';
    }

    /** Çember satırını işlem sonuna kadar kilitler: etkin kontrolün okunup açılması tek seferde olur */
    private static function cemberiKilitle(int $circleId): void
    {
        Db::one('SELECT id FROM circles WHERE id = ? FOR UPDATE', [$circleId]);
    }

    /** Yeni deprem, etkin kontrolün depreminden büyük mü (artçı kuralı) */
    private static function dahaBuyukMu(float $m, array $etkin): bool
    {
        if ((int) $etkin['is_test'] === 1) {
            return true; // deneme kontrolü gerçek depremin önünü kesmez
        }
        if ($etkin['trigger'] === 'manual') {
            return false; // elle başlatılmış kontrol herkese zaten sordu: yanıtlar sıfırlanmaz
        }
        $eskiM = $etkin['earthquake_id'] !== null
            ? Db::value('SELECT magnitude FROM earthquakes WHERE id = ?', [$etkin['earthquake_id']])
            : null;
        return $eskiM === null || $m > round((float) $eskiM, 1);
    }

    /**
     * Etki alanındaki, o çemberde konum paylaşımı açık üyeler (son konumlarına göre).
     * @return array<int,array<int,float>> çember => [kullanıcı => mesafe km]
     */
    public static function etkiAlanindakiler(float $lat, float $lng, float $km): array
    {
        $dLat = $km / 110.0;
        $dLng = $km / (111.32 * max(0.05, cos(deg2rad($lat))));
        $rows = Db::all(
            'SELECT cm.circle_id, cm.user_id, ll.lat, ll.lng
               FROM last_locations ll
               JOIN circle_members cm ON cm.user_id = ll.user_id AND cm.sharing_enabled = 1
              WHERE ll.lat BETWEEN ? AND ? AND ll.lng BETWEEN ? AND ?
              ORDER BY cm.circle_id, cm.user_id',
            [$lat - $dLat, $lat + $dLat, $lng - $dLng, $lng + $dLng]
        );
        $out = [];
        foreach ($rows as $r) {
            $d = self::mesafeKm($lat, $lng, (float) $r['lat'], (float) $r['lng']);
            if ($d <= $km) {
                $out[(int) $r['circle_id']][(int) $r['user_id']] = round($d, 1);
            }
        }
        return $out;
    }

    // ---------------------------------------------------------------- kontroller

    /** @return array<string,mixed>|null çemberin etkin kontrolü */
    public static function etkinKontrol(int $circleId): ?array
    {
        return Db::one(
            'SELECT * FROM disaster_checks WHERE circle_id = ? AND ' . self::etkinSql() . ' ORDER BY id DESC LIMIT 1',
            [$circleId]
        );
    }

    /**
     * Kontrol açar; çemberin tüm üyelerine yanıt satırı yazılır, $sorulanlar asked = 1.
     * @param list<int>|null $sorulanlar null → herkes
     */
    public static function kontrolAc(int $circleId, string $tetik, ?int $earthquakeId, ?int $startedBy, ?int $radiusKm, bool $deneme, ?array $sorulanlar): int
    {
        Db::run(
            'INSERT INTO disaster_checks (circle_id, `trigger`, is_test, earthquake_id, started_by, radius_km) VALUES (?, ?, ?, ?, ?, ?)',
            [$circleId, $tetik, $deneme ? 1 : 0, $earthquakeId, $startedBy, $radiusKm]
        );
        $kid = (int) Db::pdo()->lastInsertId();
        foreach (Circles::memberIds($circleId) as $u) {
            $asked = $sorulanlar === null || in_array($u, $sorulanlar, true) ? 1 : 0;
            Db::run('INSERT INTO disaster_responses (check_id, user_id, asked) VALUES (?, ?, ?)', [$kid, $u, $asked]);
        }
        return $kid;
    }

    public static function kapat(int $checkId, ?int $endedBy): void
    {
        Db::run(
            'UPDATE disaster_checks SET ended_at = UTC_TIMESTAMP(), ended_by = ? WHERE id = ? AND ended_at IS NULL',
            [$endedBy, $checkId]
        );
    }

    /**
     * Elle başlatma: çemberde etkin kontrol varsa onu döndürür (yeni = false). Deneme kontrolü etkinken
     * gerçek başlatma istenirse deneme kapatılır ve gerçek kontrol açılır.
     * @return array{0:int,1:bool} [kontrol id, yeni mi]
     */
    public static function elleBaslat(int $circleId, int $userId, string $ad, bool $deneme): array
    {
        // İki üye aynı anda basarsa ikinci istek kilidi bekler, birincinin açtığı kontrolü görür
        [$kid, $yeni] = Db::transaction(static function () use ($circleId, $userId, $deneme): array {
            self::cemberiKilitle($circleId);
            $etkin = self::etkinKontrol($circleId);
            if ($etkin !== null && !((int) $etkin['is_test'] === 1 && !$deneme)) {
                return [(int) $etkin['id'], false];
            }
            if ($etkin !== null) {
                self::kapat((int) $etkin['id'], $userId);
            }
            return [self::kontrolAc($circleId, 'manual', null, $userId, null, $deneme, null), true];
        });
        if ($yeni) {
            Events::emit($circleId, $userId, 'afet_basladi', ['name' => $ad, 'is_test' => $deneme], null, $kid);
        }
        return [$kid, $yeni];
    }

    /**
     * Yanıt: bu kontrole ve aynı depremden açılmış, kişinin üye olduğu diğer etkin kontrollere yazılır.
     * Durum değiştiyse çemberlere afet_iyi / afet_yardim gider (kişi başı bir kez); not bildirime girmez.
     * @param array<string,mixed> $kontrol
     */
    public static function yanitla(array $kontrol, int $userId, string $ad, string $durum, ?string $not, ?float $lat, ?float $lng, ?float $acc): void
    {
        $kontroller = [$kontrol];
        if ($kontrol['earthquake_id'] !== null) {
            $kontroller = Db::all(
                'SELECT c.* FROM disaster_checks c JOIN circle_members cm ON cm.circle_id = c.circle_id AND cm.user_id = ?
                  WHERE c.earthquake_id = ? AND ' . self::etkinSql('c') . ' ORDER BY (c.id = ?) DESC, c.id',
                [$userId, $kontrol['earthquake_id'], $kontrol['id']]
            );
        }
        $degisen = [];
        Db::transaction(static function () use ($kontroller, $userId, $durum, $not, $lat, $lng, $acc, &$degisen): void {
            foreach ($kontroller as $c) {
                $kid = (int) $c['id'];
                $eski = Db::value('SELECT status FROM disaster_responses WHERE check_id = ? AND user_id = ? FOR UPDATE', [$kid, $userId]);
                Db::run(
                    'INSERT INTO disaster_responses (check_id, user_id, asked, status, note, lat, lng, accuracy, responded_at)
                     VALUES (?, ?, 0, ?, ?, ?, ?, ?, UTC_TIMESTAMP())
                     ON DUPLICATE KEY UPDATE status = VALUES(status), note = VALUES(note), lat = VALUES(lat),
                                             lng = VALUES(lng), accuracy = VALUES(accuracy), responded_at = VALUES(responded_at)',
                    [$kid, $userId, $durum, $not, $lat, $lng, $acc]
                );
                if ($eski !== $durum) {
                    $degisen[] = $c;
                }
            }
        });
        $bildirilen = [];
        foreach ($degisen as $c) {
            $cid = (int) $c['circle_id'];
            $alicilar = array_values(array_diff(Circles::memberIds($cid, $userId), $bildirilen));
            $bildirilen = [...$bildirilen, ...$alicilar];
            Events::emit($cid, $userId, $durum === 'help' ? 'afet_yardim' : 'afet_iyi', [
                'name' => $ad,
                'is_test' => (int) $c['is_test'] === 1,
            ], null, (int) $c['id'], $alicilar);
        }
    }

    /**
     * Akışa yazılmayan, kişiye özel bildirim (afet_soru). Veri alanları Events::emit ile aynıdır.
     * @param array<string,mixed> $data @param list<int> $userIds
     */
    public static function bildir(string $type, array $data, array $userIds, int $circleId, int $checkId): void
    {
        foreach (Push::byLang($userIds) as $lang => $ids) {
            [$title, $body, $channel] = Events::text($type, $data, $lang);
            Push::toUsers($ids, (string) $title, $body, [
                'type' => $type,
                'event_id' => 0,
                'circle_id' => $circleId,
                'actor_id' => 0,
                'ref_id' => $checkId,
            ], $channel);
        }
    }

    // ---------------------------------------------------------------- çıktı

    /**
     * Çemberin etkin kontrolü (bayrak kapalıysa ya da etkin kontrol yoksa null). Tablolar henüz
     * yoksa (migration uygulanmamış) çember ekranı bozulmasın diye null.
     * @return array<string,mixed>|null
     */
    public static function cemberinKontrolu(int $circleId, int $viewerId): ?array
    {
        try {
            if (!self::acikMi()) {
                return null;
            }
            $k = self::etkinKontrol($circleId);
        } catch (\PDOException $e) {
            if ((int) ($e->errorInfo[1] ?? 0) !== 1146) {
                throw $e;
            }
            Accounts::migrationUyarisi('disaster_checks');
            return null;
        }
        return $k === null ? null : self::nesne($k, $viewerId);
    }

    /**
     * disaster nesnesi. Konum (mesafe ve yanıt anındaki konum) yalnızca kişi bu çemberde paylaşımı
     * açıksa ya da görüntüleyen kendisiyse görünür.
     * @param array<string,mixed> $k disaster_checks satırı
     * @return array<string,mixed>
     */
    public static function nesne(array $k, int $viewerId): array
    {
        $kid = (int) $k['id'];
        $eq = $k['earthquake_id'] !== null ? Db::one('SELECT * FROM earthquakes WHERE id = ?', [$k['earthquake_id']]) : null;
        $rows = Db::all(
            'SELECT cm.user_id, cm.sharing_enabled, r.asked, r.status, r.note, r.lat, r.lng, r.accuracy, r.responded_at,
                    ll.lat AS ll_lat, ll.lng AS ll_lng
               FROM circle_members cm
               LEFT JOIN disaster_responses r ON r.check_id = ? AND r.user_id = cm.user_id
               LEFT JOIN last_locations ll ON ll.user_id = cm.user_id
              WHERE cm.circle_id = ?
              ORDER BY (cm.user_id = ?) DESC, cm.joined_at, cm.user_id',
            [$kid, $k['circle_id'], $viewerId]
        );
        $uyeler = [];
        foreach ($rows as $r) {
            $uid = (int) $r['user_id'];
            $gorunur = $uid === $viewerId || (int) $r['sharing_enabled'] === 1;
            $asked = (int) ($r['asked'] ?? 0) === 1;
            $durum = (string) ($r['status'] ?? 'pending');
            $uyeler[] = [
                'user_id' => $uid,
                'asked' => $asked,
                'status' => $durum,
                'note' => $r['note'],
                'responded_at' => $r['responded_at'] !== null ? Circles::iso((string) $r['responded_at']) : null,
                'distance_km' => $eq !== null && $gorunur && $r['ll_lat'] !== null
                    ? round(self::mesafeKm((float) $eq['lat'], (float) $eq['lng'], (float) $r['ll_lat'], (float) $r['ll_lng']), 1)
                    : null,
                'location' => $gorunur && $r['lat'] !== null ? [
                    'lat' => (float) $r['lat'],
                    'lng' => (float) $r['lng'],
                    'accuracy' => $r['accuracy'] !== null ? (float) $r['accuracy'] : null,
                ] : null,
            ];
        }
        return [
            'id' => $kid,
            'circle_id' => (int) $k['circle_id'],
            'trigger' => $k['trigger'],
            'is_test' => (int) $k['is_test'] === 1,
            'created_at' => Circles::iso((string) $k['created_at']),
            'ended_at' => $k['ended_at'] !== null ? Circles::iso((string) $k['ended_at']) : null,
            'started_by' => $k['started_by'] !== null ? (int) $k['started_by'] : null,
            'ended_by' => $k['ended_by'] !== null ? (int) $k['ended_by'] : null,
            'earthquake' => $eq !== null
                ? ['radius_km' => $k['radius_km'] !== null ? (int) $k['radius_km'] : null] + self::depremOut($eq)
                : null,
            'members' => $uyeler,
            'counts' => self::sayaclar($uyeler),
        ];
    }

    /**
     * Yalnızca sorulan üyeler sayılır (asked = safe + help + pending). Sorulmamış üye de durumunu
     * bildirebilir; onun yanıtı üye listesinde görünür ama "3/2 yanıt" gibi bir oran oluşmasın diye sayılmaz.
     * @param list<array{asked:bool,status:string}> $uyeler
     * @return array{asked:int,safe:int,help:int,pending:int}
     */
    public static function sayaclar(array $uyeler): array
    {
        $sayac = ['asked' => 0, 'safe' => 0, 'help' => 0, 'pending' => 0];
        foreach ($uyeler as $u) {
            if (!$u['asked']) {
                continue;
            }
            $sayac['asked']++;
            $sayac[$u['status'] === 'safe' || $u['status'] === 'help' ? $u['status'] : 'pending']++;
        }
        return $sayac;
    }

    /** @param array<string,mixed> $e earthquakes satırı @return array<string,mixed> */
    public static function depremOut(array $e): array
    {
        return [
            'id' => (int) $e['id'],
            'source' => $e['source'],
            'event_id' => (string) $e['source_event_id'],
            'magnitude' => round((float) $e['magnitude'], 1),
            'mag_type' => $e['mag_type'],
            'location' => $e['location'],
            'province' => $e['province'],
            'district' => $e['district'],
            'lat' => (float) $e['lat'],
            'lng' => (float) $e['lng'],
            'depth_km' => $e['depth_km'] !== null ? round((float) $e['depth_km'], 1) : null,
            'occurred_at' => Circles::iso((string) $e['occurred_at']),
            'radius_km' => self::etkiYaricapiKm((float) $e['magnitude']),
            'attribution' => Afad::ATIF,
        ];
    }

    /** Uyarı metni (uygulama ve web aynı cümleyi gösterir) */
    public static function uyariMetni(?string $lang = null): string
    {
        return Dil::t(
            "Bu bir erken uyarı sistemi değildir. Deprem bilgisi AFAD'ın yayımladığı resmî veridir. Acil durumda 112'yi arayın.",
            "This is not an early warning system. Earthquake information is official data published by AFAD. In an emergency, call 112.",
            $lang
        );
    }
}
