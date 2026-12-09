<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Config;

/**
 * Apple In-App Purchase anahtarının sunucuya kurulması (deploy/apple-iap-kur.php, ailemnerede-guncelle --apple-anahtar).
 *
 * Issuer ID, Key ID ve .p8 içeriği standart girdiden okunur, biçimleri denetlenir, anahtar App Store Server
 * API'de denenir ve config/ altına iki dosya yazılır (izin 640, sahibi çalıştıran kullanıcı, yani sitenin kullanıcısı):
 *   config/apple-iap-anahtari-<KEYID>.php  .p8 metnini döndürür
 *   config/apple-iap.php                   issuer_id, key_id, private_key_file (Config::load store.apple'a ekler)
 * Önce anahtar kendi Key ID'li dosyasına, sonra onu gösteren ayar dosyası yazılır; eski anahtar dosyası ancak ayar
 * yeni anahtarı gösterdikten sonra silinir. Böylece yenileme yarıda kalsa da ayar hiçbir an başka bir anahtarın
 * Key ID'siyle eşleşmez. config.php'ye dokunulmaz. Apple anahtarı reddederse (401) hiçbir şey yazılmaz, önceki
 * anahtar yerinde kalır. Anahtarın kendisi hiçbir çıktıda görünmez.
 * Root, başka bir kullanıcıya ait config/ klasörüne yazmaz (bkz. rootEngeli).
 */
final class AppleIapAnahtari
{
    public const AYAR_DOSYASI = 'apple-iap.php';
    /** Önceki sürümün yazdığı (config.example.php'deki varsayılan) ad; yenilemede silinir */
    public const ANAHTAR_DOSYASI = 'apple-iap-anahtari.php';

    /** Anahtarın dosya adı (Key ID biçimi denetlenmiş olmalı: [A-Z0-9]{10}) */
    public static function anahtarDosyasi(string $keyId): string
    {
        return "apple-iap-anahtari-$keyId.php";
    }

    /**
     * Root ile çalıştırılıp config/ klasörü başka bir kullanıcınınsa yazılmaz: klasörün sahibi geçici dosyayı
     * sembolik bağla değiştirip root'a başka bir dosyayı ezdirebilir. Root iseniz güncelleyici sitenin kullanıcısıyla
     * çalıştırır. Engel yoksa null.
     */
    public static function rootEngeli(string $configDir): ?string
    {
        if (!function_exists('posix_geteuid') || posix_geteuid() !== 0 || @fileowner($configDir) === 0) {
            return null;
        }
        return "Root olarak başka bir kullanıcının config/ klasörüne yazılmaz ($configDir). Root iseniz: ailemnerede-guncelle --apple-anahtar"
            . ' (sitenin kullanıcısıyla çalıştırır); güncelleyici kurulu değilse sitenin kullanıcısıyla: php deploy/apple-iap-kur.php';
    }

    /** Denemede önce canlı, sonra sandbox ortamı (anahtar ikisinde de geçerlidir) */
    private const ORTAMLAR = [
        'Production' => 'api.storekit.itunes.apple.com',
        'Sandbox' => 'api.storekit-sandbox.itunes.apple.com',
    ];

    /** Zararsız deneme isteği: olmayan bir işlem sorulur. Yetki geçerliyse 400/404, değilse 401 döner. */
    private const DENEME_YOLU = '/inApps/v1/transactions/0';

    /** PEM için en çok okunacak satır (sonu gelmeyen girdide takılmamak için) */
    private const EN_COK_SATIR = 200;

