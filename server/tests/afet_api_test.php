<?php
declare(strict_types=1);

// Afet modu uçtan uca testi. Çalışan bir sunucuya karşı koşar (AN_* ortam değişkenleri sunucuyla aynı olmalı:
// deprem işlemi cron/deprem.php --dosya=... ile bu süreçten çalıştırılır):
//   AN_APP_ENV=test php -S 127.0.0.1:8080 -t public tests/dev-router.php &
//   php tests/afet_api_test.php http://127.0.0.1:8080

$base = rtrim($argv[1] ?? 'http://127.0.0.1:8080', '/') . '/api/v1';
// Test ortamında sunucu ve cron gönderdikleri bildirimleri dosyaya yazar (Services/Push.php)
$pushFile = sys_get_temp_dir() . '/ailemnerede-test-push.jsonl';
@unlink($pushFile);
$tmp = sys_get_temp_dir() . '/ailemnerede-afet-test-' . getmypid();
@mkdir($tmp);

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
 * $from satırından sonraki, $filter'a uyan bildirimler. Bildirimler yanıttan sonra gönderildiği için en az
 * $min kayıt görünene kadar kısa süre beklenir ($min = 0: yalnızca kısa bir bekleme, "gitmedi" denetimi için).
 * @return list<array<string,mixed>>
 */
