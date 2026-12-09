<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Config;

/**
 * Firebase hizmet hesabının sunucuya kurulması (deploy/firebase-kur.php, ailemnerede-guncelle --firebase-anahtar).
 *
 * Firebase konsolundan indirilen hizmet hesabı JSON'u standart girdiden okunur, biçimi denetlenir, Google'dan FCM
 * kapsamlı bir erişim jetonu alınarak denenir (hiçbir bildirim gönderilmez) ve config/ altına iki dosya yazılır
 * (izin 640, sahibi çalıştıran kullanıcı, yani sitenin kullanıcısı):
 *   config/firebase-hizmet-hesabi.php  JSON metnini döndürür (GoogleAuth::serviceAccount okur; web'den indirilemez)
 *   config/firebase.php                enabled => true, service_account_file (Config::load fcm'ye ekler)
 * Önce hesap, sonra onu gösteren ayar yazılır. config.php'ye dokunulmaz. Google hesabı reddederse hiçbir şey
 * yazılmaz, önceki hesap yerinde kalır. Özel anahtar hiçbir çıktıda görünmez.
 * Root, başka bir kullanıcıya ait config/ klasörüne yazmaz (bkz. rootEngeli).
 */
final class FirebaseAnahtari
{
    public const AYAR_DOSYASI = 'firebase.php';
    /** config.example.php'deki varsayılan ad (KURULUM.md'nin eski elle kurulum adımları da bunu yazar) */
    public const HESAP_DOSYASI = 'firebase-hizmet-hesabi.php';
    public const KAPSAM = 'https://www.googleapis.com/auth/firebase.messaging';

    /** JSON için en çok okunacak satır ve bayt (sonu gelmeyen girdide takılmamak için) */
    private const EN_COK_SATIR = 200;
    private const EN_COK_BAYT = 65536;

    /** Kabul edilen jeton adresi: imzalı onay yalnızca Google'a gider */
    private const TOKEN_URI = 'https://oauth2.googleapis.com/token';

    /** Root olarak başka bir kullanıcının config/ klasörüne yazılmaz (AppleIapAnahtari::rootEngeli ile aynı gerekçe) */
    public static function rootEngeli(string $configDir): ?string
    {
        if (!function_exists('posix_geteuid') || posix_geteuid() !== 0 || @fileowner($configDir) === 0) {
            return null;
        }
        return "Root olarak başka bir kullanıcının config/ klasörüne yazılmaz ($configDir). Root iseniz: ailemnerede-guncelle --firebase-anahtar"
            . ' (sitenin kullanıcısıyla çalıştırır); güncelleyici kurulu değilse sitenin kullanıcısıyla: php deploy/firebase-kur.php';
    }

    /**
     * Girdiden hizmet hesabı JSON'unu okur: çok satırlı (indirilen dosya) ya da tek satır olabilir; JSON tamamlanınca
     * okuma biter (terminalde yapıştırmanın sonu beklenmez). $istem okumadan önce 'json' ile çağrılır.
     * @param resource $girdi
     * @return array{hesap:?array<string,mixed>,hatalar:list<string>}
     */
    public static function girdiOku($girdi, ?callable $istem = null): array
    {
        $istem && $istem('json');
        $metin = '';
        $n = 0;
        while ($n++ < self::EN_COK_SATIR && strlen($metin) < self::EN_COK_BAYT && ($s = fgets($girdi)) !== false) {
            $metin .= str_replace("\xEF\xBB\xBF", '', $s);
            if (trim($metin) === '' || !str_contains($s, '}')) {
                continue;
            }
            $j = json_decode(trim($metin), true);
            if (is_array($j)) {
                return ['hesap' => $j, 'hatalar' => []];
            }
        }
        $hata = trim($metin) === ''
            ? 'Girdi boş: Firebase hizmet hesabı JSON dosyasının tamamı ({ ile başlayıp } ile biten metin) gerekir.'
            : 'JSON okunamadı: indirilen hizmet hesabı dosyasının tamamını değiştirmeden yapıştırın ({ ile başlayıp } ile biter).';
        return ['hesap' => null, 'hatalar' => [$hata]];
    }

