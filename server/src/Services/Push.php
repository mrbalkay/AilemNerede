<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Config;
use AilemNerede\Core\Db;
use AilemNerede\Core\Deferred;
use AilemNerede\Core\Dil;

/**
 * Firebase Cloud Messaging HTTP v1 istemcisi (bağımlılıksız, saf PHP + cURL + OpenSSL).
 * Android ve iOS'a (APNs anahtarı Firebase'e yüklendiğinde) bildirim gönderir.
 * FCM kapalıysa bildirimler yalnızca çember akışına yazılır; uygulama açıkken akıştan okunur.
 */
final class Push
{
    /** Gönderilenler — testlerde incelemek için */
    public static array $sent = [];

    /**
     * Testlerde Google'a giden HTTP isteklerinin (erişim jetonu ve FCM) yerine geçen işlev:
     * fn(string $method, string $url, ?string $body, list<string> $headers): array{0:int,1:string}.
     * null: gerçek istek (cURL).
     * @var (callable(string,string,?string,list<string>):array{0:int,1:string})|null
     */
    public static $httpIslevi = null;

    /**
     * @param list<int> $userIds
     * @param array<string,scalar> $data
     */
    public static function toUsers(
        array $userIds,
        string $title,
        string $body,
        array $data = [],
        string $channel = 'uyari',
        bool $dataOnly = false
    ): void {
        $userIds = array_values(array_unique(array_map('intval', $userIds)));
        if ($userIds === []) {
            return;
        }
        Deferred::add(static function () use ($userIds, $title, $body, $data, $channel, $dataOnly): void {
            self::sendNow($userIds, $title, $body, $data, $channel, $dataOnly);
        });
    }

    /**
     * Alıcıları kayıtlı dillerine (users.lang) göre gruplar: metinli bildirimler her alıcıya kendi dilinde
     * gönderilir. Silinmiş kullanıcılar listede yer almaz.
     * @param list<int> $userIds
     * @return array<string,list<int>> dil ('tr'/'en') => kullanıcı id'leri
     */
    public static function byLang(array $userIds): array
    {
        $userIds = array_values(array_unique(array_map('intval', $userIds)));
        if ($userIds === []) {
            return [];
        }
        $in = implode(',', array_fill(0, count($userIds), '?'));
        $out = [];
        try {
            $rows = Db::all("SELECT id, lang FROM users WHERE id IN ($in) ORDER BY id", $userIds);
        } catch (\PDOException $e) {
            // Migration eksik (lang sütunu yok): herkes Türkçe sayılır, bildirim yine gider
            if (!Accounts::sutunYok($e)) {
                throw $e;
            }
            Accounts::migrationUyarisi();
            $rows = Db::all("SELECT id, NULL AS lang FROM users WHERE id IN ($in) ORDER BY id", $userIds);
        }
        foreach ($rows as $r) {
            $out[Dil::gecerli($r['lang'])][] = (int) $r['id'];
        }
        ksort($out);
        return $out;
    }

    /** @param list<int> $userIds @param array<string,scalar> $data */
    private static function sendNow(array $userIds, string $title, string $body, array $data, string $channel, bool $dataOnly): void
    {
        $in = implode(',', array_fill(0, count($userIds), '?'));
        $sql = "SELECT id, user_id, platform, push_token, %s FROM devices
                 WHERE user_id IN ($in) AND push_token IS NOT NULL AND platform <> 'web'";
        try {
            $devices = Db::all(sprintf($sql, 'channel_schema'), $userIds);
        } catch (\PDOException $e) {
            // Migration eksik (channel_schema yok): herkese eski kanal adları gider, bildirim kaybolmaz
            if (!Accounts::sutunYok($e)) {
                throw $e;
            }
            Accounts::migrationUyarisi('devices.channel_schema');
            $devices = Db::all(sprintf($sql, 'NULL AS channel_schema'), $userIds);
        }
        $kayit = ['users' => $userIds, 'title' => $title, 'body' => $body, 'data' => $data, 'devices' => count($devices)];
        self::$sent[] = $kayit;
        if (Config::get('app.env') === 'test') {
            // Testlerde gönderimler dosyaya da yazılır (Mailer gibi): uçtan uca testte incelenir
            @file_put_contents(sys_get_temp_dir() . '/ailemnerede-test-push.jsonl', json_encode($kayit, JSON_UNESCAPED_UNICODE) . "\n", FILE_APPEND | LOCK_EX);
        }

        if (!Config::get('fcm.enabled')) {
            return;
        }
        if (in_array($channel, ['acil', 'sos'], true)) {
            // Jetonu olmayan alıcıya acil bildirim yalnızca uygulama açıkken (yoklamayla) ulaşır.
            // Yalnızca sayılar yazılır: kimlik ve ad günlüğe girmez.
            $jetonlu = count(array_unique(array_map(static fn ($d) => (int) $d['user_id'], $devices)));
            $eksik = count($userIds) - $jetonlu;
            if ($eksik > 0) {
                error_log("[ailemnerede] Acil bildirim: {$eksik}/" . count($userIds) . ' alıcının bildirim jetonlu cihazı yok');
            }
        }
        if ($devices === []) {
            return;
        }
        $erisim = self::erisim();
        if ($erisim === null) {
            return;
        }

        $strData = self::metinVeri($data);
        foreach ($devices as $d) {
            $kanal = self::cihazKanali($channel, isset($d['channel_schema']) ? (int) $d['channel_schema'] : null);
            self::cihazaGonder($erisim, $d, self::mesaj((string) $d['push_token'], $title, $body, $strData, $kanal, $dataOnly));
        }
    }

