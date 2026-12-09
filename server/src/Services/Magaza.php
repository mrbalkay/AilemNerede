<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Config;
use AilemNerede\Core\Dil;
use AilemNerede\Core\HttpException;

/**
 * Mağaza aboneliklerinin sunucuda doğrulanması.
 * Apple: App Store Server API (ES256 JWT). Google: Play Developer API subscriptionsv2 (hizmet hesabı).
 * Uygulamadan gelen bilgiye güvenilmez; durum her zaman mağazanın kendisinden okunur.
 *
 * Sonuç: ['original_id', 'product_id', 'tier', 'status', 'expires_at', 'auto_renew', 'environment', 'token'?]
 */
final class Magaza
{
    /**
     * Varsayılan ürünler: ürün kimliği => paket. Hepsi mağazada tek abonelik grubunda ("AilemNerede Paketler"):
     * Gold üst seviye, Pro alt seviye; aynı Apple kimliği gruptan aynı anda tek abonelik tutar.
     */
    public const PRODUCTS = [
        'ailemnerede_pro_aylik' => Plans::PRO,
        'ailemnerede_pro_yillik' => Plans::PRO,
        'ailemnerede_gold_aylik' => Plans::GOLD,
        'ailemnerede_gold_yillik' => Plans::GOLD,
    ];

    /** gold_sale bayrağı: Gold ürünleri uygulamaya bildirilir ve yeni Gold satın alımı doğrulanır */
    public const GOLD_SATIS_BAYRAGI = 'gold_sale';

    /**
     * Ürün haritası. config store.products varsayılan listeye eklenir (aynı kimlikte config geçerlidir), onun
     * yerine geçmez: eski bir config'te Gold kimlikleri olmasa da Pro'dan Gold'a geçen abonelik tanınır.
     * @return array<string,string>
     */
    public static function products(): array
    {
        $p = Config::get('store.products');
        return is_array($p) ? array_merge(self::PRODUCTS, $p) : self::PRODUCTS;
    }

    /**
     * Gold satışta mı: gold_sale bayrağı açık ve Gold'un Pro'dan tek ücretli farkı olan kaza algılama
     * (crash_detection) çalışıyor. İkisinden biri kapalıysa Gold ürünleri bildirilmez, yeni Gold doğrulanmaz.
     */
    public static function goldSatista(): bool
    {
        $f = Features::all();
        return (bool) ($f[self::GOLD_SATIS_BAYRAGI]['enabled'] ?? false) && Kaza::bayrakAcik();
    }

    /**
     * Uygulamanın satın alma ekranında gösterebileceği ürünler ve paketleri (GET /features store.items).
     * Gold ürünleri yalnızca Gold satışı açıkken listelenir.
     * @return list<array{id:string,tier:string}>
     */
    public static function satistakiUrunler(bool $goldSatisi): array
    {
        $out = [];
        foreach (self::products() as $id => $tier) {
            if ($tier === Plans::GOLD && !$goldSatisi) {
                continue;
            }
            $out[] = ['id' => (string) $id, 'tier' => $tier];
        }
        return $out;
    }

    public static function appleConfigured(): bool
    {
        return self::appleKey() !== null && (string) Config::get('store.apple.issuer_id', '') !== ''
            && (string) Config::get('store.apple.key_id', '') !== '';
    }

    public static function googleConfigured(): bool
    {
        return self::googleAccount() !== null && self::googlePackage() !== '';
    }

    /**
     * @return array{original_id:string,product_id:string,tier:string,status:string,expires_at:?string,auto_renew:?int,environment:string,token:?string}
     */
    /**
     * $onayla=false: Google Play'de onay bekleyen satın alım onaylanmaz ('onay_bekliyor' => true döner).
     * Kabul edip etmeyeceğine sonra karar veren çağıran, kabul ederse Magaza::onayla() çağırır; onaylanmayan
     * satın alımı Google 3 gün içinde iade eder (Gold satışı kapalıyken alınan Gold gibi).
     */
    public static function verify(string $platform, string $ref, bool $onayla = true): array
    {
        $v = self::testMode() && str_starts_with($ref, 'test-')
            ? self::fake($platform, $ref)
            : ($platform === 'apple' ? self::apple($ref) : self::google($ref));
        if ($onayla) {
            self::onayla($platform, $ref, $v);
        }
        return $v;
    }