    /**
     * Biçim denetimi. Hata iletileri anahtarın içeriğini göstermez.
     * @param array<string,mixed> $sa
     * @return list<string>
     */
    public static function denetle(array $sa): array
    {
        $h = [];
        if (($sa['type'] ?? null) !== 'service_account') {
            $h[] = "Bu bir hizmet hesabı anahtarı değil (\"type\": \"service_account\" bekleniyordu). Firebase konsolu > Proje ayarları > Hizmet hesapları > Yeni özel anahtar oluştur.";
        }
        if (!is_string($sa['project_id'] ?? null) || !preg_match('/^[a-z][a-z0-9-]{4,61}[a-z0-9]$/', $sa['project_id'])) {
            $h[] = 'project_id eksik ya da biçimi yanlış (Firebase proje kimliği, ör. ailem-nerede-1a2b3).';
        }
        if (!is_string($sa['client_email'] ?? null) || !preg_match('/^[a-z0-9._-]+@[a-z0-9-]+\.iam\.gserviceaccount\.com$/', $sa['client_email'])) {
            $h[] = 'client_email eksik ya da bir hizmet hesabı adresi değil (…@….iam.gserviceaccount.com).';
        }
        $pem = is_string($sa['private_key'] ?? null) ? $sa['private_key'] : '';
        $k = $pem !== '' ? @openssl_pkey_get_private($pem) : false;
        $d = $k !== false ? openssl_pkey_get_details($k) : false;
        if ($d === false) {
            $h[] = 'private_key okunamadı: dosyanın tamamını değiştirmeden yapıştırın ("-----BEGIN PRIVATE KEY-----" içeren alan).';
        } elseif ($d['type'] !== OPENSSL_KEYTYPE_RSA) {
            $h[] = 'private_key bir RSA anahtarı değil: Google hizmet hesabı anahtarı bekleniyordu.';
        }
        if (isset($sa['token_uri']) && $sa['token_uri'] !== self::TOKEN_URI) {
            $h[] = 'token_uri beklenmeyen bir adres (' . self::TOKEN_URI . ' olmalı): dosya değiştirilmiş olabilir.';
        }
        while (openssl_error_string() !== false) {
            // OpenSSL hata kuyruğu boşaltılır (sonraki işlemlere karışmasın)
        }
        return $h;
    }

    /**
     * Hesabı Google'da dener: FCM kapsamlı erişim jetonu istenir (önbelleğe bakılmaz, bildirim gönderilmez).
     * tamam: jeton alındı. reddedildi: 400/401/403 (anahtar silinmiş, iptal edilmiş ya da imza geçersiz).
     * belirsiz: ulaşılamadı ya da Google hatası. imzalanamadi: anahtarla imza atılamadı.
     * @param array<string,mixed> $sa
     * @return array{durum:string,kod:int}
     */
    public static function dene(array $sa, ?callable $http = null): array
    {
        [$kod, $json] = GoogleAuth::jetonIste($sa, self::KAPSAM, $http);
        if ($kod === -1) {
            return ['durum' => 'imzalanamadi', 'kod' => 0];
        }
        if ($kod === 200 && is_array($json) && is_string($json['access_token'] ?? null)) {
            return ['durum' => 'tamam', 'kod' => $kod];
        }
        return ['durum' => in_array($kod, [400, 401, 403], true) ? 'reddedildi' : 'belirsiz', 'kod' => $kod];
    }

    /** @param array{durum:string,kod:int} $s */
    public static function sonucMesaji(array $s): string
    {
        $kod = $s['kod'] === 0 ? 'bağlantı yok' : "HTTP {$s['kod']}";
        return match ($s['durum']) {
            'tamam' => "Firebase bağlantısı: tamam (Google FCM erişim jetonu verdi; $kod). Bildirim gönderilmedi.",
            'reddedildi' => "Google hizmet hesabını reddetti ($kod). Denetleyin:\n"
                . "  1) Anahtar silinmiş ya da iptal edilmiş olabilir: Firebase konsolu > Proje ayarları > Hizmet hesapları >\n"
                . "     Yeni özel anahtar oluştur ile yeni bir JSON indirin ve yeniden kurun.\n"
                . "  2) Dosyanın tamamı değiştirilmeden yapıştırılmalı.\n"
                . '  3) Sunucunun saati doğru olmalı (timedatectl).',
            'imzalanamadi' => 'Anahtarla imza atılamadı: private_key bozuk olabilir.',
            default => "UYARI: Google'a şu an ulaşılamadı ya da Google hata döndürdü ($kod); hesap doğrulanamadı.\n"
                . 'Sonra yeniden deneyin: ailemnerede-guncelle --firebase-anahtar --dene (ya da php deploy/firebase-kur.php --dene)',
        };
    }

    /**
     * Girdiyi okur, denetler, Google'da dener ve kaydeder. Dönen değer çıkış kodudur (0 kaydedildi, 1 kaydedilmedi).
     * @param resource $girdi
     * @param callable(string):void $yaz
     */
    public static function kur(string $configDir, $girdi, callable $yaz, ?callable $istem = null, ?callable $http = null): int
    {
        // Girdi istenmeden önce: anahtar boşuna yapıştırılmasın
        $engel = self::rootEngeli($configDir);
        if ($engel !== null) {
            $yaz("HATA: $engel");
            $yaz('Hizmet hesabı kaydedilmedi.');
            return 1;
        }
        $g = self::girdiOku($girdi, $istem);
        $sa = $g['hesap'];
        $hatalar = $sa === null ? $g['hatalar'] : self::denetle($sa);
        if ($sa === null || $hatalar !== []) {
            foreach ($hatalar as $h) {
                $yaz("HATA: $h");
            }
            $yaz('Hizmet hesabı kaydedilmedi.');
            return 1;
        }
        $yaz("Google'a soruluyor (Firebase projesi {$sa['project_id']}, FCM erişim jetonu)...");
        $s = self::dene($sa, $http);
        if ($s['durum'] === 'reddedildi' || $s['durum'] === 'imzalanamadi') {
            $yaz(self::sonucMesaji($s));
            $yaz('Hizmet hesabı kaydedilmedi; önceki hesap (varsa) yerinde duruyor.');
            return 1;
        }
        try {
            self::yaz($configDir, $sa);
        } catch (\RuntimeException $e) {
            $yaz('HATA: ' . $e->getMessage());
            $yaz('Hizmet hesabı kaydedilmedi.');
            return 1;
        }
        $yaz('Hizmet hesabı kaydedildi: config/' . self::AYAR_DOSYASI . ' ve config/' . self::HESAP_DOSYASI
            . ' (izin 640). Bildirimler (FCM) açıldı. config.php değişmedi.');
        $yaz(self::sonucMesaji($s));
        return 0;
    }