    /**
     * Girdiden Issuer ID, Key ID ve PEM'i okur. PEM çok satırlı ya da tek satıra yapışmış olabilir; END satırında
     * okuma biter. $istem her alandan önce alan adıyla çağrılır (issuer_id, key_id, pem).
     * @param resource $girdi
     * @return array{issuer_id:string,key_id:string,pem:string,hatalar:list<string>}
     */
    public static function girdiOku($girdi, ?callable $istem = null): array
    {
        $sonuc = ['issuer_id' => '', 'key_id' => '', 'pem' => '', 'hatalar' => []];
        $satir = static function () use ($girdi): ?string {
            while (($s = fgets($girdi)) !== false) {
                $s = trim(str_replace("\xEF\xBB\xBF", '', $s));
                if ($s !== '') {
                    return $s;
                }
            }
            return null;
        };

        $istem && $istem('issuer_id');
        $sonuc['issuer_id'] = strtolower((string) $satir());
        $istem && $istem('key_id');
        $key = (string) $satir();
        // Apple'dan inen dosyanın adı da kabul edilir: AuthKey_<KEYID>.p8
        if (preg_match('/^AuthKey_([A-Za-z0-9]{10})\.p8$/', $key, $m)) {
            $key = $m[1];
        }
        $sonuc['key_id'] = strtoupper($key);

        $istem && $istem('pem');
        $pem = '';
        $ilk = $satir();
        if ($ilk === null) {
            $sonuc['hatalar'][] = 'Girdi eksik: Issuer ID, Key ID ve .p8 dosyasının içeriği (-----BEGIN PRIVATE KEY----- ile başlayan) gerekir.';
            return $sonuc;
        }
        $pem = $ilk . "\n";
        $n = 0;
        while (!str_contains($pem, '-----END') && $n++ < self::EN_COK_SATIR && ($s = fgets($girdi)) !== false) {
            $pem .= trim($s) . "\n";
        }
        if (!preg_match('/-----BEGIN ((?:EC )?PRIVATE KEY)-----(.*?)-----END \1-----/s', $pem, $m)) {
            $sonuc['hatalar'][] = '.p8 içeriği eksik: "-----BEGIN PRIVATE KEY-----" ile başlayıp "-----END PRIVATE KEY-----" satırıyla biten metnin tamamını yapıştırın.';
            return $sonuc;
        }
        $govde = (string) preg_replace('/\s+/', '', $m[2]);
        $sonuc['pem'] = "-----BEGIN {$m[1]}-----\n" . rtrim(chunk_split($govde, 64, "\n")) . "\n-----END {$m[1]}-----\n";
        return $sonuc;
    }

    /**
     * Biçim denetimi. Hata iletileri anahtarın içeriğini göstermez.
     * @param array{issuer_id:string,key_id:string,pem:string} $g
     * @return list<string>
     */
    public static function denetle(array $g): array
    {
        $h = [];
        if (!preg_match('/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/', $g['issuer_id'])) {
            $h[] = 'Issuer ID biçimi yanlış: 8-4-4-4-12 düzeninde bir kimlik olmalı (App Store Connect > Kullanıcılar ve Erişim > Entegrasyonlar sayfasının üstünde).';
        }
        if (!preg_match('/^[A-Z0-9]{10}$/', $g['key_id'])) {
            $h[] = 'Key ID biçimi yanlış: 10 karakter olmalı (anahtarın satırındaki kimlik; dosya adı AuthKey_KEYID.p8).';
        }
        $k = @openssl_pkey_get_private($g['pem']);
        $d = $k !== false ? openssl_pkey_get_details($k) : false;
        if ($d === false) {
            $h[] = '.p8 içeriği okunamadı: Apple\'dan indirilen dosyanın tamamını değiştirmeden yapıştırın.';
        } elseif ($d['type'] !== OPENSSL_KEYTYPE_EC || ($d['ec']['curve_name'] ?? '') !== 'prime256v1') {
            $h[] = 'Bu anahtar Apple\'ın In-App Purchase anahtarı değil: EC P-256 (prime256v1) anahtarı bekleniyordu.';
        }
        while (openssl_error_string() !== false) {
            // OpenSSL hata kuyruğu boşaltılır (sonraki işlemlere karışmasın)
        }
        return $h;
    }

    /**
     * Anahtarı App Store Server API'de dener (önce canlı, sonra sandbox).
     * tamam: istek yetkilendirildi (400/404/200). reddedildi: 401. belirsiz: ulaşılamadı ya da Apple hatası.
     * @param callable(string,string,?string,list<string>):array{0:int,1:string}|null $http
     * @return array{durum:string,kodlar:array<string,int>}
     */
    public static function dene(string $issuerId, string $keyId, string $pem, string $bundleId, ?callable $http = null): array
    {
        $http ??= [GoogleAuth::class, 'http'];
        $jwt = Magaza::appleJwtUret($issuerId, $keyId, $pem, $bundleId);
        if ($jwt === null) {
            return ['durum' => 'imzalanamadi', 'kodlar' => []];
        }
        $kodlar = [];
        foreach (self::ORTAMLAR as $ad => $host) {
            [$kod] = $http('GET', "https://$host" . self::DENEME_YOLU, null, ['Authorization: Bearer ' . $jwt]);
            $kodlar[$ad] = (int) $kod;
            if (in_array($kodlar[$ad], [200, 400, 404], true)) {
                return ['durum' => 'tamam', 'kodlar' => $kodlar];
            }
        }
        return ['durum' => in_array(401, $kodlar, true) ? 'reddedildi' : 'belirsiz', 'kodlar' => $kodlar];
    }