    /**
     * Google Play'de onay bekleyen etkin satın alımı mağazada onaylar (acknowledge). Apple'da onay yoktur.
     * @param array<string,mixed> $v verify sonucu
     */
    public static function onayla(string $platform, string $ref, array $v): void
    {
        if ($platform !== 'google' || !($v['onay_bekliyor'] ?? false)) {
            return;
        }
        if (self::testMode() && str_starts_with($ref, 'test-')) {
            file_put_contents(self::testOnayDosyasi(), json_encode(['token' => $ref]) . "\n", FILE_APPEND | LOCK_EX);
            return;
        }
        $access = GoogleAuth::token((array) self::googleAccount(), 'https://www.googleapis.com/auth/androidpublisher');
        if ($access === null) {
            return; // Uygulama da onaylar; olmazsa sonraki doğrulama yeniden dener
        }
        GoogleAuth::http('POST', self::googleBase() . '/purchases/subscriptions/' . rawurlencode((string) $v['product_id']) . '/tokens/' . rawurlencode($ref) . ':acknowledge', '{}', [
            'Authorization: Bearer ' . $access, 'Content-Type: application/json',
        ]);
    }

    /** Test ortamında onaylanan Google jetonlarının yazıldığı dosya (testler okur) */
    public static function testOnayDosyasi(): string
    {
        return sys_get_temp_dir() . '/ailemnerede-test-onay.jsonl';
    }

    // ---------- Apple ----------

    private static function apple(string $transactionId): array
    {
        if (!self::appleConfigured()) {
            throw self::notConfigured();
        }
        if (!preg_match('/^\d{1,40}$/', $transactionId)) {
            throw self::invalid();
        }
        $jwt = self::appleJwt();
        $env = (string) Config::get('store.apple.environment', 'auto'); // auto | production | sandbox
        $hosts = match ($env) {
            'sandbox' => ['Sandbox' => 'api.storekit-sandbox.itunes.apple.com'],
            'production' => ['Production' => 'api.storekit.itunes.apple.com'],
            default => ['Production' => 'api.storekit.itunes.apple.com', 'Sandbox' => 'api.storekit-sandbox.itunes.apple.com'],
        };
        foreach ($hosts as $name => $host) {
            [$status, $resp] = GoogleAuth::http('GET', "https://$host/inApps/v1/subscriptions/$transactionId", null, [
                'Authorization: Bearer ' . $jwt,
            ]);
            if ($status === 404 || ($status === 400 && $name === 'Production' && count($hosts) > 1)) {
                continue; // Bu ortamda yok: TestFlight ve inceleme satın alımları sandbox'tadır
            }
            if ($status !== 200) {
                error_log("[ailemnerede] App Store $status: " . substr($resp, 0, 300));
                throw self::unavailable();
            }
            $json = json_decode($resp, true);
            return self::appleParse(is_array($json) ? $json : [], $transactionId, $name);
        }
        throw self::invalid();
    }

