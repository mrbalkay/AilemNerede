<?php
declare(strict_types=1);

// Uçtan uca API testi. Çalışan bir sunucuya karşı koşar:
//   AN_APP_ENV=test php -S 127.0.0.1:8080 -t public tests/dev-router.php &
//   php tests/api_test.php http://127.0.0.1:8080

$base = rtrim($argv[1] ?? 'http://127.0.0.1:8080', '/') . '/api/v1';
$mailFile = sys_get_temp_dir() . '/ailemnerede-test-mail.jsonl';
@unlink($mailFile);
// Test ortamında sunucu gönderdiği bildirimleri de dosyaya yazar (Services/Push.php)
$pushFile = sys_get_temp_dir() . '/ailemnerede-test-push.jsonl';
@unlink($pushFile);

$failures = 0;
$passed = 0;

/** $lang: Accept-Language başlığı; null ise başlık gönderilmez (eski uygulama sürümleri gibi) */
function call(string $method, string $path, ?array $body = null, ?string $token = null, ?string $lang = null): array
{
    global $base;
    $ch = curl_init($base . $path);
    $headers = ['Accept: application/json'];
    if ($lang !== null) {
        $headers[] = 'Accept-Language: ' . $lang;
    }
    if ($body !== null) {
        $headers[] = 'Content-Type: application/json';
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body));
    }
    if ($token !== null) {
        $headers[] = 'Authorization: Bearer ' . $token;
    }
    curl_setopt_array($ch, [
        CURLOPT_CUSTOMREQUEST => $method,
        CURLOPT_HTTPHEADER => $headers,
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_TIMEOUT => 20,
    ]);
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
    } else {
        $failures++;
        echo "  ✗ $label\n";
        if ($ctx !== null) {
            echo '    ' . substr(json_encode($ctx, JSON_UNESCAPED_UNICODE), 0, 600) . "\n";
        }
    }
}

/**
 * Sunucunun gönderdiği bildirimlerden $filter'a uyanlar. Bildirimler yanıttan sonra gönderildiği için
 * en az $min kayıt görünene kadar kısa süre beklenir.
 * @return list<array<string,mixed>>
 */
function pushes(callable $filter, int $min = 1): array
{
    global $pushFile;
    $out = [];
    for ($i = 0; $i < 40; $i++) {
        clearstatcache();
        $rows = array_map(static fn ($l) => json_decode($l, true), is_file($pushFile) ? (file($pushFile, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: []) : []);
        $out = array_values(array_filter($rows, static fn ($r) => is_array($r) && $filter($r)));
        if (count($out) >= $min) {
            break;
        }
        usleep(100_000);
    }
    return $out;
}

function iso(int $offsetSeconds = 0): string
{
    return gmdate('Y-m-d\TH:i:s', time() + $offsetSeconds) . '.000Z';
}

/** Test veritabanı (yalnızca sunucunun bize vermediği durumları kurmak için) */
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

function device(): array
{
    return ['install_id' => sprintf('%08x-%04x-4%03x-a%03x-%012x', random_int(0, 0xffffffff), random_int(0, 0xffff), random_int(0, 0xfff), random_int(0, 0xfff), random_int(0, 0xffffffffffff)), 'platform' => 'android', 'app_version' => '1.0.0'];
}

$run = bin2hex(random_bytes(3));
$parentEmail = "ebeveyn+$run@example.com";
$childEmail = "cocuk+$run@example.com";

echo "Sağlık\n";
[$s, $r] = call('GET', '/health');
check('GET /health 200', $s === 200 && ($r['ok'] ?? false) === true, $r);
check('GET /health veritabanı ve migration durumu', ($r['db'] ?? null) === 'ok', $r);
check('Paketlenmemiş sunucunun sürümü "geliştirme"', ($r['version'] ?? '') === 'geliştirme', $r);
[$s, $r] = call('GET', '/me');
check('Jetonsuz istek 401', $s === 401, $r);

echo "Kayıt ve giriş\n";
$kayitHata = static fn (array $r): string => (string) ($r['error']['message'] ?? '');
[$s, $r] = call('POST', '/auth/register', ['name' => 'Ayşe', 'email' => $parentEmail, 'password' => 'gizli-sifre-1', 'consents' => ['kvkk_notice' => true]]);
check('Konum rızası olmadan kayıt reddedilir', $s === 400, $r);
[$s, $r] = call('POST', '/auth/register', ['name' => 'Ayşe', 'email' => $parentEmail, 'password' => 'gizli-sifre-1', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true], 'device' => device()]);
check('Ebeveyn kaydı 201', $s === 201 && isset($r['token']), $r);
$A = $r['token'] ?? '';
$aId = $r['user']['id'] ?? 0;
[$s, $r] = call('POST', '/auth/register', ['name' => 'Ayşe', 'email' => $parentEmail, 'password' => 'gizli-sifre-1', 'consents' => ['kvkk_notice' => true, 'location' => true]]);
check('Aynı e-posta 409', $s === 409, $r);
[$s, $r] = call('POST', '/auth/register', ['name' => 'Can', 'email' => $childEmail, 'password' => 'cocuk-sifre-1', 'age_group' => 'minor', 'consents' => ['kvkk_notice' => true, 'location' => true]]);
check('Veli onayı olmadan çocuk kaydı reddedilir', $s === 400, $r);
[$s, $r] = call('POST', '/auth/register', ['name' => 'Can', 'email' => $childEmail, 'password' => 'cocuk-sifre-1', 'age_group' => 'minor', 'consents' => ['kvkk_notice' => true, 'location' => true, 'guardian' => true]]);
check('13+ onayı olmadan çocuk kaydı reddedilir', $s === 400 && ($r['error']['details']['field'] ?? null) === 'age_group' && $kayitHata($r) === '13 yaşından küçükler hesap açamaz.', $r);
[$s, $r] = call('POST', '/auth/register', ['name' => 'Can', 'email' => $childEmail, 'password' => 'cocuk-sifre-1', 'age_group' => 'minor', 'consents' => ['kvkk_notice' => true, 'location' => true, 'guardian' => true, 'age_13_plus' => false]], null, 'en');
check('13+ onayı false: İngilizce ileti', $s === 400 && $kayitHata($r) === 'Children under 13 cannot create an account.', $r);
[$s, $r] = call('POST', '/auth/register', ['name' => 'Can', 'email' => $childEmail, 'password' => 'cocuk-sifre-1', 'age_group' => 'child', 'consents' => ['kvkk_notice' => true, 'location' => true, 'guardian' => true, 'age_13_plus' => true]]);
check("age_group 'child' reddedilir", $s === 400 && ($r['error']['details']['field'] ?? null) === 'age_group' && $kayitHata($r) === '13 yaşından küçükler hesap açamaz.', $r);
[$s, $r] = call('POST', '/auth/register', ['name' => 'Can', 'email' => $childEmail, 'password' => 'cocuk-sifre-1', 'age_group' => 'baby', 'consents' => ['kvkk_notice' => true, 'location' => true]]);
check('Bilinmeyen age_group 400', $s === 400 && ($r['error']['details']['field'] ?? null) === 'age_group', $r);
[$s, $r] = call('POST', '/auth/login', ['email' => $childEmail, 'password' => 'cocuk-sifre-1']);
check('Reddedilen kayıtlar hesap açmaz', $s === 401, $r);
[$s, $r] = call('POST', '/auth/register', ['name' => 'Can', 'email' => $childEmail, 'password' => 'cocuk-sifre-1', 'age_group' => 'minor', 'consents' => ['kvkk_notice' => true, 'location' => true, 'guardian' => true, 'age_13_plus' => true], 'device' => device()]);
check('Çocuk kaydı (13+ ve veli onaylı) 201', $s === 201 && ($r['user']['age_group'] ?? null) === 'minor', $r);
$B = $r['token'] ?? '';
$bId = $r['user']['id'] ?? 0;
[$s, $r] = call('POST', '/auth/login', ['email' => $parentEmail, 'password' => 'yanlis']);
check('Hatalı şifre 401', $s === 401, $r);
[$s, $r] = call('POST', '/auth/login', ['email' => strtoupper($parentEmail), 'password' => 'gizli-sifre-1', 'device' => device()]);
check('Giriş (büyük harfli e-posta) 200', $s === 200 && isset($r['token']), $r);
$A2 = $r['token'] ?? '';

