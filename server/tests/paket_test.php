<?php
declare(strict_types=1);

// Ücretli paketler uçtan uca testi: Pro aboneliği (mağaza doğrulama, webhook, cron), plan sınırları,
// sürüş raporu, saklama süresi, Gold ön gösterimi (sigorta teklif talebi, haber ver).
// Çalışan sunucu ister (api_test.php gibi); sunucu acente bilgileriyle başlatılmalı:
//   AN_APP_ENV=test AN_INSURANCE_AGENCY_NAME='Test Sigorta' AN_INSURANCE_AGENCY_EMAIL=acente@example.com AN_DB_... \
//     php -S 127.0.0.1:8080 -t public tests/dev-router.php &
//   AN_APP_ENV=test AN_DB_... php tests/paket_test.php http://127.0.0.1:8080

spl_autoload_register(static function (string $class): void {
    $prefix = 'AilemNerede\\';
    if (strncmp($class, $prefix, strlen($prefix)) === 0) {
        require dirname(__DIR__) . '/src/' . str_replace('\\', '/', substr($class, strlen($prefix))) . '.php';
    }
});

use AilemNerede\Core\Config;
use AilemNerede\Core\HttpException;
use AilemNerede\Services\Magaza;

Config::load(dirname(__DIR__) . '/config');

$base = rtrim($argv[1] ?? 'http://127.0.0.1:8080', '/') . '/api/v1';
$mailFile = sys_get_temp_dir() . '/ailemnerede-test-mail.jsonl';
$failures = 0;
$passed = 0;

function call(string $method, string $path, ?array $body = null, ?string $token = null): array
{
    global $base;
    $ch = curl_init($base . $path);
    $headers = ['Accept: application/json'];
    if ($body !== null) {
        $headers[] = 'Content-Type: application/json';
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body));
    }
    if ($token !== null) {
        $headers[] = 'Authorization: Bearer ' . $token;
    }
    curl_setopt_array($ch, [CURLOPT_CUSTOMREQUEST => $method, CURLOPT_HTTPHEADER => $headers, CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 20]);
    $raw = (string) curl_exec($ch);
    $status = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return [$status, $raw === '' ? [] : (json_decode($raw, true) ?? ['_raw' => $raw])];
}

function check(string $label, bool $ok, mixed $ctx = null): void
{
    global $failures, $passed;
    if ($ok) {
        $passed++;
        echo "  ✓ $label\n";
        return;
    }
    $failures++;
    echo "  ✗ $label\n";
    if ($ctx !== null) {
        echo '    ' . substr(json_encode($ctx, JSON_UNESCAPED_UNICODE | JSON_INVALID_UTF8_SUBSTITUTE), 0, 600) . "\n";
    }
}

function db(): PDO
{
    static $pdo = null;
    return $pdo ??= new PDO(
        sprintf('mysql:host=%s;port=%s;dbname=%s;charset=utf8mb4', getenv('AN_DB_HOST') ?: '127.0.0.1', getenv('AN_DB_PORT') ?: '3306', getenv('AN_DB_NAME') ?: 'ailemnerede_test'),
        getenv('AN_DB_USER') ?: 'an',
        getenv('AN_DB_PASS') ?: 'an',
        [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]
    );
}

function q(string $sql, array $p = []): PDOStatement
{
    $st = db()->prepare($sql);
    $st->execute($p);
    return $st;
}

/** @return array{0:string,1:int} */
function kaydol(string $ad, string $eposta): array
{
    $device = ['install_id' => sprintf('%08x-0000-4000-a000-%012x', random_int(0, 0xffffffff), random_int(0, 0xffffffffffff)), 'platform' => 'ios', 'app_version' => '1.1.0'];
    [$s, $r] = call('POST', '/auth/register', ['name' => $ad, 'email' => $eposta, 'password' => 'gizli-sifre-1', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true], 'device' => $device]);
    if ($s !== 201) {
        fwrite(STDERR, "Kayıt başarısız: $s " . json_encode($r) . "\n");
        exit(1);
    }
    return [$r['token'], (int) $r['user']['id']];
}

function cember(string $token, string $ad): int
{
    [, $r] = call('POST', '/circles', ['name' => $ad], $token);
    return (int) $r['circle']['id'];
}

function plan(string $token, int $cid): array
{
    [, $r] = call('GET', "/circles/$cid", null, $token);
    return $r['circle']['plan'] ?? [];
}

function bayrak(string $k, int $on): void
{
    q('UPDATE feature_flags SET enabled = ? WHERE flag_key = ?', [$on, $k]);
    AilemNerede\Services\Features::reset();
}

/** Test ortamında sunucunun Google Play'de onayladığı (acknowledge) satın alma jetonları */
function onaylananlar(): array
{
    $f = sys_get_temp_dir() . '/ailemnerede-test-onay.jsonl';
    return is_file($f) ? array_map(static fn ($l) => (string) (json_decode($l, true)['token'] ?? ''), file($f, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES)) : [];
}

function postalar(string $to): array
{
    global $mailFile;
    $out = [];
    foreach (@file($mailFile, FILE_IGNORE_NEW_LINES) ?: [] as $line) {
        $m = json_decode($line, true);
        if (is_array($m) && strcasecmp((string) ($m['to'] ?? ''), $to) === 0) {
            $out[] = $m;
        }
    }
    return $out;
}

function jws(array $payload): string
{
    $b = static fn (string $s): string => rtrim(strtr(base64_encode($s), '+/', '-_'), '=');
    return $b('{"alg":"ES256"}') . '.' . $b((string) json_encode($payload)) . '.' . $b('imza');
}

// ---------- Mağaza yanıtlarının çözümlenmesi (sunucusuz) ----------

echo "Mağaza yanıtları\n";
$key = openssl_pkey_new(['curve_name' => 'prime256v1', 'private_key_type' => OPENSSL_KEYTYPE_EC]);
$der = '';
openssl_sign('veri', $der, $key, OPENSSL_ALGO_SHA256);
$raw = Magaza::derToRaw($der);
// Geri DER'e çevirip doğrula: r||s doğru ayrıldıysa imza geçerli kalır
$int = static function (string $x): string {
    $x = ltrim($x, "\x00");
    if ($x === '' || (ord($x[0]) & 0x80)) {
        $x = "\x00" . $x;
    }
    return "\x02" . chr(strlen($x)) . $x;
};
$seq = $int(substr($raw, 0, 32)) . $int(substr($raw, 32));
$pub = openssl_pkey_get_details($key)['key'];
check('ES256 imzası 64 bayt r||s biçimine çevrilir', strlen($raw) === 64 && openssl_verify('veri', "\x30" . chr(strlen($seq)) . $seq, $pub, OPENSSL_ALGO_SHA256) === 1);