    /** Bildirim denemesinde en çok kaç jetonlu cihaza gönderilir (isteği yapan cihaz her zaman dahil) */
    public const DENEME_EN_COK = 5;

    /** Bildirim denemesinde cihaz başına FCM isteğinin zaman aşımı (saniye) */
    private const DENEME_ZAMAN_ASIMI = 5;

    /**
     * Bildirim denemesinin toplam süre bütçesi (saniye, erişim jetonu dahil): uygulama 20 saniyede
     * vazgeçer; bütçeyi aşacak gönderimler yapılmaz, SKIPPED döner. Testler küçültür.
     */
    public static int $denemeButcesi = 15;

    /**
     * Kişinin kendi cihazlarına (web dışı, jetonlu) eşzamanlı deneme bildirimi (POST /me/push-test).
     * Jeton yanıtta yer almaz. $gonder false ise (rıza yok) yalnızca sayılar döner, gönderilmez.
     * $buCihaz: isteği yapan oturumun cihazı (sessions.device_id); sonuçlarda current ile işaretlenir,
     * önce ona gönderilir. current_has_token: bu cihazın sunucuda jetonu var mı (cihaz bilinmiyorsa ya da
     * web ise null). En çok DENEME_EN_COK cihaza, toplam süre bütçesi içinde gönderilir.
     * error: FCM hata kodu (UNREGISTERED, THIRD_PARTY_AUTH_ERROR, SENDER_ID_MISMATCH, INVALID_ARGUMENT…),
     * ağ hatasında NETWORK, sunucuda hizmet hesabı yoksa SERVER_CONFIG, Google erişim jetonu
     * alınamadıysa AUTH_TOKEN, süre bütçesi yetmediyse SKIPPED.
     * @return array{fcm_enabled:bool,devices:int,with_token:int,current_has_token:?bool,results:list<array{platform:string,app_version:?string,current:bool,ok:bool,status:int,error:?string}>}
     */
    public static function denemeGonder(int $userId, string $title, string $body, bool $gonder = true, ?int $buCihaz = null): array
    {
        $basla = microtime(true);
        $sql = "SELECT id, platform, app_version, push_token, %s FROM devices
                 WHERE user_id = ? AND platform <> 'web' ORDER BY last_seen_at DESC, id DESC";
        try {
            $devices = Db::all(sprintf($sql, 'channel_schema'), [$userId]);
        } catch (\PDOException $e) {
            if (!Accounts::sutunYok($e)) {
                throw $e;
            }
            Accounts::migrationUyarisi('devices.channel_schema');
            $devices = Db::all(sprintf($sql, 'NULL AS channel_schema'), [$userId]);
        }
        $buMu = static fn (array $d): bool => $buCihaz !== null && (int) $d['id'] === $buCihaz;
        $jetonVar = static fn (array $d): bool => $d['push_token'] !== null && $d['push_token'] !== '';
        $bu = array_values(array_filter($devices, $buMu));
        $jetonlu = array_values(array_filter($devices, $jetonVar));
        $fcm = (bool) Config::get('fcm.enabled');
        $out = [
            'fcm_enabled' => $fcm,
            'devices' => count($devices),
            'with_token' => count($jetonlu),
            'current_has_token' => $bu === [] ? null : $jetonVar($bu[0]),
            'results' => [],
        ];
        if (!$fcm || !$gonder || $jetonlu === []) {
            return $out;
        }
        // Önce isteği yapan cihaz, sonra son görülenler; en çok DENEME_EN_COK
        usort($jetonlu, static fn ($a, $b) => (int) $buMu($b) <=> (int) $buMu($a));
        $jetonlu = array_slice($jetonlu, 0, self::DENEME_EN_COK);
        $neden = null;
        $erisim = self::erisim($neden);
        foreach ($jetonlu as $d) {
            if ($erisim === null) {
                [$ok, $status, $hata] = [false, 0, $neden ?? 'SERVER_CONFIG'];
            } elseif (microtime(true) - $basla + self::DENEME_ZAMAN_ASIMI > self::$denemeButcesi) {
                [$ok, $status, $hata] = [false, 0, 'SKIPPED'];
            } else {
                $kanal = self::cihazKanali('uyari', isset($d['channel_schema']) ? (int) $d['channel_schema'] : null);
                $mesaj = self::mesaj((string) $d['push_token'], $title, $body, self::metinVeri(['type' => 'push_test']), $kanal, false);
                [$ok, $status, $hata] = self::cihazaGonder($erisim, $d, $mesaj, self::DENEME_ZAMAN_ASIMI);
            }
            $out['results'][] = [
                'platform' => (string) $d['platform'],
                'app_version' => $d['app_version'] !== null ? (string) $d['app_version'] : null,
                'current' => $buMu($d),
                'ok' => $ok,
                'status' => $status,
                'error' => $hata,
            ];
        }
        return $out;
    }