echo "Çember ve davet\n";
[$s, $r] = call('POST', '/circles', ['name' => 'Ailem'], $A);
check('Çember oluşturma 201', $s === 201 && ($r['circle']['my_role'] ?? '') === 'admin', $r);
$cid = $r['circle']['id'] ?? 0;
$code = $r['circle']['invite']['code'] ?? '';
check('Davet kodu 6 karakter', strlen($code) === 6, $r);
[$s, $r] = call('POST', '/circles/join', ['code' => 'ZZZZZZ'], $B);
check('Yanlış kod 404', $s === 404, $r);
[$s, $r] = call('POST', '/circles/join', ['code' => strtolower(substr($code, 0, 3) . '-' . substr($code, 3))], $B);
check('Kodla katılım 201', $s === 201 && count($r['members'] ?? []) === 2, $r);
[$s, $r] = call('GET', '/me', null, $A);
check('/me çemberin üye sayısını verir', $s === 200 && ($r['circles'][0]['member_count'] ?? null) === 2, $r);
[$s, $r] = call('GET', "/circles/$cid", null, $A);
$child = array_values(array_filter($r['members'] ?? [], fn ($m) => $m['id'] === $bId))[0] ?? null;
check('Çember detayı: çocuk görünüyor, henüz konum yok', $s === 200 && $child !== null && $child['location'] === null, $r);
[$s, $r] = call('POST', "/circles/$cid/invite", null, $B);
check('Üye davet kodunu yenileyemez (403)', $s === 403, $r);

echo "Yerler ve konum\n";
[$s, $r] = call('POST', "/circles/$cid/places", ['name' => 'Okul', 'icon' => 'school', 'lat' => 41.0, 'lng' => 29.0, 'radius_m' => 150], $A);
check('Yer ekleme 201', $s === 201 && ($r['place']['name'] ?? '') === 'Okul', $r);
$pid = $r['place']['id'] ?? 0;
[$s, $r] = call('POST', '/locations', ['points' => [['lat' => 41.02, 'lng' => 29.0, 'accuracy' => 20, 'recorded_at' => iso(-120)]], 'battery' => ['level' => 80, 'charging' => false]], $B);
check('Konum yükleme (uzakta)', $s === 200 && $r['accepted'] === 1, $r);
[$s, $r] = call('POST', '/locations', ['points' => [
    ['lat' => 41.005, 'lng' => 29.0, 'accuracy' => 15, 'speed' => 8.2, 'recorded_at' => iso(-60)],
    ['lat' => 41.0003, 'lng' => 29.0002, 'accuracy' => 12, 'recorded_at' => iso(-30)],
], 'battery' => ['level' => 79, 'charging' => false]], $B);
check('Toplu konum yükleme (okula varış)', $s === 200 && $r['accepted'] === 2, $r);
[$s, $r] = call('GET', "/circles/$cid", null, $A);
$child = array_values(array_filter($r['members'] ?? [], fn ($m) => $m['id'] === $bId))[0] ?? null;
check('Canlı harita: konum, pil ve "Okul" görünür', ($child['location']['lat'] ?? 0) > 41.0 && ($child['battery']['level'] ?? 0) === 79 && ($child['place']['name'] ?? '') === 'Okul', $child);
[$s, $r] = call('POST', '/locations', ['points' => [['lat' => 41.03, 'lng' => 29.01, 'accuracy' => 10, 'recorded_at' => iso(-5)]], 'battery' => ['level' => 12, 'charging' => false]], $B);
check('Okuldan ayrılış + düşük pil', $s === 200, $r);
[$s, $r] = call('POST', '/locations', ['points' => [['lat' => 41.031, 'lng' => 29.01, 'accuracy' => 10, 'recorded_at' => iso(-4)]], 'battery' => ['level' => 11, 'charging' => false]], $B);
[$s, $r] = call('GET', "/circles/$cid/events", null, $A);
$types = array_column($r['events'] ?? [], 'type');
check('Akış: katıldı, vardı, ayrıldı, düşük pil', in_array('member_joined', $types) && in_array('arrive', $types) && in_array('leave', $types) && in_array('battery_low', $types), $types);
check('Düşük pil uyarısı yalnızca bir kez', count(array_keys($types, 'battery_low')) === 1, $types);
$arrive = array_values(array_filter($r['events'], fn ($e) => $e['type'] === 'arrive'))[0] ?? [];
check('Varış bildirimi metni', ($arrive['title'] ?? '') === '📍 Okul' && ($arrive['body'] ?? '') === 'Can vardı.', $arrive);
$lastId = $r['events'][0]['id'] ?? 0;
[$s, $r] = call('GET', "/circles/$cid/events?after_id=$lastId", null, $A);
check('Yoklama: after_id sonrası boş', $s === 200 && ($r['events'] ?? null) === [], $r);
[$s, $r] = call('GET', "/circles/$cid/members/$bId/history", null, $A);
check('Günlük geçmiş: 5 nokta', $s === 200 && count($r['points'] ?? []) === 5, $r);
[$s, $r] = call('PUT', "/places/$pid/alerts", ['notify_arrive' => false, 'notify_leave' => true], $A);
check('Yer bildirim tercihi', $s === 200 && $r['place']['notify_arrive'] === false, $r);
[$s, $r] = call('POST', '/locations', ['points' => [['lat' => 95, 'lng' => 29, 'recorded_at' => iso()]]], $B);
check('Geçersiz enlem 400', $s === 400, $r);

echo "Paylaşım kontrolü\n";
[$s, $r] = call('PUT', "/circles/$cid/sharing", ['enabled' => false], $B);
check('Paylaşımı kapatma', $s === 200 && $r['sharing_enabled'] === false, $r);
[$s, $r] = call('GET', "/circles/$cid", null, $A);
$child = array_values(array_filter($r['members'] ?? [], fn ($m) => $m['id'] === $bId))[0] ?? null;
check('Paylaşım kapalıyken konum ve pil gizli', $child !== null && $child['location'] === null && $child['battery'] === null && $child['sharing_enabled'] === false, $child);
[$s, $r] = call('GET', "/circles/$cid/members/$bId/history", null, $A);
check('Paylaşım kapalıyken geçmiş 403', $s === 403, $r);
[$s, $r] = call('POST', "/circles/$cid/members/$bId/ping", null, $A);
check('Paylaşım kapalıyken konum isteği 403', $s === 403, $r);
[$s, $r] = call('GET', "/circles/$cid/events?limit=1", null, $A);
check('Akışta "paylaşımı durdurdu" olayı', ($r['events'][0]['type'] ?? '') === 'sharing_paused', $r);
call('PUT', "/circles/$cid/sharing", ['enabled' => true], $B);
[$s, $r] = call('POST', "/circles/$cid/members/$bId/ping", null, $A);
check('Konum isteği (ping) 200', $s === 200, $r);