$ms = (time() + 86400) * 1000;
$apple = Magaza::appleParse(['environment' => 'Sandbox', 'bundleId' => 'net.balkay.ailemnerede', 'data' => [['lastTransactions' => [
    ['originalTransactionId' => '2000000111', 'status' => 2, 'signedTransactionInfo' => jws(['productId' => 'ailemnerede_pro_aylik', 'expiresDate' => $ms - 9 * 86400000])],
    ['originalTransactionId' => '2000000222', 'status' => 1, 'signedTransactionInfo' => jws(['productId' => 'ailemnerede_pro_yillik', 'expiresDate' => $ms]), 'signedRenewalInfo' => jws(['autoRenewStatus' => 0])],
]]]], '2000000333', 'Sandbox');
check('Apple: etkin kayıt seçilir, yenileme kapalı okunur', $apple['original_id'] === '2000000222' && $apple['status'] === 'active'
    && $apple['product_id'] === 'ailemnerede_pro_yillik' && $apple['auto_renew'] === 0 && $apple['environment'] === 'sandbox'
    && $apple['expires_at'] === gmdate('Y-m-d H:i:s', intdiv($ms, 1000)), $apple);
$iade = Magaza::appleParse(['data' => [['lastTransactions' => [
    ['originalTransactionId' => '9', 'status' => 1, 'signedTransactionInfo' => jws(['productId' => 'ailemnerede_pro_aylik', 'expiresDate' => $ms, 'revocationDate' => 1])],
]]]], '9', 'Production');
check('Apple: iade edilen işlem erişim vermez', $iade['status'] === 'refunded');
$ekSure = Magaza::appleParse(['data' => [['lastTransactions' => [
    ['originalTransactionId' => '10', 'status' => 4, 'signedTransactionInfo' => jws(['productId' => 'ailemnerede_pro_aylik', 'expiresDate' => (time() - 3600) * 1000]),
        'signedRenewalInfo' => jws(['autoRenewStatus' => 1, 'gracePeriodExpiresDate' => $ms])],
]]]], '10', 'Production');
check('Apple: ödeme ek süresinde bitiş ek sürenin sonu olur (Pro sürer)', $ekSure['status'] === 'grace' && $ekSure['expires_at'] === gmdate('Y-m-d H:i:s', intdiv($ms, 1000)), $ekSure);
Config::set('app.env', 'production');
Config::set('store.test_receipts', true);
try {
    Magaza::verify('google', 'test-active-bedava');
    check('canlı ortamda test makbuzu kabul edilmez', false);
} catch (HttpException $e) {
    check('canlı ortamda test makbuzu kabul edilmez', $e->status >= 400, $e->errorCode);
} finally {
    Config::set('app.env', 'test');
    Config::set('store.test_receipts', null);
}
try {
    Magaza::appleParse(['bundleId' => 'baska.uygulama', 'data' => []], '1', 'Production');
    check('Apple: başka uygulamanın yanıtı reddedilir', false);
} catch (HttpException $e) {
    check('Apple: başka uygulamanın yanıtı reddedilir', $e->errorCode === 'invalid_receipt');
}
try {
    Magaza::appleParse(['data' => [['lastTransactions' => [['status' => 1, 'signedTransactionInfo' => jws(['productId' => 'baska_urun'])]]]]], '1', 'Production');
    check('Apple: tanımsız ürün reddedilir', false);
} catch (HttpException $e) {
    check('Apple: tanımsız ürün reddedilir', $e->status === 400);
}
check('Gold ürünleri ürün haritasında Gold paketine bağlı', (Magaza::products()['ailemnerede_gold_aylik'] ?? null) === 'gold'
    && (Magaza::products()['ailemnerede_gold_yillik'] ?? null) === 'gold' && (Magaza::products()['ailemnerede_pro_aylik'] ?? null) === 'pro', Magaza::products());
$eskiUrunler = Config::get('store.products');
Config::set('store.products', ['ailemnerede_pro_aylik' => 'pro', 'ailemnerede_pro_yillik' => 'pro']);
check('config yalnızca Pro ürünlerini listelese de Gold ürünleri tanınır (varsayılan listeyle birleşir)',
    (Magaza::products()['ailemnerede_gold_yillik'] ?? null) === 'gold' && (Magaza::products()['ailemnerede_pro_aylik'] ?? null) === 'pro', Magaza::products());
