<?php
declare(strict_types=1);

namespace AilemNerede\Setup;

use AilemNerede\Admin\IpList;
use AilemNerede\Admin\Totp;
use AilemNerede\Core\Config;
use AilemNerede\Core\Db;
use AilemNerede\Services\Mailer;
use AilemNerede\Services\Migrator;

/**
 * setup.php kurulum sihirbazı. Erişim, SSH ile üretilen ve 2 saat geçerli bir anahtarla açılır.
 * Adımlar sırayla ilerler; tamamlanan adımlar diskten (config.php, tablolar, yönetici) doğrulandığı için
 * yarıda kalan kurulum yeni bir oturumda kaldığı yerden sürer. Bitince kilitlenir.
 */
final class Wizard
{
    private const STEPS = [
        'anahtar' => 'Anahtar',
        'denetim' => 'Sunucu',
        'mysql' => 'MySQL',
        'tablolar' => 'Tablolar',
        'site' => 'Site ve KVKK',
        'yonetici' => 'Yönetici',
        'guvenlik' => 'Güvenlik',
        'bitti' => 'Bitti',
    ];
    private const KEY_TTL = 7200;
    private const KEY_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    private const PRIVATE_PROBES = ['/src/bootstrap.php', '/config/config.php', '/database/migrations/001_temel.php', '/cron/temizlik.php'];
    /** PHP olmayan bir özel dosya: nginx ek dosyası (deploy/hestia-nginx.conf) kurulmadıysa düz metin sunulur */
    private const STATIC_PROBE = '/deploy/hestia-nginx.conf';

    // -----------------------------------------------------------------------------------------
    // Komut satırı
    // -----------------------------------------------------------------------------------------

    /** @param list<string> $argv */
    public static function cli(array $argv): int
    {
        if (($argv[1] ?? '') !== 'anahtar') {
            echo "Kullanım: php setup.php anahtar\n  Web kurulum sihirbazı için 2 saat geçerli bir anahtar üretir.\n";
            return 2;
        }
        if (Config::installed()) {
            echo "Kurulum tamamlanmış. Yeniden kurmak için config/kurulum-kilidi.php dosyasını silin.\n";
            return 1;
        }
        if (!is_writable(dirname(self::keyFile()))) {
            echo "config/ klasörüne yazılamıyor: " . dirname(self::keyFile()) . "\n";
            return 1;
        }
        $key = '';
        for ($i = 0; $i < 24; $i++) {
            $key .= self::KEY_ALPHABET[random_int(0, strlen(self::KEY_ALPHABET) - 1)];
        }
        self::writePhp(self::keyFile(), ['hash' => password_hash($key, PASSWORD_DEFAULT), 'expires' => time() + self::KEY_TTL]);
        // Root ile çalıştırıldıysa dosyayı site sahibine ver: PHP-FPM o kullanıcıyla çalışır ve okuyabilmeli
        if (function_exists('posix_getuid') && posix_getuid() === 0) {
            $dir = dirname(self::keyFile());
            @chown(self::keyFile(), (int) fileowner($dir));
            @chgrp(self::keyFile(), (int) filegroup($dir));
        }
        $url = rtrim((string) Config::get('app.base_url'), '/') . '/setup.php';
        echo "Kurulum anahtarı (2 saat geçerli):\n\n    $key\n\n";
        echo "Tarayıcıda $url adresini açın ve bu anahtarı girin.\n";
        echo "Yeni anahtar üretirseniz eskisi geçersiz olur.\n";
        return 0;
    }

    // -----------------------------------------------------------------------------------------
    // Web
    // -----------------------------------------------------------------------------------------

    public static function web(): void
    {
        try {
            self::webSteps();
        } catch (\Throwable $e) {
            // Kurulum öncesi boş bir 500 yerine nedeni göster (kurulum anahtarı olmadan da görülür;
            // ileti dosya yolu içerebilir, sır içermez)
            error_log('Kurulum sihirbazı: ' . $e->getMessage() . ' @ ' . $e->getFile() . ':' . $e->getLine());
            if (!headers_sent()) {
                http_response_code(500);
            }
            self::render('Sihirbaz çalıştırılamadı', null, '<h1>Sihirbaz çalıştırılamadı</h1><p>Sunucu şu hatayı verdi:</p>'
                . '<pre class="kod">' . self::e($e->getMessage()) . '</pre>'
                . '<p>Sık nedenler:</p><ul class="liste">'
                . '<li>Dosyalar ya da <code>php setup.php anahtar</code> komutu root ile çalıştırıldı. SSH ile: <code>chown -R KULLANICI:KULLANICI /home/KULLANICI/web/' . self::e(self::host()) . '/public_html</code></li>'
                . '<li>Paketin bir kısmı yüklenmedi (<code>src/</code>, <code>config/</code> klasörleri <code>setup.php</code> ile aynı yerde olmalı).</li>'
                . '</ul><p><a class="dugme" href="setup.php">Yeniden dene</a></p>');
        }
    }