echo "Sürüş özeti\n";
[$s, $r] = call('POST', '/auth/register', ['name' => 'Murat', 'email' => "surucu+$run@example.com", 'password' => 'surucu-sifre-1', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true, 'trip_summary' => true, 'trip_summary_version' => '2026-12-v4'], 'device' => device()]);
$C = $r['token'] ?? '';
$cId = $r['user']['id'] ?? 0;
[$s, $r] = call('GET', '/me', null, $C);
check('Kayıtta yolculuk özeti rızası', ($r['consents']['trip_summary'] ?? null) === true, $r['consents'] ?? $r);
[$s, $r] = call('POST', '/circles/join', ['code' => $code], $C);
check('Sürücü çembere katıldı', $s === 201, $r);
$m1 = 1 / (111195.0 * cos(deg2rad(41.0)));                         // 1 m doğuya (derece boylam)
$surus = [['lat' => 41.0, 'lng' => 29.1, 'accuracy' => 10, 'speed' => 0, 'recorded_at' => iso(-1530)]];
for ($i = 1; $i <= 20; $i++) {
    $surus[] = ['lat' => 41.0, 'lng' => 29.1 + 450 * $i * $m1, 'accuracy' => 10, 'speed' => $i === 7 ? 25.0 : 15.0, 'recorded_at' => iso(-1530 + 30 * $i)];
}
[$s, $r] = call('POST', '/locations', ['points' => $surus], $C);
check('Sürüş noktaları yüklendi', $s === 200 && $r['accepted'] === 21, $r);
[$s, $r] = call('GET', "/circles/$cid/events?limit=5", null, $A);
check('Sürüş sürerken özet yok', !in_array('trip_completed', array_column($r['events'] ?? [], 'type')), $r);
[$s, $r] = call('POST', '/locations', ['points' => [['lat' => 41.0, 'lng' => 29.1 + 9010 * $m1, 'accuracy' => 10, 'speed' => 0, 'recorded_at' => iso(-300)]]], $C);
[$s, $r] = call('GET', "/circles/$cid/events?limit=5", null, $A);
$trip = array_values(array_filter($r['events'] ?? [], fn ($e) => $e['type'] === 'trip_completed'))[0] ?? [];
check('Durunca sürüş özeti akışta', ($trip['title'] ?? '') === '🚗 Murat' && ($trip['body'] ?? '') === '9,0 km yolu 10 dakikada tamamladı. En yüksek hız 90 km/sa.', $trip);
check('Özet verisi: mesafe, hız, süre', abs(($trip['data']['distance_m'] ?? 0) - 9000) <= 5 && ($trip['data']['max_speed_kmh'] ?? 0) == 90 && ($trip['data']['duration_s'] ?? 0) === 600, $trip);
[$s, $r] = call('POST', '/locations', ['points' => [['lat' => 41.0, 'lng' => 29.1 + 9012 * $m1, 'accuracy' => 10, 'speed' => 0, 'recorded_at' => iso(-60)]]], $C);
[$s, $r] = call('GET', "/circles/$cid/events?limit=10", null, $A);
check('Özet bir kez gönderilir', count(array_keys(array_column($r['events'] ?? [], 'type'), 'trip_completed')) === 1, array_column($r['events'] ?? [], 'type'));
[$s, $r] = call('GET', "/circles/$cid/members/$cId/history", null, $A);
check('Günlük geçmişte sürüş özeti', in_array('trip_completed', array_column($r['events'] ?? [], 'type')), $r['events'] ?? $r);
[$s, $r] = call('GET', '/me/export', null, $C);
check('Verilerimi indir: yolculuklar dahil', count($r['trips'] ?? []) === 1 && abs(($r['trips'][0]['distance_m'] ?? 0) - 9000) <= 5, $r['trips'] ?? $r);
[$s, $r] = call('POST', '/auth/register', ['name' => 'Deniz', 'email' => "gizli+$run@example.com", 'password' => 'gizli-sifre-9', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true, 'trip_summary' => true, 'trip_summary_version' => '2026-12-v4'], 'device' => device()]);
$D = $r['token'] ?? '';
call('POST', '/circles/join', ['code' => $code], $D);
[$s, $r] = call('PUT', "/circles/$cid/sharing", ['enabled' => false], $D);
check('Paylaşımı kapalı sürücü', $s === 200 && $r['sharing_enabled'] === false, $r);
call('POST', '/locations', ['points' => $surus], $D);
call('POST', '/locations', ['points' => [['lat' => 41.0, 'lng' => 29.1 + 9010 * $m1, 'accuracy' => 10, 'speed' => 0, 'recorded_at' => iso(-300)]]], $D);
[$s, $r] = call('GET', "/circles/$cid/events?limit=10", null, $A);
$denizTrip = array_filter($r['events'] ?? [], fn ($e) => $e['type'] === 'trip_completed' && ($e['data']['name'] ?? '') === 'Deniz');
check('Paylaşım kapalıyken sürüş özeti gönderilmez', $denizTrip === [], $r['events'] ?? $r);
[$s, $r] = call('GET', '/me/export', null, $D);
check('Paylaşım kapalıyken yolculuk saklanmaz', $s === 200 && ($r['trips'] ?? null) === [], $r['trips'] ?? $r);
call('DELETE', '/me', ['password' => 'gizli-sifre-9'], $D);

// Yolculuk özeti ayrı, isteğe bağlı açık rızaya bağlı
$dur = [['lat' => 41.0, 'lng' => 29.1 + 9010 * $m1, 'accuracy' => 10, 'speed' => 0, 'recorded_at' => iso(-300)]];
$tripsOf = function (string $ad) use ($cid, $A): array {
    [, $r] = call('GET', "/circles/$cid/events?limit=30", null, $A);
    return array_values(array_filter($r['events'] ?? [], fn ($e) => $e['type'] === 'trip_completed' && ($e['data']['name'] ?? '') === $ad));
};
[$s, $r] = call('POST', '/auth/register', ['name' => 'Ece', 'email' => "rizasiz+$run@example.com", 'password' => 'rizasiz-sifre-3', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true], 'device' => device()]);
$E = $r['token'] ?? '';
call('POST', '/circles/join', ['code' => $code], $E);
[$s, $r] = call('GET', '/me', null, $E);
check('Yanıtlanmamış yolculuk rızası null', array_key_exists('trip_summary', $r['consents'] ?? []) && $r['consents']['trip_summary'] === null, $r['consents'] ?? $r);
call('POST', '/locations', ['points' => $surus], $E);
call('POST', '/locations', ['points' => $dur], $E);
check('Rıza yokken sürüş özeti gönderilmez', $tripsOf('Ece') === []);
[$s, $r] = call('GET', '/me/export', null, $E);
check('Rıza yokken yolculuk saklanmaz', $s === 200 && ($r['trips'] ?? null) === [], $r['trips'] ?? $r);
[$s, $r] = call('PUT', '/me/consents', [], $E);
check('Rıza güncellemesi boşsa 400', $s === 400, $r);
call('DELETE', '/me', ['password' => 'rizasiz-sifre-3'], $E);

[$s, $r] = call('POST', '/auth/register', ['name' => 'Fikret', 'email' => "sonradan+$run@example.com", 'password' => 'sonradan-sifre-4', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true], 'device' => device()]);
$F = $r['token'] ?? '';
call('POST', '/circles/join', ['code' => $code], $F);
[$s, $r] = call('PUT', '/me/consents', ['trip_summary' => true, 'trip_summary_version' => '2026-12-v4'], $F);
check('Yolculuk rızası sonradan verilir', $s === 200 && ($r['consents']['trip_summary'] ?? null) === true, $r);
[$s, $r] = call('GET', '/me', null, $F);
check('Rıza /me\'de görünür, bildirim rızası değişmez', ($r['consents']['trip_summary'] ?? null) === true && ($r['consents']['push_abroad'] ?? null) === false, $r['consents'] ?? $r);
call('POST', '/locations', ['points' => $surus], $F);
call('POST', '/locations', ['points' => $dur], $F);
check('Rızadan sonra sürüş özeti gönderilir', count($tripsOf('Fikret')) === 1);
[$s, $r] = call('PUT', '/me/consents', ['trip_summary' => false], $F);
check('Yolculuk rızası geri alınır', $s === 200 && ($r['consents']['trip_summary'] ?? null) === false, $r);
check('Rıza geri alınınca özetler akıştan silinir', $tripsOf('Fikret') === []);
[$s, $r] = call('GET', '/me/export', null, $F);
check('Rıza geri alınınca yolculuklar silinir', ($r['trips'] ?? null) === [], $r['trips'] ?? $r);
$rizalar = array_values(array_filter($r['consents'] ?? [], fn ($c) => $c['type'] === 'trip_summary'));
check('Yolculuk rızası kayıtları güncel rıza metni sürümüyle', count($rizalar) === 2 && $rizalar[0]['version'] === '2026-12-v4', $rizalar);
call('DELETE', '/me', ['password' => 'sonradan-sifre-4'], $F);
[$s, $r] = call('DELETE', '/me', ['password' => 'surucu-sifre-1'], $C);
check('Sürücü hesabı silinir (yolculuklarıyla)', $s === 204, $r);

