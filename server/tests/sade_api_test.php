<?php
declare(strict_types=1);

// Sade görünüm "Ben iyiyim" (check-in) uçtan uca testi. Çalışan bir sunucuya karşı koşar (AN_* ortam
// değişkenleri sunucuyla aynı olmalı: temizlik cron/temizlik.php ile bu süreçten çalıştırılır):
//   AN_APP_ENV=test php -S 127.0.0.1:8080 -t public tests/dev-router.php &
//   php tests/sade_api_test.php http://127.0.0.1:8080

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

/** Türü checkin olan ve kullanıcıyı içeren bildirimler */
function checkinPush(int $from, int $uid, int $min = 1): array
{
    return pushes($from, static fn ($p) => ($p['data']['type'] ?? '') === 'checkin' && in_array($uid, $p['users'] ?? [], true), $min);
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
    [$s, $r] = call('POST', '/auth/register', ['name' => $ad, 'email' => $eposta, 'password' => 'sade-sifre-1', 'age_group' => 'adult', 'consents' => ['kvkk_notice' => true, 'location' => true], 'device' => device()], null, $lang);
    check("$ad kaydı", $s === 201, $r);
    return [(string) ($r['token'] ?? ''), (int) ($r['user']['id'] ?? 0)];
}

/** Kişinin çemberdeki check-in olay sayısı */
function checkinSayisi(int $cid, int $uid): int
{
    return (int) q("SELECT COUNT(*) FROM events WHERE circle_id = ? AND actor_id = ? AND type = 'checkin'", [$cid, $uid])->fetchColumn();
}

/** Akıştaki checkin olayı (id verilirse o) */
function akistaCheckin(int $cid, string $token, string $lang, ?int $id = null): ?array
{
    [, $r] = call('GET', "/circles/$cid/events", null, $token, $lang);
    foreach ($r['events'] ?? [] as $e) {
        if ($e['type'] === 'checkin' && ($id === null || $e['id'] === $id)) {
            return $e;
        }
    }
    return null;
}

/** Kişinin check-in olaylarını $sn saniye geriye taşır (60 sn sınırını test için aşmak) */
function geriTasi(int $cid, int $uid, int $sn): void
{
    q("UPDATE events SET created_at = created_at - INTERVAL ? SECOND WHERE circle_id = ? AND actor_id = ? AND type = 'checkin'", [$sn, $cid, $uid]);
}

/**
 * Aynı isteği aynı anda $n kez gönderir (sunucu birden çok işçiyle çalışmalı: PHP_CLI_SERVER_WORKERS).
 * @return list<array{0:int,1:array<string,mixed>}>
 */
function esZamanli(string $path, string $token, int $n): array
{
    global $base;
    $mh = curl_multi_init();
    $ch = [];
    for ($i = 0; $i < $n; $i++) {
        $c = curl_init($base . $path);
        curl_setopt_array($c, [
            CURLOPT_CUSTOMREQUEST => 'POST',
            CURLOPT_HTTPHEADER => ['Accept: application/json', 'Content-Type: application/json', 'Authorization: Bearer ' . $token],
            CURLOPT_POSTFIELDS => '{}',
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_TIMEOUT => 20,
        ]);
        curl_multi_add_handle($mh, $c);
        $ch[] = $c;
    }
    do {
        $durum = curl_multi_exec($mh, $calisan);
        if ($calisan > 0) {
            curl_multi_select($mh, 0.1);
        }
    } while ($calisan > 0 && $durum === CURLM_OK);
    $out = [];
    foreach ($ch as $c) {
        $out[] = [(int) curl_getinfo($c, CURLINFO_RESPONSE_CODE), json_decode((string) curl_multi_getcontent($c), true) ?? []];
        curl_multi_remove_handle($mh, $c);
        curl_close($c);
    }
    curl_multi_close($mh);
    return $out;
}

$run = bin2hex(random_bytes(3));
$eskiBayrak = (int) (q("SELECT enabled FROM feature_flags WHERE flag_key = 'sade_gorunum'")->fetchColumn() ?: 0);

