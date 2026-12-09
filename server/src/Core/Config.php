<?php
declare(strict_types=1);

namespace AilemNerede\Core;

final class Config
{
    /** @var array<string,mixed> */
    private static array $data = [];

    /** Ortam değişkeni eşlemeleri: AN_DB_HOST → db.host */
    private const ENV_MAP = [
        'AN_DB_HOST' => 'db.host',
        'AN_DB_PORT' => 'db.port',
        'AN_DB_NAME' => 'db.name',
        'AN_DB_USER' => 'db.user',
        'AN_DB_PASS' => 'db.pass',
        'AN_APP_ENV' => 'app.env',
        'AN_APP_DEBUG' => 'app.debug',
        'AN_BASE_URL' => 'app.base_url',
        'AN_FCM_ENABLED' => 'fcm.enabled',
        'AN_IOS_LATEST' => 'mobile.ios_latest_version',
        'AN_ANDROID_LATEST' => 'mobile.android_latest_version',
        'AN_APP_STORE_URL' => 'mobile.app_store_url',
        'AN_INSURANCE_AGENCY_NAME' => 'insurance.agency_name',
        'AN_INSURANCE_AGENCY_EMAIL' => 'insurance.agency_email',
        'AN_AFAD_URL' => 'disaster.afad_url',
    ];

    public static function load(string $dir): void
    {
        $example = require $dir . '/config.example.php';
        $local = is_file($dir . '/config.php') ? require $dir . '/config.php' : [];
        self::$data = array_replace_recursive($example, is_array($local) ? $local : []);

        // Apple In-App Purchase anahtarı (deploy/apple-iap-kur.php yazar): config.php'ye dokunmadan
        // store.apple'ın kimlik alanlarını verir; varsa config.php'deki değerlerin yerine geçer. Okunamazsa yok sayılır.
        $apple = is_readable($dir . '/apple-iap.php') ? require $dir . '/apple-iap.php' : null;
        if (is_array($apple)) {
            foreach (['issuer_id', 'key_id', 'private_key_file'] as $k) {
                if (is_string($apple[$k] ?? null) && $apple[$k] !== '') {
                    self::$data['store']['apple'][$k] = $apple[$k];
                }
            }
        }

        // Firebase hizmet hesabı (deploy/firebase-kur.php yazar): config.php'ye dokunmadan fcm'yi açar ve hesap
        // dosyasını gösterir; varsa config.php'deki değerlerin yerine geçer. Okunamazsa yok sayılır.
        $firebase = is_readable($dir . '/firebase.php') ? require $dir . '/firebase.php' : null;
        if (is_array($firebase)) {
            if (is_bool($firebase['enabled'] ?? null)) {
                self::$data['fcm']['enabled'] = $firebase['enabled'];
            }
            if (is_string($firebase['service_account_file'] ?? null) && $firebase['service_account_file'] !== '') {
                self::$data['fcm']['service_account_file'] = $firebase['service_account_file'];
            }
        }

        foreach (self::ENV_MAP as $env => $key) {
            $value = getenv($env);
            if ($value !== false && $value !== '') {
                if (in_array(strtolower($value), ['true', 'false'], true)) {
                    $value = strtolower($value) === 'true';
                }
                self::set($key, $value);
            }
        }
    }

    /** Kurulum sihirbazı tamamlandı mı (config/kurulum-kilidi.php) */
    public static function installed(): bool
    {
        return is_file(AN_KOK . '/config/kurulum-kilidi.php');
    }

    public static function get(string $key, mixed $default = null): mixed
    {
        $node = self::$data;
        foreach (explode('.', $key) as $part) {
            if (!is_array($node) || !array_key_exists($part, $node)) {
                return $default;
            }
            $node = $node[$part];
        }
        return $node;
    }

    public static function set(string $key, mixed $value): void
    {
        $node = &self::$data;
        foreach (explode('.', $key) as $part) {
            if (!isset($node[$part]) || !is_array($node[$part])) {
                $node[$part] = $node[$part] ?? [];
            }
            $node = &$node[$part];
        }
        $node = $value;
    }
}