echo "Küçük güncelleme (Shorebird, yurt dışı) rızası\n";
// Ayrı, isteğe bağlı açık rıza (KVKK m.9): varsayılan kapalı, kayıt için zorunlu değil
[$s, $r] = call('POST', '/auth/register', ['name' => 'Gül', 'email' => "ota+$run@example.com", 'password' => 'ota-sifre-1', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true], 'device' => device()]);
check('Güncelleme rızası olmadan kayıt olunur', $s === 201, $r);
$G = $r['token'] ?? '';
[$s, $r] = call('GET', '/me', null, $G);
check('/me: güncelleme rızası varsayılan kapalı', array_key_exists('ota_abroad', $r['consents'] ?? []) && $r['consents']['ota_abroad'] === false, $r['consents'] ?? $r);
[$s, $r] = call('PUT', '/me/consents', ['ota_abroad' => 'evet'], $G);
check('Güncelleme rızası true/false olmalı', $s === 400, $r);
[$s, $r] = call('PUT', '/me/consents', ['ota_abroad' => true], $G);
check('Güncelleme rızası sonradan verilir', $s === 200 && ($r['consents']['ota_abroad'] ?? null) === true && ($r['consents']['push_abroad'] ?? null) === false, $r);
[$s, $r] = call('GET', '/me', null, $G);
check('/me güncelleme rızasını gösterir, bildirim rızası değişmez', ($r['consents']['ota_abroad'] ?? null) === true && ($r['consents']['push_abroad'] ?? null) === false, $r['consents'] ?? $r);
[$s, $r] = call('PUT', '/me/consents', ['push_abroad' => true], $G);
check('Bildirim rızası güncelleme rızasını değiştirmez', $s === 200 && ($r['consents']['ota_abroad'] ?? null) === true, $r);
[$s, $r] = call('PUT', '/me/consents', ['ota_abroad' => false], $G);
check('Güncelleme rızası geri alınır', $s === 200 && ($r['consents']['ota_abroad'] ?? null) === false && ($r['consents']['push_abroad'] ?? null) === true, $r);
[$s, $r] = call('GET', '/me', null, $G);
check('/me: geri alınan güncelleme rızası kapalı', ($r['consents']['ota_abroad'] ?? null) === false, $r['consents'] ?? $r);
[$s, $r] = call('GET', '/me/export', null, $G);
$otaRizalari = array_values(array_filter($r['consents'] ?? [], fn ($c) => $c['type'] === 'ota_abroad'));
check('Verilerimi indir güncelleme rızası kayıtlarını içerir (sürümüyle)', $s === 200 && array_map('intval', array_column($otaRizalari, 'granted')) === [1, 0]
    && array_unique(array_column($otaRizalari, 'version')) === ['2026-12-v1'], $otaRizalari);
[$s, $r] = call('PUT', '/me/consents', [], $G);
check('Boş rıza güncellemesinin iletisi güncelleme rızasını da sayar', $s === 400 && str_contains($r['error']['message'] ?? '', 'ota_abroad'), $r);
call('DELETE', '/me', ['password' => 'ota-sifre-1'], $G);
[$s, $r] = call('POST', '/auth/register', ['name' => 'Gürkan', 'email' => "ota2+$run@example.com", 'password' => 'ota-sifre-2', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true, 'ota_abroad' => true], 'device' => device()]);
$G2 = $r['token'] ?? '';
[$s, $r] = call('GET', '/me', null, $G2);
check('Kayıtta verilen güncelleme rızası /me\'de görünür', ($r['consents']['ota_abroad'] ?? null) === true, $r['consents'] ?? $r);
[$s, $r] = call('GET', '/me/export', null, $G2);
$otaRizalari = array_values(array_filter($r['consents'] ?? [], fn ($c) => $c['type'] === 'ota_abroad'));
check('Kayıttaki güncelleme rızası güncel sürümle saklanır', count($otaRizalari) === 1 && (int) $otaRizalari[0]['granted'] === 1 && $otaRizalari[0]['version'] === '2026-12-v1', $otaRizalari);
call('DELETE', '/me', ['password' => 'ota-sifre-2'], $G2);

echo "Hareket durumu ve son konum\n";
[$s, $r] = call('POST', '/auth/register', ['name' => 'Elif', 'email' => "izleyen+$run@example.com", 'password' => 'izleyen-sifre-1', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true], 'device' => device()]);
$E = $r['token'] ?? '';
[$s, $r] = call('POST', '/auth/register', ['name' => 'Gizem', 'email' => "yuruyen+$run@example.com", 'password' => 'yuruyen-sifre-1', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true], 'device' => device()]);
$G = $r['token'] ?? '';
$gId = $r['user']['id'] ?? 0;
[$s, $r] = call('POST', '/circles', ['name' => 'Hareket'], $E);
$hcid = $r['circle']['id'] ?? 0;
call('POST', '/circles/join', ['code' => $r['circle']['invite']['code'] ?? ''], $G);
$uyeG = function () use ($hcid, $gId, $E): ?array {
    [, $r] = call('GET', "/circles/$hcid", null, $E);
    return array_values(array_filter($r['members'] ?? [], fn ($m) => $m['id'] === $gId))[0] ?? null;
};
[$s, $r] = call('POST', '/locations', ['points' => [['lat' => 40.5, 'lng' => 29.5, 'accuracy' => 15, 'speed' => 1.3, 'activity' => 'walking', 'recorded_at' => iso(-200)]]], $G);
check('Hareket durumlu nokta yüklenir', $s === 200 && ($r['accepted'] ?? 0) === 1, $r);
check('Çemberde hareket durumu görünür', ($uyeG()['location']['activity'] ?? null) === 'walking', $uyeG());
[$s, $r] = call('POST', '/locations', ['points' => [['lat' => 40.5001, 'lng' => 29.5, 'accuracy' => 15, 'activity' => 'ucuyor', 'recorded_at' => iso(-150)]]], $G);
check('Geçersiz hareket durumu yok sayılır', $s === 200 && array_key_exists('activity', $uyeG()['location'] ?? []) && $uyeG()['location']['activity'] === null, $uyeG());
[$s, $r] = call('POST', '/locations', ['points' => [['lat' => 40.52, 'lng' => 29.5, 'accuracy' => 1200, 'activity' => 'still', 'recorded_at' => iso(-90)]]], $G);
check('Baz istasyonu noktası iyi son konumu bozmaz', $s === 200 && abs(($uyeG()['location']['lat'] ?? 0) - 40.5001) < 0.00001, $uyeG());
[$s, $r] = call('POST', '/locations', ['points' => [
    ['lat' => 40.5002, 'lng' => 29.5, 'accuracy' => 12, 'recorded_at' => iso(-60)],
    ['lat' => 40.53, 'lng' => 29.5, 'accuracy' => 1500, 'recorded_at' => iso(-30)],
]], $G);
check('Toplu yüklemede son iyi nokta seçilir', abs(($uyeG()['location']['lat'] ?? 0) - 40.5002) < 0.00001, $uyeG());