    /** @param array<string,scalar> $data @return array<string,string> */
    private static function metinVeri(array $data): array
    {
        return array_map(static fn ($v) => is_bool($v) ? ($v ? '1' : '0') : (string) $v, $data);
    }

    /**
     * Hizmet hesabı ve erişim jetonu; biri yoksa null (nedeni günlüğe yazılmıştır). $neden: hizmet hesabı
     * okunamadıysa SERVER_CONFIG, erişim jetonu alınamadıysa (ağ hatası, iptal edilmiş anahtar) AUTH_TOKEN.
     * @return array{proje:string,jeton:string}|null
     */
    private static function erisim(?string &$neden = null): ?array
    {
        $neden = null;
        $sa = self::serviceAccount();
        if ($sa === null) {
            $neden = 'SERVER_CONFIG';
            return null;
        }
        $access = GoogleAuth::token($sa, 'https://www.googleapis.com/auth/firebase.messaging', self::$httpIslevi);
        if ($access === null) {
            $neden = 'AUTH_TOKEN';
            return null;
        }
        return ['proje' => (string) $sa['project_id'], 'jeton' => $access];
    }

    /**
     * Tek cihaza gönderim (sendNow ve denemeGonder ortak kullanır). Geçersiz jeton (404, UNREGISTERED,
     * 400 "registration token") cihazdan silinir. Başarısız her yanıt, ağ hatası (durum 0) dahil,
     * günlüğe yazılır: yalnızca durum kodu ve FCM hata kodu (jeton ve kişisel veri yazılmaz).
     * @param array{proje:string,jeton:string} $erisim
     * @param array<string,mixed> $cihaz en az id
     * @param array<string,mixed> $mesaj
     * @param int $zamanAsimi saniye (bildirim denemesi kısaltır)
     * @return array{0:bool,1:int,2:?string} başarılı mı, HTTP durumu, hata kodu
     */
    private static function cihazaGonder(array $erisim, array $cihaz, array $mesaj, int $zamanAsimi = 10): array
    {
        [$status, $resp] = self::http(
            'https://fcm.googleapis.com/v1/projects/' . rawurlencode($erisim['proje']) . '/messages:send',
            json_encode(['message' => $mesaj], JSON_UNESCAPED_UNICODE) ?: '{}',
            ['Authorization: Bearer ' . $erisim['jeton'], 'Content-Type: application/json'],
            $zamanAsimi
        );
        if ($status >= 200 && $status < 300) {
            return [true, $status, null];
        }
        $hata = self::hataKodu($status, $resp);
        if ($status === 404 || $hata === 'UNREGISTERED' || ($status === 400 && str_contains($resp, 'registration token'))) {
            Db::run('UPDATE devices SET push_token = NULL WHERE id = ?', [$cihaz['id']]);
        }
        error_log("[ailemnerede] FCM gönderilemedi: durum $status, hata $hata");
        return [false, $status, $hata];
    }