function pushes(int $from, callable $filter, int $min = 1): array
{
    global $pushFile;
    $out = [];
    for ($i = 0; $i < ($min === 0 ? 5 : 40); $i++) {
        clearstatcache();
        $rows = array_map(static fn ($l) => json_decode($l, true), is_file($pushFile) ? (file($pushFile, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: []) : []);
        $out = array_values(array_filter(array_slice($rows, $from), static fn ($r) => is_array($r) && $filter($r)));
        if ($min > 0 && count($out) >= $min) {
            break;
        }
        usleep(100_000);
    }
    return $out;
}

/** Türü $tur olan ve kullanıcıyı içeren bildirimler */
function pushTo(int $from, string $tur, int $uid, int $min = 1): array
{
    return pushes($from, static fn ($p) => ($p['data']['type'] ?? '') === $tur && in_array($uid, $p['users'] ?? [], true), $min);
}

function iso(int $offsetSeconds = 0): string
{
    return gmdate('Y-m-d\TH:i:s', time() + $offsetSeconds) . '.000Z';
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
function kayit(string $ad, string $eposta): array
{
    [$s, $r] = call('POST', '/auth/register', ['name' => $ad, 'email' => $eposta, 'password' => 'afet-sifre-1', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true], 'device' => device()]);
    check("$ad kaydı", $s === 201, $r);
    return [(string) ($r['token'] ?? ''), (int) ($r['user']['id'] ?? 0)];
}

/** Merkezden $km kuzeye */
function kuzey(array $merkez, float $km): array
{
    return [$merkez[0] + $km / 111.195, $merkez[1]];
}

function konum(string $token, array $nokta): void
{
    [$s, $r] = call('POST', '/locations', ['points' => [['lat' => $nokta[0], 'lng' => $nokta[1], 'accuracy' => 15, 'recorded_at' => iso(-30)]]], $token);
    check('Konum yüklendi', $s === 200 && ($r['accepted'] ?? 0) === 1, $r);
}

/** AFAD biçiminde olay */
function olay(string $id, float $m, array $nokta, int $oncesiSn, string $yer = 'Test Bölgesi (Deneme)'): array
{
    return [
        'rms' => '0.4', 'eventID' => $id, 'location' => $yer,
        'latitude' => (string) $nokta[0], 'longitude' => (string) $nokta[1], 'depth' => '7.2', 'type' => 'ML',
        'magnitude' => (string) $m, 'country' => 'Türkiye', 'province' => 'Deneme', 'district' => 'Test',
        'neighborhood' => null, 'date' => gmdate('Y-m-d\TH:i:s', time() - $oncesiSn), 'isEventUpdate' => false, 'lastUpdateDate' => null,
    ];
}

/** cron/deprem.php'yi fixture dosyasıyla çalıştırır. @return array{0:int,1:string} */
function cron(array $olaylar, string $ek = ''): array
{
    global $tmp;
    $dosya = $tmp . '/afad-' . bin2hex(random_bytes(4)) . '.json';
    file_put_contents($dosya, json_encode($olaylar, JSON_UNESCAPED_UNICODE));
    $cikti = [];
    exec(PHP_BINARY . ' ' . escapeshellarg(dirname(__DIR__) . '/cron/deprem.php') . ' --dosya=' . escapeshellarg($dosya) . " $ek 2>&1", $cikti, $kod);
    return [$kod, implode("\n", $cikti)];
}

/**
 * İstekleri aynı anda gönderir (sunucu birden çok işçiyle çalışmalı: PHP_CLI_SERVER_WORKERS).
 * @param list<array{0:string,1:string,2:?array,3:?string}> $istekler
 * @return list<array{0:int,1:array<string,mixed>}>
 */
function esZamanli(array $istekler): array
{
    global $base;
    $mh = curl_multi_init();
    $ch = [];
    foreach ($istekler as $i => [$method, $path, $body, $token]) {
        $c = curl_init($base . $path);
        $headers = ['Accept: application/json', 'Content-Type: application/json'];
        if ($token !== null) {
            $headers[] = 'Authorization: Bearer ' . $token;
        }
        curl_setopt_array($c, [
            CURLOPT_CUSTOMREQUEST => $method,
            CURLOPT_HTTPHEADER => $headers,
            CURLOPT_POSTFIELDS => json_encode($body ?? new stdClass()),
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_TIMEOUT => 20,
        ]);
        curl_multi_add_handle($mh, $c);
        $ch[$i] = $c;
    }
    do {
        $durum = curl_multi_exec($mh, $calisan);
        if ($calisan > 0) {
            curl_multi_select($mh, 0.1);
        }
    } while ($calisan > 0 && $durum === CURLM_OK);
    $out = [];
    foreach ($ch as $i => $c) {
        $raw = (string) curl_multi_getcontent($c);
        $out[$i] = [(int) curl_getinfo($c, CURLINFO_RESPONSE_CODE), $raw === '' ? [] : (json_decode($raw, true) ?? ['_raw' => $raw])];
        curl_multi_remove_handle($mh, $c);
        curl_close($c);
    }
    curl_multi_close($mh);
    return $out;
}

/** AFAD'ın son başarılı sorgu zamanı (cron/deprem.php --pencere bu değere göre süzer); null → silinir */
function sonSorgu(?string $v): void
{
    if ($v === null) {
        q("DELETE FROM system_state WHERE k = 'afad.son_sorgu'");
    } else {
        q("REPLACE INTO system_state (k, v, updated_at) VALUES ('afad.son_sorgu', ?, UTC_TIMESTAMP())", [$v]);
    }
}

/** Kayıtlı depremin olay saati, AFAD biçiminde */
function olaySaati(string $eventId): string
{
    return str_replace(' ', 'T', (string) q('SELECT occurred_at FROM earthquakes WHERE source_event_id = ?', [$eventId])->fetchColumn());
}

/** Bu çalıştırmanın çemberlerindeki etkin kontrolleri kapatır */
function hepsiniKapat(): void
{
    global $k1, $k2;
    q('UPDATE disaster_checks SET ended_at = UTC_TIMESTAMP() WHERE circle_id IN (?, ?) AND ended_at IS NULL', [$k1, $k2]);
}

/** @return array<string,mixed>|null */
function afet(int $cid, string $token): ?array
{
    [, $r] = call('GET', "/circles/$cid/disaster", null, $token);
    return $r['disaster'] ?? null;
}

/** @return array<string,mixed>|null */
function uye(?array $d, int $uid): ?array
{
    foreach ($d['members'] ?? [] as $m) {
        if ($m['user_id'] === $uid) {
            return $m;
        }
    }
    return null;
}

/** @return list<array<string,mixed>> bu depremden açılmış kontroller */
function kontroller(string $eventId): array
{
    global $k1, $k2;
    return q("SELECT c.* FROM disaster_checks c JOIN earthquakes e ON e.id = c.earthquake_id WHERE e.source_event_id = ? AND c.circle_id IN (?, ?) ORDER BY c.id", [$eventId, $k1, $k2])->fetchAll(PDO::FETCH_ASSOC);
}

/** Bildirim bu çalıştırmanın kullanıcılarından birine mi */
function bizim(array $p): bool
{
    global $aId, $bId, $cId, $dId, $eId;
    return array_intersect($p['users'] ?? [], [$aId, $bId, $cId, $dId, $eId]) !== [];
}

$eskiBayrak = q("SELECT flag_key, enabled FROM feature_flags WHERE flag_key IN ('afet_modu', 'toplanma_alanlari')")->fetchAll(PDO::FETCH_KEY_PAIR);
if (count($eskiBayrak) !== 2) {
    echo "afet_modu / toplanma_alanlari bayrakları yok: önce php database/migrate.php\n";
    exit(1);
}
bayrak('afet_modu', 0);
bayrak('toplanma_alanlari', 0);

// Önceki çalıştırmaların kullanıcıları etki alanına girmesin: son konumları silinir
q("DELETE ll FROM last_locations ll JOIN users u ON u.id = ll.user_id WHERE u.email LIKE 'afet-_+%@example.com'");

$run = bin2hex(random_bytes(3));
// Her çalıştırma farklı bir bölgede: önceki çalıştırmaların kullanıcıları etki alanına girmesin
$merkez = [38.6 + random_int(0, 900) / 1000, 36.5 + random_int(0, 5000) / 1000];

echo "Kurulum\n";
[$A, $aId] = kayit('Ayşe', "afet-a+$run@example.com");
[$B, $bId] = kayit('Burak', "afet-b+$run@example.com");
[$C, $cId] = kayit('Cem', "afet-c+$run@example.com");
[$D, $dId] = kayit('Deniz', "afet-d+$run@example.com");
[$E, $eId] = kayit('Elif', "afet-e+$run@example.com");
[$s, $r] = call('POST', '/circles', ['name' => 'Aile'], $A);
$k1 = (int) ($r['circle']['id'] ?? 0);
$kod1 = (string) ($r['circle']['invite']['code'] ?? '');
check('Bayrak kapalıyken çember detayında disaster null', $s === 201 && array_key_exists('disaster', $r) && $r['disaster'] === null, $r);
call('POST', '/circles/join', ['code' => $kod1], $B);
call('POST', '/circles/join', ['code' => $kod1], $C);
[$s, $r] = call('POST', '/circles', ['name' => 'İş'], $E);
$k2 = (int) ($r['circle']['id'] ?? 0);
[$s] = call('POST', '/circles/join', ['code' => (string) ($r['circle']['invite']['code'] ?? '')], $B);
check('Burak iki çemberde (Aile ve İş)', $s === 201 && $k1 > 0 && $k2 > 0);
[$s, $r] = call('PUT', "/circles/$k2/sharing", ['enabled' => false], $E);
check('Elif İş çemberinde konum paylaşımını kapattı', $s === 200 && $r['sharing_enabled'] === false, $r);
konum($A, kuzey($merkez, 10));
konum($B, kuzey($merkez, 20));
konum($C, kuzey($merkez, 100));
konum($E, kuzey($merkez, 30));
konum($D, kuzey($merkez, 5));

echo "Bayrak kapalı\n";
[$s, $r] = call('POST', "/circles/$k1/disaster", [], $A);
check('Elle başlatma 403 feature_disabled', $s === 403 && ($r['error']['code'] ?? '') === 'feature_disabled', $r);
[$s, $r] = call('GET', "/circles/$k1/disaster", null, $A);
check('GET disaster null', $s === 200 && array_key_exists('disaster', $r) && $r['disaster'] === null, $r);
[$s, $r] = call('GET', '/earthquakes', null, $A);
check('Son depremler 403', $s === 403, $r);
[$s, $r] = call('GET', "/circles/$k1/meeting-points", null, $A);
check('Buluşma noktaları 403', $s === 403, $r);
[$s, $r] = call('GET', '/assembly-areas?lat=38.4189&lng=27.1287', null, $A);
check('Toplanma alanları bayrağı kapalı: boş liste, kapsam yok', $s === 200 && $r === ['areas' => [], 'coverage' => false], $r);
$m = isaret();
[$kod, $cikti] = cron([olay("t$run-0", 5.0, $merkez, 120)]);
check('Bayrak kapalıyken deprem kaydedilir', $kod === 0 && (int) q("SELECT COUNT(*) FROM earthquakes WHERE source_event_id = ?", ["t$run-0"])->fetchColumn() === 1, $cikti);
check('Bayrak kapalıyken kontrol açılmaz, bildirim gitmez', kontroller("t$run-0") === [] && pushes($m, static fn ($p) => bizim($p) && str_starts_with((string) ($p['data']['type'] ?? ''), 'afet_'), 0) === []);

bayrak('afet_modu', 1);

echo "Elle başlatma (deneme)\n";
[$s, $r] = call('POST', "/circles/$k1/disaster", [], $D);
check('Üye olmayan başlatamaz (404)', $s === 404, $r);
[$s, $r] = call('POST', "/circles/$k1/disaster", ['test' => 'evet'], $A);
check("'test' true/false olmalı (400)", $s === 400, $r);
$m = isaret();
[$s, $r] = call('POST', "/circles/$k1/disaster", ['test' => true], $A);
$d = $r['disaster'] ?? [];
$deneme = (int) ($d['id'] ?? 0);
check('Deneme başlatma 201', $s === 201 && $deneme > 0 && $d['trigger'] === 'manual' && $d['is_test'] === true && $d['started_by'] === $aId && $d['earthquake'] === null, $r);
check('Herkese soruldu (başlatan dahil)', ($d['counts'] ?? null) === ['asked' => 3, 'safe' => 0, 'help' => 0, 'pending' => 3] && (uye($d, $aId)['asked'] ?? false) === true, $d);
$p = pushTo($m, 'afet_basladi', $bId);
check('afet_basladi başlatan dışındakilere, "Deneme: " önekiyle, acil kanal', count($p) === 1 && in_array($cId, $p[0]['users'], true) && !in_array($aId, $p[0]['users'], true)
    && $p[0]['title'] === "Deneme: Ayşe ailene 'İyi misin?' diye soruyor" && ($p[0]['data']['circle_id'] ?? 0) === $k1 && ($p[0]['data']['ref_id'] ?? 0) === $deneme, $p);
[$s, $r] = call('POST', "/circles/$k1/disaster", ['test' => true], $B);
check('Etkin kontrol varken başlatma aynı kontrolü 200 ile döndürür', $s === 200 && ($r['disaster']['id'] ?? 0) === $deneme, $r);
[$s, $r] = call('GET', "/circles/$k1", null, $C);
check('GET /circles/{id} disaster alanı', $s === 200 && ($r['disaster']['id'] ?? 0) === $deneme && ($r['disaster']['is_test'] ?? null) === true, $r['disaster'] ?? $r);
[$s, $r] = call('GET', "/circles/$k1/disaster", null, $D);
check('Üye olmayan göremez (404)', $s === 404, $r);

echo "Yanıt\n";
[$s, $r] = call('POST', "/disaster/$deneme/respond", ['status' => 'iyi'], $B);
check('Geçersiz durum 400', $s === 400, $r);
[$s, $r] = call('POST', "/disaster/$deneme/respond", ['status' => 'safe', 'note' => str_repeat('a', 141)], $B);
check('141 karakterlik not 400', $s === 400 && ($r['error']['details']['field'] ?? '') === 'note', $r);
[$s, $r] = call('POST', "/disaster/$deneme/respond", ['status' => 'safe', 'lat' => 38.5], $B);
check('lng olmadan lat 400', $s === 400, $r);
[$s, $r] = call('POST', "/disaster/$deneme/respond", ['status' => 'safe'], $D);
check('Üye olmayan yanıtlayamaz (404)', $s === 404, $r);
$m = isaret();
[$s, $r] = call('POST', "/disaster/$deneme/respond", ['status' => 'safe', 'note' => str_repeat('ş', 140)], $B);
check('140 karakterlik notla "iyiyim" 200', $s === 200 && (uye($r['disaster'] ?? null, $bId)['status'] ?? '') === 'safe' && mb_strlen((string) uye($r['disaster'] ?? null, $bId)['note']) === 140 && ($r['disaster']['counts']['safe'] ?? 0) === 1, $r);
$p = pushTo($m, 'afet_iyi', $aId);
check('afet_iyi: deneme önekli, notsuz, Burak hariç', count($p) === 1 && $p[0]['title'] === 'Deneme: ✅ Burak iyi olduğunu bildirdi' && !in_array($bId, $p[0]['users'], true) && !str_contains(json_encode($p[0], JSON_UNESCAPED_UNICODE), 'şşş'), $p);
$m = isaret();
[$s, $r] = call('POST', "/disaster/$deneme/respond", ['status' => 'safe', 'note' => 'yine iyiyim'], $B);
check('Aynı durumla not güncellenir, yeniden bildirim gitmez', $s === 200 && uye($r['disaster'] ?? null, $bId)['note'] === 'yine iyiyim' && pushTo($m, 'afet_iyi', $aId, 0) === [], $r);
$m = isaret();
[$s, $r] = call('POST', "/disaster/$deneme/respond", ['status' => 'help', 'note' => 'ilacım bitti', 'lat' => 38.7, 'lng' => 37.1, 'accuracy' => 12], $C);
check('"Yardım lazım" konumla 200', $s === 200 && (uye($r['disaster'] ?? null, $cId)['location']['lat'] ?? null) === 38.7 && ($r['disaster']['counts'] ?? null) === ['asked' => 3, 'safe' => 1, 'help' => 1, 'pending' => 1], $r);
$p = pushTo($m, 'afet_yardim', $aId);
check('afet_yardim acil kanalda, not bildirimde yok', count($p) === 1 && $p[0]['title'] === 'Deneme: 🆘 Cem yardım istiyor' && !str_contains(json_encode($p[0], JSON_UNESCAPED_UNICODE), 'ilacım'), $p);
[, $r] = call('GET', "/circles/$k1/disaster", null, $A);
check('Not çemberde görünür, konum paylaşım açıkken görünür', (uye($r['disaster'] ?? null, $cId)['note'] ?? '') === 'ilacım bitti' && uye($r['disaster'] ?? null, $cId)['location'] !== null, $r);
call('PUT', "/circles/$k1/sharing", ['enabled' => false], $C);
[, $r] = call('GET', "/circles/$k1/disaster", null, $A);
check('Paylaşımı kapatan üyenin yanıt konumu başkalarına gizli', uye($r['disaster'] ?? null, $cId)['location'] === null && uye($r['disaster'] ?? null, $cId)['status'] === 'help', uye($r['disaster'] ?? null, $cId));
[, $r] = call('GET', "/circles/$k1/disaster", null, $C);
check('Kişi kendi yanıt konumunu görür', uye($r['disaster'] ?? null, $cId)['location'] !== null);
call('PUT', "/circles/$k1/sharing", ['enabled' => true], $C);
$m = isaret();
[$s, $r] = call('POST', "/disaster/$deneme/respond", ['status' => 'safe'], $C);
check('help → safe geçişi bildirilir', $s === 200 && count(pushTo($m, 'afet_iyi', $aId)) === 1 && uye($r['disaster'] ?? null, $cId)['note'] === null, $r);
[$s, $r] = call('GET', "/circles/$k1/events", null, $A);
$turler = array_column($r['events'] ?? [], 'type');
$basladi = array_values(array_filter($r['events'] ?? [], static fn ($e) => $e['type'] === 'afet_basladi'))[0] ?? [];
check('Akışta afet olayları, deneme önekiyle', in_array('afet_basladi', $turler, true) && in_array('afet_iyi', $turler, true) && in_array('afet_yardim', $turler, true)
    && ($basladi['title'] ?? '') === "Deneme: Ayşe ailene 'İyi misin?' diye soruyor", $r);
[, $r] = call('GET', "/circles/$k1/events", null, $A, 'en');
$basladi = array_values(array_filter($r['events'] ?? [], static fn ($e) => $e['type'] === 'afet_basladi'))[0] ?? [];
check('Akış İngilizce', ($basladi['title'] ?? '') === 'Test: Ayşe is asking your family "Are you OK?"', $basladi);
// Accept-Language kayıtlı dili de değiştirir: Ayşe'nin bildirimleri yeniden Türkçe olsun
call('GET', '/me', null, $A, 'tr');

echo "Afet modu ücretli pakete bağlanamaz\n";
$eskiPremium = (int) q("SELECT premium_only FROM feature_flags WHERE flag_key = 'afet_modu'")->fetchColumn();
// Yönetim panelinden yanlışlıkla "yalnızca Pro" işaretlenmiş olsa da
q("UPDATE feature_flags SET premium_only = 1 WHERE flag_key = 'afet_modu'");
[$s, $r] = call('POST', "/disaster/$deneme/respond", ['status' => 'safe'], $A);
check('Ücretsiz kullanıcı yanıt verebilir (200)', $s === 200 && (uye($r['disaster'] ?? null, $aId)['status'] ?? '') === 'safe', $r);
[$s, $r] = call('GET', '/earthquakes', null, $A);
check('Ücretsiz kullanıcı son depremleri görür', $s === 200, $r);
[$s, $r] = call('GET', "/circles/$k1/meeting-points", null, $A);
check('Ücretsiz kullanıcı buluşma noktalarını görür', $s === 200, $r);
q("UPDATE feature_flags SET premium_only = ? WHERE flag_key = 'afet_modu'", [$eskiPremium]);

echo "Gerçek başlatma ve bitirme\n";
$m = isaret();
[$s, $r] = call('POST', "/circles/$k1/disaster", ['test' => false], $C);
$elle = (int) ($r['disaster']['id'] ?? 0);
check('Deneme etkinken gerçek başlatma denemeyi kapatır, yenisini açar (201)', $s === 201 && $elle !== $deneme && $r['disaster']['is_test'] === false && $r['disaster']['started_by'] === $cId
    && q('SELECT ended_at IS NOT NULL FROM disaster_checks WHERE id = ?', [$deneme])->fetchColumn() == 1, $r);
$p = pushTo($m, 'afet_basladi', $aId);
check('Gerçek başlatmada önek yok', count($p) === 1 && $p[0]['title'] === "Cem ailene 'İyi misin?' diye soruyor", $p);
[$s, $r] = call('POST', "/disaster/$elle/end", null, $D);
check('Üye olmayan bitiremez (404)', $s === 404, $r);
$m = isaret();
[$s, $r] = call('POST', "/disaster/$elle/end", null, $B);
check('Herhangi bir üye bitirir', $s === 200 && ($r['disaster']['ended_at'] ?? null) !== null && ($r['disaster']['ended_by'] ?? 0) === $bId, $r);
check('Bitirmede bildirim gitmez', pushes($m, static fn ($p) => ($p['data']['type'] ?? '') === 'afet_bitti', 0) === []);
[$s, $r] = call('GET', "/circles/$k1", null, $A);
check('Bitince çember detayında disaster null', $s === 200 && $r['disaster'] === null, $r['disaster'] ?? $r);
[$s, $r] = call('POST', "/disaster/$elle/respond", ['status' => 'safe'], $A);
check('Bitmiş kontrole yanıt 409', $s === 409 && ($r['error']['code'] ?? '') === 'disaster_ended', $r);
[$s, $r] = call('POST', "/disaster/$elle/end", null, $A);
check('İkinci bitirme aynı kaydı döndürür', $s === 200 && ($r['disaster']['ended_by'] ?? 0) === $bId, $r);
[$s, $r] = call('GET', "/circles/$k1/events", null, $A);
check('Akışta afet_bitti', in_array('afet_bitti', array_column($r['events'] ?? [], 'type'), true), $r);

echo "Elle başlatma: üç üye aynı anda basar\n";
$m = isaret();
$yanitlar = esZamanli([
    ['POST', "/circles/$k1/disaster", ['test' => false], $A],
    ['POST', "/circles/$k1/disaster", ['test' => false], $B],
    ['POST', "/circles/$k1/disaster", ['test' => false], $C],
]);
$kodlar = array_column($yanitlar, 0);
sort($kodlar);
$idler = array_values(array_unique(array_map(static fn ($y) => (int) ($y[1]['disaster']['id'] ?? 0), $yanitlar)));
$etkinSayisi = (int) q('SELECT COUNT(*) FROM disaster_checks WHERE circle_id = ? AND ended_at IS NULL', [$k1])->fetchColumn();
check('Tek kontrol açılır (bir 201, iki 200), herkes aynı kontrolü alır', $kodlar === [200, 200, 201] && count($idler) === 1 && $idler[0] > 0 && $etkinSayisi === 1, [$kodlar, $idler, $etkinSayisi]);
$p = pushes($m, static fn ($p) => ($p['data']['type'] ?? '') === 'afet_basladi' && ($p['data']['circle_id'] ?? 0) === $k1, 2);
check('afet_basladi bir kez gider', count($p) === 1, $p);
hepsiniKapat();

echo "Buluşma noktaları\n";
[$s, $r] = call('GET', "/circles/$k1/meeting-points", null, $A);
check('Boş liste', $s === 200 && $r === ['meeting_points' => []], $r);
[$s, $r] = call('POST', "/circles/$k1/meeting-points", ['name' => 'Park', 'lat' => 95, 'lng' => 27], $A);
check('Geçersiz enlem 400', $s === 400, $r);
[$s, $r] = call('POST', "/circles/$k1/meeting-points", ['name' => str_repeat('x', 61), 'lat' => 38.4, 'lng' => 27.1], $A);
check('61 karakterlik ad 400', $s === 400, $r);
[$s, $r] = call('POST', "/circles/$k1/meeting-points", ['name' => 'Park', 'lat' => 38.4], $A);
check('lng eksik 400', $s === 400, $r);
[$s, $r] = call('POST', "/circles/$k1/meeting-points", ['name' => 'Okul bahçesi', 'lat' => 38.41, 'lng' => 27.12, 'note' => 'Ana kapının önü'], $B);
$mp = (int) ($r['meeting_point']['id'] ?? 0);
check('Ekleme 201', $s === 201 && $mp > 0 && $r['meeting_point']['note'] === 'Ana kapının önü' && $r['meeting_point']['created_by'] === $bId && $r['meeting_point']['circle_id'] === $k1, $r);
[$s, $r] = call('POST', "/circles/$k1/meeting-points", ['name' => 'Park', 'lat' => 38.42, 'lng' => 27.13], $A);
$mp2 = (int) ($r['meeting_point']['id'] ?? 0);
[$s, $r] = call('POST', "/circles/$k1/meeting-points", ['name' => 'Cami avlusu', 'lat' => 38.43, 'lng' => 27.14], $C);
check('Üçüncü nokta 201', $s === 201, $r);
[$s, $r] = call('POST', "/circles/$k1/meeting-points", ['name' => 'Dördüncü', 'lat' => 38.44, 'lng' => 27.15], $A);
check('Dördüncü nokta 409', $s === 409 && ($r['error']['code'] ?? '') === 'too_many_meeting_points', $r);
[$s, $r] = call('POST', "/circles/$k1/meeting-points", ['name' => 'Yabancı', 'lat' => 38.44, 'lng' => 27.15], $D);
check('Üye olmayan ekleyemez (404)', $s === 404, $r);
[$s, $r] = call('PATCH', "/meeting-points/$mp", ['name' => 'Okulun arka bahçesi', 'note' => null], $C);
check('Düzenleme (başka üye) 200, not silinir', $s === 200 && $r['meeting_point']['name'] === 'Okulun arka bahçesi' && $r['meeting_point']['note'] === null && $r['meeting_point']['lat'] === 38.41, $r);
[$s, $r] = call('PATCH', "/meeting-points/$mp", ['lat' => 38.5], $A);
check('lat tek başına 400', $s === 400, $r);
[$s, $r] = call('PATCH', "/meeting-points/$mp", ['name' => 'X'], $D);
check('Üye olmayan düzenleyemez (404)', $s === 404, $r);
[$s] = call('DELETE', "/meeting-points/$mp2", null, $D);
check('Üye olmayan silemez (404)', $s === 404);
[$s] = call('DELETE', "/meeting-points/$mp2", null, $A);
[, $r] = call('GET', "/circles/$k1/meeting-points", null, $C);
check('Silme 204, listede 2 nokta', $s === 204 && count($r['meeting_points'] ?? []) === 2, $r);
[$s, $r] = call('GET', "/circles/$k1/meeting-points", null, $D);
check('Üye olmayan listeleyemez (404)', $s === 404, $r);

echo "Toplanma alanları\n";
$cikti = [];
exec(PHP_BINARY . ' ' . escapeshellarg(dirname(__DIR__) . '/cron/toplanma_aktar.php') . ' izmir --dosya=' . escapeshellarg(__DIR__ . '/fixtures/izmir_ornek.csv') . ' 2>&1', $cikti, $kod);
check('İçe aktarma (fixture)', $kod === 0 && str_contains(implode("\n", $cikti), 'izmir: 5 alan yazıldı'), $cikti);
$cikti = [];
exec(PHP_BINARY . ' ' . escapeshellarg(dirname(__DIR__) . '/cron/toplanma_aktar.php') . ' yok 2>&1', $cikti, $kod);
check('Bilinmeyen kaynak hata verir', $kod === 1, $cikti);
[$s, $r] = call('GET', '/assembly-areas?lat=38.4189&lng=27.1287', null, $A);
check('Bayrak kapalıyken veri olsa da boş', $s === 200 && $r === ['areas' => [], 'coverage' => false], $r);
bayrak('toplanma_alanlari', 1);
[$s, $r] = call('GET', '/assembly-areas?lat=38.4189&lng=27.1287&limit=2', null, $A);
$a = $r['areas'] ?? [];
check('En yakın 2 alan, mesafeye göre', $s === 200 && $r['coverage'] === true && count($a) === 2 && $a[0]['distance_m'] <= $a[1]['distance_m'] && $a[0]['distance_m'] < 50
    && $a[0]['name'] === '2 NO LU AFET VE ACİL DURUM TOPLANMA ALANI', $r);
check('Alan alanları ve atıf', isset($a[0]['id'], $a[0]['address'], $a[0]['district'], $a[0]['province'], $a[0]['lat'], $a[0]['lng']) && $a[0]['source'] === 'izmir' && $a[0]['license'] === 'CC BY 4.0'
    && $a[0]['attribution'] === 'Kaynak: İzmir Büyükşehir Belediyesi Açık Veri Portalı (CC BY 4.0)', $a[0] ?? null);
[$s, $r] = call('GET', '/assembly-areas?lat=38.4189&lng=27.1287', null, $A);
check('Varsayılan en fazla 3 (10 km içinde)', $s === 200 && count($r['areas']) === 3, $r);
[$s, $r] = call('GET', '/assembly-areas?lat=39.93&lng=32.85', null, $A);
check('Kapsam dışı (10 km içinde kayıt yok)', $s === 200 && $r === ['areas' => [], 'coverage' => false], $r);
[$s, $r] = call('GET', '/assembly-areas?lat=38.4&lng=27.1&limit=11', null, $A);
check('limit 11 → 400', $s === 400, $r);
[$s, $r] = call('GET', '/assembly-areas?lng=27.1', null, $A);
check('lat eksik → 400', $s === 400, $r);
[$s, $r] = call('GET', '/assembly-areas?lat=38.4&lng=27.1');
check('Oturumsuz 401', $s === 401, $r);
bayrak('toplanma_alanlari', (int) $eskiBayrak['toplanma_alanlari']);

echo "Depremler: 30 dakika kuralı ve deneme modu\n";
$m = isaret();
[$kod, $cikti] = cron([olay("t$run-eski", 6.0, $merkez, 45 * 60)]);
check('45 dakika önceki deprem kaydedilir ama kontrol açılmaz', $kod === 0 && kontroller("t$run-eski") === [] && afet($k1, $A) === null
    && pushes($m, static fn ($p) => bizim($p) && str_starts_with((string) ($p['data']['type'] ?? ''), 'afet_'), 0) === [], $cikti);
$q1 = olay("t$run-1", 4.6, $merkez, 180, 'Deneme (Test)');
[$kod, $cikti] = cron([$q1], '--deneme');
check('--deneme ne yapacağını basar, hiçbir şey yazmaz', $kod === 0 && str_contains($cikti, '[deneme]') && str_contains($cikti, 'acilan') && str_contains($cikti, (string) $k1)
    && (int) q('SELECT COUNT(*) FROM earthquakes WHERE source_event_id = ?', ["t$run-1"])->fetchColumn() === 0 && afet($k1, $A) === null, $cikti);

echo "Depremler: etki alanı ve hedefleme (M4,6 → 50 km)\n";
$m = isaret();
[$kod, $cikti] = cron([$q1]);
$d1 = afet($k1, $A);
$d2 = afet($k2, $B);
check('Cron başarılı', $kod === 0, $cikti);
check('Aile çemberinde kontrol açıldı (deprem, 50 km, atıf)', ($d1['trigger'] ?? '') === 'earthquake' && ($d1['earthquake']['event_id'] ?? '') === "t$run-1" && ($d1['earthquake']['radius_km'] ?? 0) === 50
    && ($d1['earthquake']['attribution'] ?? '') === 'AFAD Deprem Dairesi Başkanlığı' && ($d1['earthquake']['magnitude'] ?? 0) === 4.6 && ($d1['is_test'] ?? true) === false, $d1);
check('Etki alanındakilere soruldu (Ayşe 10 km, Burak 20 km), dışındakine sorulmadı (Cem 100 km)', (uye($d1, $aId)['asked'] ?? false) === true && (uye($d1, $bId)['asked'] ?? false) === true
    && (uye($d1, $cId)['asked'] ?? true) === false && ($d1['counts'] ?? null) === ['asked' => 2, 'safe' => 0, 'help' => 0, 'pending' => 2], $d1);
check('Mesafe: paylaşan üyelerde km', abs((float) (uye($d1, $aId)['distance_km'] ?? 0) - 10.0) < 0.3 && abs((float) (uye($d1, $cId)['distance_km'] ?? 0) - 100.0) < 0.5, $d1['members'] ?? null);
check('İş çemberinde kontrol: Burak soruldu, paylaşımı kapalı Elif sorulmadı', (uye($d2, $bId)['asked'] ?? false) === true && (uye($d2, $eId)['asked'] ?? true) === false, $d2);
check('Paylaşımı kapalı üyenin mesafesi başkalarına gizli', array_key_exists('distance_km', uye($d2, $eId) ?? []) && uye($d2, $eId)['distance_km'] === null, uye($d2, $eId));
check('Kişi kendi mesafesini görür', abs((float) (uye(afet($k2, $E), $eId)['distance_km'] ?? 0) - 30.0) < 0.3);
$soruA = pushTo($m, 'afet_soru', $aId);
$soruB = pushTo($m, 'afet_soru', $bId);
check('afet_soru Ayşe\'ye bir kez, acil kanal ve metin', count($soruA) === 1 && $soruA[0]['title'] === 'İyi misin?'
    && $soruA[0]['body'] === 'Yakınında 4,6 büyüklüğünde deprem oldu (AFAD). Ailene durumunu bildir.', $soruA);
check('Kişi başı tek bildirim: iki çemberdeki Burak\'a bir kez', count($soruB) === 1, $soruB);
check('Etki alanı dışındaki ve paylaşımı kapalı üyeye soru gitmez', pushTo($m, 'afet_soru', $cId, 0) === [] && pushTo($m, 'afet_soru', $eId, 0) === []);
$durumC = pushTo($m, 'afet_durum', $cId);
check('Diğer üyelere çember başına afet_durum', count($durumC) === 1 && $durumC[0]['title'] === 'Deneme (Test) 4,6 deprem' && $durumC[0]['body'] === 'Ailenden 2 kişi etki alanında. Durumlarını gör.'
    && count(pushTo($m, 'afet_durum', $eId)) === 1 && pushTo($m, 'afet_durum', $aId, 0) === [] && pushTo($m, 'afet_durum', $bId, 0) === [], $durumC);
check('Etki alanındaki çember dışı kişiye (Deniz) bir şey gitmez', pushes($m, static fn ($p) => in_array($dId, $p['users'] ?? [], true), 0) === []);
[$s, $r] = call('POST', "/circles/$k1/disaster", ['test' => true], $C);
check('Deprem kontrolü etkinken elle başlatma onu döndürür (200)', $s === 200 && ($r['disaster']['id'] ?? 0) === ($d1['id'] ?? -1), $r);
$m = isaret();
[$kod] = cron([$q1]);
check('Aynı olay yeniden gelince bir şey yapılmaz', $kod === 0 && count(kontroller("t$run-1")) === 2 && pushes($m, static fn ($p) => bizim($p) && str_starts_with((string) ($p['data']['type'] ?? ''), 'afet_'), 0) === []);

echo "Yanıt aynı depremin diğer çemberlerine de yazılır\n";
$m = isaret();
[$s, $r] = call('POST', '/disaster/' . ($d1['id'] ?? 0) . '/respond', ['status' => 'safe'], $B);
check('Burak Aile çemberinde iyi', $s === 200 && (uye($r['disaster'] ?? null, $bId)['status'] ?? '') === 'safe', $r);
check('İş çemberinde de iyi görünür', (uye(afet($k2, $E), $bId)['status'] ?? '') === 'safe');
check('Her çembere afet_iyi, kişi başı bir kez', count(pushTo($m, 'afet_iyi', $aId)) === 1 && count(pushTo($m, 'afet_iyi', $eId)) === 1 && count(pushTo($m, 'afet_iyi', $cId)) === 1
    && pushTo($m, 'afet_iyi', $bId, 0) === []);
[$s, $r] = call('POST', '/disaster/' . ($d1['id'] ?? 0) . '/respond', ['status' => 'safe'], $C);
check('Etki alanı dışındaki (sorulmamış) Cem de yanıt verebilir', $s === 200 && (uye($r['disaster'] ?? null, $cId)['status'] ?? '') === 'safe' && (uye($r['disaster'] ?? null, $cId)['asked'] ?? true) === false, $r);
check('Sayaçlar yalnızca sorulanları sayar (asked = safe + help + pending)', ($r['disaster']['counts'] ?? null) === ['asked' => 2, 'safe' => 1, 'help' => 0, 'pending' => 1], $r['disaster']['counts'] ?? $r);

echo "Artçı kuralı\n";
$m = isaret();
[$kod, $cikti] = cron([olay("t$run-2", 4.5, $merkez, 60)]);
check('Küçük artçı yeni kontrol açmaz, soru gitmez', $kod === 0 && kontroller("t$run-2") === [] && (afet($k1, $A)['id'] ?? 0) === ($d1['id'] ?? -1)
    && pushes($m, static fn ($p) => bizim($p) && ($p['data']['type'] ?? '') === 'afet_soru', 0) === [], $cikti);
[$kod, $cikti] = cron([olay("t$run-2b", 4.6, $merkez, 50)]);
check('Eşit büyüklükte deprem de dokunmaz', $kod === 0 && kontroller("t$run-2b") === [] && (afet($k1, $A)['id'] ?? 0) === ($d1['id'] ?? -1), $cikti);
$m = isaret();
$q3 = olay("t$run-3", 5.1, $merkez, 30, 'Deneme (Test)');
[$kod, $cikti] = cron([$q3]);
$d1b = afet($k1, $A);
check('Daha büyük deprem eskisini kapatıp yenisini açar (80 km)', $kod === 0 && ($d1b['earthquake']['event_id'] ?? '') === "t$run-3" && ($d1b['earthquake']['radius_km'] ?? 0) === 80
    && q('SELECT ended_at IS NOT NULL FROM disaster_checks WHERE id = ?', [$d1['id'] ?? 0])->fetchColumn() == 1 && ($d1b['counts']['safe'] ?? -1) === 0, $d1b);
check('Yeni depremde yeniden soruldu, kişi başı bir kez', count(pushTo($m, 'afet_soru', $aId)) === 1 && count(pushTo($m, 'afet_soru', $bId)) === 1 && pushTo($m, 'afet_soru', $cId, 0) === []);

echo "AFAD düzeltmesi\n";
$m = isaret();
$q3['magnitude'] = '4.2';
$q3['isEventUpdate'] = true;
$q3['lastUpdateDate'] = gmdate('Y-m-d\TH:i:s');
[$kod, $cikti] = cron([$q3]);
check('Büyüklük eşiğin altına düşünce kontroller kapanır', $kod === 0 && afet($k1, $A) === null && afet($k2, $B) === null
    && (float) q('SELECT magnitude FROM earthquakes WHERE source_event_id = ?', ["t$run-3"])->fetchColumn() === 4.2, $cikti);
$duz = pushes($m, static fn ($p) => bizim($p) && ($p['data']['type'] ?? '') === 'afet_duzeltme', 1);
$duzAlicilar = array_values(array_intersect(array_merge(...array_map(static fn ($p) => $p['users'], $duz ?: [['users' => []]])), [$aId, $bId, $cId, $dId, $eId]));
sort($duzAlicilar);
$beklenen = [$aId, $bId, $cId, $eId];
sort($beklenen);
check('afet_duzeltme tüm üyelere, kişi başı bir kez', $duzAlicilar === $beklenen && ($duz[0]['body'] ?? '') === 'AFAD depremin büyüklüğünü 4,2 olarak güncelledi. Afet modu kapatıldı.', $duz);

echo "Yarıçap büyüyünce yeni etki alanına girenlere sorulur\n";
$q4 = olay("t$run-4", 4.6, $merkez, 20);
[$kod] = cron([$q4]);
$d4 = afet($k1, $A);
check('M4,6: Cem (100 km) sorulmadı', $kod === 0 && (uye($d4, $cId)['asked'] ?? true) === false && ($d4['earthquake']['radius_km'] ?? 0) === 50, $d4);
$m = isaret();
$q4['magnitude'] = '5.6';
$q4['isEventUpdate'] = true;
[$kod, $cikti] = cron([$q4]);
$d4b = afet($k1, $A);
check('M5,6\'ya güncellendi: aynı kontrol, 120 km, Cem soruldu', $kod === 0 && ($d4b['id'] ?? 0) === ($d4['id'] ?? -1) && ($d4b['earthquake']['radius_km'] ?? 0) === 120
    && (uye($d4b, $cId)['asked'] ?? false) === true && ($d4b['counts']['asked'] ?? 0) === 3, [$cikti, $d4b]);
check('Yalnızca yeni girene soru gider (önce sorulanlara yeniden gitmez)', count(pushTo($m, 'afet_soru', $cId)) === 1 && pushTo($m, 'afet_soru', $aId, 0) === [] && pushTo($m, 'afet_soru', $bId, 0) === []);
$cikti = [];
exec(PHP_BINARY . ' ' . escapeshellarg(dirname(__DIR__) . '/cron/deprem.php') . ' --olay=' . escapeshellarg("t$run-4") . ' --deneme 2>&1', $cikti, $kod);
check('--olay ile kayıtlı olay yeniden işlenebilir (deneme)', $kod === 0 && str_contains(implode("\n", $cikti), "t$run-4"), $cikti);
$cikti = [];
exec(PHP_BINARY . ' ' . escapeshellarg(dirname(__DIR__) . '/cron/deprem.php') . ' --olay=yok-' . $run . ' 2>&1', $cikti, $kod);
check('--olay: kayıtsız olay hata verir', $kod === 1, $cikti);
check('İşlenen büyüklük kaydedilir', (float) q('SELECT processed_magnitude FROM earthquakes WHERE source_event_id = ?', ["t$run-4"])->fetchColumn() === 5.6);

echo "AFAD sorgu penceresi: gecikmeli yayımlanan ve sonradan düzeltilen olaylar\n";
hepsiniKapat();
$eskiSonSorgu = q("SELECT v FROM system_state WHERE k = 'afad.son_sorgu'")->fetchColumn();
// Cron 20 saniye önce başarıyla sorgulamış; --pencere AFAD'ın olay saatine göre süzmesini taklit eder
sonSorgu((string) (time() - 20));
[$kod, $cikti] = cron([olay("t$run-p1", 6.1, $merkez, 3 * 3600)], '--pencere');
check('Pencere dışındaki olay (3 saat önce) sorguya girmez', $kod === 0 && (int) q('SELECT COUNT(*) FROM earthquakes WHERE source_event_id = ?', ["t$run-p1"])->fetchColumn() === 0, $cikti);
$m = isaret();
$gec = olay("t$run-gec", 4.7, $merkez, 15 * 60);
[$kod, $cikti] = cron([$gec], '--pencere');
check('Olaydan 15 dk sonra yayımlanan deprem görülür, kontrol açılır', $kod === 0 && count(kontroller("t$run-gec")) === 2 && afet($k1, $A) !== null && count(pushTo($m, 'afet_soru', $aId)) === 1, $cikti);
// Olay 41 dk önce oldu, kontrol 40 dk önce açıldı; AFAD büyüklüğü şimdi düşürüyor
q('UPDATE earthquakes SET occurred_at = UTC_TIMESTAMP() - INTERVAL 41 MINUTE WHERE source_event_id = ?', ["t$run-gec"]);
q('UPDATE disaster_checks c JOIN earthquakes e ON e.id = c.earthquake_id SET c.created_at = UTC_TIMESTAMP() - INTERVAL 40 MINUTE WHERE e.source_event_id = ?', ["t$run-gec"]);
$gec['date'] = olaySaati("t$run-gec");
$gec['magnitude'] = '4.3';
$gec['isEventUpdate'] = true;
$gec['lastUpdateDate'] = gmdate('Y-m-d\TH:i:s');
$m = isaret();
[$kod, $cikti] = cron([$gec], '--pencere');
check('Olaydan 40 dk sonra gelen büyüklük düşüşü kontrolü kapatır', $kod === 0 && afet($k1, $A) === null && afet($k2, $B) === null, $cikti);
check('Düzeltme bildirimi gider', count(pushTo($m, 'afet_duzeltme', $aId)) === 1);
$yuk = olay("t$run-yuk", 4.2, $merkez, 8 * 60);
[$kod, $cikti] = cron([$yuk], '--pencere');
check('Eşiğin altındaki deprem yalnızca kaydedilir', $kod === 0 && kontroller("t$run-yuk") === [] && afet($k1, $A) === null, $cikti);
// AFAD'ın gözden geçirilmiş büyüklüğü olaydan 20 dk sonra eşiği geçiyor
q('UPDATE earthquakes SET occurred_at = UTC_TIMESTAMP() - INTERVAL 20 MINUTE WHERE source_event_id = ?', ["t$run-yuk"]);
$yuk['date'] = olaySaati("t$run-yuk");
$yuk['magnitude'] = '4.8';
$yuk['isEventUpdate'] = true;
$m = isaret();
[$kod, $cikti] = cron([$yuk], '--pencere');
check('Olaydan 20 dk sonra eşiği geçen güncelleme kontrol açar', $kod === 0 && count(kontroller("t$run-yuk")) === 2 && count(pushTo($m, 'afet_soru', $aId)) === 1, $cikti);
sonSorgu($eskiSonSorgu === false ? null : (string) $eskiSonSorgu);

echo "Kayıttan sonra işleme yarıda kalırsa sonraki tur tamamlar\n";
hepsiniKapat();
$y1 = olay("t$run-y1", 4.8, $merkez, 60);
// depremKaydet yazdı, depremIsle hata verdi: deprem kayıtlı ama işlenmemiş
q("INSERT INTO earthquakes (source, source_event_id, occurred_at, lat, lng, depth_km, magnitude, mag_type, location, province, district)
   VALUES ('afad', ?, ?, ?, ?, 7.2, 4.8, 'ML', ?, 'Deneme', 'Test')", ["t$run-y1", str_replace('T', ' ', $y1['date']), $merkez[0], $merkez[1], $y1['location']]);
$m = isaret();
[$kod, $cikti] = cron([$y1], '-v');
check('Aynı veriyle gelse de işlenmemiş deprem işlenir: kontrol açılır, soru gider', $kod === 0 && count(kontroller("t$run-y1")) === 2 && count(pushTo($m, 'afet_soru', $aId)) === 1, $cikti);
check('İşlendi olarak işaretlenir', (float) q('SELECT processed_magnitude FROM earthquakes WHERE source_event_id = ?', ["t$run-y1"])->fetchColumn() === 4.8);
// Kontrollerin bir kısmı açıldıktan sonra hata: İş çemberinin kontrolü açılmamış, deprem işlenmemiş
q('DELETE c FROM disaster_checks c JOIN earthquakes e ON e.id = c.earthquake_id WHERE e.source_event_id = ? AND c.circle_id = ?', ["t$run-y1", $k2]);
q('UPDATE earthquakes SET processed_magnitude = NULL WHERE source_event_id = ?', ["t$run-y1"]);
$aileKontrol = (int) (afet($k1, $A)['id'] ?? 0);
$m = isaret();
[$kod, $cikti] = cron([$y1]);
check('Kalan çemberin kontrolü açılır, açılmış olana dokunulmaz', $kod === 0 && count(kontroller("t$run-y1")) === 2 && $aileKontrol > 0 && (afet($k1, $A)['id'] ?? 0) === $aileKontrol
    && (uye(afet($k2, $B), $bId)['asked'] ?? false) === true, $cikti);
check('Önce sorulanlara yeniden soru gitmez', pushTo($m, 'afet_soru', $aId, 0) === [] && pushTo($m, 'afet_soru', $bId, 0) === []);
$m = isaret();
[$kod] = cron([$y1]);
check('İşlendikten sonra aynı olay yeniden işlenmez', $kod === 0 && count(kontroller("t$run-y1")) === 2 && pushes($m, static fn ($p) => bizim($p) && str_starts_with((string) ($p['data']['type'] ?? ''), 'afet_'), 0) === []);
hepsiniKapat();

echo "Son depremler\n";
[$s, $r] = call('GET', '/earthquakes?min=3&limit=100', null, $A);
$ids = array_column($r['earthquakes'] ?? [], 'event_id');
check('Liste ve atıf', $s === 200 && ($r['attribution'] ?? '') === 'AFAD Deprem Dairesi Başkanlığı' && in_array("t$run-1", $ids, true) && in_array("t$run-eski", $ids, true), $r['attribution'] ?? $r);
$e = array_values(array_filter($r['earthquakes'] ?? [], static fn ($x) => $x['event_id'] === "t$run-1"))[0] ?? [];
check('Deprem alanları', ($e['magnitude'] ?? 0) === 4.6 && ($e['radius_km'] ?? 0) === 50 && ($e['source'] ?? '') === 'afad' && ($e['depth_km'] ?? 0) === 7.2
    && preg_match('/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/', (string) ($e['occurred_at'] ?? '')) === 1 && ($e['location'] ?? '') === 'Deneme (Test)', $e);
$zamanlar = array_column($r['earthquakes'] ?? [], 'occurred_at');
$sirali = $zamanlar;
rsort($sirali);
check('Yeniden eskiye sıralı', $zamanlar === $sirali);
[$s, $r] = call('GET', '/earthquakes?min=5.5', null, $A);
check('min=5.5 süzer', $s === 200 && array_filter($r['earthquakes'], static fn ($x) => $x['magnitude'] < 5.5) === [] && in_array("t$run-4", array_column($r['earthquakes'], 'event_id'), true), $r);
[$s, $r] = call('GET', '/earthquakes?limit=101', null, $A);
check('limit 101 → 400', $s === 400, $r);
q("UPDATE earthquakes SET occurred_at = UTC_TIMESTAMP() - INTERVAL 8 DAY WHERE source_event_id = ?", ["t$run-eski"]);
[, $r] = call('GET', '/earthquakes?limit=100', null, $A);
check('7 günden eski deprem listelenmez', !in_array("t$run-eski", array_column($r['earthquakes'] ?? [], 'event_id'), true));

echo "Temizlik ve dışa aktarma\n";
[$s, $r] = call('GET', '/me/export', null, $B);
check('Dışa aktarımda afet yanıtları', $s === 200 && count($r['disaster_responses'] ?? []) >= 3, $r['disaster_responses'] ?? $r);
q('UPDATE disaster_checks SET created_at = UTC_TIMESTAMP() - INTERVAL 31 DAY WHERE id = ?', [$deneme]);
// "Yardım lazım" akışta da görünür (sağlık verisi sayılabilir): afet akış kayıtları da 30 günde silinmeli
q('UPDATE events SET created_at = UTC_TIMESTAMP() - INTERVAL 31 DAY WHERE circle_id = ?', [$k1]);
$afetAkis = static fn (): int => (int) q("SELECT COUNT(*) FROM events WHERE circle_id = ? AND type LIKE 'afet\\_%'", [$k1])->fetchColumn();
$digerAkis = static fn (): int => (int) q("SELECT COUNT(*) FROM events WHERE circle_id = ? AND type NOT LIKE 'afet\\_%'", [$k1])->fetchColumn();
check('Temizlik öncesi akışta afet_yardim ve diğer kayıtlar var', $afetAkis() > 0 && $digerAkis() > 0
    && (int) q("SELECT COUNT(*) FROM events WHERE circle_id = ? AND type = 'afet_yardim'", [$k1])->fetchColumn() > 0);
q("UPDATE earthquakes SET occurred_at = UTC_TIMESTAMP() - INTERVAL 91 DAY WHERE source_event_id IN (?, ?)", ["t$run-eski", "t$run-1"]);
$cikti = [];
exec(PHP_BINARY . ' ' . escapeshellarg(dirname(__DIR__) . '/cron/temizlik.php') . ' 2>&1', $cikti, $kod);
check('Temizlik çalıştı', $kod === 0, $cikti);
check('30 günden eski kontrol ve yanıtları silindi', (int) q('SELECT COUNT(*) FROM disaster_checks WHERE id = ?', [$deneme])->fetchColumn() === 0
    && (int) q('SELECT COUNT(*) FROM disaster_responses WHERE check_id = ?', [$deneme])->fetchColumn() === 0);
check('30 günden eski afet akış kayıtları silindi, diğer akış kayıtları 90 gün kalır', $afetAkis() === 0 && $digerAkis() > 0, [$afetAkis(), $digerAkis()]);
check('90 günden eski, kontrole bağlı olmayan deprem silindi; bağlı olan kaldı', (int) q('SELECT COUNT(*) FROM earthquakes WHERE source_event_id = ?', ["t$run-eski"])->fetchColumn() === 0
    && (int) q('SELECT COUNT(*) FROM earthquakes WHERE source_event_id = ?', ["t$run-1"])->fetchColumn() === 1);

// Bu çalıştırmanın etkin kontrolleri kapatılır: sonraki çalıştırmaları etkilemesin
q('UPDATE disaster_checks SET ended_at = UTC_TIMESTAMP() WHERE circle_id IN (?, ?) AND ended_at IS NULL', [$k1, $k2]);
bayrak('afet_modu', (int) $eskiBayrak['afet_modu']);
bayrak('toplanma_alanlari', (int) $eskiBayrak['toplanma_alanlari']);
array_map('unlink', glob($tmp . '/*') ?: []);
@rmdir($tmp);

echo "\n$passed geçti, $failures başarısız\n";
exit($failures > 0 ? 1 : 0);