    /** Kayıtlı hesabı Google'da dener. Çıkış kodu: 0 kabul edildi, 1 yok ya da reddedildi, 3 doğrulanamadı. */
    public static function kayitliyiDene(callable $yaz, ?callable $http = null): int
    {
        $sa = self::kayitli();
        if ($sa === null) {
            $yaz('Firebase hizmet hesabı: yok. Kurmak için: ailemnerede-guncelle --firebase-anahtar');
            return 1;
        }
        $s = self::dene($sa, $http);
        $yaz(self::sonucMesaji($s));
        return match ($s['durum']) {
            'tamam' => 0,
            'belirsiz' => 3,
            default => 1,
        };
    }

    /** 'var' (fcm açık ve hesap okunuyor) ya da 'yok'; gizli bilgi içermez */
    public static function durum(): string
    {
        return self::kayitli() !== null ? 'var' : 'yok';
    }

    /** @return array<string,string>|null fcm açıksa okunan hesap */
    private static function kayitli(): ?array
    {
        if (Config::get('fcm.enabled') !== true) {
            return null;
        }
        return GoogleAuth::serviceAccount((string) Config::get('fcm.service_account_file', ''));
    }

    /**
     * Önce hesap dosyası, sonra onu gösteren ayar yazılır. Ayar yazılamazsa ve hesap dosyası yeni oluşturulduysa geri alınır.
     * @param array<string,mixed> $sa
     */
    public static function yaz(string $configDir, array $sa): void
    {
        $engel = self::rootEngeli($configDir);
        if ($engel !== null) {
            throw new \RuntimeException($engel);
        }
        $hesap = $configDir . '/' . self::HESAP_DOSYASI;
        $vardi = is_file($hesap);
        $json = (string) json_encode($sa, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
        self::dosyaYaz($hesap, "<?php\n// Firebase hizmet hesabı (FCM). deploy/firebase-kur.php yazdı: " . gmdate('Y-m-d H:i')
            . " UTC\n// Doğrudan istendiğinde çıktı vermez. Gizlidir: paylaşmayın.\nreturn " . var_export($json, true) . ";\n");
        try {
            self::dosyaYaz($configDir . '/' . self::AYAR_DOSYASI, "<?php\n// Firebase Cloud Messaging (fcm'ye eklenir, config.php'deki değerlerin yerine geçer).\n"
                . '// deploy/firebase-kur.php yazdı: ' . gmdate('Y-m-d H:i') . " UTC. Değiştirmek için: ailemnerede-guncelle --firebase-anahtar\n"
                . "return [\n    'enabled' => true,\n    'service_account_file' => __DIR__ . '/" . self::HESAP_DOSYASI . "',\n];\n");
        } catch (\RuntimeException $e) {
            if (!$vardi) {
                @unlink($hesap);
            }
            throw $e;
        }
    }

    /**
     * Geçici dosya + taşıma: yarım dosya kalmaz. Geçici dosya rastgele adla, yalnızca yoksa (sembolik bağı izlemeden)
     * ve doğrudan 640 izinle açılır (umask); anahtar hiçbir an herkese okunur olmaz. Sahiplik değiştirilmez.
     */
    private static function dosyaYaz(string $dosya, string $icerik): void
    {
        $dir = dirname($dosya);
        $tmp = $dir . '/.firebase-' . bin2hex(random_bytes(8));
        $h = false;
        if (is_dir($dir) && is_writable($dir)) {
            $umask = umask(0137);
            $h = @fopen($tmp, 'x');
            umask($umask);
        }
        if ($h === false) {
            throw new \RuntimeException("config/ klasörüne yazılamıyor ($dir). Sitenin kullanıcısıyla çalıştırın; root iseniz: ailemnerede-guncelle --firebase-anahtar");
        }
        $ok = fwrite($h, $icerik) === strlen($icerik);
        $ok = fclose($h) && $ok;
        if (!$ok || !@rename($tmp, $dosya)) {
            @unlink($tmp);
            throw new \RuntimeException('config/' . basename($dosya) . ' yazılamadı. config/ klasörünün sahibini ve iznini denetleyin.');
        }
        if (function_exists('opcache_invalidate')) {
            @opcache_invalidate($dosya, true);
        }
    }
}
