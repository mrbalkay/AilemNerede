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

    /** @param array<string,string> $sa */
    public static function token(array $sa, string $scope): ?string
    {
        $cache = sys_get_temp_dir() . '/ailemnerede-g-' . md5($sa['client_email'] . '|' . $scope) . '.json';
        if (is_readable($cache)) {
            $c = json_decode((string) file_get_contents($cache), true);
            if (is_array($c) && ($c['exp'] ?? 0) > time() + 60) {
                return (string) $c['token'];
            }
        }

        $now = time();
        $header = self::b64((string) json_encode(['alg' => 'RS256', 'typ' => 'JWT']));
        $claims = self::b64((string) json_encode([
            'iss' => $sa['client_email'],
            'scope' => $scope,
            'aud' => $sa['token_uri'] ?? 'https://oauth2.googleapis.com/token',
            'iat' => $now,
            'exp' => $now + 3600,
        ]));
        $signature = '';
        if (!openssl_sign("$header.$claims", $signature, $sa['private_key'], OPENSSL_ALGO_SHA256)) {
            error_log('[ailemnerede] Google JWT imzalanamadı');
            return null;
        }
        $jwt = "$header.$claims." . self::b64($signature);

        [$status, $resp] = self::http(
            'POST',
            $sa['token_uri'] ?? 'https://oauth2.googleapis.com/token',
            http_build_query(['grant_type' => 'urn:ietf:params:oauth:grant-type:jwt-bearer', 'assertion' => $jwt]),
            ['Content-Type: application/x-www-form-urlencoded']
        );
        $json = json_decode($resp, true);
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

    public static function b64(string $s): string
    {
        return rtrim(strtr(base64_encode($s), '+/', '-_'), '=');
    }

    /** @param list<string> $headers @return array{0:int,1:string} */
    public static function http(string $method, string $url, ?string $body, array $headers): array
    {
        $ch = curl_init($url);
        $opts = [
            CURLOPT_CUSTOMREQUEST => $method,
            CURLOPT_HTTPHEADER => $headers,
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_CONNECTTIMEOUT => 5,
            CURLOPT_TIMEOUT => 10,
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