echo "Hız gizliliği (yolculuk rızası)\n";
[$s, $r] = call('POST', '/locations', ['points' => [['lat' => 40.51, 'lng' => 29.5, 'accuracy' => 10, 'speed' => 20.0, 'heading' => 90.0, 'activity' => 'driving', 'recorded_at' => iso(-20)]]], $G);
$l = $uyeG()['location'] ?? [];
check('Rızasız üyenin hızı ve yönü gizli', array_key_exists('speed', $l) && $l['speed'] === null && $l['heading'] === null && ($l['activity'] ?? '') === 'driving', $l);
[, $r] = call('GET', "/circles/$hcid", null, $G);
$kendim = array_values(array_filter($r['members'] ?? [], fn ($m) => $m['is_me']))[0] ?? [];
check('Kişi kendi hızını görür', ($kendim['location']['speed'] ?? null) === 20.0, $kendim);
[$s, $r] = call('GET', "/circles/$hcid/members/$gId/history", null, $E);
check('Geçmişte rızasız hız gizli', $s === 200 && count($r['points'] ?? []) > 0 && array_filter($r['points'], fn ($p) => $p['speed'] !== null) === [], $r['points'] ?? $r);
[$s, $r] = call('POST', '/auth/register', ['name' => 'Hakan', 'email' => "rizali+$run@example.com", 'password' => 'rizali-sifre-1', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true, 'trip_summary' => true, 'trip_summary_version' => '2026-12-v4'], 'device' => device()]);
$H = $r['token'] ?? '';
$hId = $r['user']['id'] ?? 0;
[, $r] = call('GET', "/circles/$hcid", null, $E);
call('POST', "/circles/$hcid/invite", null, $E);
[, $r] = call('GET', "/circles/$hcid", null, $E);
call('POST', '/circles/join', ['code' => $r['circle']['invite']['code'] ?? ''], $H);
call('POST', '/locations', ['points' => [['lat' => 40.6, 'lng' => 29.6, 'accuracy' => 10, 'speed' => 15.0, 'heading' => 45.0, 'activity' => 'driving', 'recorded_at' => iso(-10)]]], $H);
$uyeH = function () use ($hcid, $hId, $E): ?array {
    [, $r] = call('GET', "/circles/$hcid", null, $E);
    return array_values(array_filter($r['members'] ?? [], fn ($m) => $m['id'] === $hId))[0] ?? null;
};
check('Yeni sürüm rızayla hız görünür', ($uyeH()['location']['speed'] ?? null) === 15.0 && ($uyeH()['location']['heading'] ?? null) === 45.0, $uyeH());
db()->prepare("UPDATE consents SET version = '2026-12-v3' WHERE user_id = ? AND type = 'trip_summary'")->execute([$hId]);
[, $r] = call('GET', '/me', null, $H);
check('Eski sürüm rıza yeniden sorulur', array_key_exists('trip_summary', $r['consents'] ?? []) && $r['consents']['trip_summary'] === null, $r['consents'] ?? $r);
$l = $uyeH()['location'] ?? [];
check('Eski sürüm rızayla hız gizli', array_key_exists('speed', $l) && $l['speed'] === null, $l);
// Eski uygulama sürümü eski metni gösterip "evet" der: yeni sürüm rızası sayılmaz
[$s, $r] = call('PUT', '/me/consents', ['trip_summary' => true], $H);
check('Eski uygulamanın rızası yeni sürüm sayılmaz', $s === 200 && array_key_exists('trip_summary', $r['consents'] ?? []) && $r['consents']['trip_summary'] === null, $r);
$l = $uyeH()['location'] ?? [];
check('Eski uygulamanın rızasıyla hız gizli', array_key_exists('speed', $l) && $l['speed'] === null && $l['heading'] === null, $l);
[$s, $r] = call('POST', '/auth/register', ['name' => 'Eski', 'email' => "eskiapp+$run@example.com", 'password' => 'eskiapp-sifre-1', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true, 'trip_summary' => true], 'device' => device()]);
$eskiRiza = call('GET', '/me', null, $r['token'] ?? '')[1]['consents'] ?? [];
check('Eski uygulamayla kayıtta yolculuk rızası yeniden sorulur', $s === 201 && array_key_exists('trip_summary', $eskiRiza) && $eskiRiza['trip_summary'] === null, $eskiRiza);
[$s, $r] = call('PUT', '/me/consents', ['trip_summary' => true, 'trip_summary_version' => '2026-12-v4'], $H);
check('Yeniden verilen rızayla hız görünür', $s === 200 && ($r['consents']['trip_summary'] ?? null) === true && ($uyeH()['location']['speed'] ?? null) === 15.0, $uyeH());
[$s, $r] = call('POST', "/circles/$hcid/places", ['name' => 'Ofis', 'icon' => 'work', 'lat' => 40.6, 'lng' => 29.6, 'radius_m' => 150], $E);
call('POST', '/locations', ['points' => [['lat' => 40.6001, 'lng' => 29.6, 'accuracy' => 10, 'activity' => 'still', 'recorded_at' => iso(-5)]]], $H);
check('Yerdeki üyenin varış zamanı görünür', ($uyeH()['place']['name'] ?? '') === 'Ofis' && is_string($uyeH()['place']['since'] ?? null), $uyeH());

echo "SOS\n";
[$s, $r] = call('POST', '/sos', ['lat' => 41.03, 'lng' => 29.01, 'accuracy' => 8], $B);
check('SOS gönderme 201', $s === 201 && ($r['sos']['status'] ?? '') === 'active', $r);
$sosId = $r['sos']['id'] ?? 0;
[$s, $r] = call('GET', '/sos/active', null, $A);
check('Ebeveyn aktif SOS görüyor', count($r['alerts'] ?? []) === 1, $r);

// Firebase'siz yedek: konum yükleme yanıtı ve GET /sos/incoming başkalarının etkin SOS'larını verir
$sosOzeti = static fn (array $r): array => array_values(array_filter($r['active_sos'] ?? [], static fn ($a) => ($a['id'] ?? 0) === $sosId));
[$s, $r] = call('POST', '/locations', ['points' => [['lat' => 41.0, 'lng' => 29.0, 'accuracy' => 10, 'recorded_at' => iso(-3)]]], $A);
$o = $sosOzeti($r)[0] ?? [];
check('Konum yanıtında çemberdeki etkin SOS var', $s === 200 && ($o['user_id'] ?? 0) === $bId && ($o['circle_id'] ?? 0) === $cid
    && ($o['name'] ?? '') === 'Can' && is_string($o['created_at'] ?? null), $r);
check('SOS özeti konum içermez', $o !== [] && array_keys($o) === ['id', 'user_id', 'name', 'circle_id', 'created_at', 'pressed_at'], $o);
check('İlk basışta son basış zamanı açılış zamanıdır', ($o['pressed_at'] ?? null) === ($o['created_at'] ?? ''), $o);
// Art arda basma: aynı etkin SOS güncellenir, son basış zamanı ilerler (uygulama yeniden çalar)
db()->prepare('UPDATE sos_alerts SET created_at = UTC_TIMESTAMP() - INTERVAL 5 MINUTE WHERE id = ?')->execute([$sosId]);
db()->prepare("UPDATE events SET created_at = UTC_TIMESTAMP() - INTERVAL 5 MINUTE WHERE type = 'sos' AND ref_id = ?")->execute([$sosId]);
[$s, $r] = call('POST', '/sos', ['lat' => 41.031, 'lng' => 29.011, 'accuracy' => 8], $B);
check('Yeniden basış aynı SOS', $s === 201 && ($r['sos']['id'] ?? 0) === $sosId, $r);
[$s, $r] = call('GET', '/sos/incoming', null, $A);
$o = $sosOzeti($r)[0] ?? [];
check('Yeniden basışta son basış zamanı ilerler, açılış zamanı kalır', $s === 200 && is_string($o['pressed_at'] ?? null)
    && strtotime((string) $o['pressed_at']) - strtotime((string) ($o['created_at'] ?? '')) >= 280, $o);