echo "Kurulum\n";
check('sade_gorunum bayrağı migration ile var', q("SELECT COUNT(*) FROM feature_flags WHERE flag_key = 'sade_gorunum'")->fetchColumn() == 1);
bayrak('sade_gorunum', 1);
[$A, $aId] = kayit('Ayşe', "sade-a+$run@example.com");
[$B, $bId] = kayit('Burak', "sade-b+$run@example.com");
[$C, $cId] = kayit('Clara', "sade-c+$run@example.com", 'en');
[$D, $dId] = kayit('Deniz', "sade-d+$run@example.com");
[$s, $r] = call('POST', '/circles', ['name' => 'Aile'], $A);
$k1 = (int) ($r['circle']['id'] ?? 0);
$kod = (string) ($r['circle']['invite']['code'] ?? '');
call('POST', '/circles/join', ['code' => $kod], $B);
[$s] = call('POST', '/circles/join', ['code' => $kod], $C);
check('Ayşe, Burak ve Clara aynı çemberde', $s === 201 && $k1 > 0);
[$s, $r] = call('GET', '/features', null, $A);
check('Bayrak /features içinde açık', $s === 200 && ($r['flags']['sade_gorunum'] ?? null) === true, $r['flags'] ?? $r);

echo "Yetki\n";
[$s, $r] = call('POST', "/circles/$k1/checkin", []);
check('Oturumsuz → 401', $s === 401, $r);
[$s, $r] = call('POST', "/circles/$k1/checkin", [], $D);
check('Üye olmayan → 404', $s === 404, $r);
[$s, $r] = call('POST', '/circles/999999999/checkin', [], $A);
check('Olmayan çember → 404', $s === 404, $r);
check('Reddedilen isteklerde olay yazılmadı', checkinSayisi($k1, $dId) === 0 && checkinSayisi($k1, $aId) === 0);

echo "Doğrulama\n";
[$s, $r] = call('POST', "/circles/$k1/checkin", ['lat' => 41.0], $A);
check('Yalnızca lat → 400', $s === 400, $r);
[$s, $r] = call('POST', "/circles/$k1/checkin", ['lat' => 91, 'lng' => 29], $A);
check('Geçersiz lat → 400', $s === 400, $r);
[$s, $r] = call('POST', "/circles/$k1/checkin", ['lat' => 41.0, 'lng' => 29.0, 'accuracy' => -5], $A);
check('Geçersiz accuracy → 400', $s === 400, $r);
check('Hatalı isteklerde olay yazılmadı', checkinSayisi($k1, $aId) === 0);

echo "Ben iyiyim (konumlu)\n";
$i = isaret();
[$s, $r] = call('POST', "/circles/$k1/checkin", ['lat' => 41.0123, 'lng' => 29.0456, 'accuracy' => 12], $A, 'tr');
$olay = $r['event'] ?? [];
check('201, yinelenen değil', $s === 201 && ($r['duplicate'] ?? null) === false, $r);
check('Yanıtta olay', ($olay['type'] ?? null) === 'checkin' && ($olay['actor_id'] ?? null) === $aId && ($olay['title'] ?? null) === 'Ayşe: Ben iyiyim', $olay);
check('Tek olay yazıldı', checkinSayisi($k1, $aId) === 1);
$e = akistaCheckin($k1, $B, 'tr', (int) ($olay['id'] ?? 0));
// Uygulamada "konumu gör" yok: metin olmayan bir işlevi vaat etmez
check('Burak akışta görür (TR)', $e !== null && $e['title'] === 'Ayşe: Ben iyiyim' && $e['body'] === '', $e);
check('Konum olay verisinde', $e !== null && $e['data']['lat'] === 41.0123 && $e['data']['lng'] === 29.0456 && $e['data']['accuracy'] == 12 && $e['data']['name'] === 'Ayşe', $e['data'] ?? null);
$e = akistaCheckin($k1, $C, 'en', (int) ($olay['id'] ?? 0));
check('Clara akışta görür (EN)', $e !== null && $e['title'] === "Ayşe: I'm OK" && $e['body'] === '', $e);
$pb = checkinPush($i, $bId);
check('Burak bildirim aldı (TR)', count($pb) === 1 && $pb[0]['title'] === 'Ayşe: Ben iyiyim' && $pb[0]['body'] === '', $pb);
$pc = checkinPush($i, $cId);
check('Clara bildirim aldı (EN)', count($pc) === 1 && $pc[0]['title'] === "Ayşe: I'm OK", $pc);
check('Ayşe kendine bildirim almadı', checkinPush($i, $aId, 0) === []);
check('Çember dışındaki Deniz bildirim almadı', checkinPush($i, $dId, 0) === []);