    /** @param array{durum:string,kodlar:array<string,int>} $s */
    public static function sonucMesaji(array $s, string $bundleId): string
    {
        $kodlar = implode(', ', array_map(
            static fn (string $ad, int $kod): string => "$ad " . ($kod === 0 ? 'bağlantı yok' : "HTTP $kod"),
            array_keys($s['kodlar']),
            $s['kodlar']
        ));
        return match ($s['durum']) {
            'tamam' => "Apple bağlantısı: tamam (anahtar App Store Server API'de kabul edildi; $kodlar).",
            'reddedildi' => "Apple anahtarı reddetti ($kodlar). Denetleyin:\n"
                . "  1) Anahtar \"In-App Purchase\" türünde olmalı: App Store Connect > Kullanıcılar ve Erişim > Entegrasyonlar > In-App Purchase.\n"
                . "     App Store Connect API (Team Keys) anahtarı, TestFlight'a yükleme için kullanılan anahtar, burada geçmez.\n"
                . "  2) Issuer ID, aynı Entegrasyonlar sayfasının üstündeki kimliktir.\n"
                . "  3) Key ID, anahtarın satırındaki 10 karakterdir (dosya adı AuthKey_KEYID.p8); .p8 ile aynı anahtarın olmalı.\n"
                . "  4) Anahtar uygulamanın ekibinde olmalı (paket kimliği $bundleId).\n"
                . "  5) Sunucunun saati doğru olmalı (timedatectl). Anahtar yeni oluşturulduysa birkaç dakika sonra yeniden deneyin.",
            'imzalanamadi' => 'Anahtarla imza atılamadı: .p8 içeriği bozuk olabilir.',
            default => "UYARI: Apple'a şu an ulaşılamadı ya da Apple hata döndürdü ($kodlar); anahtar doğrulanamadı.\n"
                . 'Sonra yeniden deneyin: ailemnerede-guncelle --apple-anahtar --dene (ya da php deploy/apple-iap-kur.php --dene)',
        };
    }

    /**
     * Girdiyi okur, denetler, Apple'da dener ve kaydeder. Dönen değer çıkış kodudur (0 kaydedildi, 1 kaydedilmedi).
     * @param resource $girdi
     * @param callable(string):void $yaz
     */
    public static function kur(string $configDir, $girdi, callable $yaz, ?callable $istem = null, ?callable $http = null): int
    {
        // Girdi istenmeden önce: anahtar boşuna yapıştırılmasın
        $engel = self::rootEngeli($configDir);
        if ($engel !== null) {
            $yaz("HATA: $engel");
            $yaz('Anahtar kaydedilmedi.');
            return 1;
        }
        $g = self::girdiOku($girdi, $istem);
        $hatalar = $g['hatalar'] !== [] ? $g['hatalar'] : self::denetle($g);
        if ($hatalar !== []) {
            foreach ($hatalar as $h) {
                $yaz("HATA: $h");
            }
            $yaz('Anahtar kaydedilmedi.');
            return 1;
        }
        $bundle = self::bundleId();
        $yaz("Apple'a soruluyor (App Store Server API, Key ID {$g['key_id']})...");
        $s = self::dene($g['issuer_id'], $g['key_id'], $g['pem'], $bundle, $http);
        if ($s['durum'] === 'reddedildi' || $s['durum'] === 'imzalanamadi') {
            $yaz(self::sonucMesaji($s, $bundle));
            $yaz('Anahtar kaydedilmedi; önceki anahtar (varsa) yerinde duruyor.');
            return 1;
        }
        try {
            self::yaz($configDir, $g['issuer_id'], $g['key_id'], $g['pem']);
        } catch (\RuntimeException $e) {
            $yaz('HATA: ' . $e->getMessage());
            $yaz('Anahtar kaydedilmedi; önceki anahtar (varsa) yerinde duruyor.');
            return 1;
        }
        $yaz('Anahtar kaydedildi: config/' . self::AYAR_DOSYASI . ' ve config/' . self::anahtarDosyasi($g['key_id']) . ' (izin 640). config.php değişmedi.');
        $yaz(self::sonucMesaji($s, $bundle));
        return 0;
    }