try {
    $yukselen = Magaza::appleParse(['data' => [['lastTransactions' => [
        ['originalTransactionId' => '3000000999', 'status' => 1, 'signedTransactionInfo' => jws(['productId' => 'ailemnerede_gold_aylik', 'expiresDate' => $ms])],
    ]]]], '3000000999', 'Production');
    check('Apple: Pro\'dan Gold\'a yükseltme (yalnız Gold işlemi) eski config ile de Gold doğrulanır', $yukselen['tier'] === 'gold', $yukselen);
} catch (HttpException $e) {
    check('Apple: Pro\'dan Gold\'a yükseltme (yalnız Gold işlemi) eski config ile de Gold doğrulanır', false, $e->errorCode);
}
Config::set('store.products', $eskiUrunler);
try {
    Magaza::appleParse(['data' => [['lastTransactions' => [['status' => 1, 'signedTransactionInfo' => jws(['productId' => 'ailemnerede_platin_aylik'])]]]]], '1', 'Production');
    check('Apple: tanınmayan ürün ayrı bir hata koduyla reddedilir', false);
} catch (HttpException $e) {
    check('Apple: tanınmayan ürün ayrı bir hata koduyla reddedilir', $e->status === 400 && $e->errorCode === 'unknown_product', $e->errorCode);
}
$ikiPaket = Magaza::appleParse(['data' => [['lastTransactions' => [
    ['originalTransactionId' => '3000000111', 'status' => 1, 'signedTransactionInfo' => jws(['productId' => 'ailemnerede_pro_yillik', 'expiresDate' => $ms + 300 * 86400000])],
    ['originalTransactionId' => '3000000222', 'status' => 1, 'signedTransactionInfo' => jws(['productId' => 'ailemnerede_gold_aylik', 'expiresDate' => $ms])],
    ['originalTransactionId' => '3000000333', 'status' => 2, 'signedTransactionInfo' => jws(['productId' => 'ailemnerede_gold_yillik', 'expiresDate' => $ms - 9 * 86400000])],
]]]], '3000000111', 'Production');
check('Apple: etkin kayıtlar arasında Gold, daha geç biten Pro\'nun önüne geçer', $ikiPaket['original_id'] === '3000000222' && $ikiPaket['tier'] === 'gold', $ikiPaket);
$bitmisGold = Magaza::appleParse(['data' => [['lastTransactions' => [
    ['originalTransactionId' => '3000000444', 'status' => 2, 'signedTransactionInfo' => jws(['productId' => 'ailemnerede_gold_yillik', 'expiresDate' => $ms - 9 * 86400000])],
    ['originalTransactionId' => '3000000555', 'status' => 1, 'signedTransactionInfo' => jws(['productId' => 'ailemnerede_pro_aylik', 'expiresDate' => $ms])],
]]]], '3000000444', 'Production');
check('Apple: süresi dolmuş Gold etkin Pro\'nun önüne geçmez', $bitmisGold['original_id'] === '3000000555' && $bitmisGold['tier'] === 'pro', $bitmisGold);
$g = Magaza::googleParse(['subscriptionState' => 'SUBSCRIPTION_STATE_CANCELED', 'latestOrderId' => 'GPA.3344-5566-7788-99001..3', 'testPurchase' => [],
    'lineItems' => [['productId' => 'ailemnerede_pro_aylik', 'expiryTime' => '2027-01-05T10:00:00.123Z', 'autoRenewingPlan' => ['autoRenewEnabled' => false]]]], 'jeton');
check('Google: iptal edilen abonelik dönem sonuna kadar etkin', $g['status'] === 'active' && $g['auto_renew'] === 0
    && $g['original_id'] === 'GPA.3344-5566-7788-99001' && $g['expires_at'] === '2027-01-05 10:00:00' && $g['environment'] === 'sandbox' && $g['token'] === 'jeton', $g);
$g2 = Magaza::googleParse(['subscriptionState' => 'SUBSCRIPTION_STATE_ON_HOLD', 'latestOrderId' => 'GPA.1', 'lineItems' => [['productId' => 'ailemnerede_pro_yillik', 'expiryTime' => '2026-01-01T00:00:00Z']]], 'j');
check('Google: askıdaki abonelik erişim vermez', $g2['status'] === 'expired' && $g2['environment'] === 'production');

// ---------- Uçtan uca ----------

$run = bin2hex(random_bytes(3));
[$A, $aId] = kaydol('Ayşe', "paket-a+$run@example.com");
[$B, $bId] = kaydol('Burak', "paket-b+$run@example.com");
[$C, $cId] = kaydol('Cem', "paket-c+$run@example.com");
$aile = cember($A, 'Aile');
[, $r] = call('GET', "/circles/$aile", null, $A);
call('POST', '/circles/join', ['code' => $r['circle']['invite']['code']], $B);
$cemin = cember($C, 'Cem');

echo "Ücretsiz paket\n";
$p = plan($B, $aile);
check('çember ücretsiz: 30 gün geçmiş, 30 yer, sürüş raporu yok', $p === ['tier' => 'free', 'history_days' => 30, 'max_places' => 30, 'driving_report' => false], $p);
[$s, $r] = call('GET', '/features', null, $B);
check('özellikler: ürünler, Gold ve sigorta bilgisi', $s === 200 && $r['store']['products'] === ['ailemnerede_pro_aylik', 'ailemnerede_pro_yillik']
    && $r['store']['items'] === [['id' => 'ailemnerede_pro_aylik', 'tier' => 'pro'], ['id' => 'ailemnerede_pro_yillik', 'tier' => 'pro']]
    && $r['flags']['gold_sale'] === false
    && $r['gold']['interested'] === false && $r['insurance']['available'] === true && $r['insurance']['agency_name'] === 'Test Sigorta'
    && $r['flags']['gold_preview'] === true && $r['flags']['driving'] === true && $r['premium']['active'] === false, $r);

echo "Pro satın alma\n";
bayrak('premium', 0);
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $aile, 'platform' => 'apple', 'transaction_id' => "test-active-$run"], $A);
check('premium bayrağı kapalıyken satın alma doğrulanmaz', $s === 403 && ($r['error']['code'] ?? '') === 'feature_disabled', $r);
bayrak('premium', 1);
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $cemin, 'platform' => 'apple', 'transaction_id' => "test-active-$run"], $B);
check('üyesi olunmayan çembere abonelik bağlanamaz', $s === 403 || $s === 404, $r);
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $aile, 'platform' => 'apple', 'transaction_id' => "test-active-$run-ailemnerede_pro_yillik"], $A);
check('Apple satın alımı doğrulanır, çember Pro olur', $s === 200 && $r['subscription']['status'] === 'active' && $r['subscription']['product_id'] === 'ailemnerede_pro_yillik'
    && $r['plan'] === ['tier' => 'pro', 'history_days' => 90, 'max_places' => 100, 'driving_report' => true], $r);