    private static function webSteps(): void
    {
        header('Content-Type: text/html; charset=utf-8');
        header('Cache-Control: no-store');
        header('X-Robots-Tag: noindex, nofollow');
        header('X-Frame-Options: DENY');
        header('X-Content-Type-Options: nosniff');
        header('Referrer-Policy: no-referrer');
        header("Content-Security-Policy: default-src 'self'; frame-ancestors 'none'; form-action 'self'; base-uri 'none'");

        if (Config::installed()) {
            http_response_code(403);
            self::render('Kurulum tamamlandı', null, '<p>Kurulum tamamlandı. Güvenlik için <code>setup.php</code> dosyasını silebilirsiniz.</p>'
                . '<p><a class="dugme" href="/yonetim">Yönetim paneline git</a></p>');
            return;
        }

        $post = ($_SERVER['REQUEST_METHOD'] ?? 'GET') === 'POST';
        $key = self::loadKey();
        if ($key === null) {
            if ($post) {
                http_response_code(403);
            }
            self::render('Kurulum anahtarı gerekli', null, self::noKeyHtml(is_file(self::keyFile())));
            return;
        }

        self::startSession();
        if ($post && !hash_equals((string) ($_SESSION['csrf'] ?? ''), (string) ($_POST['csrf'] ?? ''))) {
            http_response_code(400);
            self::render('Oturum doğrulanamadı', null, '<p>Form süresi dolmuş olabilir. Sayfayı yenileyip tekrar deneyin.</p><p><a class="dugme" href="setup.php">Sihirbaza dön</a></p>');
            return;
        }

        $adim = (string) ($_GET['adim'] ?? '');
        $authed = ($_SESSION['anahtar'] ?? '') === self::fingerprint($key);
        if (!$authed) {
            if ($post && $adim === 'anahtar') {
                $given = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', (string) ($_POST['anahtar'] ?? '')) ?? '');
                if (password_verify($given, (string) $key['hash'])) {
                    session_regenerate_id(true);
                    $_SESSION['anahtar'] = self::fingerprint($key);
                    self::redirect(self::currentStep());
                    return;
                }
                usleep(500000);
                self::step('anahtar', ['Anahtar hatalı. SSH ile ürettiğiniz anahtarı girin.']);
                return;
            }
            if ($adim !== '' && $adim !== 'anahtar') {
                self::redirect('anahtar');
                return;
            }
            self::step('anahtar');
            return;
        }

        $current = self::currentStep();
        $order = array_keys(self::STEPS);
        $idx = array_search($adim, $order, true);
        if ($idx === false || $adim === 'anahtar' || $adim === 'bitti' || $idx > array_search($current, $order, true)) {
            self::redirect($current);
            return;
        }

        if ($post) {
            $errors = self::handle($adim);
            if ($errors === null) {
                return; // işleyici yanıtı kendisi verdi
            }
            if ($errors === []) {
                self::redirect(self::currentStep());
                return;
            }
            self::step($adim, $errors);
            return;
        }
        self::step($adim);
    }

    // -----------------------------------------------------------------------------------------
    // Adım durumu
    // -----------------------------------------------------------------------------------------

    private static function currentStep(): string
    {
        if (empty($_SESSION['denetim']) && !is_file(ConfigWriter::path())) {
            return 'denetim';
        }
        if (!is_file(ConfigWriter::path()) || !self::dbWorks()) {
            return 'mysql';
        }
        try {
            if (Migrator::pending() !== []) {
                return 'tablolar';
            }
        } catch (\Throwable) {
            return 'tablolar';
        }
        if ((ConfigWriter::current()['kurulum']['site'] ?? false) !== true) {
            return 'site';
        }
        if ((int) Db::value('SELECT COUNT(*) FROM admin_users') === 0) {
            return 'yonetici';
        }
        return 'guvenlik';
    }

    private static function dbWorks(): bool
    {
        try {
            Db::pdo()->query('SELECT 1');
            return true;
        } catch (\Throwable) {
            return false;
        }
    }

    /** @return list<string>|null boş dizi: başarı (yönlendir); null: yanıt verildi */
    private static function handle(string $adim): ?array
    {
        return match ($adim) {
            'denetim' => self::postDenetim(),
            'mysql' => self::postMysql(),
            'tablolar' => self::postTablolar(),
            'site' => self::postSite(),
            'yonetici' => self::postYonetici(),
            'guvenlik' => self::postGuvenlik(),
            default => [],
        };
    }

    // -----------------------------------------------------------------------------------------
    // Adım işleyicileri
    // -----------------------------------------------------------------------------------------

    /** @return list<array{0:string,1:bool,2:string}> [ad, geçti mi, açıklama] */
    private static function checks(): array
    {
        $https = self::isHttps();
        $local = self::isLocal();
        $out = [['PHP 8.1 veya üstü', PHP_VERSION_ID >= 80100, 'Kurulu: ' . PHP_VERSION]];
        foreach (['pdo_mysql', 'curl', 'openssl', 'mbstring'] as $ext) {
            $out[] = ["$ext eklentisi", extension_loaded($ext), extension_loaded($ext) ? 'Yüklü' : 'Hestia: PHP sürümünüzün eklentisini kurun'];
        }
        $dir = AN_KOK . '/config';
        $out[] = ['config/ klasörü yazılabilir', is_writable($dir), is_writable($dir) ? 'Yazılabilir' : "chmod 750 $dir ve sahibinin web kullanıcısı olduğundan emin olun"];
        $out[] = ['HTTPS bağlantısı', $https || $local, $https ? 'Açık' : ($local ? 'Yerel deneme: atlandı' : "Hestia'da alan adı için SSL'i (Let's Encrypt) açın")];
        return $out;
    }

    private static function postDenetim(): array
    {
        $failed = array_filter(self::checks(), static fn ($c) => !$c[1]);
        if ($failed !== []) {
            return array_map(static fn ($c) => $c[0] . ': ' . $c[2], array_values($failed));
        }
        $_SESSION['denetim'] = true;
        return [];
    }

    private static function postMysql(): array
    {
        $cur = ConfigWriter::current();
        $db = [
            'host' => trim((string) ($_POST['host'] ?? '')),
            'port' => (int) ($_POST['port'] ?? 3306),
            'name' => trim((string) ($_POST['name'] ?? '')),
            'user' => trim((string) ($_POST['user'] ?? '')),
            'pass' => (string) ($_POST['pass'] ?? ''),
        ];
        if ($db['pass'] === '' && isset($cur['db']['pass']) && ($cur['db']['user'] ?? null) === $db['user']) {
            $db['pass'] = (string) $cur['db']['pass'];
        }
        $errors = [];
        if ($db['host'] === '' || $db['name'] === '' || $db['user'] === '') {
            $errors[] = 'Sunucu, veritabanı adı ve kullanıcı zorunludur.';
        }
        if ($db['port'] < 1 || $db['port'] > 65535) {
            $errors[] = 'Port 1-65535 arasında olmalı.';
        }
        if ($errors !== []) {
            return $errors;
        }
        try {
            $pdo = new \PDO(
                sprintf('mysql:host=%s;port=%d;dbname=%s;charset=utf8mb4', $db['host'], $db['port'], $db['name']),
                $db['user'],
                $db['pass'],
                [\PDO::ATTR_ERRMODE => \PDO::ERRMODE_EXCEPTION, \PDO::ATTR_TIMEOUT => 5]
            );
            $version = (string) $pdo->query('SELECT VERSION()')->fetchColumn();
        } catch (\Throwable $e) {
            return ['Bağlantı kurulamadı: ' . $e->getMessage()];
        }
        if (!self::versionOk($version)) {
            return ["Veritabanı sürümü çok eski ($version). MySQL 5.7.8+ veya MariaDB 10.2.7+ gerekir."];
        }
        try {
            ConfigWriter::merge(['db' => $db]);
        } catch (\Throwable $e) {
            return ['config.php yazılamadı: ' . $e->getMessage()];
        }
        $_SESSION['flash'] = "MySQL bağlantısı kuruldu (sürüm $version). Ayarlar config/config.php dosyasına yazıldı.";
        return [];
    }