    /** Kayıtlı anahtarı Apple'da dener. Çıkış kodu: 0 kabul edildi, 1 yok ya da reddedildi, 3 doğrulanamadı. */
    public static function kayitliyiDene(callable $yaz, ?callable $http = null): int
    {
        if (!Magaza::appleConfigured()) {
            $yaz('Apple IAP anahtarı: yok. Kurmak için: ailemnerede-guncelle --apple-anahtar');
            return 1;
        }
        $bundle = self::bundleId();
        $s = self::dene((string) Config::get('store.apple.issuer_id'), (string) Config::get('store.apple.key_id'), (string) Magaza::appleKey(), $bundle, $http);
        $yaz(self::sonucMesaji($s, $bundle));
        return match ($s['durum']) {
            'tamam' => 0,
            'belirsiz' => 3,
            default => 1,
        };
    }

    /** 'var' ya da 'yok' (gizli bilgi içermez) */
    public static function durum(): string
    {
        return Magaza::appleConfigured() ? 'var' : 'yok';
    }

    /**
     * Önce anahtar kendi Key ID'li dosyasına, sonra onu gösteren ayar dosyası yazılır, en son eski anahtar dosyaları
     * silinir. Ayar yazılamazsa yeni anahtar dosyası geri alınır: eski ayar eski anahtarını göstermeyi sürdürür.
     */
    public static function yaz(string $configDir, string $issuerId, string $keyId, string $pem): void
    {
        $engel = self::rootEngeli($configDir);
        if ($engel !== null) {
            throw new \RuntimeException($engel);
        }
        $ad = self::anahtarDosyasi($keyId);
        $anahtar = $configDir . '/' . $ad;
        $vardi = is_file($anahtar);
        self::dosyaYaz($anahtar, "<?php\n// Apple In-App Purchase anahtarı (.p8). deploy/apple-iap-kur.php yazdı: " . gmdate('Y-m-d H:i')
            . " UTC\n// Doğrudan istendiğinde çıktı vermez. Gizlidir: paylaşmayın.\nreturn " . var_export($pem, true) . ";\n");
        try {
            self::dosyaYaz($configDir . '/' . self::AYAR_DOSYASI, "<?php\n// Apple In-App Purchase anahtarının kimliği (store.apple'a eklenir, config.php'deki değerlerin yerine geçer).\n"
                . '// deploy/apple-iap-kur.php yazdı: ' . gmdate('Y-m-d H:i') . " UTC. Değiştirmek için: ailemnerede-guncelle --apple-anahtar\n"
                . "return [\n    'issuer_id' => " . var_export($issuerId, true) . ",\n    'key_id' => " . var_export($keyId, true)
                . ",\n    'private_key_file' => __DIR__ . '/" . $ad . "',\n];\n");
        } catch (\RuntimeException $e) {
            if (!$vardi) {
                @unlink($anahtar);
            }
            throw $e;
        }
        foreach (glob($configDir . '/apple-iap-anahtari*.php') ?: [] as $f) {
            $b = basename($f);
            if ($b !== $ad && preg_match('/^apple-iap-anahtari(-[A-Z0-9]{10})?\.php$/', $b) === 1) {
                @unlink($f);
            }
        }
    }

    private static function bundleId(): string
    {
        return (string) Config::get('store.apple.bundle_id', Config::get('mobile.ios_bundle_id', ''));
    }

    /**
     * Geçici dosya + taşıma: yarım dosya kalmaz. Geçici dosya rastgele adla, yalnızca yoksa (sembolik bağı izlemeden)
     * ve doğrudan 640 izinle açılır (umask); anahtar hiçbir an herkese okunur olmaz. Sahiplik değiştirilmez.
     */
    private static function dosyaYaz(string $dosya, string $icerik): void
    {
        $dir = dirname($dosya);
        $tmp = $dir . '/.apple-iap-' . bin2hex(random_bytes(8));
        $h = false;
        if (is_dir($dir) && is_writable($dir)) {
            $umask = umask(0137);
            $h = @fopen($tmp, 'x');
            umask($umask);
        }
        if ($h === false) {
            throw new \RuntimeException("config/ klasörüne yazılamıyor ($dir). Sitenin kullanıcısıyla çalıştırın; root iseniz: ailemnerede-guncelle --apple-anahtar");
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