check('çemberin diğer üyesi de Pro', plan($B, $aile)['tier'] === 'pro' && call('GET', '/features', null, $B)[1]['premium']['active'] === true);
check('başka çember Pro olmaz', plan($C, $cemin)['tier'] === 'free');
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $aile, 'platform' => 'apple', 'transaction_id' => "test-active-$run-ailemnerede_pro_yillik"], $A);
$n = (int) q('SELECT COUNT(*) FROM subscriptions WHERE user_id = ?', [$aId])->fetchColumn();
check('aynı satın alım tekrar doğrulanınca kopya oluşmaz', $s === 200 && $n === 1, [$s, $n]);
$ikinci = cember($A, 'İş');
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $ikinci, 'platform' => 'apple', 'transaction_id' => "test-active-$run-ailemnerede_pro_yillik", 'move' => false], $A);
check('kendiliğinden gelen yenileme aboneliği başka çembere kaydırmaz', $s === 200 && $r['subscription']['circle_id'] === $aile && plan($A, $ikinci)['tier'] === 'free', $r);
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $ikinci, 'platform' => 'apple', 'transaction_id' => "test-active-$run-ailemnerede_pro_yillik"], $A);
check('geri yükle ile abonelik seçilen çembere taşınır', $s === 200 && $r['subscription']['circle_id'] === $ikinci && plan($A, $ikinci)['tier'] === 'pro' && plan($A, $aile)['tier'] === 'free', $r);
call('POST', '/subscriptions/verify', ['circle_id' => $aile, 'platform' => 'apple', 'transaction_id' => "test-active-$run-ailemnerede_pro_yillik"], $A);
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $cemin, 'platform' => 'apple', 'transaction_id' => "test-active-$run-ailemnerede_pro_yillik"], $C);
check('başka hesaba bağlı abonelik taşınamaz', $s === 409 && ($r['error']['code'] ?? '') === 'subscription_in_use', $r);
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $cemin, 'platform' => 'apple', 'transaction_id' => "test-expired-$run"], $C);
check('süresi dolmuş satın alım Pro açmaz', $s === 200 && $r['subscription']['status'] === 'expired' && $r['plan']['tier'] === 'free', $r);
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $cemin, 'platform' => 'apple', 'transaction_id' => "test-active-$run-baska_urun"], $C);
check('tanımsız ürün reddedilir', $s === 400 && ($r['error']['code'] ?? '') === 'unknown_product', $r);
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $cemin, 'platform' => 'apple', 'transaction_id' => '2000000999'], $C);
check('mağaza anahtarı yokken gerçek makbuz 503', $s === 503 && ($r['error']['code'] ?? '') === 'store_not_configured', $r);
[$s, $r] = call('GET', '/subscriptions/status', null, $B);
check('abonelik durumu: üye görür, satın alan o değil', $s === 200 && $r['premium'] === true && count($r['subscriptions']) === 1
    && $r['subscriptions'][0]['mine'] === false && $r['plans'][(string) $aile]['tier'] === 'pro' && !isset($r['subscriptions'][0]['receipt']), $r);
check('diğer üye satın alanın ürününü, bitişini ve yenileme durumunu görmez', !array_key_exists('auto_renew', $r['subscriptions'][0])
    && !array_key_exists('expires_at', $r['subscriptions'][0]) && !array_key_exists('product_id', $r['subscriptions'][0]) && $r['subscriptions'][0]['status'] === 'active', $r['subscriptions'][0]);
[$s, $r] = call('GET', '/subscriptions/status', null, $A);
check('satın alan kendi ayrıntılarını görür', $s === 200 && $r['subscriptions'][0]['mine'] === true && array_key_exists('auto_renew', $r['subscriptions'][0])
    && $r['subscriptions'][0]['product_id'] === 'ailemnerede_pro_yillik', $r);
[, $fa] = call('GET', '/features', null, $A);
[, $fb] = call('GET', '/features', null, $B);
check('özellikler kişinin kendi aboneliğinin hangi çemberde olduğunu söyler', ($fa['premium']['own']['circle_id'] ?? null) === $aile
    && ($fa['premium']['own']['circle_name'] ?? null) === 'Aile' && $fb['premium']['own'] === null, [$fa['premium'], $fb['premium']]);

echo "Satın alan çemberden ayrılırsa\n";
q('DELETE FROM circle_members WHERE circle_id = ? AND user_id = ?', [$aile, $aId]);
check('satın alan ayrılınca çember ücretsize döner', plan($B, $aile)['tier'] === 'free');
q("INSERT INTO circle_members (circle_id, user_id, role) VALUES (?, ?, 'admin')", [$aile, $aId]);
check('geri dönünce Pro sürer', plan($B, $aile)['tier'] === 'pro');

echo "Webhook ve yeniden sorgu\n";
q("UPDATE subscriptions SET status = 'expired', last_checked_at = NULL WHERE user_id = ?", [$aId]);
check('durum bozulunca Pro kapanır', plan($B, $aile)['tier'] === 'free');
$orig = (string) q('SELECT original_transaction_id FROM subscriptions WHERE user_id = ?', [$aId])->fetchColumn();
[$s, $r] = call('POST', '/subscriptions/webhook/apple', ['signedPayload' => jws(['notificationType' => 'DID_RENEW', 'data' => ['signedTransactionInfo' => jws(['originalTransactionId' => $orig, 'status' => 'sahte'])]])]);
check('Apple bildirimi mağazaya yeniden sorar (içeriğe güvenmez)', $s === 200 && $r['refreshed'] === 'active' && plan($B, $aile)['tier'] === 'pro', $r);
q("UPDATE subscriptions SET status = 'expired' WHERE user_id = ?", [$aId]);
[$s, $r] = call('POST', '/subscriptions/webhook/apple', ['signedPayload' => jws(['data' => ['signedTransactionInfo' => jws(['originalTransactionId' => $orig])]])]);
check('az önce sorulan abonelik için bildirim mağazaya yeniden sormaz', $s === 200 && $r['refreshed'] === null, $r);
q("UPDATE subscriptions SET status = 'active' WHERE user_id = ?", [$aId]);
[$s, $r] = call('POST', '/subscriptions/webhook/apple', ['signedPayload' => jws(['data' => ['signedTransactionInfo' => jws(['originalTransactionId' => 'bilinmeyen'])]])]);
check('bilinmeyen abonelik bildirimi yok sayılır', $s === 200 && $r['refreshed'] === null, $r);
[$s] = call('POST', '/subscriptions/webhook/apple', ['signedPayload' => 'bozuk']);
check('bozuk Apple bildirimi 400', $s === 400);