$p = pushes(fn ($x) => ($x['data']['type'] ?? '') === 'sos' && ($x['data']['ref_id'] ?? 0) === $sosId && in_array($aId, $x['users'] ?? [], true), 2);
check('SOS push\'u basış zamanını taşır (uygulama aynı basışı iki yoldan çalmaz)', count($p) >= 2
    && abs(strtotime((string) (end($p)['data']['created_at'] ?? '')) - strtotime((string) $o['pressed_at'])) <= 5, $p);
[$s, $r] = call('POST', '/locations', ['points' => [['lat' => 41.03, 'lng' => 29.01, 'accuracy' => 10, 'recorded_at' => iso(-2)]]], $B);
check('Kişi kendi SOS\'unu yedek listede görmez', $s === 200 && is_array($r['active_sos'] ?? null) && $sosOzeti($r) === [], $r);
[$s, $r] = call('GET', '/sos/incoming', null, $A);
check('GET /sos/incoming: çemberdeki etkin SOS ve sunucu saati', $s === 200 && count($sosOzeti($r)) === 1 && !isset($sosOzeti($r)[0]['lat'])
    && is_string($r['server_time'] ?? null), $r);
[$s, $r] = call('GET', '/sos/incoming', null, $G);
check('Çember dışındaki kişi SOS\'u görmez', $s === 200 && is_array($r['active_sos'] ?? null) && $sosOzeti($r) === [], $r);
[$s, $r] = call('GET', '/sos/incoming');
check('GET /sos/incoming jetonsuz 401', $s === 401, $r);
db()->prepare('UPDATE sos_alerts SET created_at = UTC_TIMESTAMP() - INTERVAL 3 HOUR WHERE id = ?')->execute([$sosId]);
[$s, $r] = call('GET', '/sos/incoming', null, $A);
check('Saatler önce açılıp kapatılmamış SOS yedek listede yok', $s === 200 && $sosOzeti($r) === [], $r);
db()->prepare('UPDATE sos_alerts SET created_at = UTC_TIMESTAMP() - INTERVAL 1 MINUTE WHERE id = ?')->execute([$sosId]);

[$s, $r] = call('POST', "/sos/$sosId/resolve", null, $A);
check('Ebeveyn SOS kapatıyor', $s === 200 && $r['sos']['status'] === 'resolved', $r);
[$s, $r] = call('GET', '/sos/incoming', null, $A);
check('Kapatılan SOS yedek listeden çıkar', $s === 200 && $sosOzeti($r) === [], $r);

echo "Tam paket altyapısı\n";
[$s, $r] = call('GET', '/features', null, $A);
check('Özellik bayrakları kapalı', $s === 200 && ($r['flags']['chat'] ?? null) === false && ($r['premium']['active'] ?? null) === false, $r);
[$s, $r] = call('POST', "/circles/$cid/messages", ['body' => 'Merhaba'], $A);
check('Sohbet kapalıyken 403 feature_disabled', $s === 403 && ($r['error']['code'] ?? '') === 'feature_disabled', $r);
[$s, $r] = call('POST', '/trips', ['started_at' => iso(-600), 'ended_at' => iso(), 'distance_m' => 1000], $A);
check('Cihazdan sürüş kaydı (güvenli sürüş puanı) kapalıyken 403', $s === 403 && ($r['error']['code'] ?? '') === 'feature_disabled', $r);

echo "Şifre sıfırlama\n";
[$s, $r] = call('POST', '/auth/password/forgot', ['email' => $childEmail]);
check('Sıfırlama kodu isteği', $s === 200, $r);
[$s, $r] = call('POST', '/auth/password/forgot', ['email' => "yok+$run@example.com"]);
check('Olmayan e-posta da aynı yanıt', $s === 200, $r);
$mails = array_values(array_filter(array_map('json_decode', file($mailFile) ?: [], array_fill(0, 10, true)), fn ($m) => is_array($m) && $m['to'] === $childEmail));
preg_match('/kodunuz: (\d{6})/', $mails[0]['text'] ?? '', $m);
[$s, $r] = call('POST', '/auth/password/reset', ['email' => $childEmail, 'code' => '000000', 'password' => 'yeni-sifre-12']);
check('Yanlış kod reddedilir', $s === 400 || ($m[1] ?? '') === '000000', $r);
[$s, $r] = call('POST', '/auth/password/reset', ['email' => $childEmail, 'code' => $m[1] ?? '', 'password' => 'yeni-sifre-12']);
check('Doğru kodla şifre değişir', $s === 200, $r);
[$s, $r] = call('GET', '/me', null, $B);
check('Eski oturumlar kapanır', $s === 401, $r);
[$s, $r] = call('POST', '/auth/login', ['email' => $childEmail, 'password' => 'yeni-sifre-12']);
check('Yeni şifreyle giriş', $s === 200, $r);
$B = $r['token'] ?? '';

echo "Dil (Türkçe / İngilizce)\n";
$msg = static fn (array $r): string => (string) ($r['error']['message'] ?? '');
[$s, $r] = call('GET', '/me');
check('Başlık yoksa hata iletisi Türkçe', $s === 401 && $msg($r) === 'Oturum açmanız gerekiyor.', $r);
[$s, $r] = call('GET', '/me', null, null, 'en');
check('Accept-Language: en ile hata iletisi İngilizce', $s === 401 && $msg($r) === 'Please sign in to continue.', $r);
[$s, $r] = call('GET', '/me', null, null, 'tr-TR,tr;q=0.9,en-US;q=0.8');
check('İlk dil tr-TR ise Türkçe', $msg($r) === 'Oturum açmanız gerekiyor.', $r);
[$s, $r] = call('GET', '/me', null, null, 'en-US,en;q=0.9,tr;q=0.8');
check('İlk dil en-US ise İngilizce (sonraki tr sayılmaz)', $msg($r) === 'Please sign in to continue.', $r);
[$s, $r] = call('GET', '/me', null, null, 'de-DE,de;q=0.9');
check('Başka bir dil (de) İngilizce alır', $msg($r) === 'Please sign in to continue.', $r);
[$s, $r] = call('GET', '/yok-boyle-bir-yol', null, null, 'en');
check('Bilinmeyen uç nokta iletisi İngilizce', $s === 404 && $msg($r) === 'Endpoint not found.', $r);
[$s, $r] = call('POST', '/auth/register', ['name' => 'Emma', 'email' => 'gecersiz', 'password' => 'english-pass-1'], null, 'en');
check('Doğrulama hatası İngilizce', $s === 400 && $msg($r) === 'Please enter a valid email address.' && ($r['error']['details']['field'] ?? '') === 'email', $r);
[$s, $r] = call('POST', '/auth/register', ['name' => 'Emma', 'email' => 'gecersiz', 'password' => 'english-pass-1']);
check('Aynı doğrulama hatası başlıksız Türkçe', $s === 400 && $msg($r) === 'Geçerli bir e-posta adresi girin.', $r);
[$s, $r] = call('POST', '/auth/login', ['email' => "emma+$run@example.com", 'password' => 'yanlis'], null, 'en');
check('Hatalı giriş iletisi İngilizce', $s === 401 && $msg($r) === 'Incorrect email or password.', $r);

