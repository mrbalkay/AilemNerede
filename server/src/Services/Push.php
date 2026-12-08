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
     * @param list<int> $userIds
     * @param array<string,scalar> $data
     */
    public static function toUsers(
        array $userIds,
        string $title,
        string $body,
        array $data = [],
        string $channel = 'alerts',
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
        $devices = Db::all(
            "SELECT id, platform, push_token FROM devices
              WHERE user_id IN ($in) AND push_token IS NOT NULL AND platform <> 'web'",
            $userIds
        );
        $kayit = ['users' => $userIds, 'title' => $title, 'body' => $body, 'data' => $data, 'devices' => count($devices)];
        self::$sent[] = $kayit;
        if (Config::get('app.env') === 'test') {
            // Testlerde gönderimler dosyaya da yazılır (Mailer gibi): uçtan uca testte incelenir
            @file_put_contents(sys_get_temp_dir() . '/ailemnerede-test-push.jsonl', json_encode($kayit, JSON_UNESCAPED_UNICODE) . "\n", FILE_APPEND | LOCK_EX);
        }

        if (!Config::get('fcm.enabled') || $devices === []) {
            return;
        }
        $sa = self::serviceAccount();
        if ($sa === null) {
            return;
        }
        $access = self::accessToken($sa);
        if ($access === null) {
            return;
        }

        $strData = array_map(static fn ($v) => is_bool($v) ? ($v ? '1' : '0') : (string) $v, $data);
        $strData['channel'] = $channel;

        foreach ($devices as $d) {
            $message = ['token' => $d['push_token'], 'data' => $strData];
            if ($dataOnly) {
                $message['android'] = ['priority' => 'HIGH'];
                $message['apns'] = [
                    'headers' => ['apns-priority' => '5', 'apns-push-type' => 'background'],
                    'payload' => ['aps' => ['content-available' => 1]],
                ];
            } else {
                $message['notification'] = ['title' => $title, 'body' => $body];
                $message['android'] = [
                    'priority' => 'HIGH',
                    'notification' => ['channel_id' => $channel, 'sound' => 'default'],
                ];
                $message['apns'] = [
                    'headers' => ['apns-priority' => '10', 'apns-push-type' => 'alert'],
                    'payload' => ['aps' => [
                        'sound' => 'default',
                        'interruption-level' => $channel === 'sos' ? 'time-sensitive' : 'active',
                    ]],
                ];
            }

            [$status, $resp] = self::http(
                'https://fcm.googleapis.com/v1/projects/' . rawurlencode((string) $sa['project_id']) . '/messages:send',
                json_encode(['message' => $message], JSON_UNESCAPED_UNICODE) ?: '{}',
                ['Authorization: Bearer ' . $access, 'Content-Type: application/json']
            );
            if ($status === 404 || ($status === 400 && str_contains($resp, 'registration token'))) {
                Db::run('UPDATE devices SET push_token = NULL WHERE id = ?', [$d['id']]);
            } elseif ($status >= 300) {
                error_log("[ailemnerede] FCM $status: " . substr($resp, 0, 300));
            }
        }
    }

    /** @return array<string,string>|null */
    private static function serviceAccount(): ?array
    {
        $sa = GoogleAuth::serviceAccount((string) Config::get('fcm.service_account_file'));
        if ($sa === null) {
            error_log('[ailemnerede] FCM servis hesabı dosyası okunamadı');
        }
        return $sa;
    }

    /** @param array<string,string> $sa */
    private static function accessToken(array $sa): ?string
    {
        return GoogleAuth::token($sa, 'https://www.googleapis.com/auth/firebase.messaging');
    }

    /** @param list<string> $headers @return array{0:int,1:string} */
    private static function http(string $url, string $body, array $headers): array
    {
        return GoogleAuth::http('POST', $url, $body, $headers);
    }
}
