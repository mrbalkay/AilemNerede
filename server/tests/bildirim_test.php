<?php
declare(strict_types=1);

// Bildirim kanalları ve sesleri (veritabanı gerekmez): php tests/bildirim_test.php

spl_autoload_register(static function (string $class): void {
    $prefix = 'AilemNerede\\';
    if (strncmp($class, $prefix, strlen($prefix)) === 0) {
        require dirname(__DIR__) . '/src/' . str_replace('\\', '/', substr($class, strlen($prefix))) . '.php';
    }
});

use AilemNerede\Services\Events;
use AilemNerede\Services\Push;

$passed = 0;
$failures = 0;
function check(string $label, bool $ok, mixed $ctx = null): void
{
    global $passed, $failures;
    if ($ok) {
        $passed++;
        echo "  ✓ $label\n";
    } else {
        $failures++;
        echo "  ✗ $label" . ($ctx !== null ? ' → ' . json_encode($ctx, JSON_UNESCAPED_UNICODE) : '') . "\n";
    }
}

echo "Olay türü → kanal\n";
$kanal = static fn (string $tur): string => Events::text($tur, ['name' => 'Can', 'place_name' => 'Okul', 'distance_m' => 5000, 'duration_s' => 600], 'tr')[2];
$beklenen = [
    'arrive' => 'varis', 'leave' => 'ayrilis', 'trip_completed' => 'surus',
    'sos' => 'acil', 'crash_detected' => 'acil',
    'sos_resolved' => 'uyari', 'sos_cancelled' => 'uyari', 'battery_low' => 'uyari',
    'member_joined' => 'uyari', 'member_left' => 'uyari', 'sharing_paused' => 'uyari', 'sharing_resumed' => 'uyari',
];
foreach ($beklenen as $tur => $k) {
    check("$tur → $k", $kanal($tur) === $k, $kanal($tur));
}
check('her kanalın sesi var (sohbet hariç)', array_diff(array_unique(array_values($beklenen)), array_keys(Push::SESLER)) === []);

echo "FCM mesajı\n";
$m = Push::mesaj('jeton', 'Okul', 'Can vardı.', ['type' => 'arrive'], 'varis', false);
check('Android kanalı ve sesi', ($m['android']['notification'] ?? null) === ['channel_id' => 'varis', 'sound' => 'bildirim_varis'], $m['android'] ?? null);
check('iOS sesi .caf', ($m['apns']['payload']['aps']['sound'] ?? null) === 'bildirim_varis.caf', $m['apns'] ?? null);
check('iOS normal öncelik', ($m['apns']['payload']['aps']['interruption-level'] ?? null) === 'active');
check('veride kanal', ($m['data']['channel'] ?? null) === 'varis' && ($m['data']['type'] ?? null) === 'arrive');
check('başlık ve metin', $m['notification'] === ['title' => 'Okul', 'body' => 'Can vardı.']);

$m = Push::mesaj('jeton', 'SOS', 'Yardım', [], 'acil', false);
check('SOS: acil ses', ($m['android']['notification']['sound'] ?? null) === 'bildirim_acil' && ($m['apns']['payload']['aps']['sound'] ?? null) === 'bildirim_acil.caf');
check('SOS: iOS zamana duyarlı', ($m['apns']['payload']['aps']['interruption-level'] ?? null) === 'time-sensitive');

$m = Push::mesaj('jeton', '💬 Ayşe', 'Merhaba', [], 'chat', false);
check('sohbet: varsayılan ses', ($m['android']['notification'] ?? null) === ['channel_id' => 'chat', 'sound' => 'default'] && ($m['apns']['payload']['aps']['sound'] ?? null) === 'default');

echo "Eski uygulama sürümleri (yeni kanallar yok)\n";
foreach ([null, '', '1.0.0', '1.1.0 (82)', '1.1.9', 'bozuk'] as $s) {
    check('eski sürüm: ' . var_export($s, true), Push::yeniKanallarVar($s) === false);
}
foreach (['1.2.0', '1.2.0 (95)', '1.10.0 (1)', '2.0.0 (yayın 3)'] as $s) {
    check("yeni sürüm: $s", Push::yeniKanallarVar($s) === true);
}
$eslesme = ['varis' => 'alerts', 'ayrilis' => 'alerts', 'surus' => 'alerts', 'uyari' => 'alerts', 'acil' => 'sos', 'chat' => 'chat', 'silent' => 'silent'];
foreach ($eslesme as $yeni => $eski) {
    check("$yeni → eski sürümde $eski", Push::cihazKanali($yeni, '1.1.0 (82)') === $eski, Push::cihazKanali($yeni, '1.1.0 (82)'));
    check("$yeni → yeni sürümde aynı", Push::cihazKanali($yeni, '1.2.0 (90)') === $yeni);
}
$m = Push::mesaj('jeton', 'SOS', 'Yardım', [], Push::cihazKanali('acil', '1.1.0 (82)'), false);
check('eski sürüm SOS: sos kanalı, varsayılan ses', ($m['android']['notification'] ?? null) === ['channel_id' => 'sos', 'sound' => 'default'], $m['android'] ?? null);
check('eski sürüm SOS: veride sos (eski uygulama tanır)', ($m['data']['channel'] ?? null) === 'sos');
check('eski sürüm SOS: iOS zamana duyarlı', ($m['apns']['payload']['aps']['interruption-level'] ?? null) === 'time-sensitive');
$m = Push::mesaj('jeton', 'Okul', 'Can vardı.', [], Push::cihazKanali('varis', null), false);
check('eski sürüm varış: alerts kanalı', ($m['android']['notification'] ?? null) === ['channel_id' => 'alerts', 'sound' => 'default']);

$m = Push::mesaj('jeton', '', '', ['type' => 'location_request'], 'silent', true);
check('sessiz veri mesajında bildirim ve ses yok', !isset($m['notification']) && !isset($m['android']['notification']) && !isset($m['apns']['payload']['aps']['sound']));
check('sessiz veri mesajı arka plan', ($m['apns']['headers']['apns-push-type'] ?? null) === 'background');

echo "Ses dosyaları uygulamada\n";
$kok = dirname(__DIR__, 2);
foreach (Push::SESLER as $k => $ses) {
    check("$ses: Android res/raw", is_file("$kok/app/android/app/src/main/res/raw/$ses.ogg"));
    check("$ses: iOS Runner/Sesler", is_file("$kok/app/ios/Runner/Sesler/$ses.caf"));
}

echo "\n$passed geçti, $failures başarısız\n";
exit($failures === 0 ? 0 : 1);
