<?php
declare(strict_types=1);

// Apple In-App Purchase anahtarını sunucuya kurar (abonelik doğrulaması için). Sitenin kullanıcısıyla çalıştırın;
// root iseniz aynı işi yapan: ailemnerede-guncelle --apple-anahtar
//
//   php deploy/apple-iap-kur.php           Issuer ID, Key ID ve .p8 içeriğini sorar (borudan da okunur),
//                                          Apple'da dener, config/apple-iap.php ve config/apple-iap-anahtari-KEYID.php yazar
//   php deploy/apple-iap-kur.php --dene    Kayıtlı anahtarı Apple'da dener
//   php deploy/apple-iap-kur.php --durum   "Apple IAP anahtarı: var/yok" (gizli bilgi göstermez)
//
// Borudan girdi: 1. satır Issuer ID, 2. satır Key ID, sonra .p8 dosyasının tamamı.
// Çıkış kodu: 0 tamam, 1 kaydedilmedi / reddedildi, 2 kullanım hatası, 3 Apple'a ulaşılamadı (--dene).

// Yalnızca komut satırından çalışır; web isteğine 404
if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

// Root ile, başka bir kullanıcıya ait kod ağacında çalıştırılmaz: sitenin kullanıcısının yazabildiği kod
// (src/bootstrap.php, config/*.php) root olarak yüklenmesin. Root iseniz güncelleyiciyi kullanın.
if (function_exists('posix_geteuid') && posix_geteuid() === 0 && @fileowner(dirname(__DIR__)) !== 0) {
    fwrite(STDERR, "Root olarak çalıştırmayın: bu klasör başka bir kullanıcının ve kodu root yetkisiyle yüklenirdi. Root iseniz: ailemnerede-guncelle --apple-anahtar\n");
    exit(2);
}

require dirname(__DIR__) . '/src/bootstrap.php';

use AilemNerede\Services\AppleIapAnahtari;

$yaz = static function (string $s): void {
    fwrite(STDOUT, $s . "\n");
};

switch ($argv[1] ?? '') {
    case '--durum':
        $yaz('Apple IAP anahtarı: ' . AppleIapAnahtari::durum());
        exit(0);
    case '--dene':
        exit(AppleIapAnahtari::kayitliyiDene($yaz));
    case '':
        break;
    case '-h':
    case '--help':
        foreach (array_slice(file(__FILE__) ?: [], 3, 12) as $s) {
            echo preg_replace('/^\/\/ ?/', '', $s);
        }
        exit(0);
    default:
        fwrite(STDERR, "Bilinmeyen seçenek: {$argv[1]} (yardım: --help)\n");
        exit(2);
}

// Terminalde soru yazılır; .p8 yapıştırılırken ekranda (ve terminal geçmişinde) görünmez
$terminal = stream_isatty(STDIN);
$gizli = false;
$goster = static function () use (&$gizli): void {
    if ($gizli) {
        shell_exec('stty echo 2> /dev/null');
        $gizli = false;
        fwrite(STDOUT, "\n");
    }
};
register_shutdown_function($goster);
$istem = !$terminal ? null : static function (string $alan) use (&$gizli): void {
    switch ($alan) {
        case 'issuer_id':
            fwrite(STDOUT, "App Store Connect > Kullanıcılar ve Erişim > Entegrasyonlar > In-App Purchase\n");
            fwrite(STDOUT, 'Issuer ID (sayfanın üstündeki kimlik): ');
            break;
        case 'key_id':
            fwrite(STDOUT, 'Key ID (10 karakter): ');
            break;
        case 'pem':
            fwrite(STDOUT, ".p8 dosyasının tüm içeriğini yapıştırın (görünmez; END PRIVATE KEY satırından sonra Enter):\n");
            $gizli = shell_exec('stty -echo 2> /dev/null && echo tamam') !== null;
            break;
    }
};

$girdi = STDIN;
$kod = AppleIapAnahtari::kur(dirname(__DIR__) . '/config', $girdi, static function (string $s) use ($yaz, $goster): void {
    $goster();
    $yaz($s);
}, $istem);
exit($kod);