    private static function versionOk(string $v): bool
    {
        if (!preg_match('/^(\d+\.\d+\.\d+)/', $v, $m)) {
            return true;
        }
        return stripos($v, 'mariadb') !== false ? version_compare($m[1], '10.2.7', '>=') : version_compare($m[1], '5.7.8', '>=');
    }

    private static function postTablolar(): array
    {
        try {
            $done = Migrator::apply();
        } catch (\Throwable $e) {
            return ['Tablolar kurulamadı: ' . $e->getMessage()];
        }
        $_SESSION['flash'] = $done === [] ? 'Tablolar zaten güncel.' : count($done) . ' migration uygulandı: ' . implode(', ', $done);
        return [];
    }

    private static function postSite(): array
    {
        $cur = ConfigWriter::current();
        $f = static fn (string $k): string => trim((string) ($_POST[$k] ?? ''));
        $errors = [];

        $base = rtrim($f('base_url'), '/');
        $scheme = parse_url($base, PHP_URL_SCHEME);
        $host = (string) parse_url($base, PHP_URL_HOST);
        if (!filter_var($base, FILTER_VALIDATE_URL) || !in_array($scheme, ['https', 'http'], true)) {
            $errors[] = 'Site adresi geçerli bir adres olmalı (ör. https://ailemnerede.com.tr).';
        } elseif ($scheme === 'http' && !in_array($host, ['127.0.0.1', 'localhost', '::1'], true)) {
            $errors[] = 'Site adresi https:// ile başlamalı.';
        }
        if (mb_strlen($f('controller_name')) < 2 || mb_strlen($f('controller_name')) > 200) {
            $errors[] = 'Veri sorumlusu adı / unvanı gerekli.';
        }
        if (mb_strlen($f('controller_address')) < 2 || mb_strlen($f('controller_address')) > 300) {
            $errors[] = 'Veri sorumlusu adresi gerekli.';
        }
        if (!filter_var($f('contact_email'), FILTER_VALIDATE_EMAIL)) {
            $errors[] = 'İletişim e-postası geçerli değil.';
        }
        if (!filter_var($f('mail_from'), FILTER_VALIDATE_EMAIL)) {
            $errors[] = 'Gönderen e-posta adresi geçerli değil.';
        }
        $port = (int) $f('smtp_port');
        if ($f('smtp_host') !== '' && ($port < 1 || $port > 65535)) {
            $errors[] = 'SMTP portu geçerli değil.';
        }
        $secure = in_array($f('smtp_secure'), ['tls', 'ssl', 'none'], true) ? $f('smtp_secure') : 'tls';
        if ($errors !== []) {
            return $errors;
        }
        $smtpPass = (string) ($_POST['smtp_pass'] ?? '');
        if ($smtpPass === '' && $f('smtp_host') !== '') {
            $smtpPass = (string) ($cur['mail']['smtp_pass'] ?? '');
        }
        $values = [
            'app' => ['base_url' => $base],
            'legal' => [
                'controller_name' => $f('controller_name'),
                'controller_address' => $f('controller_address'),
                'contact_email' => $f('contact_email'),
            ],
            'mail' => [
                'from' => $f('mail_from'),
                'from_name' => 'Ailem Nerede?',
                'smtp_host' => $f('smtp_host'),
                'smtp_port' => $port > 0 ? $port : 587,
                'smtp_user' => $f('smtp_user'),
                'smtp_pass' => $smtpPass,
                'smtp_secure' => $secure,
            ],
            'kurulum' => ['site' => true],
        ];
        try {
            ConfigWriter::merge($values);
        } catch (\Throwable $e) {
            return ['config.php yazılamadı: ' . $e->getMessage()];
        }
        $_SESSION['flash'] = 'Site ve KVKK bilgileri kaydedildi.';
        if (!empty($_POST['deneme_eposta'])) {
            foreach (['app', 'legal', 'mail'] as $g) {
                foreach ($values[$g] as $k => $v) {
                    Config::set("$g.$k", $v);
                }
            }
            $ok = Mailer::send($f('contact_email'), 'Ailem Nerede? deneme e-postası', "Bu e-posta kurulum sihirbazından gönderildi. E-posta ayarların çalışıyor.\n");
            $_SESSION['flash'] .= $ok ? ' Deneme e-postası ' . $f('contact_email') . ' adresine gönderildi.' : ' Deneme e-postası gönderilemedi; SMTP ayarlarını sonra config.php içinde düzeltebilirsin.';
        }
        return [];
    }

