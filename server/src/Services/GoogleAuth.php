<?php
declare(strict_types=1);

namespace AilemNerede\Services;

/** Google hizmet hesabıyla OAuth erişim jetonu (FCM ve Play Developer API ortak kullanır). */
final class GoogleAuth
{
    /** @return array<string,string>|null */
    public static function serviceAccount(string $file): ?array
    {
        if ($file === '' || !is_readable($file)) {
            return null;
        }
        // .php: JSON metnini döndüren dosya (public_html altında web'den okunamaz); .json: eski biçim
        $raw = str_ends_with($file, '.php') ? (require $file) : file_get_contents($file);
        $sa = is_array($raw) ? $raw : json_decode((string) $raw, true);
        return is_array($sa) && isset($sa['client_email'], $sa['private_key'], $sa['project_id']) ? $sa : null;
    }

    /**
     * @param array<string,string> $sa
     * @param (callable(string,string,?string,list<string>):array{0:int,1:string})|null $http testlerde sahte HTTP
     */
    public static function token(array $sa, string $scope, ?callable $http = null): ?string
    {
        $cache = sys_get_temp_dir() . '/ailemnerede-g-' . md5($sa['client_email'] . '|' . $scope) . '.json';
        if (is_readable($cache)) {
            $c = json_decode((string) file_get_contents($cache), true);
            if (is_array($c) && ($c['exp'] ?? 0) > time() + 60) {
                return (string) $c['token'];
            }
        }

        $now = time();
        [$status, $json] = self::jetonIste($sa, $scope, $http);
        if ($status === -1) {
            error_log('[ailemnerede] Google JWT imzalanamadı');
            return null;
        }
        if ($status !== 200 || !is_array($json) || !isset($json['access_token'])) {
            error_log("[ailemnerede] Google erişim jetonu alınamadı ($status)");
            return null;
        }
        @file_put_contents($cache, json_encode([
            'token' => $json['access_token'],
            'exp' => $now + (int) ($json['expires_in'] ?? 3600),
        ]), LOCK_EX);
        @chmod($cache, 0600);
        return (string) $json['access_token'];
    }

    /**
     * Önbelleğe bakmadan erişim jetonu ister (kurulum denemesi de kullanır). JWT imzalanamazsa [-1, null].
     * @param array<string,string> $sa
     * @param (callable(string,string,?string,list<string>):array{0:int,1:string})|null $http
     * @return array{0:int,1:mixed} HTTP kodu ve çözülmüş yanıt
     */
    public static function jetonIste(array $sa, string $scope, ?callable $http = null): array
    {
        $http ??= [self::class, 'http'];
        $now = time();
        $uri = $sa['token_uri'] ?? 'https://oauth2.googleapis.com/token';
        $header = self::b64((string) json_encode(['alg' => 'RS256', 'typ' => 'JWT']));
        $claims = self::b64((string) json_encode([
            'iss' => $sa['client_email'],
            'scope' => $scope,
            'aud' => $uri,
            'iat' => $now,
            'exp' => $now + 3600,
        ]));
        $signature = '';
        if (!@openssl_sign("$header.$claims", $signature, $sa['private_key'], OPENSSL_ALGO_SHA256)) {
            return [-1, null];
        }
        $jwt = "$header.$claims." . self::b64($signature);
        [$status, $resp] = $http(
            'POST',
            $uri,
            http_build_query(['grant_type' => 'urn:ietf:params:oauth:grant-type:jwt-bearer', 'assertion' => $jwt]),
            ['Content-Type: application/x-www-form-urlencoded']
        );
        return [(int) $status, json_decode((string) $resp, true)];
    }

    public static function b64(string $s): string
    {
        return rtrim(strtr(base64_encode($s), '+/', '-_'), '=');
    }

    /**
     * @param list<string> $headers
     * @param int $zamanAsimi toplam süre sınırı (saniye); bağlantı en çok 5 saniye
     * @return array{0:int,1:string}
     */
    public static function http(string $method, string $url, ?string $body, array $headers, int $zamanAsimi = 10): array
    {
        $ch = curl_init($url);
        $opts = [
            CURLOPT_CUSTOMREQUEST => $method,
            CURLOPT_HTTPHEADER => $headers,
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_CONNECTTIMEOUT => min(5, $zamanAsimi),
            CURLOPT_TIMEOUT => $zamanAsimi,
        ];
        if ($body !== null) {
            $opts[CURLOPT_POSTFIELDS] = $body;
        }
        curl_setopt_array($ch, $opts);
        $resp = curl_exec($ch);
        $status = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
        curl_close($ch);
        return [$status, is_string($resp) ? $resp : ''];
    }
}