    /** @param array<string,mixed> $json */
    public static function appleParse(array $json, string $transactionId, string $env): array
    {
        $bundle = (string) Config::get('store.apple.bundle_id', Config::get('mobile.ios_bundle_id', ''));
        if ($bundle !== '' && isset($json['bundleId']) && $json['bundleId'] !== $bundle) {
            throw self::invalid();
        }
        $best = null;
        $tanimsiz = false;
        foreach ((array) ($json['data'] ?? []) as $group) {
            foreach ((array) ($group['lastTransactions'] ?? []) as $t) {
                $info = self::jwsPayload((string) ($t['signedTransactionInfo'] ?? ''));
                if ($info === null) {
                    continue;
                }
                if (!isset(self::products()[(string) ($info['productId'] ?? '')])) {
                    $tanimsiz = true;
                    continue;
                }
                $renewal = self::jwsPayload((string) ($t['signedRenewalInfo'] ?? '')) ?? [];
                $row = [
                    'original_id' => (string) ($t['originalTransactionId'] ?? $info['originalTransactionId'] ?? $transactionId),
                    'product_id' => (string) $info['productId'],
                    'tier' => self::products()[(string) $info['productId']],
                    // 1 etkin, 2 süresi doldu, 3 ödeme yeniden deneniyor, 4 ek süre, 5 iade/iptal edildi
                    'status' => match ((int) ($t['status'] ?? 0)) {
                        1 => 'active',
                        4 => 'grace',
                        5 => 'refunded',
                        default => 'expired',
                    },
                    'expires_at' => isset($info['expiresDate']) ? gmdate('Y-m-d H:i:s', intdiv((int) $info['expiresDate'], 1000)) : null,
                    'auto_renew' => isset($renewal['autoRenewStatus']) ? (int) $renewal['autoRenewStatus'] : null,
                    'environment' => strtolower((string) ($json['environment'] ?? $env)),
                    'token' => null,
                ];
                if (isset($info['revocationDate'])) {
                    $row['status'] = 'refunded';
                }
                // Ödeme ek süresinde işlemin bitişi geçmiştedir; erişim ek sürenin sonuna kadar sürer
                if ($row['status'] === 'grace' && isset($renewal['gracePeriodExpiresDate'])) {
                    $row['expires_at'] = gmdate('Y-m-d H:i:s', intdiv((int) $renewal['gracePeriodExpiresDate'], 1000));
                }
                // Aynı grupta birden çok kayıt: etkin olan, üst paket, yoksa en geç biten
                if ($best === null || self::rank($row) > self::rank($best)) {
                    $best = $row;
                }
            }
        }
        if ($best === null) {
            throw $tanimsiz ? self::unknownProduct() : self::invalid();
        }
        return $best;
    }

    private static function appleJwt(): string
    {
        $jwt = self::appleJwtUret(
            (string) Config::get('store.apple.issuer_id'),
            (string) Config::get('store.apple.key_id'),
            (string) self::appleKey(),
            (string) Config::get('store.apple.bundle_id', Config::get('mobile.ios_bundle_id', ''))
        );
        if ($jwt === null) {
            error_log('[ailemnerede] App Store JWT imzalanamadı');
            throw self::notConfigured();
        }
        return $jwt;
    }

    /** App Store Server API için ES256 JWT (30 dakika geçerli). İmzalanamazsa null. */
    public static function appleJwtUret(string $issuerId, string $keyId, string $pem, string $bundleId): ?string
    {
        $now = time();
        $header = GoogleAuth::b64((string) json_encode(['alg' => 'ES256', 'kid' => $keyId, 'typ' => 'JWT']));
        $claims = GoogleAuth::b64((string) json_encode([
            'iss' => $issuerId,
            'iat' => $now,
            'exp' => $now + 1800,
            'aud' => 'appstoreconnect-v1',
            'bid' => $bundleId,
        ]));
        $der = '';
        if ($pem === '' || !@openssl_sign("$header.$claims", $der, $pem, OPENSSL_ALGO_SHA256)) {
            return null;
        }
        return "$header.$claims." . GoogleAuth::b64(self::derToRaw($der));
    }

    /** OpenSSL'in DER (ASN.1) ECDSA imzasını JWT'nin istediği 64 baytlık r||s biçimine çevirir */
    public static function derToRaw(string $der): string
    {
        $pos = 2; // SEQUENCE + uzunluk
        if ((ord($der[1]) & 0x80) !== 0) {
            $pos += ord($der[1]) & 0x7f;
        }
        $out = '';
        for ($i = 0; $i < 2; $i++) {
            $len = ord($der[$pos + 1]);
            $int = substr($der, $pos + 2, $len);
            $pos += 2 + $len;
            $out .= str_pad(ltrim($int, "\x00"), 32, "\x00", STR_PAD_LEFT);
        }
        return $out;
    }

    /** Yapılandırılmış Apple anahtarının PEM metni (dosya yoksa ya da okunamıyorsa null) */
    public static function appleKey(): ?string
    {
        $file = (string) Config::get('store.apple.private_key_file', '');
        if ($file === '' || !is_readable($file)) {
            return null;
        }
        // .php: anahtar metnini döndüren dosya (web'den okunamaz); .p8: Apple'dan inen dosya
        $key = str_ends_with($file, '.php') ? (require $file) : file_get_contents($file);
        return is_string($key) && str_contains($key, 'PRIVATE KEY') ? $key : null;
    }

    // ---------- Google ----------