    private static function postYonetici(): array
    {
        $pending = $_SESSION['yonetici_bekleyen'] ?? null;
        if (is_array($pending) && isset($_POST['totp_kodu'])) {
            if (!empty($_POST['vazgec'])) {
                unset($_SESSION['yonetici_bekleyen']);
                return [];
            }
            $counter = Totp::match((string) $pending['secret'], (string) $_POST['totp_kodu']);
            if ($counter === null) {
                return ['Kod doğrulanamadı. Kimlik doğrulayıcı uygulamadaki güncel 6 haneli kodu girin; telefonun saatinin doğru olduğundan emin olun.'];
            }
            self::createAdmin((string) $pending['username'], (string) $pending['hash'], (string) $pending['secret'], (array) $pending['ips'], $counter);
            unset($_SESSION['yonetici_bekleyen'], $_SESSION['ip_uyari']);
            return [];
        }

        $username = strtolower(trim((string) ($_POST['username'] ?? '')));
        $password = (string) ($_POST['password'] ?? '');
        $errors = [];
        if (!preg_match('/^[a-z0-9_.-]{3,40}$/', $username)) {
            $errors[] = 'Kullanıcı adı 3-40 karakter olmalı; yalnızca harf (a-z), rakam, nokta, tire ve alt çizgi.';
        } elseif (Db::value('SELECT id FROM admin_users WHERE username = ?', [$username]) !== null) {
            $errors[] = 'Bu kullanıcı adı zaten var.';
        }
        if (mb_strlen($password) < 12 || mb_strlen($password) > 200) {
            $errors[] = 'Şifre en az 12 karakter olmalı.';
        } elseif ($password !== (string) ($_POST['password2'] ?? '')) {
            $errors[] = 'Şifreler eşleşmiyor.';
        }
        [$ips, $bad] = IpList::parse((string) ($_POST['allowed_ips'] ?? ''));
        if ($bad !== []) {
            $errors[] = 'Geçersiz IP / CIDR: ' . implode(', ', $bad);
        }
        $me = (string) ($_SERVER['REMOTE_ADDR'] ?? '');
        if ($errors === [] && $ips !== [] && !IpList::contains($ips, $me) && empty($_POST['ip_onay'])) {
            $_SESSION['ip_uyari'] = true;
            $errors[] = "Şu anki IP adresin ($me) listede yok. Böyle kaydedersen yönetim paneline bu bağlantıdan giremezsin. Yine de kaydetmek için onay kutusunu işaretle.";
        }
        if ($errors !== []) {
            return $errors;
        }
        $hash = password_hash($password, PASSWORD_DEFAULT);
        if (!empty($_POST['totp'])) {
            $_SESSION['yonetici_bekleyen'] = ['username' => $username, 'hash' => $hash, 'ips' => $ips, 'secret' => Totp::generateSecret()];
            return []; // aynı adıma döner, doğrulama formu gösterilir
        }
        self::createAdmin($username, $hash, null, $ips);
        return [];
    }

    /** @param list<string> $ips */
    /** @param ?int $totpCounter onay kodunun adımı: aynı kod girişte yeniden kullanılamasın */
    private static function createAdmin(string $username, string $hash, ?string $secret, array $ips, ?int $totpCounter = null): void
    {
        $id = Db::insert('admin_users', ['username' => $username, 'password_hash' => $hash, 'totp_secret' => $secret, 'totp_last_counter' => $totpCounter]);
        Db::insert('admin_audit', [
            'admin_id' => $id,
            'action' => 'kurulum.yonetici',
            'target' => $username,
            'details' => json_encode(['totp' => $secret !== null, 'izinli_ip' => $ips]),
            'ip' => (string) ($_SERVER['REMOTE_ADDR'] ?? ''),
        ]);
        $cfg = ConfigWriter::current();
        $cfg['admin']['allowed_ips'] = $ips; // liste: birleştirme değil, değiştirme
        ConfigWriter::write($cfg);
        $_SESSION['flash'] = "Yönetici \"$username\" oluşturuldu" . ($secret !== null ? ' (iki aşamalı doğrulama açık).' : '.');
    }

    private static function postGuvenlik(): ?array
    {
        $results = self::probe();
        $_SESSION['guvenlik'] = $results;
        $exposed = array_filter($results, static fn ($r) => $r['durum'] === 'acik');
        $unknown = array_filter($results, static fn ($r) => $r['durum'] === 'bilinmiyor');
        if ($exposed !== []) {
            return ['Özel klasörlerdeki dosyalar web\'den okunabiliyor. Aşağıdaki nginx ayarını ekleyip tekrar denetleyin.'];
        }
        if ($unknown !== [] && empty($_POST['elle_denetledim'])) {
            return ['Sunucu kendi adresine bağlanamadı, bu yüzden denetim yapılamadı. Adresleri tarayıcıdan açıp 404 aldığınızı doğrulayın, sonra onay kutusunu işaretleyin.'];
        }
        $nginxMissing = self::fetch(self::STATIC_PROBE)['acik'];
        self::writePhp(self::lockFile(), ['tamamlandi' => gmdate('c')]);
        @unlink(self::keyFile());
        $_SESSION = [];
        session_destroy();
        self::render('Kurulum tamamlandı', 'bitti', self::doneHtml($nginxMissing));
        return null;
    }

    /** @return list<array{yol:string, durum:string, ayrinti:string}> */
    private static function probe(): array
    {
        $out = [];
        foreach (self::PRIVATE_PROBES as $path) {
            $r = self::fetch($path);
            if ($r['status'] === 0) {
                $out[] = ['yol' => $path, 'durum' => 'bilinmiyor', 'ayrinti' => 'Bağlanılamadı: ' . $r['hata']];
            } elseif ($r['acik']) {
                $out[] = ['yol' => $path, 'durum' => 'acik', 'ayrinti' => 'HTTP ' . $r['status'] . ', içerik döndü'];
            } else {
                $out[] = ['yol' => $path, 'durum' => 'kapali', 'ayrinti' => 'HTTP ' . $r['status'] . ($r['bos'] ? ', içerik yok' : '')];
            }
        }
        return $out;
    }