$token = "test-active-g$run";
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $cemin, 'platform' => 'google', 'purchase_token' => $token], $C);
check('Google satın alımı doğrulanır', $s === 200 && $r['plan']['tier'] === 'pro' && $r['subscription']['platform'] === 'google', $r);
q("UPDATE subscriptions SET status = 'grace', last_checked_at = NULL WHERE platform = 'google' AND user_id = ?", [$cId]);
$msg = base64_encode((string) json_encode(['packageName' => 'net.balkay.ailemnerede', 'subscriptionNotification' => ['notificationType' => 2, 'purchaseToken' => $token]]));
[$s, $r] = call('POST', '/subscriptions/webhook/google', ['message' => ['data' => $msg]]);
check('Google bildirimi jetonla aboneliği bulup yeniden sorar', $s === 200 && $r['refreshed'] === 'active', $r);
$yeniJeton = "test-active-y$run@$token";
$msg = base64_encode((string) json_encode(['packageName' => 'net.balkay.ailemnerede', 'subscriptionNotification' => ['notificationType' => 4, 'purchaseToken' => $yeniJeton]]));
[$s, $r] = call('POST', '/subscriptions/webhook/google', ['message' => ['data' => $msg]]);
$yeni = q('SELECT user_id, circle_id, status FROM subscriptions WHERE token_hash = ?', [hash('sha256', $yeniJeton)])->fetch(PDO::FETCH_ASSOC);
check('Google\'da yeniden abone olununca yeni jeton eski aboneliğin sahibine ve çemberine bağlanır', $s === 200 && $r['refreshed'] === 'active'
    && $yeni && (int) $yeni['user_id'] === $cId && (int) $yeni['circle_id'] === $cemin, [$r, $yeni]);
$msg = base64_encode((string) json_encode(['packageName' => 'net.balkay.ailemnerede', 'subscriptionNotification' => ['notificationType' => 4, 'purchaseToken' => "test-active-z$run@bilinmeyen"]]));
[$s, $r] = call('POST', '/subscriptions/webhook/google', ['message' => ['data' => $msg]]);
check('bağlı jetonu tanınmayan yeni abonelik kaydedilmez', $s === 200 && $r['refreshed'] === null
    && !q('SELECT 1 FROM subscriptions WHERE token_hash = ?', [hash('sha256', "test-active-z$run@bilinmeyen")])->fetchColumn(), $r);

q("UPDATE subscriptions SET status = 'expired', last_checked_at = NULL WHERE platform = 'google' AND user_id = ?", [$cId]);
q("UPDATE subscriptions SET status = 'active', last_checked_at = NULL WHERE platform = 'google' AND user_id = ?", [$cId]);
q("UPDATE subscriptions SET expires_at = UTC_TIMESTAMP() + INTERVAL 1 HOUR, last_checked_at = UTC_TIMESTAMP() - INTERVAL 2 DAY WHERE user_id = ?", [$aId]);
$cikti = shell_exec(escapeshellarg(PHP_BINARY) . ' ' . escapeshellarg(dirname(__DIR__) . '/cron/abonelik.php') . ' 2>&1');
$yeniBitis = (string) q('SELECT expires_at FROM subscriptions WHERE user_id = ?', [$aId])->fetchColumn();
check('saatlik görev süresi yaklaşanı yeniden sorar', str_contains((string) $cikti, 'güncellendi') && strtotime($yeniBitis . ' UTC') > time() + 86400 * 20, [$cikti, $yeniBitis]);
q("INSERT INTO subscriptions (user_id, circle_id, platform, product_id, original_transaction_id, status) VALUES (?, ?, 'apple', 'ailemnerede_pro_aylik', ?, 'pending_verification')", [$cId, $cemin, "test-active-eski$run"]);
$eskiId = (int) db()->lastInsertId();
$cikti = shell_exec(escapeshellarg(PHP_BINARY) . ' ' . escapeshellarg(dirname(__DIR__) . '/cron/abonelik.php') . ' 2>&1');
check('eski uç noktanın doğrulanmamış kaydı mağazaya sorulmadan kapanır', q('SELECT status FROM subscriptions WHERE id = ?', [$eskiId])->fetchColumn() === 'expired', $cikti);
$kilit = fopen(sys_get_temp_dir() . '/ailemnerede-abonelik.lock', 'c');
flock($kilit, LOCK_EX);
$cikti = shell_exec(escapeshellarg(PHP_BINARY) . ' ' . escapeshellarg(dirname(__DIR__) . '/cron/abonelik.php') . ' 2>&1');
flock($kilit, LOCK_UN);
fclose($kilit);
check('saatlik görev önceki çalışma sürerken yeniden başlamaz', str_contains((string) $cikti, 'zaten çalışıyor') && !str_contains((string) $cikti, 'güncellendi'), $cikti);

echo "Pro sınırları\n";
$yer = static function (string $t, int $cid, int $i): int {
    return call('POST', "/circles/$cid/places", ['name' => "Yer $i", 'lat' => 41.0 + $i / 1000, 'lng' => 29.0, 'radius' => 100], $t)[0];
};
q("UPDATE subscriptions SET status = 'expired' WHERE user_id = ?", [$cId]);
for ($i = 0; $i < 30; $i++) {
    q('INSERT INTO places (circle_id, name, lat, lng, radius_m, created_by) VALUES (?, ?, 41, 29, 100, ?)', [$cemin, "Yer $i", $cId]);
    q('INSERT INTO places (circle_id, name, lat, lng, radius_m, created_by) VALUES (?, ?, 41, 29, 100, ?)', [$aile, "Yer $i", $aId]);
}
check('ücretsiz çemberde 31. yer eklenemez', $yer($C, $cemin, 31) === 409);
check('Pro çemberde 31. yer eklenir', $yer($A, $aile, 31) === 201);

$gun = (new DateTimeImmutable('now', new DateTimeZone('Europe/Istanbul')))->modify('-60 days')->format('Y-m-d');
[$s, $r] = call('GET', "/circles/$aile/members/$aId/history?date=$gun", null, $B);
check('Pro çemberde 60 gün önceki geçmiş istenebilir', $s === 200 && $r['retention_days'] === 90, $r);
[$s, $r] = call('GET', "/circles/$cemin/members/$cId/history?date=$gun", null, $C);
check('ücretsiz çemberde saklama 30 gün', $s === 200 && $r['retention_days'] === 30 && $r['points'] === [], $r);

