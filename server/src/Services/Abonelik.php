<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Db;
use AilemNerede\Core\Dil;
use AilemNerede\Core\HttpException;

/** Doğrulanmış mağaza aboneliğinin kaydı ve yeniden sorgulanması. */
final class Abonelik
{
    /**
     * Doğrulanmış aboneliği kaydeder ya da günceller.
     * Aynı mağaza aboneliği başka bir hesaba bağlıysa taşınmaz (409). Aynı kişi aboneliği yalnızca
     * $move ile (satın al / geri yükle düğmesi) başka çembere taşır; uygulamanın kendiliğinden ilettiği
     * yenilemeler aboneliği seçili çembere kaydırmaz (satın alan eski çemberden ayrıldıysa kaydırır).
     * Google Play'de paket değişince (Pro → Gold) yeni jeton eskisine bağlanır (linked_token); bkz. eskisiniKapat.
     *
     * @param array{original_id:string,product_id:string,tier:string,status:string,expires_at:?string,auto_renew:?int,environment:string,token:?string} $v
     */
    public static function save(array $v, string $platform, int $userId, int $circleId, bool $move = true): int
    {
        return Db::transaction(static function () use ($v, $platform, $userId, $circleId, $move): int {
            $old = Db::one(
                'SELECT id, user_id, circle_id FROM subscriptions WHERE platform = ? AND original_transaction_id = ? FOR UPDATE',
                [$platform, $v['original_id']]
            );
            if ($old !== null && (int) $old['user_id'] !== $userId) {
                throw HttpException::conflict('subscription_in_use', Dil::t(
                    'Bu abonelik başka bir Ailem Nerede? hesabına bağlı. O hesapla giriş yapıp kullanabilirsin.',
                    'This subscription is linked to another Ailem Nerede? account. Sign in with that account to use it.'
                ));
            }
            if ($old !== null && !$move && $old['circle_id'] !== null
                && Db::value('SELECT 1 FROM circle_members WHERE circle_id = ? AND user_id = ?', [$old['circle_id'], $userId])) {
                $circleId = (int) $old['circle_id'];
            }
            $row = [
                'user_id' => $userId,
                'circle_id' => $circleId,
                'platform' => $platform,
                'product_id' => $v['product_id'],
                'tier' => $v['tier'],
                'environment' => $v['environment'],
                'original_transaction_id' => $v['original_id'],
                'token_hash' => $v['token'] !== null ? hash('sha256', $v['token']) : null,
                'receipt' => $v['token'],
                'status' => $v['status'],
                'expires_at' => $v['expires_at'],
                'auto_renew' => $v['auto_renew'],
                'last_checked_at' => gmdate('Y-m-d H:i:s'),
            ];
            if ($old === null) {
                $id = Db::insert('subscriptions', $row);
            } else {
                $sets = implode(', ', array_map(static fn ($k) => "$k = ?", array_keys($row)));
                Db::run("UPDATE subscriptions SET $sets WHERE id = ?", [...array_values($row), (int) $old['id']]);
                $id = (int) $old['id'];
            }
            if ($platform === 'google' && ($v['linked_token'] ?? null) !== null) {
                self::eskisiniKapat((string) $v['linked_token'], $v, $userId, $id);
            }
            return $id;
        });
    }

    /**
     * Gold kapısı: Gold satışta değilken (Magaza::goldSatista) yalnızca zaten Gold olarak kayıtlı aboneliğin
     * yenilemesi ve geri yüklemesi kabul edilir. Apple'da Pro → Gold yükseltmesi aynı asıl işlem kimliğini
     * taşıdığından kayıtlı bir Pro satırı yetmez; kaydın Gold olması gerekir.
     *
     * @param array{original_id:string,tier:string} $v
     */
    public static function goldIzinli(array $v, string $platform, int $userId): bool
    {
        return $v['tier'] !== Plans::GOLD || Magaza::goldSatista() || (bool) Db::value(
            'SELECT 1 FROM subscriptions WHERE platform = ? AND original_transaction_id = ? AND user_id = ? AND tier = ?',
            [$platform, $v['original_id'], $userId, Plans::GOLD]
        );
    }