    private static function google(string $token): array
    {
        if (!self::googleConfigured()) {
            throw self::notConfigured();
        }
        if (!preg_match('/^[A-Za-z0-9._\-:]{10,4096}$/', $token)) {
            throw self::invalid();
        }
        $access = GoogleAuth::token((array) self::googleAccount(), 'https://www.googleapis.com/auth/androidpublisher');
        if ($access === null) {
            throw self::unavailable();
        }
        [$status, $resp] = GoogleAuth::http('GET', self::googleBase() . '/purchases/subscriptionsv2/tokens/' . rawurlencode($token), null, [
            'Authorization: Bearer ' . $access,
        ]);
        if ($status === 400 || $status === 404 || $status === 410) {
            throw self::invalid();
        }
        if ($status !== 200) {
            error_log("[ailemnerede] Google Play $status: " . substr($resp, 0, 300));
            throw self::unavailable();
        }
        $json = json_decode($resp, true);
        $row = self::googleParse(is_array($json) ? $json : [], $token);
        // Onaylanmayan abonelik 3 gün içinde iade edilir; uygulama onaylayamadıysa sunucu onaylar (verify / onayla)
        $row['onay_bekliyor'] = ($json['acknowledgementState'] ?? '') === 'ACKNOWLEDGEMENT_STATE_PENDING' && in_array($row['status'], ['active', 'grace'], true);
        return $row;
    }

    private static function googleBase(): string
    {
        return 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/' . rawurlencode(self::googlePackage());
    }

    /** @param array<string,mixed> $json */
    public static function googleParse(array $json, string $token): array
    {
        $best = null;
        foreach ((array) ($json['lineItems'] ?? []) as $li) {
            $pid = (string) ($li['productId'] ?? '');
            if (isset(self::products()[$pid])) {
                if ($best === null || strcmp((string) ($li['expiryTime'] ?? ''), (string) ($best['expiryTime'] ?? '')) > 0) {
                    $best = $li;
                }
            }
        }
        if ($best === null) {
            throw ($json['lineItems'] ?? []) !== [] ? self::unknownProduct() : self::invalid();
        }
        $state = (string) ($json['subscriptionState'] ?? '');
        $order = (string) ($json['latestOrderId'] ?? '');
        $expiry = isset($best['expiryTime']) ? strtotime((string) $best['expiryTime']) : false;
        return [
            // Yenilemelerde sipariş numarası "..0", "..1" diye uzar; kök numara aboneliğin kimliğidir
            'original_id' => $order !== '' ? (string) preg_replace('/\.\.\d+$/', '', $order) : 'token:' . hash('sha256', $token),
            'product_id' => (string) $best['productId'],
            'tier' => self::products()[(string) $best['productId']],
            'status' => match ($state) {
                // İptal edilen abonelik dönem sonuna kadar geçerlidir (yenilenmez)
                'SUBSCRIPTION_STATE_ACTIVE', 'SUBSCRIPTION_STATE_CANCELED' => 'active',
                'SUBSCRIPTION_STATE_IN_GRACE_PERIOD' => 'grace',
                'SUBSCRIPTION_STATE_PENDING' => 'pending_verification',
                default => 'expired', // ON_HOLD, PAUSED, EXPIRED
            },
            'expires_at' => $expiry !== false ? gmdate('Y-m-d H:i:s', $expiry) : null,
            'auto_renew' => isset($best['autoRenewingPlan']['autoRenewEnabled']) ? (int) (bool) $best['autoRenewingPlan']['autoRenewEnabled'] : null,
            'environment' => isset($json['testPurchase']) ? 'sandbox' : 'production',
            'token' => $token,
            // Yeniden abone olununca yeni jeton eskisine bağlanır
            'linked_token' => isset($json['linkedPurchaseToken']) ? (string) $json['linkedPurchaseToken'] : null,
        ];
    }

    /** @return array<string,string>|null */
    private static function googleAccount(): ?array
    {
        $file = (string) Config::get('store.google.service_account_file', '');
        return GoogleAuth::serviceAccount($file);
    }

    private static function googlePackage(): string
    {
        return (string) Config::get('store.google.package_name', Config::get('mobile.android_package', ''));
    }

    // ---------- Ortak ----------