$emmaEmail = "emma+$run@example.com";
$zeynepEmail = "zeynep+$run@example.com";
$riza = ['kvkk_notice' => true, 'location' => true, 'trip_summary' => true];
[$s, $r] = call('POST', '/auth/register', ['name' => 'Emma', 'email' => $emmaEmail, 'password' => 'english-pass-1', 'consents' => $riza, 'device' => device()], null, 'en-GB');
check('İngilizce kayıt: lang = en', $s === 201 && ($r['user']['lang'] ?? null) === 'en', $r);
$EN = $r['token'] ?? '';
$enId = $r['user']['id'] ?? 0;
[$s, $r] = call('POST', '/auth/register', ['name' => 'Zeynep', 'email' => $zeynepEmail, 'password' => 'turkce-sifre-1', 'consents' => $riza, 'device' => device()]);
check('Başlıksız kayıt: lang = tr', $s === 201 && ($r['user']['lang'] ?? null) === 'tr', $r);
$TR = $r['token'] ?? '';
$trId = $r['user']['id'] ?? 0;
[$s, $r] = call('GET', '/me', null, $EN);
check('Başlıksız istek kayıtlı dili değiştirmez', ($r['user']['lang'] ?? null) === 'en', $r['user'] ?? $r);

[$s, $r] = call('POST', '/circles', ['name' => 'Family'], $EN, 'en');
$dilCid = $r['circle']['id'] ?? 0;
$dilCode = $r['circle']['invite']['code'] ?? '';
[$s, $r] = call('POST', '/circles/join', ['code' => $dilCode], $TR);
check('Türkçe üye İngilizce üyenin çemberine katıldı', $s === 201, $r);
[$s, $r] = call('GET', "/circles/$dilCid/events", null, $EN, 'en');
$enJoin = array_values(array_filter($r['events'] ?? [], fn ($e) => $e['type'] === 'member_joined'))[0] ?? [];
check('Akış metni İngilizce', ($enJoin['title'] ?? '') === 'Family' && ($enJoin['body'] ?? '') === 'Zeynep joined the circle.', $enJoin);
[$s, $r] = call('GET', "/circles/$dilCid/events", null, $TR);
$trJoin = array_values(array_filter($r['events'] ?? [], fn ($e) => $e['type'] === 'member_joined'))[0] ?? [];
check('Aynı olay başlıksız istekte Türkçe', ($trJoin['id'] ?? 0) === ($enJoin['id'] ?? -1) && ($trJoin['body'] ?? '') === 'Zeynep çembere katıldı.', $trJoin);
$p = pushes(fn ($x) => ($x['data']['event_id'] ?? 0) === ($enJoin['id'] ?? -1));
check('Bildirim alıcının dilinde: Türkçe üyenin eylemi İngilizce üyeye İngilizce gider', count($p) === 1 && $p[0]['users'] === [$enId] && $p[0]['body'] === 'Zeynep joined the circle.', $p);

[$s, $r] = call('PUT', "/circles/$dilCid/sharing", ['enabled' => false], $EN, 'en');
[$s, $r] = call('GET', "/circles/$dilCid/events?limit=1", null, $EN, 'en');
$pause = $r['events'][0] ?? [];
check('Paylaşımı durdurma akışta İngilizce', ($pause['type'] ?? '') === 'sharing_paused' && ($pause['body'] ?? '') === 'Paused location sharing.', $pause);
$p = pushes(fn ($x) => ($x['data']['event_id'] ?? 0) === ($pause['id'] ?? -1));
check('İngilizce üyenin eylemi Türkçe üyeye Türkçe gider', count($p) === 1 && $p[0]['users'] === [$trId] && $p[0]['title'] === 'Emma' && $p[0]['body'] === 'Konum paylaşımını durdurdu.', $p);
call('PUT', "/circles/$dilCid/sharing", ['enabled' => true], $EN, 'en');

// Üçüncü üye: tek olay, iki dilde iki ayrı bildirim; ardından sürüş özeti
[$s, $r] = call('POST', '/auth/register', ['name' => 'Hans', 'email' => "hans+$run@example.com", 'password' => 'deutsch-pass-1', 'consents' => $riza, 'device' => device()], null, 'de-DE,de;q=0.9');
check('Almanca cihaz: lang = en', $s === 201 && ($r['user']['lang'] ?? null) === 'en', $r);
$DE = $r['token'] ?? '';
$deId = $r['user']['id'] ?? 0;
[$s, $r] = call('POST', '/circles/join', ['code' => $dilCode], $DE, 'de-DE,de;q=0.9');
[$s, $r] = call('GET', "/circles/$dilCid/events?limit=1", null, $TR);
$hansJoin = $r['events'][0] ?? [];
$p = pushes(fn ($x) => ($x['data']['event_id'] ?? 0) === ($hansJoin['id'] ?? -1), 2);
usort($p, fn ($a, $b) => strcmp($a['body'], $b['body']));
check(
    'Tek olay her alıcıya kendi dilinde bildirilir',
    count($p) === 2
        && $p[0]['users'] === [$enId] && $p[0]['body'] === 'Hans joined the circle.'
        && $p[1]['users'] === [$trId] && $p[1]['body'] === 'Hans çembere katıldı.',
    $p
);
call('POST', '/locations', ['points' => $surus], $DE, 'de');
call('POST', '/locations', ['points' => $dur], $DE, 'de');
$tripOf = function (string $token, ?string $lang) use ($dilCid): array {
    [, $r] = call('GET', "/circles/$dilCid/events?limit=10", null, $token, $lang);
    return array_values(array_filter($r['events'] ?? [], fn ($e) => $e['type'] === 'trip_completed'))[0] ?? [];
};
$enTrip = $tripOf($EN, 'en');
check('Sürüş özeti İngilizce', ($enTrip['title'] ?? '') === '🚗 Hans' && ($enTrip['body'] ?? '') === 'Completed a 9.0 km trip in 10 minutes. Top speed 90 km/h.', $enTrip);
$trTrip = $tripOf($TR, null);
check('Aynı sürüş özeti Türkçe', ($trTrip['id'] ?? 0) === ($enTrip['id'] ?? -1) && ($trTrip['body'] ?? '') === '9,0 km yolu 10 dakikada tamamladı. En yüksek hız 90 km/sa.', $trTrip);
$p = pushes(fn ($x) => ($x['data']['event_id'] ?? 0) === ($enTrip['id'] ?? -1), 2);
usort($p, fn ($a, $b) => strcmp($a['body'], $b['body']));
check(
    'Sürüş özeti bildirimi alıcının dilinde',
    count($p) === 2
        && $p[0]['users'] === [$trId] && $p[0]['body'] === '9,0 km yolu 10 dakikada tamamladı. En yüksek hız 90 km/sa.'
        && $p[1]['users'] === [$enId] && $p[1]['body'] === 'Completed a 9.0 km trip in 10 minutes. Top speed 90 km/h.',
    $p
);
[$s, $r] = call('GET', "/circles/$dilCid/members/$deId/history", null, $EN, 'en');
$histTrip = array_values(array_filter($r['events'] ?? [], fn ($e) => $e['type'] === 'trip_completed'))[0] ?? [];
check('Günlük geçmişteki olay metni de istek dilinde', ($histTrip['body'] ?? '') === 'Completed a 9.0 km trip in 10 minutes. Top speed 90 km/h.', $histTrip);

