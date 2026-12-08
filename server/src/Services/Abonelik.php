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
                return Db::insert('subscriptions', $row);
            }
            $sets = implode(', ', array_map(static fn ($k) => "$k = ?", array_keys($row)));
            Db::run("UPDATE subscriptions SET $sets WHERE id = ?", [...array_values($row), (int) $old['id']]);
            return (int) $old['id'];
        });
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
            if ($e->status === 400) {
                // Mağaza artık tanımıyor (iade, süresi çok önce dolmuş jeton): erişim kapanır
                Db::run("UPDATE subscriptions SET status = 'expired', last_checked_at = UTC_TIMESTAMP() WHERE id = ?", [$sub['id']]);
                return 'expired';
            }
            return null;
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