echo "Sürüş raporu\n";
[$s, $r] = call('GET', "/circles/$cemin/members/$cId/trips", null, $C);
check('ücretsiz çemberde sürüş raporu 402', $s === 402 && ($r['error']['code'] ?? '') === 'plan_required', $r);
q("INSERT INTO trips (user_id, started_at, ended_at, distance_m, max_speed_kmh, avg_speed_kmh) VALUES
   (?, UTC_TIMESTAMP() - INTERVAL 2 DAY, UTC_TIMESTAMP() - INTERVAL 2 DAY + INTERVAL 30 MINUTE, 18000, 92.4, 36),
   (?, UTC_TIMESTAMP() - INTERVAL 50 DAY, UTC_TIMESTAMP() - INTERVAL 50 DAY + INTERVAL 10 MINUTE, 4000, 51, 24)", [$aId, $aId]);
[$s, $r] = call('GET', "/circles/$aile/members/$aId/trips", null, $B);
check('rıza yoksa üyenin yolculukları gösterilmez', $s === 200 && $r['consent'] === false && $r['trips'] === [], $r);
q("INSERT INTO consents (user_id, type, version, granted) VALUES (?, 'trip_summary', ?, 1)", [$aId, AilemNerede\Controllers\AuthController::TRIP_CONSENT_VERSION]);
[$s, $r] = call('GET', "/circles/$aile/members/$aId/trips", null, $B);
check('Pro çemberde sürüş raporu ve özeti', $s === 200 && $r['consent'] === true && $r['days'] === 90 && count($r['trips']) === 2
    && $r['summary'] === ['trips' => 2, 'distance_m' => 22000, 'duration_s' => 2400, 'max_speed_kmh' => 92.4]
    && $r['trips'][0]['distance_m'] === 18000 && $r['trips'][0]['duration_s'] === 1800, $r);
[$s, $r] = call('GET', "/circles/$aile/members/$aId/trips", null, $C);
check('çember dışından sürüş raporu görülemez', $s === 403 || $s === 404, $r);

echo "Saklama süresi\n";
foreach ([[$bId, 60], [$bId, 100], [$cId, 60]] as [$u, $d]) {
    q('INSERT INTO locations (user_id, lat, lng, accuracy, recorded_at) VALUES (?, 41, 29, 10, UTC_TIMESTAMP() - INTERVAL ? DAY)', [$u, $d]);
}
shell_exec(escapeshellarg(PHP_BINARY) . ' ' . escapeshellarg(dirname(__DIR__) . '/cron/temizlik.php') . ' 2>&1');
$kalan = static fn (int $u, int $min, int $max): int => (int) q('SELECT COUNT(*) FROM locations WHERE user_id = ? AND recorded_at < UTC_TIMESTAMP() - INTERVAL ? DAY AND recorded_at > UTC_TIMESTAMP() - INTERVAL ? DAY', [$u, $min, $max])->fetchColumn();
check('Pro çember üyesinin 60 günlük geçmişi kalır', $kalan($bId, 59, 61) === 1);
check('90 günden eskisi Pro üyede de silinir', $kalan($bId, 99, 101) === 0);
check('ücretsiz üyenin 30 günden eskisi silinir', $kalan($cId, 59, 61) === 0);
check('Pro üyenin 50 günlük yolculuğu kalır', (int) q('SELECT COUNT(*) FROM trips WHERE user_id = ?', [$aId])->fetchColumn() === 2);

echo "Gold ön gösterimi: sigorta teklif talebi\n";
$talep = ['type' => 'kasko', 'phone' => '+90 532 111 22 33', 'note' => 'Aracım 2019 model.', 'consent' => true];
[$s, $r] = call('POST', '/insurance/requests', ['consent' => false] + $talep, $B);
check('açık rıza olmadan talep gönderilmez', $s === 400 && ($r['error']['details']['field'] ?? '') === 'consent', $r);
[$s, $r] = call('POST', '/insurance/requests', ['phone' => '12ab'] + $talep, $B);
check('geçersiz telefon reddedilir', $s === 400, $r);
[$s, $r] = call('POST', '/insurance/requests', ['type' => 'hayat_disi'] + $talep, $B);
check('tanımsız sigorta türü reddedilir', $s === 400, $r);
@unlink($mailFile);
[$s, $r] = call('POST', '/insurance/requests', $talep, $B);
check('teklif talebi kaydedilir', $s === 201 && $r['agency_name'] === 'Test Sigorta', $r);
$acente = postalar('acente@example.com');
check('acenteye e-posta gider (ad, telefon, tür, not; konum yok)', count($acente) === 1 && str_contains($acente[0]['text'], '+90 532 111 22 33')
    && str_contains($acente[0]['text'], 'Kasko') && str_contains($acente[0]['text'], 'Burak') && str_contains($acente[0]['text'], '2019 model')
    && !preg_match('/\b41\.\d+|\b29\.\d+/', $acente[0]['text']), $acente);
check('kişiye onay e-postası gider', count(postalar("paket-b+$run@example.com")) === 1);
$riza = q("SELECT version, granted FROM consents WHERE user_id = ? AND type = 'insurance_share'", [$bId])->fetch(PDO::FETCH_ASSOC);
check('açık rıza kaydedilir', $riza !== false && $riza['version'] === '2026-12-v1' && (int) $riza['granted'] === 1, $riza);
check('talep e-postası işaretlenir', q('SELECT emailed_at FROM insurance_requests WHERE user_id = ?', [$bId])->fetchColumn() !== null);
[$s, $r] = call('GET', '/insurance/requests', null, $B);
check('kişi kendi taleplerini görür', $s === 200 && count($r['requests']) === 1 && $r['requests'][0]['type'] === 'kasko' && $r['requests'][0]['status'] === 'new', $r);
check('başkasının talebi görünmez', call('GET', '/insurance/requests', null, $C)[1]['requests'] === []);
bayrak('insurance_requests', 0);
[$s, $r] = call('POST', '/insurance/requests', $talep, $B);
[, $f] = call('GET', '/features', null, $B);
check('bayrak kapalıyken talep alınmaz ve uygulamaya "yakında" denir', $s === 403 && $f['insurance']['available'] === false && $f['insurance']['agency_name'] === null, [$s, $f['insurance'] ?? null]);
bayrak('insurance_requests', 1);

echo "Gold: haber ver\n";
[$s, $r] = call('POST', '/gold/interest', [], $B);
check('Gold ilgisi kaydedilir', $s === 200 && $r['interested'] === true && call('GET', '/features', null, $B)[1]['gold']['interested'] === true, $r);
call('POST', '/gold/interest', [], $B);
check('iki kez basmak tek kayıt', (int) q('SELECT COUNT(*) FROM gold_interest WHERE user_id = ?', [$bId])->fetchColumn() === 1);
[$s, $r] = call('DELETE', '/gold/interest', null, $B);
check('Gold ilgisi geri alınır', $s === 200 && $r['interested'] === false && call('GET', '/features', null, $B)[1]['gold']['interested'] === false);

echo "Gold satın alma\n";
[$D, $dId] = kaydol('Deniz', "paket-d+$run@example.com");
[$E, $eId] = kaydol('Ece', "paket-e+$run@example.com");
[$F, $fId] = kaydol('Filiz', "paket-f+$run@example.com");
$denizin = cember($D, 'Deniz');
$ecenin = cember($E, 'Ece');
$filizin = cember($F, 'Filiz');
$eskiKaza = (int) (q("SELECT enabled FROM feature_flags WHERE flag_key = 'crash_detection'")->fetchColumn() ?: 0);
bayrak('crash_detection', 1);
@unlink(sys_get_temp_dir() . '/ailemnerede-test-onay.jsonl');
q('UPDATE feature_flags SET enabled = 0, premium_only = 1 WHERE flag_key = ?', ['gold_sale']);
[$s, $r] = call('GET', '/features', null, $D);
check('Gold satışı kapalıyken Gold ürünleri uygulamaya bildirilmez', $s === 200 && $r['flags']['gold_sale'] === false
    && array_column($r['store']['items'], 'id') === ['ailemnerede_pro_aylik', 'ailemnerede_pro_yillik'], $r['store'] ?? $r);
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $denizin, 'platform' => 'apple', 'transaction_id' => "test-active-gd$run-ailemnerede_gold_aylik"], $D);
check('Gold satışı kapalıyken Gold satın alımı doğrulanmaz', $s === 403 && ($r['error']['code'] ?? '') === 'feature_disabled'
    && ($r['error']['details']['feature'] ?? '') === 'gold_sale' && plan($D, $denizin)['tier'] === 'free', $r);