// Şifre sıfırlama e-postası isteğin değil hesabın dilinde
call('POST', '/auth/password/forgot', ['email' => $emmaEmail]);
call('POST', '/auth/password/forgot', ['email' => $zeynepEmail], null, 'en');
$mailTo = static function (string $to) use ($mailFile): array {
    $rows = array_map(static fn ($l) => json_decode($l, true), file($mailFile, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: []);
    return array_values(array_filter($rows, static fn ($m) => is_array($m) && $m['to'] === $to))[0] ?? [];
};
$m = $mailTo($emmaEmail);
check('İngilizce hesabın sıfırlama e-postası İngilizce (istek başlıksız)', ($m['subject'] ?? '') === 'Your Ailem Nerede? password reset code' && preg_match('/^Hi Emma,\n\nYour password reset code: \d{6}\n/', $m['text'] ?? '') === 1, $m);
$m = $mailTo($zeynepEmail);
check('Türkçe hesabın sıfırlama e-postası Türkçe (istek İngilizce)', ($m['subject'] ?? '') === 'Ailem Nerede? şifre sıfırlama kodunuz' && preg_match('/^Merhaba Zeynep,\n\nŞifre sıfırlama kodunuz: \d{6}\n/', $m['text'] ?? '') === 1, $m);

// Kayıtlı dil: açık başlıkla güncellenir, girişte istekten alınır
[$s, $r] = call('GET', '/me', null, $TR, 'en-US');
check('Kimlikli istekte farklı dil kayıtlı dili günceller', $s === 200 && ($r['user']['lang'] ?? null) === 'en', $r['user'] ?? $r);
[$s, $r] = call('GET', '/me', null, $TR);
check('Sonraki başlıksız istekte dil korunur', ($r['user']['lang'] ?? null) === 'en', $r['user'] ?? $r);
[$s, $r] = call('PATCH', '/me', ['name' => ''], $TR, 'tr');
check('Dil tr\'ye dönünce hata Türkçe', $s === 400 && $msg($r) === "'name' alanı zorunludur.", $r);
[$s, $r] = call('GET', '/me', null, $TR);
check('Kayıtlı dil yeniden tr', ($r['user']['lang'] ?? null) === 'tr', $r['user'] ?? $r);
[$s, $r] = call('POST', '/auth/login', ['email' => $emmaEmail, 'password' => 'english-pass-1'], null, 'tr-TR');
check('Türkçe cihazdan giriş: lang = tr', $s === 200 && ($r['user']['lang'] ?? null) === 'tr', $r);
[$s, $r] = call('POST', '/auth/login', ['email' => $emmaEmail, 'password' => 'english-pass-1'], null, 'en');
check('İngilizce cihazdan giriş: lang = en', $s === 200 && ($r['user']['lang'] ?? null) === 'en', $r);
[$s, $r] = call('DELETE', '/me', ['password' => 'yanlis'], $EN, 'en');
check('Hesap silmede hatalı şifre iletisi İngilizce', $s === 400 && $msg($r) === 'Incorrect password.', $r);
call('DELETE', '/me', ['password' => 'deutsch-pass-1'], $DE);
call('DELETE', '/me', ['password' => 'turkce-sifre-1'], $TR);
[$s, $r] = call('DELETE', '/me', ['password' => 'english-pass-1'], $EN, 'en');
check('Dil testi hesapları silindi', $s === 204, $r);

echo "KVKK hakları\n";
[$s, $r] = call('GET', '/me/export', null, $B);
check('Verilerimi indir', $s === 200 && count($r['locations'] ?? []) === 6 && count($r['consents'] ?? []) === 4 && in_array('age_13_plus', array_column($r['consents'] ?? [], 'type'), true), ['status' => $s, 'loc' => count($r['locations'] ?? [])]);
[$s, $r] = call('POST', '/auth/logout', null, $A2);
check('Çıkış 204', $s === 204, $r);
[$s, $r] = call('GET', '/me', null, $A2);
check('Çıkıştan sonra jeton geçersiz', $s === 401, $r);
[$s, $r] = call('DELETE', '/me', ['password' => 'yanlis'], $A);
check('Hesap silme şifre ister', $s === 400, $r);
[$s, $r] = call('DELETE', '/me', ['password' => 'gizli-sifre-1'], $A);
check('Hesap silme 204', $s === 204, $r);
[$s, $r] = call('GET', "/circles/$cid", null, $B);
$meRow = array_values(array_filter($r['members'] ?? [], fn ($x) => $x['is_me']))[0] ?? [];
check('Yönetici silinince kalan üye yönetici olur', $s === 200 && count($r['members']) === 1 && ($meRow['role'] ?? '') === 'admin', $r);
[$s, $r] = call('POST', '/auth/login', ['email' => $parentEmail, 'password' => 'gizli-sifre-1']);
check('Silinen hesapla giriş yapılamaz', $s === 401, $r);
[$s, $r] = call('DELETE', '/me', ['password' => 'yeni-sifre-12'], $B);
check('Son üye silinince çember de silinir', $s === 204, $r);

echo "Mağazadaki son sürüm (Güncelle barı)\n";
[$s, $r] = call('GET', '/app/version?platform=ios');
check('iOS sürüm sorgusu oturumsuz 200', $s === 200 && array_key_exists('latest', $r) && array_key_exists('url', $r), $r);
if (getenv('AN_IOS_LATEST')) {
    check('iOS sürümü config/ortamdan gelir', ($r['latest'] ?? null) === getenv('AN_IOS_LATEST'), $r);
}
[$s, $r] = call('GET', '/app/version?platform=android');
check('Android sürüm sorgusu Play adresini verir', $s === 200 && str_starts_with((string) ($r['url'] ?? ''), 'https://play.google.com/store/apps/details?id='), $r);
[$s, $r] = call('GET', '/app/version?platform=windows', null, null, 'en');
check('Geçersiz platform 400 (İngilizce mesaj)', $s === 400 && str_contains((string) ($r['error']['message'] ?? ''), 'invalid'), $r);

// Dosyalar yüklenip migration henüz çalıştırılmadıysa (users.lang yok) hesap işlemleri kilitlenmemeli:
// dil kaydedilemez ama giriş, kayıt, oturumlu istekler ve şifre sıfırlama çalışır.
$dbHost = getenv('AN_DB_HOST');
if ($dbHost !== false && $dbHost !== '') {
    echo "Migration eksikken (users.lang yok)\n";
    $pdo = new PDO(
        sprintf('mysql:host=%s;port=%s;dbname=%s;charset=utf8mb4', $dbHost, getenv('AN_DB_PORT') ?: '3306', getenv('AN_DB_NAME')),
        (string) getenv('AN_DB_USER'),
        (string) getenv('AN_DB_PASS'),
        [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]
    );
    $pdo->exec('ALTER TABLE users DROP COLUMN lang');
    try {
        $mEmail = 'migrasyon-' . bin2hex(random_bytes(4)) . '@example.com';
        $kayit = ['name' => 'Eksik', 'email' => $mEmail, 'password' => 'eksik-sifre-1', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true]];
        [$s, $r] = call('POST', '/auth/register', $kayit, null, 'en');
        check('lang sütunu yokken kayıt 201', $s === 201 && isset($r['token']), $r);
        [$s, $r] = call('POST', '/auth/login', ['email' => $mEmail, 'password' => 'eksik-sifre-1'], null, 'en');
        check('lang sütunu yokken giriş 200', $s === 200 && isset($r['token']), $r);
        $M = $r['token'] ?? '';
        [$s, $r] = call('GET', '/me', null, $M, 'en');
        check('lang sütunu yokken dil başlıklı /me 200', $s === 200, $r);
        [$s, $r] = call('POST', '/circles', ['name' => 'Eksik çember'], $M, 'en');
        check('lang sütunu yokken çember kurulur', $s === 201, $r);
        $mCid = $r['circle']['id'] ?? 0;
        [$s, $r] = call('PUT', "/circles/$mCid/sharing", ['enabled' => false], $M, 'en');
        check('lang sütunu yokken bildirimli olay (paylaşım kapatma) 200', $s === 200, $r);
        [$s, $r] = call('POST', '/auth/password/forgot', ['email' => $mEmail], null, 'en');
        check('lang sütunu yokken şifre sıfırlama 200', $s === 200, $r);
        [$s, $r] = call('DELETE', '/me', ['password' => 'eksik-sifre-1'], $M, 'en');
        check('lang sütunu yokken hesap silme 204', $s === 204, $r);
    } finally {
        $pdo->exec("ALTER TABLE users ADD COLUMN lang CHAR(2) NOT NULL DEFAULT 'tr'");
    }
    [$s, $r] = call('POST', '/auth/login', ['email' => 'yok@example.com', 'password' => 'x-sifre-123'], null, 'en');
    check('Sütun geri gelince API çalışmaya devam eder', $s === 401, $r);
}

echo "\n$passed başarılı, $failures başarısız\n";
exit($failures === 0 ? 0 : 1);
