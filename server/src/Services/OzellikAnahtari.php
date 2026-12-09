<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Db;

/**
 * Mağaza ile ilgili bayrakları SSH'tan açıp kapama (deploy/ozellik.php, ailemnerede-guncelle --ozellik).
 * Yönetim paneliyle aynı kurallar: yalnızca açık/kapalı değişir (premium_only korunur) ve değişiklik
 * yönetim paneli işlem günlüğüne (admin_audit, feature.update) yazılır; yönetici yerine kaynak "ssh" görünür.
 */
final class OzellikAnahtari
{
    /** Yalnızca bu bayraklar SSH'tan değiştirilebilir; diğerleri yönetim panelinden */
    public const IZINLI = ['premium', 'gold_sale', 'crash_detection'];

    /** @return array<string,?bool> bayrak => açık mı (veritabanında yoksa null) */
    public static function durumlar(): array
    {
        Features::reset();
        $tum = Features::all();
        $out = [];
        foreach (self::IZINLI as $k) {
            $out[$k] = isset($tum[$k]) ? $tum[$k]['enabled'] : null;
        }
        return $out;
    }

    /**
     * @return array{degisti:bool,uyari:?string}
     * @throws \InvalidArgumentException izin listesinde olmayan ya da veritabanında bulunmayan bayrak
     * @throws \DomainException kural: Gold satışı kaza algılama açık değilken açılamaz
     */
    public static function degistir(string $bayrak, bool $acik): array
    {
        if (!in_array($bayrak, self::IZINLI, true)) {
            throw new \InvalidArgumentException("SSH'tan yalnızca şu bayraklar değiştirilebilir: " . implode(', ', self::IZINLI)
                . '. Diğerleri için yönetim paneli > Özellikler.');
        }
        $sonuc = Db::transaction(static function () use ($bayrak, $acik): array {
            $satir = Db::one('SELECT enabled, premium_only FROM feature_flags WHERE flag_key = ? FOR UPDATE', [$bayrak]);
            if ($satir === null) {
                throw new \InvalidArgumentException("$bayrak bayrağı veritabanında yok (migration uygulanmamış olabilir: php database/migrate.php).");
            }
            $kaza = (bool) Db::value("SELECT enabled FROM feature_flags WHERE flag_key = 'crash_detection'");
            if ($bayrak === Magaza::GOLD_SATIS_BAYRAGI && $acik && !$kaza) {
                throw new \DomainException('gold_sale açılmadı: önce kaza algılama (crash_detection) açılmalı. Gold\'un Pro\'dan tek ücretli farkı kaza algılamadır.');
            }
            $uyari = null;
            if ($bayrak === 'crash_detection' && !$acik
                && (bool) Db::value('SELECT enabled FROM feature_flags WHERE flag_key = ?', [Magaza::GOLD_SATIS_BAYRAGI])) {
                $uyari = 'UYARI: gold_sale açık; kaza algılama kapalıyken Gold satılmaz ve yeni Gold satın alımı doğrulanmaz.';
            }
            if ((bool) $satir['enabled'] === $acik) {
                return ['degisti' => false, 'uyari' => $uyari];
            }
            $premium = in_array($bayrak, Features::HEP_UCRETSIZ, true) ? 0 : (int) $satir['premium_only'];
            Db::run('UPDATE feature_flags SET enabled = ? WHERE flag_key = ?', [(int) $acik, $bayrak]);
            // Yönetim panelindeki kayıtla aynı biçim (AdminAuth::audit); yönetici yok, IP yerine SSH
            Db::insert('admin_audit', [
                'admin_id' => null,
                'action' => 'feature.update',
                'target' => $bayrak,
                'details' => json_encode(['enabled' => $acik, 'premium_only' => (bool) $premium, 'kaynak' => 'ssh'], JSON_UNESCAPED_UNICODE),
                'ip' => 'SSH',
            ]);
            return ['degisti' => true, 'uyari' => $uyari];
        });
        Features::reset();
        return $sonuc;
    }
}
