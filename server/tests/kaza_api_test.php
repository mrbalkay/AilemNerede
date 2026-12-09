<?php
declare(strict_types=1);

// Kaza algılama (Gold ya da yönetimden verilen beta erişimi) uçtan uca testi. Çalışan bir sunucuya karşı
// koşar (AN_* ortam değişkenleri sunucuyla aynı olmalı: temizlik cron/temizlik.php ile bu süreçten çalıştırılır):
//   AN_APP_ENV=test php -S 127.0.0.1:8080 -t public tests/dev-router.php &
//   php tests/kaza_api_test.php http://127.0.0.1:8080

$base = rtrim($argv[1] ?? 'http://127.0.0.1:8080', '/') . '/api/v1';
// Test ortamında sunucu gönderdiği bildirimleri dosyaya yazar (Services/Push.php)
$pushFile = sys_get_temp_dir() . '/ailemnerede-test-push.jsonl';

$failures = 0;
$passed = 0;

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
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body ?: new stdClass()));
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
            echo '    ' . substr(json_encode($ctx, JSON_UNESCAPED_UNICODE), 0, 900) . "\n";
        }
    }
}

/** Bildirim dosyasının satır sayısı (sonraki pushes() çağrısı yalnızca bundan sonrakilere bakar) */
function isaret(): int
{
    global $pushFile;
    clearstatcache();
    return is_file($pushFile) ? count(file($pushFile, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: []) : 0;
}

/**
 * $from satırından sonraki, $type türündeki ve $uid'yi içeren bildirimler. Bildirimler yanıttan sonra
 * gönderildiği için en az $min kayıt görünene kadar kısa süre beklenir ($min = 0: "gitmedi" denetimi).
 * @return list<array<string,mixed>>
 */
function pushes(int $from, string $type, int $uid, int $min = 1): array
{
    global $pushFile;
    $out = [];
    for ($i = 0; $i < ($min === 0 ? 5 : 40); $i++) {
        clearstatcache();
        $rows = array_map(static fn ($l) => json_decode($l, true), is_file($pushFile) ? (file($pushFile, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: []) : []);
        $out = array_values(array_filter(array_slice($rows, $from), static fn ($r) => is_array($r)
            && ($r['data']['type'] ?? '') === $type && in_array($uid, $r['users'] ?? [], true)));
        if ($min > 0 && count($out) >= $min) {
            break;
        }
        usleep(100_000);
    }
    return $out;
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
    $s = db()->prepare($sql);
    $s->execute($p);
    return $s;
}

function bayrak(string $k, int $on): void
{
    q('UPDATE feature_flags SET enabled = ? WHERE flag_key = ?', [$on, $k]);
}

function device(): array
{
    return ['install_id' => sprintf('%08x-%04x-4%03x-a%03x-%012x', random_int(0, 0xffffffff), random_int(0, 0xffff), random_int(0, 0xfff), random_int(0, 0xfff), random_int(0, 0xffffffffffff)), 'platform' => 'android', 'app_version' => '1.3.0'];
}

/** @return array{0:string,1:int} [jeton, kullanıcı id] */
function kayit(string $ad, string $eposta, string $lang = 'tr'): array
{
    [$s, $r] = call('POST', '/auth/register', ['name' => $ad, 'email' => $eposta, 'password' => 'kaza-sifre-1', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true], 'device' => device()], null, $lang);
    check("$ad kaydı", $s === 201, $r);
    return [(string) ($r['token'] ?? ''), (int) ($r['user']['id'] ?? 0)];
}

/** @return array{0:int,1:string} [çember id, davet kodu] */
function cember(string $token, string $ad): array
{
    [, $r] = call('POST', '/circles', ['name' => $ad], $token);
    return [(int) ($r['circle']['id'] ?? 0), (string) ($r['circle']['invite']['code'] ?? '')];
}

/** Çembere doğrudan veritabanından etkin abonelik bağlar (mağazada Gold ürünü henüz yok) */
function abonelik(int $uid, int $cid, string $tier): void
{
    q("INSERT INTO subscriptions (user_id, circle_id, platform, product_id, tier, original_transaction_id, status, expires_at)
       VALUES (?, ?, 'apple', ?, ?, ?, 'active', UTC_TIMESTAMP() + INTERVAL 30 DAY)", [$uid, $cid, "ailemnerede_{$tier}_aylik", $tier, 'kaza-' . bin2hex(random_bytes(6))]);
}

function kazaBilgisi(string $token): array
{
    [, $r] = call('GET', '/features', null, $token);
    return $r['crash_detection'] ?? [];
}

function riza(string $token, bool $verildi, ?string $surum): array
{
    $b = ['crash_detection' => $verildi];
    if ($surum !== null) {
        $b['crash_detection_version'] = $surum;
    }
    return call('PUT', '/me/consents', $b, $token);
}

function kaza(string $token, array $ek = []): array
{
    return call('POST', '/crash-events', $ek + [
        'lat' => 41.0123, 'lng' => 29.0456, 'g_force' => 5.2, 'speed_kmh' => 48.5,
        'trigger' => 'no_response', 'detected_at' => gmdate('Y-m-d\TH:i:s') . 'Z',
    ], $token);
}

function kayitSayisi(int $uid): int
{
    return (int) q('SELECT COUNT(*) FROM crash_events WHERE user_id = ?', [$uid])->fetchColumn();
}

function olaySayisi(int $uid, string $type, ?int $cid = null): int
{
    return (int) q('SELECT COUNT(*) FROM events WHERE actor_id = ? AND type = ?' . ($cid !== null ? ' AND circle_id = ?' : ''), array_values(array_filter([$uid, $type, $cid], static fn ($x) => $x !== null)))->fetchColumn();
}

function hata(array $r): string
{
    return (string) ($r['error']['code'] ?? '');
}

$run = bin2hex(random_bytes(3));
$eskiBayrak = (int) (q("SELECT enabled FROM feature_flags WHERE flag_key = 'crash_detection'")->fetchColumn() ?: 0);

echo "Kurulum\n";
check('crash_detection bayrağı var', q("SELECT COUNT(*) FROM feature_flags WHERE flag_key = 'crash_detection'")->fetchColumn() == 1);
bayrak('crash_detection', 1);
[$A, $aId] = kayit('Ayşe', "kaza-a+$run@example.com");
[$B, $bId] = kayit('Burak', "kaza-b+$run@example.com");
[$C, $cId] = kayit('Clara', "kaza-c+$run@example.com", 'en');
[$P, $pId] = kayit('Pelin', "kaza-p+$run@example.com");
[$N, $nId] = kayit('Nuri', "kaza-n+$run@example.com");
[$T, $tId] = kayit('Tuna', "kaza-t+$run@example.com");
[$aile, $kod] = cember($A, 'Aile');
call('POST', '/circles/join', ['code' => $kod], $B);
call('POST', '/circles/join', ['code' => $kod], $C);
[$is, $kod2] = cember($A, 'İş');
call('POST', '/circles/join', ['code' => $kod2], $B);
[$pro] = cember($P, 'Pro çember');
[$bos] = cember($N, 'Ücretsiz');
[$tCember, $kod3] = cember($T, 'Tuna ailesi');
call('POST', '/circles/join', ['code' => $kod3], $N);
abonelik($aId, $aile, 'gold');
abonelik($pId, $pro, 'pro');
q('UPDATE users SET kaza_beta = 1 WHERE id = ?', [$tId]);

echo "Uygunluk ve rıza bilgisi (/features, /me)\n";
$k = kazaBilgisi($A);
$surum = (string) ($k['consent_version'] ?? '');
check('Gold üye: uygun, rıza sorulmamış, etkin değil', ($k['eligible'] ?? null) === true && array_key_exists('consent', $k) && $k['consent'] === null
    && ($k['active'] ?? null) === false && ($k['beta'] ?? null) === false && $surum !== '', $k);
$k = kazaBilgisi($B);
check('Gold çemberin diğer üyesi de uygun', ($k['eligible'] ?? null) === true, $k);
$k = kazaBilgisi($P);
check('Pro üye uygun değil', ($k['eligible'] ?? null) === false && ($k['active'] ?? null) === false, $k);
$k = kazaBilgisi($N);
check('Paketsiz üye uygun değil', ($k['eligible'] ?? null) === false, $k);
$k = kazaBilgisi($T);
check('Beta erişimli kişi uygun ve beta işaretli', ($k['eligible'] ?? null) === true && ($k['beta'] ?? null) === true, $k);
[, $r] = call('GET', '/features', null, $A);
check('Eski alanlar yerinde (geriye uyumlu)', isset($r['flags'], $r['premium'], $r['store'], $r['gold'], $r['insurance']) && ($r['flags']['crash_detection'] ?? null) === true, array_keys($r));
[, $r] = call('GET', '/me', null, $A);
check('/me rızalarında crash_detection null (sorulmamış)', is_array($r['consents'] ?? null) && array_key_exists('crash_detection', $r['consents']) && $r['consents']['crash_detection'] === null, $r['consents'] ?? $r);

echo "Erişim: rıza\n";
[$s, $r] = kaza($A);
check('Gold, rıza yok → 403 consent_required', $s === 403 && hata($r) === 'consent_required' && ($r['error']['details']['version'] ?? null) === $surum, $r);
[$s, $r] = riza($A, true, null);
check('Sürümsüz rıza kaydedilir ama etkin sayılmaz', $s === 200 && array_key_exists('crash_detection', $r['consents'] ?? []) && $r['consents']['crash_detection'] === null, $r);
[$s, $r] = kaza($A);
check('Eski sürüm rızayla → 403 consent_required', $s === 403 && hata($r) === 'consent_required', $r);
[$s, $r] = riza($A, true, $surum);
check('Güncel sürümle rıza verilir', $s === 200 && ($r['consents']['crash_detection'] ?? null) === true, $r);
$v = q("SELECT version, granted FROM consents WHERE user_id = ? AND type = 'crash_detection' ORDER BY id DESC LIMIT 1", [$aId])->fetch(PDO::FETCH_ASSOC);
check('Rıza kaydı sürümüyle tutulur', $v !== false && $v['version'] === $surum && (int) $v['granted'] === 1, $v);
$k = kazaBilgisi($A);
check('Rıza sonrası etkin', ($k['active'] ?? null) === true && ($k['consent'] ?? null) === true, $k);
foreach ([[$P, 'Pro'], [$N, 'Paketsiz'], [$T, 'Beta'], [$C, 'Clara']] as [$tok, $ad]) {
    [$s, $r] = riza($tok, true, $surum);
    check("$ad rıza verir", $s === 200 && ($r['consents']['crash_detection'] ?? null) === true, $r);
}

echo "Erişim: paket\n";
[$s, $r] = call('POST', '/crash-events', ['trigger' => 'no_response']);
check('Oturumsuz → 401', $s === 401, $r);
[$s, $r] = kaza($P);
check('Pro → 402 plan_required (gold)', $s === 402 && hata($r) === 'plan_required' && ($r['error']['details']['plan'] ?? null) === 'gold', $r);
[$s, $r] = kaza($N);
check('Paketsiz → 402 plan_required', $s === 402 && hata($r) === 'plan_required', $r);
check('Reddedilenlerde kayıt ve olay yok', kayitSayisi($pId) === 0 && kayitSayisi($nId) === 0 && olaySayisi($pId, 'crash_detected') === 0);

echo "Erişim: bayrak\n";
bayrak('crash_detection', 0);
[$s, $r] = kaza($A);
check('Bayrak kapalı → 403 feature_disabled', $s === 403 && hata($r) === 'feature_disabled', $r);
$k = kazaBilgisi($A);
check('Bayrak kapalıyken uygun ve etkin değil', ($k['eligible'] ?? null) === false && ($k['active'] ?? null) === false, $k);
bayrak('crash_detection', 1);
check('Bayrak kapalıyken kayıt yok', kayitSayisi($aId) === 0);

echo "Doğrulama\n";
[$s, $r] = kaza($A, ['trigger' => 'baska']);
check('Geçersiz trigger → 400', $s === 400, $r);
[$s, $r] = call('POST', '/crash-events', ['lat' => 41, 'lng' => 29], $A);
check('trigger zorunlu → 400', $s === 400, $r);
[$s, $r] = kaza($A, ['lat' => 95]);
check('Geçersiz enlem → 400', $s === 400, $r);
check('Hatalı isteklerde kayıt yok', kayitSayisi($aId) === 0);

echo "Kaza bildirimi (yanıt yok)\n";
$i = isaret();
[$s, $r] = kaza($A);
$kid = (int) ($r['id'] ?? 0);
check('Gold + rıza → 201', $s === 201 && $kid > 0 && ($r['duplicate'] ?? null) === false, $r);
$row = q('SELECT * FROM crash_events WHERE id = ?', [$kid])->fetch(PDO::FETCH_ASSOC);
check('Kayıt: tetik, konum, tepe g, hız, durum', $row !== false && $row['trigger'] === 'no_response' && (float) $row['lat'] === 41.0123
    && abs((float) $row['g_force'] - 5.2) < 0.01 && abs((float) $row['speed_kmh'] - 48.5) < 0.01 && $row['status'] === 'confirmed', $row);
check('Bütün çemberlere olay (Aile ve İş)', olaySayisi($aId, 'crash_detected', $aile) === 1 && olaySayisi($aId, 'crash_detected', $is) === 1);
$veri = json_decode((string) q("SELECT data FROM events WHERE actor_id = ? AND type = 'crash_detected' AND circle_id = ?", [$aId, $aile])->fetchColumn(), true);
check('Olay verisi: ad, konum, tetik', ($veri['name'] ?? null) === 'Ayşe' && ($veri['lat'] ?? null) === 41.0123 && ($veri['lng'] ?? null) === 29.0456 && ($veri['trigger'] ?? null) === 'no_response', $veri);
$pb = pushes($i, 'crash_detected', $bId, 2);
check('Burak iki çemberden bildirim aldı (TR, yanıt vermedi)', count($pb) === 2 && $pb[0]['title'] === '🚑 Ayşe kaza geçirmiş olabilir'
    && str_contains($pb[0]['body'], 'Yanıt vermedi') && ($pb[0]['data']['ref_id'] ?? null) === $kid, $pb);
$pc = pushes($i, 'crash_detected', $cId);
check('Clara bildirim aldı (EN)', count($pc) === 1 && $pc[0]['title'] === '🚑 Ayşe may have been in a crash' && str_contains($pc[0]['body'], "didn't respond"), $pc);
check('Ayşe kendine bildirim almadı', pushes($i, 'crash_detected', $aId, 0) === []);
[, $r] = call('GET', "/circles/$aile/events", null, $B, 'tr');
$e = array_values(array_filter($r['events'] ?? [], static fn ($x) => $x['type'] === 'crash_detected'))[0] ?? null;
check('Akışta "kaza geçirmiş olabilir" (kesin ifade yok)', $e !== null && $e['title'] === '🚑 Ayşe kaza geçirmiş olabilir' && $e['ref_id'] === $kid, $e);

echo "30 dakika tekrarı\n";
$i = isaret();
[$s, $r] = kaza($A, ['lat' => 41.02, 'lng' => 29.05, 'trigger' => 'user_help']);
check('30 dk içinde ikinci istek → 200 duplicate, aynı kayıt', $s === 200 && ($r['duplicate'] ?? null) === true && ($r['id'] ?? null) === $kid, $r);
$row = q('SELECT * FROM crash_events WHERE id = ?', [$kid])->fetch(PDO::FETCH_ASSOC);
check('Açık kayıt güncellendi (konum, tetik yardım)', (float) $row['lat'] === 41.02 && $row['trigger'] === 'user_help', $row);
check('Yeni kayıt ve olay yok', kayitSayisi($aId) === 1 && olaySayisi($aId, 'crash_detected') === 2);
check('Tekrarda bildirim yok', pushes($i, 'crash_detected', $bId, 0) === []);
q('UPDATE crash_events SET created_at = created_at - INTERVAL 31 MINUTE WHERE user_id = ?', [$aId]);
$i = isaret();
[$s, $r] = kaza($A, ['trigger' => 'user_help']);
$kid2 = (int) ($r['id'] ?? 0);
check('31 dk sonra yeni kayıt → 201', $s === 201 && $kid2 !== $kid && ($r['duplicate'] ?? null) === false, $r);
$pb = pushes($i, 'crash_detected', $bId, 2);
check('Yardım istedi metni (TR)', count($pb) === 2 && str_contains($pb[0]['body'], 'Yardım istedi') && !str_contains($pb[0]['body'], 'Yanıt vermedi'), $pb);
$pc = pushes($i, 'crash_detected', $cId);
check('Yardım istedi metni (EN)', count($pc) === 1 && str_contains($pc[0]['body'], 'asked for help'), $pc);

echo "Durum: yanıtlandı ve yanlış alarm\n";
[$s, $r] = call('POST', "/crash-events/$kid2/status", ['status' => 'false_alarm'], $B);
check('Başkasının kaydı → 404', $s === 404, $r);
[$s, $r] = call('POST', "/crash-events/$kid2/status", ['status' => 'iptal'], $A);
check('Geçersiz durum → 400', $s === 400, $r);
$i = isaret();
[$s, $r] = call('POST', "/crash-events/$kid/status", ['status' => 'responded'], $A);
check('responded → 200', $s === 200 && ($r['ok'] ?? null) === true, $r);
check('responded sessiz: olay ve bildirim yok', olaySayisi($aId, 'crash_cancelled') === 0 && pushes($i, 'crash_cancelled', $bId, 0) === []);
check('Durum kaydedildi', q('SELECT status FROM crash_events WHERE id = ?', [$kid])->fetchColumn() === 'responded');
$i = isaret();
[$s, $r] = call('POST', "/crash-events/$kid2/status", ['status' => 'false_alarm'], $A);
check('false_alarm → 200', $s === 200, $r);
check('crash_cancelled iki çembere', olaySayisi($aId, 'crash_cancelled', $aile) === 1 && olaySayisi($aId, 'crash_cancelled', $is) === 1);
$pb = pushes($i, 'crash_cancelled', $bId, 2);
check('Burak "iyi olduğunu bildirdi" aldı (TR)', count($pb) === 2 && str_contains($pb[0]['title'], 'Ayşe iyi olduğunu bildirdi') && ($pb[0]['data']['ref_id'] ?? null) === $kid2, $pb);
$pc = pushes($i, 'crash_cancelled', $cId);
check('Clara "says they\'re OK" aldı (EN)', count($pc) === 1 && str_contains($pc[0]['title'], "Ayşe says they're OK"), $pc);
$i = isaret();
[$s] = call('POST', "/crash-events/$kid2/status", ['status' => 'false_alarm'], $A);
check('İkinci false_alarm yeniden yaymaz', $s === 200 && olaySayisi($aId, 'crash_cancelled') === 2 && pushes($i, 'crash_cancelled', $bId, 0) === []);
// Yanlış alarm son durumdur: responded ↔ false_alarm döngüsüyle çembere sınırsız bildirim gönderilemez
$i = isaret();
[$s, $r] = call('POST', "/crash-events/$kid2/status", ['status' => 'responded'], $A);
check('false_alarm sonrası responded → 409', $s === 409 && hata($r) === 'crash_closed', $r);
check('Durum false_alarm kaldı', q('SELECT status FROM crash_events WHERE id = ?', [$kid2])->fetchColumn() === 'false_alarm');
[$s] = call('POST', "/crash-events/$kid2/status", ['status' => 'false_alarm'], $A);
check('responded denemesinden sonra false_alarm yeniden yaymaz', $s === 200 && olaySayisi($aId, 'crash_cancelled') === 2 && pushes($i, 'crash_cancelled', $bId, 0) === []);
// Durum başka bir yoldan geri dönmüş olsa da aynı kayıt için crash_cancelled ikinci kez gitmez
q("UPDATE crash_events SET status = 'responded' WHERE id = ?", [$kid2]);
$i = isaret();
[$s] = call('POST', "/crash-events/$kid2/status", ['status' => 'false_alarm'], $A);
check('Önceden crash_cancelled gitmiş kayıtta yeniden yayın yok', $s === 200 && olaySayisi($aId, 'crash_cancelled') === 2 && pushes($i, 'crash_cancelled', $bId, 0) === []);
// responded'dan false_alarm'a bir kez geçilir ve bir kez yayılır
$i = isaret();
[$s] = call('POST', "/crash-events/$kid/status", ['status' => 'false_alarm'], $A);
check('responded → false_alarm bir kez yayar', $s === 200 && olaySayisi($aId, 'crash_cancelled') === 4 && count(pushes($i, 'crash_cancelled', $bId, 2)) === 2);
$i = isaret();
[$s] = call('POST', "/crash-events/$kid/status", ['status' => 'responded'], $A);
[$s2] = call('POST', "/crash-events/$kid/status", ['status' => 'false_alarm'], $A);
check('Döngü yeniden yaymaz', $s === 409 && $s2 === 200 && olaySayisi($aId, 'crash_cancelled') === 4 && pushes($i, 'crash_cancelled', $bId, 0) === []);
$i = isaret();
[$s, $r] = kaza($A);
$kid3 = (int) ($r['id'] ?? 0);
check('Yanlış alarmdan sonra 30 dk içinde yeni kaza yeni kayıt açar', $s === 201 && $kid3 !== $kid2 && count(pushes($i, 'crash_detected', $bId, 2)) === 2, $r);

echo "Beta erişimi\n";
$i = isaret();
[$s, $r] = kaza($T);
check('Beta (paketsiz) + rıza → 201', $s === 201 && ($r['duplicate'] ?? null) === false, $r);
check('Beta kişinin çemberine bildirim', count(pushes($i, 'crash_detected', $nId)) === 1);
q('UPDATE users SET kaza_beta = 0 WHERE id = ?', [$tId]);
q('UPDATE crash_events SET created_at = created_at - INTERVAL 31 MINUTE WHERE user_id = ?', [$tId]);
[$s, $r] = kaza($T);
check('Beta kapatılınca → 402', $s === 402 && hata($r) === 'plan_required', $r);
q('UPDATE users SET kaza_beta = 1 WHERE id = ?', [$tId]);

echo "Saatte 5 sınırı\n";
q("DELETE FROM crash_events WHERE user_id = ?", [$tId]);
for ($n = 0; $n < 5; $n++) {
    q("INSERT INTO crash_events (user_id, status, `trigger`, detected_at, created_at) VALUES (?, 'false_alarm', 'no_response', UTC_TIMESTAMP(), UTC_TIMESTAMP() - INTERVAL ? MINUTE)", [$tId, 5 + $n * 10]);
}
$once = olaySayisi($tId, 'crash_detected');
[$s, $r] = kaza($T);
check('Son bir saatte 5 kayıttan sonra → 429', $s === 429 && hata($r) === 'rate_limited', $r);
check('429 sonrası kayıt ve olay yok', kayitSayisi($tId) === 5 && olaySayisi($tId, 'crash_detected') === $once);
q('UPDATE crash_events SET created_at = created_at - INTERVAL 1 HOUR WHERE user_id = ?', [$tId]);
[$s, $r] = kaza($T);
check('Saat dolunca yine gönderilebilir', $s === 201, $r);

echo "Dışa aktarma\n";
[$s, $r] = call('GET', '/me/export', null, $A);
$ke = $r['crash_events'] ?? null;
check('Dışa aktarımda kaza kayıtları', $s === 200 && is_array($ke) && count($ke) === 3, $ke);
$ilk = is_array($ke) ? ($ke[0] ?? []) : [];
check('Dışa aktarılan alanlar: zaman, konum, tepe g, hız, tetik, durum', isset($ilk['detected_at'], $ilk['status']) && array_key_exists('lat', $ilk)
    && array_key_exists('g_force', $ilk) && array_key_exists('speed_kmh', $ilk) && array_key_exists('trigger', $ilk), $ilk);
[, $r] = call('GET', '/me/export', null, $B);
check('Başkasının kaza kaydı dışa aktarılmaz', ($r['crash_events'] ?? null) === [], $r['crash_events'] ?? null);

echo "Saklama (90 gün)\n";
q('UPDATE crash_events SET created_at = UTC_TIMESTAMP() - INTERVAL 91 DAY, detected_at = UTC_TIMESTAMP() - INTERVAL 91 DAY WHERE id = ?', [$kid]);
q('UPDATE crash_events SET created_at = UTC_TIMESTAMP() - INTERVAL 89 DAY, detected_at = UTC_TIMESTAMP() - INTERVAL 89 DAY WHERE id = ?', [$kid2]);
$cikti = [];
exec(PHP_BINARY . ' ' . escapeshellarg(dirname(__DIR__) . '/cron/temizlik.php') . ' 2>&1', $cikti, $kodu);
check('Temizlik çalıştı', $kodu === 0 && str_contains(implode("\n", $cikti), 'kaza kayıtları'), $cikti);
check('90 günden eski kaza kaydı silindi', (int) q('SELECT COUNT(*) FROM crash_events WHERE id = ?', [$kid])->fetchColumn() === 0);
check('89 günlük kayıt kalır', (int) q('SELECT COUNT(*) FROM crash_events WHERE id = ?', [$kid2])->fetchColumn() === 1);

echo "Rızanın geri alınması\n";
[$s, $r] = riza($A, false, null);
check('Rıza geri alınır', $s === 200 && ($r['consents']['crash_detection'] ?? null) === false, $r);
check('Kişinin kaza kayıtları silindi', kayitSayisi($aId) === 0);
check('Akıştaki kaza olayları silindi', olaySayisi($aId, 'crash_detected') === 0 && olaySayisi($aId, 'crash_cancelled') === 0);
check('Başkasının kayıtları kalır', kayitSayisi($tId) > 0);
$k = kazaBilgisi($A);
check('Geri alınca etkin değil, rıza false', ($k['active'] ?? null) === false && ($k['consent'] ?? null) === false && ($k['eligible'] ?? null) === true, $k);
[$s, $r] = kaza($A);
check('Geri alınca → 403 consent_required', $s === 403 && hata($r) === 'consent_required', $r);
[, $r] = call('GET', '/me', null, $A);
check('/me rızalarında crash_detection false', ($r['consents']['crash_detection'] ?? null) === false, $r['consents'] ?? $r);
[$s, $r] = call('PUT', '/me/consents', [], $A);
check('Boş rıza isteği 400 ve crash_detection alanını anar', $s === 400 && str_contains((string) ($r['error']['message'] ?? ''), 'crash_detection'), $r);

bayrak('crash_detection', $eskiBayrak);

echo "\n$passed geçti, $failures başarısız\n";
exit($failures > 0 ? 1 : 0);