$proJeton = "test-active-gp$run-ailemnerede_pro_aylik";
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $ecenin, 'platform' => 'google', 'purchase_token' => $proJeton], $E);
check('Google Pro aboneliği (sunucu mağazada onaylar)', $s === 200 && $r['plan']['tier'] === 'pro' && in_array($proJeton, onaylananlar(), true), $r);
[, $r] = call('GET', '/features', null, $E);
check('kişinin kendi Google aboneliği jeton özetiyle bildirilir (uygulama Play\'de değiştireceği aboneliği eşleştirir)',
    ($r['premium']['own']['token_hash'] ?? null) === hash('sha256', $proJeton) && ($r['premium']['own']['platform'] ?? null) === 'google', $r['premium']);
$kapaliGold = "test-active-gk$run-ailemnerede_gold_aylik";
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $filizin, 'platform' => 'google', 'purchase_token' => $kapaliGold], $F);
check('Gold satışı kapalıyken Google Gold satın alımı mağazada onaylanmaz (Play kendisi iade eder)', $s === 403
    && !in_array($kapaliGold, onaylananlar(), true) && plan($F, $filizin)['tier'] === 'free', [$r, onaylananlar()]);
$rtdnGold = "test-active-gr$run-ailemnerede_gold_yillik@$proJeton";
$msg = base64_encode((string) json_encode(['packageName' => 'net.balkay.ailemnerede', 'subscriptionNotification' => ['notificationType' => 4, 'purchaseToken' => $rtdnGold]]));
[$s, $r] = call('POST', '/subscriptions/webhook/google', ['message' => ['data' => $msg]]);
check('Gold satışı kapalıyken Pro\'dan Gold\'a geçiş bildirimi Gold\'u açmaz, onaylanmaz', $s === 200 && $r['refreshed'] === null
    && !q('SELECT 1 FROM subscriptions WHERE token_hash = ?', [hash('sha256', $rtdnGold)])->fetchColumn()
    && !in_array($rtdnGold, onaylananlar(), true) && plan($E, $ecenin)['tier'] === 'pro', [$r, plan($E, $ecenin)]);

// Gold'un Pro'dan tek ücretli farkı kaza algılama: o kapalıyken Gold satılmaz
bayrak('gold_sale', 1);
bayrak('crash_detection', 0);
[$s, $r] = call('GET', '/features', null, $D);
check('kaza algılama kapalıyken Gold satışı açık olsa da Gold ürünleri bildirilmez', $s === 200
    && array_column($r['store']['items'], 'id') === ['ailemnerede_pro_aylik', 'ailemnerede_pro_yillik'], $r['store'] ?? $r);
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $denizin, 'platform' => 'apple', 'transaction_id' => "test-active-gd$run-ailemnerede_gold_aylik"], $D);
check('kaza algılama kapalıyken Gold satın alımı doğrulanmaz', $s === 403 && ($r['error']['code'] ?? '') === 'feature_disabled'
    && plan($D, $denizin)['tier'] === 'free', $r);
bayrak('crash_detection', 1);

[$s, $r] = call('GET', '/features', null, $D);
check('Gold satışı açıkken Gold ürünleri paketleriyle bildirilir (eski uygulamaların listesi Pro kalır)', $s === 200 && $r['flags']['gold_sale'] === true
    && $r['store']['products'] === ['ailemnerede_pro_aylik', 'ailemnerede_pro_yillik']
    && $r['store']['items'] === [['id' => 'ailemnerede_pro_aylik', 'tier' => 'pro'], ['id' => 'ailemnerede_pro_yillik', 'tier' => 'pro'],
        ['id' => 'ailemnerede_gold_aylik', 'tier' => 'gold'], ['id' => 'ailemnerede_gold_yillik', 'tier' => 'gold']], $r['store'] ?? $r);
check('Gold satışı bayrağı Pro\'ya bağlanamaz (premium_only yok sayılır)', $r['flags']['gold_sale'] === true
    && AilemNerede\Services\Features::all()['gold_sale']['premium_only'] === false
    && call('POST', '/subscriptions/verify', ['circle_id' => $denizin, 'platform' => 'apple', 'transaction_id' => "test-active-gd$run-ailemnerede_gold_aylik"], $D)[0] === 200);