    /**
     * Google Play'de yükseltme ya da aynı paketin yenisi (aylık → yıllık, yeniden abonelik) eski satın alma
     * jetonunun yerini hemen alır: eski kayıt kapanır, çemberde ikinci bir etkin abonelik kalmaz.
     * Düşürmede (Gold → Pro) mağaza değişikliği dönem sonunda yapar; eski üst paket bitişine kadar sürer.
     * Yalnızca aynı kişinin kaydı kapatılır.
     *
     * @param array{tier:string,status:string} $yeni
     */
    private static function eskisiniKapat(string $eskiJeton, array $yeni, int $userId, int $yeniId): void
    {
        if (!in_array($yeni['status'], ['active', 'grace'], true)) {
            return;
        }
        $eski = Db::one(
            "SELECT id, tier FROM subscriptions WHERE platform = 'google' AND token_hash = ? AND user_id = ? AND id <> ? FOR UPDATE",
            [hash('sha256', $eskiJeton), $userId, $yeniId]
        );
        if ($eski === null || Plans::seviye($yeni['tier']) < Plans::seviye((string) $eski['tier'])) {
            return;
        }
        Db::run(
            "UPDATE subscriptions SET status = 'expired', auto_renew = 0, last_checked_at = UTC_TIMESTAMP() WHERE id = ? AND status IN ('active','grace','pending_verification')",
            [(int) $eski['id']]
        );
    }

    /**
     * Kayıtlı aboneliği mağazaya yeniden sorar. Mağazaya ulaşılamazsa kayıt değişmez.
     * @param array<string,mixed> $sub subscriptions satırı
     */
    public static function refresh(array $sub): ?string
    {
        $ref = $sub['platform'] === 'google' ? (string) $sub['receipt'] : (string) $sub['original_transaction_id'];
        try {
            $v = Magaza::verify((string) $sub['platform'], $ref);
        } catch (HttpException $e) {
            if ($e->errorCode === 'unknown_product') {
                // Ürün listemizde yok (config eksik): erişim kapatılmaz, yönetici düzeltene kadar kayıt olduğu gibi kalır
                error_log('[ailemnerede] abonelik ' . $sub['id'] . ': mağaza tanınmayan bir ürün döndürdü; kayıt değiştirilmedi');
                return null;
            }
            if ($e->status === 400) {
                // Mağaza artık tanımıyor (iade, süresi çok önce dolmuş jeton): erişim kapanır
                Db::run("UPDATE subscriptions SET status = 'expired', last_checked_at = UTC_TIMESTAMP() WHERE id = ?", [$sub['id']]);
                return 'expired';
            }
            return null;
        }
        // Gold satışta değilken mağazada Pro'dan Gold'a geçilmişse (iOS Ayarlar > Abonelikler) kayıt Pro kalır:
        // erişim sürer, Gold satış açılınca bir sonraki sorguda Gold olur
        if (!self::goldIzinli($v, (string) $sub['platform'], (int) $sub['user_id'])) {
            $v['tier'] = (string) $sub['tier'];
            $v['product_id'] = (string) $sub['product_id'];
        }
        Db::run(
            'UPDATE subscriptions SET status = ?, expires_at = ?, auto_renew = ?, product_id = ?, tier = ?, environment = ?, last_checked_at = UTC_TIMESTAMP() WHERE id = ?',
            [$v['status'], $v['expires_at'], $v['auto_renew'], $v['product_id'], $v['tier'], $v['environment'], $sub['id']]
        );
        return $v['status'];
    }

    /** @return array<string,mixed>|null */
    public static function byAppleOriginal(string $originalId): ?array
    {
        return Db::one("SELECT * FROM subscriptions WHERE platform = 'apple' AND original_transaction_id = ?", [$originalId]);
    }

    /** @return array<string,mixed>|null */
    public static function byGoogleToken(string $token): ?array
    {
        return Db::one("SELECT * FROM subscriptions WHERE platform = 'google' AND token_hash = ?", [hash('sha256', $token)]);
    }

    /** @param array<string,mixed> $r @return array<string,mixed> */
    public static function out(array $r): array
    {
        return [
            'id' => (int) $r['id'],
            'circle_id' => $r['circle_id'] !== null ? (int) $r['circle_id'] : null,
            'platform' => $r['platform'],
            'product_id' => $r['product_id'],
            'tier' => $r['tier'],
            'status' => $r['status'],
            'expires_at' => Circles::iso($r['expires_at'] !== null ? (string) $r['expires_at'] : null),
            'auto_renew' => $r['auto_renew'] !== null ? (bool) $r['auto_renew'] : null,
        ];
    }
}