    /**
     * FCM yanıtındaki hata kodu: önce ayrıntıdaki FcmError.errorCode (UNREGISTERED, THIRD_PARTY_AUTH_ERROR…),
     * yoksa genel durum (INVALID_ARGUMENT, UNAUTHENTICATED…). Durum 0: ağ hatası ya da zaman aşımı.
     */
    public static function hataKodu(int $status, string $resp): string
    {
        if ($status === 0) {
            return 'NETWORK';
        }
        $j = json_decode($resp, true);
        $err = is_array($j) && is_array($j['error'] ?? null) ? $j['error'] : [];
        foreach (is_array($err['details'] ?? null) ? $err['details'] : [] as $d) {
            if (is_array($d) && is_string($d['errorCode'] ?? null) && preg_match('/^[A-Z_]{2,64}$/', $d['errorCode'])) {
                return $d['errorCode'];
            }
        }
        if (is_string($err['status'] ?? null) && preg_match('/^[A-Z_]{2,64}$/', $err['status'])) {
            return $err['status'];
        }
        return 'HTTP_' . $status;
    }

    /**
     * Özgün sesli kanalların (varis, ayrilis, surus, uyari, acil) kanal şeması. Uygulama bunu
     * POST /devices'ta channel_schema olarak bildirir (app/lib/services/notifications.dart kanalSemasi).
     */
    public const KANAL_SEMASI = 2;

    /**
     * Cihaza gönderilecek kanal adı. Eski sürümlerde yalnızca 'alerts', 'sos' ve 'chat' kanalları
     * vardır: yeni ad gönderilirse Android SOS'u sıradan kanaldan (ya da FCM'in "Diğer" kanalından)
     * gösterir. Güncellenen uygulama kanalları kurar, kaydolurken şemasını bildirir ve eski kanalları
     * ancak bu kayıt başarılı olunca siler.
     */
    public static function cihazKanali(string $kanal, ?int $sema): string
    {
        if ($sema !== null && $sema >= self::KANAL_SEMASI) {
            return $kanal;
        }
        return match ($kanal) {
            'acil' => 'sos',
            'varis', 'ayrilis', 'surus', 'uyari' => 'alerts',
            default => $kanal,
        };
    }

    /**
     * Bildirim kanalı → uygulamaya gömülü ses (uzantısız). Uygulamadaki kanallarla aynı olmalı:
     * app/lib/services/notifications.dart (Android kanalları), app/ios/Runner/Sesler (iOS .caf).
     * Listede olmayan kanal (sohbet) cihazın varsayılan sesini çalar.
     */
    public const SESLER = [
        'varis' => 'bildirim_varis',
        'ayrilis' => 'bildirim_ayrilis',
        'surus' => 'bildirim_surus',
        'uyari' => 'bildirim_genel',
        'acil' => 'bildirim_acil',
    ];

    /**
     * FCM HTTP v1 mesajı. Android'de ses kanaldan gelir (8.0+); eski uygulama sürümlerine eski kanal
     * adları gider (bkz. cihazKanali). iOS'ta ses dosyası uygulamada yoksa varsayılan ses çalar.
     * @param array<string,string> $strData
     * @return array<string,mixed>
     */
    public static function mesaj(string $token, string $title, string $body, array $strData, string $channel, bool $dataOnly): array
    {
        $strData['channel'] = $channel;
        $message = ['token' => $token, 'data' => $strData];
        if ($dataOnly) {
            $message['android'] = ['priority' => 'HIGH'];
            $message['apns'] = [
                'headers' => ['apns-priority' => '5', 'apns-push-type' => 'background'],
                'payload' => ['aps' => ['content-available' => 1]],
            ];
            return $message;
        }
        $ses = self::SESLER[$channel] ?? null;
        $message['notification'] = ['title' => $title, 'body' => $body];
        $message['android'] = [
            'priority' => 'HIGH',
            'notification' => ['channel_id' => $channel, 'sound' => $ses ?? 'default'],
        ];
        $message['apns'] = [
            'headers' => ['apns-priority' => '10', 'apns-push-type' => 'alert'],
            'payload' => ['aps' => [
                'sound' => $ses !== null ? $ses . '.caf' : 'default',
                'interruption-level' => in_array($channel, ['acil', 'sos'], true) ? 'time-sensitive' : 'active',
            ]],
        ];
        return $message;
    }

    private static function serviceAccount(): ?array
    {
        $sa = GoogleAuth::serviceAccount((string) Config::get('fcm.service_account_file'));
        if ($sa === null) {
            error_log('[ailemnerede] FCM servis hesabı dosyası okunamadı');
        }
        return $sa;
    }

    /** @param list<string> $headers @return array{0:int,1:string} */
    private static function http(string $url, string $body, array $headers, int $zamanAsimi = 10): array
    {
        if (self::$httpIslevi !== null) {
            [$status, $resp] = (self::$httpIslevi)('POST', $url, $body, $headers);
            return [(int) $status, (string) $resp];
        }
        return GoogleAuth::http('POST', $url, $body, $headers, $zamanAsimi);
    }
}