echo "60 saniye sınırı\n";
$i = isaret();
[$s, $r] = call('POST', "/circles/$k1/checkin", ['lat' => 41.5, 'lng' => 29.5], $A);
check('İkinci basış → 200 duplicate', $s === 200 && ($r['duplicate'] ?? null) === true, $r);
check('Yinelenende yeni olay yok', checkinSayisi($k1, $aId) === 1);
check('Yinelenende bildirim yok', checkinPush($i, $bId, 0) === []);
[$s, $r] = call('POST', "/circles/$k1/checkin", [], $B);
check('Sınır kişiye özel: Burak gönderebilir', $s === 201 && ($r['duplicate'] ?? null) === false, $r);

echo "Konumsuz\n";
geriTasi($k1, $aId, 61);
$i = isaret();
[$s, $r] = call('POST', "/circles/$k1/checkin", [], $A);
$olay2 = $r['event'] ?? [];
check('60 sn sonra yeni olay', $s === 201 && ($r['duplicate'] ?? null) === false && checkinSayisi($k1, $aId) === 2, $r);
$e = akistaCheckin($k1, $B, 'tr', (int) ($olay2['id'] ?? 0));
check('Konumsuz olayda konum yok, metin boş', $e !== null && !isset($e['data']['lat']) && $e['body'] === '' && $e['title'] === 'Ayşe: Ben iyiyim', $e);
check('Konumsuzda da bildirim gitti', count(checkinPush($i, $bId)) === 1);

echo "Paylaşım kapalı çember\n";
// Ayşe ikinci çemberde konum paylaşımını kapatır: oradaki check-in konumu olay verisine yazmamalı
[$s, $r] = call('POST', '/circles', ['name' => 'Komşular'], $A);
$k2 = (int) ($r['circle']['id'] ?? 0);
[$s] = call('POST', '/circles/join', ['code' => (string) ($r['circle']['invite']['code'] ?? '')], $B);
check('Ayşe ve Burak ikinci çemberde', $s === 201 && $k2 > 0);
[$s, $r] = call('PUT', "/circles/$k2/sharing", ['enabled' => false], $A);
check('Ayşe ikinci çemberde paylaşımı kapattı', $s === 200 && ($r['sharing_enabled'] ?? null) === false, $r);
$i = isaret();
[$s, $r] = call('POST', "/circles/$k2/checkin", ['lat' => 41.0777, 'lng' => 29.0888, 'accuracy' => 8], $A, 'tr');
$olay3 = $r['event'] ?? [];
check('Paylaşım kapalıyken de check-in gider (201)', $s === 201 && ($r['duplicate'] ?? null) === false, $r);
check('Yanıttaki olayda konum yok', $olay3 !== [] && !isset($olay3['data']['lat']) && !isset($olay3['data']['lng']) && !isset($olay3['data']['accuracy']), $olay3);
$veri = json_decode((string) q('SELECT data FROM events WHERE id = ?', [(int) ($olay3['id'] ?? 0)])->fetchColumn(), true) ?? [];
check('Veritabanındaki olay verisinde konum yok', $veri !== [] && !array_key_exists('lat', $veri) && !array_key_exists('lng', $veri) && !array_key_exists('accuracy', $veri), $veri);
$e = akistaCheckin($k2, $B, 'tr', (int) ($olay3['id'] ?? 0));
check('Burak akışta konumu görmez', $e !== null && !isset($e['data']['lat']) && $e['body'] === '' && $e['title'] === 'Ayşe: Ben iyiyim', $e);
$pb = checkinPush($i, $bId);
check('Burak bildirim aldı, metinde konum vaadi yok', count($pb) === 1 && $pb[0]['body'] === '', $pb);