    /** JWS'nin imzasız gövdesi. Yalnızca doğrudan mağaza API'sinden (TLS) gelen ya da yeniden sorulacak veride kullanılır. */
    public static function jwsPayload(string $jws): ?array
    {
        $parts = explode('.', $jws);
        if (count($parts) !== 3) {
            return null;
        }
        $json = json_decode((string) base64_decode(strtr($parts[1], '-_', '+/'), true), true);
        return is_array($json) ? $json : null;
    }

    /**
     * Sıralama: önce etkin olan, sonra üst paket (Gold > Pro), sonra en geç biten.
     * @param array<string,mixed> $r
     */
    private static function rank(array $r): string
    {
        $active = in_array($r['status'], ['active', 'grace'], true) ? '1' : '0';
        return $active . Plans::seviye((string) $r['tier']) . ($r['expires_at'] ?? '');
    }

    private static function testMode(): bool
    {
        $env = Config::get('app.env');
        // store.test_receipts yalnızca geliştirme ortamında geçerlidir; canlıda sahte makbuz asla kabul edilmez
        return $env === 'test' || ($env === 'development' && Config::get('store.test_receipts') === true);
    }

    /**
     * Test ortamı makbuzları: test-<durum>-<kimlik>[-<ürün>]. Durum: active, grace, expired, refunded, cancelled.
     * cancelled: otomatik yenileme kapalı ama dönem sonuna kadar etkin.
     */
    private static function fake(string $platform, string $ref): array
    {
        // test-...@<eski jeton>: Google'da yeniden abonelik (linkedPurchaseToken)
        [$base, $linked] = explode('@', $ref, 2) + [1 => null];
        $parts = explode('-', $base, 4);
        $state = $parts[1] ?? 'active';
        $product = $parts[3] ?? 'ailemnerede_pro_aylik';
        if (!in_array($state, ['active', 'grace', 'expired', 'refunded', 'cancelled'], true)) {
            throw self::invalid();
        }
        if (!isset(self::products()[$product])) {
            throw self::unknownProduct();
        }
        $expires = match ($state) {
            'expired', 'refunded' => time() - 86400,
            'grace' => time() + 3 * 86400,
            default => time() + 30 * 86400,
        };
        return [
            // Apple'da yeniden sorgu asıl kimlikle yapılır; testte o da aynı makbuz
            'original_id' => $platform === 'apple' ? $ref : 'GPA.test-' . ($parts[2] ?? 'x'),
            'product_id' => $product,
            'tier' => self::products()[$product],
            'status' => $state === 'cancelled' ? 'active' : $state,
            'expires_at' => gmdate('Y-m-d H:i:s', $expires),
            'auto_renew' => $state === 'active' ? 1 : 0,
            'environment' => 'sandbox',
            'token' => $platform === 'google' ? $ref : null,
            'linked_token' => $platform === 'google' ? $linked : null,
            // Testte her etkin Google satın alımı onay bekler
            'onay_bekliyor' => $platform === 'google' && in_array($state, ['active', 'grace', 'cancelled'], true),
        ];
    }

    private static function notConfigured(): HttpException
    {
        return new HttpException(503, 'store_not_configured', Dil::t(
            'Satın alma şu an doğrulanamıyor. Ödemen alındıysa merak etme: birazdan "Satın alımları geri yükle" ile tekrar dene.',
            'We can\'t verify purchases right now. If you were charged, don\'t worry: try "Restore purchases" again shortly.'
        ));
    }

    private static function unavailable(): HttpException
    {
        return new HttpException(502, 'store_unavailable', Dil::t(
            'Mağazaya şu an ulaşılamıyor. Birazdan tekrar dene.',
            'The store can\'t be reached right now. Please try again shortly.'
        ));
    }

    /**
     * Mağaza aboneliği döndürdü ama ürünü bizim listemizde yok (config eksik ya da yeni ürün).
     * Doğrulamada 400'dür; yenileme sorgusunda kayıt kapatılmaz (bkz. Abonelik::refresh).
     */
    private static function unknownProduct(): HttpException
    {
        return new HttpException(400, 'unknown_product', Dil::t(
            'Bu satın alım doğrulanamadı.',
            'This purchase could not be verified.'
        ));
    }

    private static function invalid(): HttpException
    {
        return new HttpException(400, 'invalid_receipt', Dil::t(
            'Bu satın alım doğrulanamadı.',
            'This purchase could not be verified.'
        ));
    }
}