    /** @return array{status:int, acik:bool, bos:bool, hata:string} Sitenin kendi adresine istek */
    private static function fetch(string $path): array
    {
        $ch = curl_init(rtrim((string) Config::get('app.base_url'), '/') . $path);
        curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 6, CURLOPT_CONNECTTIMEOUT => 4, CURLOPT_FOLLOWLOCATION => false, CURLOPT_USERAGENT => 'AilemNerede-Kurulum']);
        $body = curl_exec($ch);
        $status = $body === false ? 0 : (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
        $err = curl_error($ch);
        curl_close($ch);
        $empty = trim((string) $body) === '';
        return ['status' => $status, 'acik' => $status !== 0 && !in_array($status, [403, 404], true) && !$empty, 'bos' => $empty, 'hata' => $err];
    }

    /** İstekteki alan adı (yalnızca harf, rakam, nokta, tire); yoksa yer tutucu */
    private static function host(): string
    {
        $h = strtolower(explode(':', (string) ($_SERVER['HTTP_HOST'] ?? ''))[0]);
        return preg_match('/^[a-z0-9.-]{1,190}$/', $h) ? $h : 'ALANADI';
    }

    /** @return string nginx ek dosyasını (HTTPS ve HTTP) kuran komut */
    private static function nginxCommand(): string
    {
        [$user, $domain] = self::hestiaNames();
        $src = AN_KOK . '/deploy/hestia-nginx.conf';
        $dir = "/home/$user/conf/web/$domain";
        return "cp $src $dir/nginx.ssl.conf_ailemnerede\ncp $src $dir/nginx.conf_ailemnerede\nv-restart-web";
    }

    // -----------------------------------------------------------------------------------------
    // Sayfalar
    // -----------------------------------------------------------------------------------------

    /** @param list<string> $errors */
    private static function step(string $adim, array $errors = []): void
    {
        $html = '';
        if (!empty($_SESSION['flash'])) {
            $html .= '<p class="bildiri basarili" role="status">' . self::e((string) $_SESSION['flash']) . '</p>';
            unset($_SESSION['flash']);
        }
        if ($errors !== []) {
            $html .= '<div class="bildiri hata" role="alert"><ul>' . implode('', array_map(static fn ($e) => '<li>' . self::e($e) . '</li>', $errors)) . '</ul></div>';
        }
        $html .= match ($adim) {
            'anahtar' => self::formAnahtar(),
            'denetim' => self::formDenetim(),
            'mysql' => self::formMysql(),
            'tablolar' => self::formTablolar(),
            'site' => self::formSite(),
            'yonetici' => self::formYonetici(),
            'guvenlik' => self::formGuvenlik(),
            default => '',
        };
        self::render(self::STEPS[$adim] ?? 'Kurulum', $adim, $html);
    }

    private static function formAnahtar(): string
    {
        return '<h1>Kurulum anahtarı</h1>
<p>Sunucuda SSH ile <code>php setup.php anahtar</code> komutunu çalıştırdığında ekrana basılan 24 karakterlik anahtarı gir. Anahtar 2 saat geçerlidir.</p>'
            . self::form('anahtar', self::field('Anahtar', 'anahtar', '', 'text', '', 'autocomplete="off" autocapitalize="characters" spellcheck="false" required autofocus'), 'Devam et');
    }

    private static function formDenetim(): string
    {
        $rows = '';
        foreach (self::checks() as [$name, $ok, $note]) {
            $rows .= '<tr><td>' . ($ok ? '<span class="durum iyi">Uygun</span>' : '<span class="durum kotu">Eksik</span>') . '</td><td>' . self::e($name) . '</td><td>' . self::e($note) . '</td></tr>';
        }
        return '<h1>Sunucu denetimi</h1><p>Uygulamanın çalışması için gerekenler:</p>
<table class="tablo"><thead><tr><th>Durum</th><th>Gereksinim</th><th>Ayrıntı</th></tr></thead><tbody>' . $rows . '</tbody></table>'
            . self::form('denetim', '', 'Devam et');
    }

    private static function formMysql(): string
    {
        $cur = ConfigWriter::current()['db'] ?? [];
        $hasPass = isset($cur['pass']) && $cur['pass'] !== '';
        $fields = '<p class="ipucu">Hestia: <b>Veritabanı → Ekle</b> ile bir veritabanı oluştur. Ad ve kullanıcı, panel kullanıcı adınla başlar (ör. <code>admin_ailemnerede</code>). Sunucu genellikle <code>localhost</code>.</p>'
            . '<div class="iki">' . self::field('Sunucu', 'host', (string) ($cur['host'] ?? 'localhost'), 'text', '', 'required')
            . self::field('Port', 'port', (string) ($cur['port'] ?? '3306'), 'number', '', 'min="1" max="65535" required') . '</div>'
            . self::field('Veritabanı adı', 'name', (string) ($cur['name'] ?? ''), 'text', '', 'required autocomplete="off"')
            . self::field('Kullanıcı', 'user', (string) ($cur['user'] ?? ''), 'text', '', 'required autocomplete="off"')
            . self::field('Şifre', 'pass', '', 'password', $hasPass ? 'Boş bırakırsan kayıtlı şifre korunur.' : '', 'autocomplete="new-password"');
        return '<h1>MySQL bağlantısı</h1><p>Bağlantı denenir; başarılı olursa ayarlar <code>config/config.php</code> dosyasına yazılır (izin 0640).</p>'
            . self::form('mysql', $fields, 'Bağlan ve kaydet');
    }

    private static function formTablolar(): string
    {
        try {
            $pending = Migrator::pending();
        } catch (\Throwable $e) {
            return '<h1>Tablolar</h1><p class="bildiri hata">Veritabanına bağlanılamadı: ' . self::e($e->getMessage()) . '</p>';
        }
        $list = $pending === [] ? '<p>Tüm tablolar güncel.</p>' : '<p>Uygulanacak migration\'lar:</p><ul class="liste">' . implode('', array_map(static fn ($v) => '<li><code>' . self::e($v) . '</code></li>', $pending)) . '</ul>';
        return '<h1>Tablolar</h1>' . $list . '<p class="ipucu">Güncellemelerde aynı işlemi SSH ile <code>php database/migrate.php</code> yapar.</p>'
            . self::form('tablolar', '', 'Tabloları kur');
    }

    private static function formSite(): string
    {
        $cfg = ConfigWriter::current();
        $placeholder = static fn (string $v): string => str_starts_with($v, '[') ? '' : $v;
        $host = (string) ($_SERVER['HTTP_HOST'] ?? 'ailemnerede.com.tr');
        $base = (string) ($cfg['app']['base_url'] ?? ((self::isHttps() ? 'https://' : 'http://') . $host));
        $legal = $cfg['legal'] ?? [];
        $mail = $cfg['mail'] ?? [];
        $sec = (string) ($mail['smtp_secure'] ?? 'tls');
        $opt = static fn (string $v, string $l) => '<option value="' . $v . '"' . ($sec === $v ? ' selected' : '') . ">$l</option>";
        $fields = self::field('Site adresi', 'base_url', $base, 'url', 'Davet bağlantıları ve e-postalarda kullanılır.', 'required')
            . '<h2>KVKK veri sorumlusu</h2><p class="ipucu">Gizlilik politikası ve KVKK aydınlatma metninde görünür.</p>'
            . self::field('Ad / unvan', 'controller_name', $placeholder((string) ($legal['controller_name'] ?? '')), 'text', '', 'required')
            . self::field('Açık adres', 'controller_address', $placeholder((string) ($legal['controller_address'] ?? '')), 'text', '', 'required')
            . self::field('İletişim e-postası', 'contact_email', $placeholder((string) ($legal['contact_email'] ?? '')), 'email', 'KVKK başvuruları ve askıya alınan hesapların destek talepleri bu adrese gelir.', 'required')
            . '<h2>E-posta gönderimi</h2><p class="ipucu">Şifre sıfırlama kodları için. SMTP sunucusu boşsa PHP <code>mail()</code> kullanılır. Hestia: <b>Posta</b> bölümünde oluşturduğun hesabı kullanabilirsin (sunucu <code>localhost</code> ya da <code>mail.' . self::e($host) . '</code>, port 587, TLS).</p>'
            . self::field('Gönderen adresi', 'mail_from', (string) ($mail['from'] ?? ('noreply@' . preg_replace('/:\d+$/', '', $host))), 'email', '', 'required')
            . '<div class="iki">' . self::field('SMTP sunucusu', 'smtp_host', (string) ($mail['smtp_host'] ?? ''))
            . self::field('SMTP portu', 'smtp_port', (string) ($mail['smtp_port'] ?? '587'), 'number', '', 'min="1" max="65535"') . '</div>'
            . '<div class="iki">' . self::field('SMTP kullanıcı', 'smtp_user', (string) ($mail['smtp_user'] ?? ''), 'text', '', 'autocomplete="off"')
            . self::field('SMTP şifre', 'smtp_pass', '', 'password', !empty($mail['smtp_pass']) ? 'Boş bırakırsan kayıtlı şifre korunur.' : '', 'autocomplete="new-password"') . '</div>'
            . '<div class="alan"><label for="smtp_secure">Şifreleme</label><select id="smtp_secure" name="smtp_secure">' . $opt('tls', 'STARTTLS (587)') . $opt('ssl', 'SSL (465)') . $opt('none', 'Yok') . '</select></div>'
            . self::check('deneme_eposta', 'Kaydettikten sonra iletişim adresine deneme e-postası gönder');
        return '<h1>Site ve KVKK bilgileri</h1>' . self::form('site', $fields, 'Kaydet');
    }

    private static function formYonetici(): string
    {
        $pending = $_SESSION['yonetici_bekleyen'] ?? null;
        if (is_array($pending)) {
            $secret = (string) $pending['secret'];
            $fields = '<p>Kimlik doğrulayıcı uygulamana (Google Authenticator, Aegis, 1Password vb.) bu gizli anahtarı elle ekle:</p>'
                . '<p class="gizli-anahtar"><code>' . self::e(trim(chunk_split($secret, 4, ' '))) . '</code></p>'
                . '<details><summary>otpauth adresi</summary><p><code class="kirp">' . self::e(Totp::uri($secret, (string) $pending['username'])) . '</code></p></details>'
                . self::field('Uygulamadaki 6 haneli kod', 'totp_kodu', '', 'text', 'Kod doğrulanmadan yönetici oluşturulmaz.', 'inputmode="numeric" pattern="[0-9 ]{6,7}" autocomplete="one-time-code" required autofocus');
            return '<h1>İki aşamalı doğrulama</h1>' . self::form('yonetici', $fields, 'Doğrula ve yöneticiyi oluştur')
                . self::form('yonetici', '<input type="hidden" name="totp_kodu" value=""><input type="hidden" name="vazgec" value="1">', 'Vazgeç, baştan gir', 'ikincil');
        }
        $ip = (string) ($_SERVER['REMOTE_ADDR'] ?? '');
        $fields = self::field('Kullanıcı adı', 'username', (string) ($_POST['username'] ?? ''), 'text', 'Küçük harf, rakam, nokta, tire, alt çizgi.', 'required autocomplete="username" pattern="[A-Za-z0-9_.\-]{3,40}"')
            . self::field('Şifre', 'password', '', 'password', 'En az 12 karakter. Bir parola yöneticisi kullan.', 'required minlength="12" autocomplete="new-password"')
            . self::field('Şifre (tekrar)', 'password2', '', 'password', '', 'required minlength="12" autocomplete="new-password"')
            . self::check('totp', 'İki aşamalı doğrulamayı aç (önerilir)', !empty($_POST['totp']))
            . '<div class="alan"><label for="allowed_ips">İzinli IP adresleri (isteğe bağlı)</label><textarea id="allowed_ips" name="allowed_ips" rows="2" placeholder="ör. 85.105.0.0/16, 2a02:e0::/32">' . self::e((string) ($_POST['allowed_ips'] ?? '')) . '</textarea>'
            . '<p class="ipucu">Doluysa yönetim paneli yalnızca bu adreslerden açılır, diğerlerine 404 döner. Virgülle ayırın; tek adres ya da CIDR blok. Şu anki adresin: <code>' . self::e($ip) . '</code></p></div>'
            . (!empty($_SESSION['ip_uyari']) ? self::check('ip_onay', 'Kendi IP adresim listede olmasa da kaydet') : '');
        return '<h1>İlk yönetici</h1><p>Yönetim paneline (<code>/yonetim</code>) giriş için. Panelde kullanıcıların konumları ve geçmişi hiçbir zaman görüntülenemez.</p>'
            . self::form('yonetici', $fields, 'Yöneticiyi oluştur');
    }

    private static function formGuvenlik(): string
    {
        $results = $_SESSION['guvenlik'] ?? null;
        $html = '<h1>Güvenlik denetimi</h1><p>Uygulama dosyaları <code>public_html</code> altında durduğu için özel klasörlerin web\'den okunamadığını doğrularız. Sunucu kendi adresine şu istekleri atar:</p>';
        $html .= '<table class="tablo"><thead><tr><th>Durum</th><th>Adres</th><th>Sonuç</th></tr></thead><tbody>';
        foreach (self::PRIVATE_PROBES as $i => $path) {
            $r = is_array($results) ? ($results[$i] ?? null) : null;
            $badge = match ($r['durum'] ?? null) {
                'kapali' => '<span class="durum iyi">Kapalı</span>',
                'acik' => '<span class="durum kotu">Açık</span>',
                'bilinmiyor' => '<span class="durum orta">Denetlenemedi</span>',
                default => '<span class="durum">Bekliyor</span>',
            };
            $html .= '<tr><td>' . $badge . '</td><td><code>' . self::e($path) . '</code></td><td>' . self::e($r['ayrinti'] ?? '') . '</td></tr>';
        }
        $html .= '</tbody></table>';
        $exposed = is_array($results) && array_filter($results, static fn ($r) => $r['durum'] === 'acik') !== [];
        $unknown = is_array($results) && array_filter($results, static fn ($r) => $r['durum'] === 'bilinmiyor') !== [];
        if ($exposed || $unknown) {
            $html .= self::nginxHelpHtml();
        }
        $extra = $unknown && !$exposed ? self::check('elle_denetledim', 'Adresleri tarayıcıdan açtım, hepsi 404 veriyor') : '';
        return $html . self::form('guvenlik', $extra, 'Denetle ve kurulumu bitir');
    }

    private static function nginxHelpHtml(): string
    {
        $conf = (string) @file_get_contents(AN_KOK . '/deploy/hestia-nginx.conf');
        return '<h2>nginx ayarı</h2><p>SSH ile root olarak şu komutları çalıştır:</p>'
            . '<pre class="kod">' . self::e(self::nginxCommand()) . '</pre><details><summary>Dosyanın içeriği</summary><pre class="kod">' . self::e($conf) . '</pre></details>';
    }

    private static function doneHtml(bool $nginxMissing = false): string
    {
        $cron = '15 3 * * * php ' . AN_KOK . '/cron/temizlik.php';
        $nginx = self::nginxCommand();
        $warn = $nginxMissing
            ? '<div class="bildiri hata" role="alert" data-k="nginx-uyari"><p><strong>nginx ek dosyası etkin değil.</strong> <code>' . self::e(self::STATIC_PROBE) . '</code> web\'den okunabiliyor. PHP dosyaları güvende, ama özel klasörlere konan başka türden bir dosya (ör. bir JSON anahtar) indirilebilir. Aşağıdaki 2. adımı uygulayın.</p></div>'
            : '';
        return '<h1>Kurulum tamamlandı</h1><p>Sihirbaz kilitlendi ve kurulum anahtarı silindi.</p>' . $warn . '
<h2>Son adımlar (SSH)</h2>
<ol class="liste">
<li><p>Eski verileri silen günlük görevi ekle. Hestia: <b>Cron → Ekle</b>, ya da <code>crontab -e</code>:</p><pre class="kod">' . self::e($cron) . '</pre></li>
<li><p>Henüz eklemediysen özel klasörleri nginx\'te kapat (root olarak):</p><pre class="kod">' . self::e($nginx) . '</pre></li>
<li><p>Güvenlik için sihirbazı sil:</p><pre class="kod">rm ' . self::e(AN_KOK) . '/setup.php</pre></li>
</ol>
<p><a class="dugme" href="/yonetim">Yönetim paneline git</a></p>';
    }

    private static function noKeyHtml(bool $expired): string
    {
        return '<h1>Kurulum anahtarı gerekli</h1>'
            . ($expired ? '<p class="bildiri hata">Anahtarın süresi doldu. Yeni bir anahtar üret.</p>' : '')
            . '<p>Kurulumu yalnızca sunucuya erişimi olan kişi başlatabilir. SSH ile bağlanıp site klasöründe şu komutu çalıştır:</p>
<pre class="kod">cd /home/KULLANICI/web/' . self::e(self::host()) . '/public_html
php setup.php anahtar</pre>
<p>Komutu sitenin sahibi olan kullanıcıyla (Hestia kullanıcısı) çalıştır. Root isen: <code>sudo -u KULLANICI php setup.php anahtar</code></p>
<p>Ekrana basılan anahtarla bu sayfayı yenile. Anahtar 2 saat geçerlidir.</p>';
    }

    /** @return array{0:string,1:string} Hestia kullanıcı ve alan adı (bilinmiyorsa yer tutucu) */
    private static function hestiaNames(): array
    {
        if (preg_match('#^/home/([^/]+)/web/([^/]+)/public_html$#', AN_KOK, $m)) {
            return [$m[1], $m[2]];
        }
        return ['KULLANICI', 'ALANADI'];
    }

    private static function render(string $title, ?string $current, string $body): void
    {
        $bar = '';
        if ($current !== null) {
            $order = array_keys(self::STEPS);
            $ci = array_search($current, $order, true);
            foreach (self::STEPS as $k => $label) {
                $i = array_search($k, $order, true);
                $cls = $i < $ci ? 'tamam' : ($i === $ci ? 'simdi' : 'sonra');
                $bar .= '<li class="' . $cls . '"' . ($i === $ci ? ' aria-current="step"' : '') . '>' . self::e($label) . '</li>';
            }
            $bar = '<ol class="adimlar-cubugu" aria-label="Kurulum adımları">' . $bar . '</ol>';
        }
        echo '<!DOCTYPE html><html lang="tr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
            . '<meta name="robots" content="noindex, nofollow"><title>' . self::e($title) . ' · Kurulum · Ailem Nerede?</title>'
            . '<link rel="icon" href="/favicon.svg?v=2" type="image/svg+xml"><link rel="stylesheet" href="/assets/site.css?v=5"><link rel="stylesheet" href="/assets/yonetim.css?v=1"></head>'
            . '<body class="kurulum"><header class="kurulum-ust"><span class="marka"><svg viewBox="0 0 48 48" aria-hidden="true"><path fill="#073B37" d="M24 3C13.5 3 6 10.8 6 20.6 6 33.4 24 46 24 46s18-12.6 18-25.4C42 10.8 34.5 3 24 3z"/><path fill="#fff" d="M24 11.2c.55 0 1.1.18 1.55.56l7.07 5.95c.56.5.88 1.18.88 1.92V27.8a2.17 2.17 0 0 1-2.17 2.17H16.67a2.17 2.17 0 0 1-2.17-2.17v-8.17c0-.74.32-1.43.88-1.92l7.07-5.95c.45-.38 1-.56 1.55-.56z"/><circle cx="24" cy="22.1" r="3.45" fill="#F6B93B"/></svg><span>Ailem Nerede?</span></span><span class="etiket">Kurulum</span></header>'
            . $bar . '<main class="kart">' . $body . '</main></body></html>';
    }

    // -----------------------------------------------------------------------------------------
    // Yardımcılar
    // -----------------------------------------------------------------------------------------

    private static function form(string $adim, string $fields, string $button, string $cls = ''): string
    {
        return '<form method="post" action="setup.php?adim=' . self::e($adim) . '" class="form">'
            . '<input type="hidden" name="csrf" value="' . self::e((string) ($_SESSION['csrf'] ?? '')) . '">'
            . $fields . '<p><button class="dugme ' . $cls . '" type="submit">' . self::e($button) . '</button></p></form>';
    }

    private static function field(string $label, string $name, string $value = '', string $type = 'text', string $hint = '', string $attrs = ''): string
    {
        $hintId = $hint !== '' ? ' aria-describedby="' . $name . '-ipucu"' : '';
        return '<div class="alan"><label for="' . $name . '">' . self::e($label) . '</label>'
            . '<input id="' . $name . '" name="' . $name . '" type="' . $type . '" value="' . self::e($value) . '"' . $hintId . ' ' . $attrs . '>'
            . ($hint !== '' ? '<p class="ipucu" id="' . $name . '-ipucu">' . self::e($hint) . '</p>' : '') . '</div>';
    }

    private static function check(string $name, string $label, bool $checked = false): string
    {
        return '<div class="alan secim"><input type="checkbox" id="' . $name . '" name="' . $name . '" value="1"' . ($checked ? ' checked' : '') . '><label for="' . $name . '">' . self::e($label) . '</label></div>';
    }

    private static function e(?string $s): string
    {
        return htmlspecialchars((string) $s, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
    }

    private static function redirect(string $adim): void
    {
        header('Location: setup.php?adim=' . rawurlencode($adim), true, 302);
    }

    private static function startSession(): void
    {
        ini_set('session.use_strict_mode', '1');
        ini_set('session.use_only_cookies', '1');
        session_name('an_kurulum');
        session_set_cookie_params(['lifetime' => 0, 'path' => '/', 'secure' => self::isHttps(), 'httponly' => true, 'samesite' => 'Strict']);
        session_start();
        if (empty($_SESSION['csrf'])) {
            $_SESSION['csrf'] = bin2hex(random_bytes(32));
        }
    }

    private static function isHttps(): bool
    {
        return (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off')
            || (string) ($_SERVER['SERVER_PORT'] ?? '') === '443'
            || strtolower((string) ($_SERVER['HTTP_X_FORWARDED_PROTO'] ?? '')) === 'https';
    }

    private static function isLocal(): bool
    {
        $host = strtolower(preg_replace('/:\d+$/', '', (string) ($_SERVER['HTTP_HOST'] ?? '')) ?? '');
        return in_array($_SERVER['REMOTE_ADDR'] ?? '', ['127.0.0.1', '::1'], true) && in_array($host, ['127.0.0.1', 'localhost', '[::1]'], true);
    }

    private static function keyFile(): string
    {
        return AN_KOK . '/config/kurulum-anahtari.php';
    }

    private static function lockFile(): string
    {
        return AN_KOK . '/config/kurulum-kilidi.php';
    }

    /** @return array{hash:string, expires:int}|null geçerli anahtar (yoksa ya da süresi dolduysa null) */
    private static function loadKey(): ?array
    {
        $file = self::keyFile();
        if (!is_file($file)) {
            return null;
        }
        if (!is_readable($file)) {
            throw new \RuntimeException('Kurulum anahtarı dosyası okunamıyor (config/kurulum-anahtari.php). Anahtar büyük olasılıkla root ile üretildi; sitenin kullanıcısıyla yeniden üretin ya da dosyanın sahibini değiştirin.');
        }
        if (function_exists('opcache_invalidate')) {
            @opcache_invalidate($file, true);
        }
        $k = require $file;
        if (!is_array($k) || !isset($k['hash'], $k['expires']) || (int) $k['expires'] < time()) {
            return null;
        }
        return $k;
    }

    /** @param array{hash:string} $key */
    private static function fingerprint(array $key): string
    {
        return hash('sha256', (string) $key['hash']);
    }

    /** @param array<string,mixed> $data */
    private static function writePhp(string $file, array $data): void
    {
        $tmp = tempnam(dirname($file), '.kurulum-');
        if ($tmp === false) {
            throw new \RuntimeException('config klasörüne yazılamıyor.');
        }
        $ok = file_put_contents($tmp, "<?php\n// Kurulum sihirbazı dosyası: doğrudan istendiğinde çıktı vermez.\nreturn " . var_export($data, true) . ";\n") !== false
            && chmod($tmp, 0640)
            && @rename($tmp, $file);
        if (!$ok) {
            @unlink($tmp);
            throw new \RuntimeException('config/' . basename($file) . ' yazılamadı. config/ klasörünün sahibini ve iznini denetleyin.');
        }
        if (function_exists('opcache_invalidate')) {
            @opcache_invalidate($file, true);
        }
    }
}