check('Gold satın alımı doğrulanır, çember Gold olur', plan($D, $denizin)['tier'] === 'gold' && plan($D, $denizin)['driving_report'] === true);
q("INSERT INTO subscriptions (user_id, circle_id, platform, product_id, tier, environment, original_transaction_id, status, expires_at)
   VALUES (?, ?, 'apple', 'ailemnerede_pro_yillik', 'pro', 'sandbox', ?, 'active', UTC_TIMESTAMP() + INTERVAL 300 DAY)", [$dId, $denizin, "pro-eski-$run"]);
[, $r] = call('GET', '/features', null, $D);
check('kişinin kendi aboneliği: Gold, daha geç biten Pro\'nun önüne geçer', ($r['premium']['own']['tier'] ?? null) === 'gold', $r['premium']);

$goldJeton = "test-active-gg$run-ailemnerede_gold_aylik@$proJeton";
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $ecenin, 'platform' => 'google', 'purchase_token' => $goldJeton], $E);
$eski = q('SELECT status FROM subscriptions WHERE token_hash = ?', [hash('sha256', $proJeton)])->fetchColumn();
check('Google\'da Gold\'a yükseltince eski Pro kaydı kapanır, çember Gold olur, satın alım onaylanır', $s === 200 && $r['plan']['tier'] === 'gold'
    && $r['subscription']['tier'] === 'gold' && $eski === 'expired' && in_array($goldJeton, onaylananlar(), true), [$r, $eski]);
$proyaDonus = "test-active-gq$run-ailemnerede_pro_yillik@$goldJeton";
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $ecenin, 'platform' => 'google', 'purchase_token' => $proyaDonus], $E);
$gold = q('SELECT status FROM subscriptions WHERE token_hash = ?', [hash('sha256', $goldJeton)])->fetchColumn();
check('Google\'da Pro\'ya düşürmede Gold dönem sonuna kadar sürer', $s === 200 && $gold === 'active' && $r['plan']['tier'] === 'gold', [$r, $gold]);
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $denizin, 'platform' => 'google', 'purchase_token' => "test-active-gx$run-ailemnerede_gold_yillik@$proyaDonus"], $D);
$ecePro = q('SELECT status FROM subscriptions WHERE token_hash = ?', [hash('sha256', $proyaDonus)])->fetchColumn();
check('başka hesabın jetonuna bağlı yeni abonelik o hesabın kaydını kapatmaz', $s === 200 && $ecePro === 'active', [$r, $ecePro]);

bayrak('gold_sale', 0);
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $denizin, 'platform' => 'apple', 'transaction_id' => "test-active-gd$run-ailemnerede_gold_aylik", 'move' => false], $D);
check('Gold satışı kapansa da kayıtlı Gold aboneliğinin yenilemesi doğrulanır', $s === 200 && $r['plan']['tier'] === 'gold', $r);

// Apple'da Pro → Gold yükseltmesi aynı originalTransactionId'yi taşır: kayıtlı Pro satırı Gold'a kapı açmaz
$yukseltme = "test-active-gu$run-ailemnerede_gold_aylik";
q("INSERT INTO subscriptions (user_id, circle_id, platform, product_id, tier, environment, original_transaction_id, status, expires_at)
   VALUES (?, ?, 'apple', 'ailemnerede_pro_aylik', 'pro', 'sandbox', ?, 'active', UTC_TIMESTAMP() + INTERVAL 20 DAY)", [$fId, $filizin, $yukseltme]);
[$s, $r] = call('POST', '/subscriptions/verify', ['circle_id' => $filizin, 'platform' => 'apple', 'transaction_id' => $yukseltme, 'move' => false], $F);
check('Gold satışı kapalıyken Apple\'da Pro\'dan Gold\'a yükseltme doğrulanmaz (aynı asıl işlem kimliği)', $s === 403
    && plan($F, $filizin)['tier'] === 'pro', [$s, $r]);
$satir = q('SELECT * FROM subscriptions WHERE original_transaction_id = ?', [$yukseltme])->fetch(PDO::FETCH_ASSOC);
$sonuc = AilemNerede\Services\Abonelik::refresh($satir);
$satir = q('SELECT tier, status FROM subscriptions WHERE original_transaction_id = ?', [$yukseltme])->fetch(PDO::FETCH_ASSOC);
check('Gold satışı kapalıyken yenileme sorgusu da Pro kaydını Gold yapmaz, Pro sürer', $sonuc === 'active' && $satir['tier'] === 'pro' && $satir['status'] === 'active', $satir);
bayrak('gold_sale', 1);
$satir = q('SELECT * FROM subscriptions WHERE original_transaction_id = ?', [$yukseltme])->fetch(PDO::FETCH_ASSOC);
AilemNerede\Services\Abonelik::refresh($satir);
check('Gold satışı açılınca yenileme sorgusu yükseltilmiş aboneliği Gold yapar',
    q('SELECT tier FROM subscriptions WHERE original_transaction_id = ?', [$yukseltme])->fetchColumn() === 'gold');
bayrak('gold_sale', 0);

// Mağazanın döndürdüğü ürün tanınmıyorsa (config eksik) var olan erişim kapatılmaz
$tanimsiz = "test-active-pl$run-ailemnerede_platin_aylik";
q("INSERT INTO subscriptions (user_id, circle_id, platform, product_id, tier, environment, original_transaction_id, status, expires_at)
   VALUES (?, ?, 'apple', 'ailemnerede_pro_aylik', 'pro', 'sandbox', ?, 'active', UTC_TIMESTAMP() + INTERVAL 20 DAY)", [$eId, $ecenin, $tanimsiz]);
$satir = q('SELECT * FROM subscriptions WHERE original_transaction_id = ?', [$tanimsiz])->fetch(PDO::FETCH_ASSOC);
$sonuc = AilemNerede\Services\Abonelik::refresh($satir);
check('tanınmayan ürün dönen yenileme sorgusu kaydı süresi dolmuş saymaz', $sonuc === null
    && q('SELECT status FROM subscriptions WHERE original_transaction_id = ?', [$tanimsiz])->fetchColumn() === 'active', $sonuc);
q('UPDATE feature_flags SET premium_only = 0 WHERE flag_key = ?', ['gold_sale']);
bayrak('crash_detection', $eskiKaza);

echo "Veri dışa aktarımı\n";
[$s, $r] = call('GET', '/me/export', null, $B);
check('dışa aktarımda sigorta talepleri', $s === 200 && count($r['insurance_requests']) === 1 && $r['insurance_requests'][0]['phone'] === '+90 532 111 22 33', $r['insurance_requests'] ?? $r);
[$s, $r] = call('GET', '/me/export', null, $A);
check('dışa aktarımda abonelik (makbuzsuz)', $s === 200 && count($r['subscriptions']) === 1 && !isset($r['subscriptions'][0]['receipt']), $r['subscriptions'] ?? $r);

bayrak('premium', 0);
echo "\n$passed geçti, $failures başarısız\n";
exit($failures > 0 ? 1 : 0);