echo "Aynı anda basış\n";
geriTasi($k1, $aId, 61);
$sonuclar = esZamanli("/circles/$k1/checkin", $A, 3);
$kodlar = array_column($sonuclar, 0);
sort($kodlar);
check('Aynı anda üç basış: biri 201, ikisi 200 duplicate', $kodlar === [200, 200, 201]
    && count(array_filter($sonuclar, static fn ($x) => ($x[1]['duplicate'] ?? null) === true)) === 2, $sonuclar);
check('Aynı anda üç basışta tek olay', checkinSayisi($k1, $aId) === 3);

echo "Saatte 20 sınırı\n";
geriTasi($k1, $aId, 61);
// Son bir saatte 3 olay var; 17 tane daha (hepsi 60 sn'den eski) → 20
for ($n = 0; $n < 17; $n++) {
    q("INSERT INTO events (circle_id, actor_id, type, data, created_at) VALUES (?, ?, 'checkin', ?, UTC_TIMESTAMP() - INTERVAL ? MINUTE)", [$k1, $aId, json_encode(['name' => 'Ayşe']), 2 + $n * 3]);
}
$i = isaret();
[$s, $r] = call('POST', "/circles/$k1/checkin", [], $A);
check('21. olay → 429', $s === 429 && ($r['error']['code'] ?? null) === 'rate_limited', $r);
check('429 sonrası olay yazılmadı, bildirim yok', checkinSayisi($k1, $aId) === 20 && checkinPush($i, $bId, 0) === []);
q("UPDATE events SET created_at = UTC_TIMESTAMP() - INTERVAL 2 HOUR WHERE circle_id = ? AND actor_id = ? AND type = 'checkin' AND created_at > UTC_TIMESTAMP() - INTERVAL 30 MINUTE", [$k1, $aId]);
[$s, $r] = call('POST', "/circles/$k1/checkin", [], $A);
check('Eski olaylar saat dışına çıkınca yine gönderilebilir', $s === 201, $r);

echo "Bayrak kapalı\n";
bayrak('sade_gorunum', 0);
geriTasi($k1, $aId, 3600);
$once = checkinSayisi($k1, $aId);
[$s, $r] = call('POST', "/circles/$k1/checkin", [], $A);
check('Bayrak kapalı → 403 feature_disabled', $s === 403 && ($r['error']['code'] ?? null) === 'feature_disabled', $r);
check('Bayrak kapalıyken olay yazılmadı', checkinSayisi($k1, $aId) === $once);
[, $r] = call('GET', '/features', null, $A);
check('/features içinde kapalı', ($r['flags']['sade_gorunum'] ?? null) === false, $r['flags'] ?? $r);
bayrak('sade_gorunum', 1);

echo "Dışa aktarma ve temizlik\n";
[$s, $r] = call('GET', '/me/export', null, $A);
$aktarilan = array_values(array_filter($r['events'] ?? [], static fn ($e) => $e['type'] === 'checkin' && (int) $e['circle_id'] === $k1));
check('Dışa aktarımda check-in olayları', $s === 200 && count($aktarilan) === $once, count($aktarilan));
check('Dışa aktarımda konum verisi', in_array(41.0123, array_map(static fn ($e) => json_decode((string) $e['data'], true)['lat'] ?? null, $aktarilan), true));
$ilk = (int) ($olay['id'] ?? 0);
q("UPDATE events SET created_at = UTC_TIMESTAMP() - INTERVAL 31 DAY WHERE circle_id = ? AND actor_id = ? AND type = 'checkin'", [$k1, $aId]);
q('UPDATE events SET created_at = UTC_TIMESTAMP() - INTERVAL 91 DAY WHERE id = ?', [$ilk]);
$cikti = [];
exec(PHP_BINARY . ' ' . escapeshellarg(dirname(__DIR__) . '/cron/temizlik.php') . ' 2>&1', $cikti, $kod);
check('Temizlik çalıştı', $kod === 0, $cikti);
check('90 günden eski check-in silindi', (int) q('SELECT COUNT(*) FROM events WHERE id = ?', [$ilk])->fetchColumn() === 0);
check('31 günlük check-in kalır (akışın genel 90 günü)', checkinSayisi($k1, $aId) === $once - 1, checkinSayisi($k1, $aId));

bayrak('sade_gorunum', $eskiBayrak);

echo "\n$passed geçti, $failures başarısız\n";
exit($failures > 0 ? 1 : 0);
