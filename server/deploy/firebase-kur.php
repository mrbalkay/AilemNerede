<?php
declare(strict_types=1);

// Firebase hizmet hesabını sunucuya kurar (uygulama kapalıyken de anlık bildirim için). Sitenin kullanıcısıyla
// çalıştırın; root iseniz aynı işi yapan: ailemnerede-guncelle --firebase-anahtar
//
//   php deploy/firebase-kur.php           Hizmet hesabı JSON'unu sorar (borudan da okunur), Google'da dener,
//                                         config/firebase.php ve config/firebase-hizmet-hesabi.php yazar
//   php deploy/firebase-kur.php --dene    Kayıtlı hesapla Google'dan FCM erişim jetonu alır (bildirim göndermez)
//   php deploy/firebase-kur.php --durum   "Firebase hizmet hesabı: var/yok" (gizli bilgi göstermez)
//
// JSON: Firebase konsolu > Proje ayarları > Hizmet hesapları > Yeni özel anahtar oluştur ile inen dosyanın tamamı.
// Çıkış kodu: 0 tamam, 1 kaydedilmedi / reddedildi, 2 kullanım hatası, 3 Google'a ulaşılamadı (--dene).

// Yalnızca komut satırından çalışır; web isteğine 404
if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

// Root ile, başka bir kullanıcıya ait kod ağacında çalıştırılmaz: sitenin kullanıcısının yazabildiği kod
// (src/bootstrap.php, config/*.php) root olarak yüklenmesin. Root iseniz güncelleyiciyi kullanın.
if (function_exists('posix_geteuid') && posix_geteuid() === 0 && @fileowner(dirname(__DIR__)) !== 0) {
    fwrite(STDERR, "Root olarak çalıştırmayın: bu klasör başka bir kullanıcının ve kodu root yetkisiyle yüklenirdi. Root iseniz: ailemnerede-guncelle --firebase-anahtar\n");
    exit(2);
}

require dirname(__DIR__) . '/src/bootstrap.php';

use AilemNerede\Services\FirebaseAnahtari;

$yaz = static function (string $s): void {
    fwrite(STDOUT, $s . "\n");
};

switch ($argv[1] ?? '') {
    case '--durum':
        $yaz('Firebase hizmet hesabı: ' . FirebaseAnahtari::durum());
        exit(0);
    case '--dene':
        exit(FirebaseAnahtari::kayitliyiDene($yaz));
    case '':
        break;
    case '-h':
    case '--help':
        foreach (array_slice(file(__FILE__) ?: [], 3, 11) as $s) {
            echo preg_replace('/^\/\/ ?/', '', $s);
        }
        exit(0);
    default:
        fwrite(STDERR, "Bilinmeyen seçenek: {$argv[1]} (yardım: --help)\n");
        exit(2);
}

// Terminalde soru yazılır; JSON yapıştırılırken ekranda (ve terminal geçmişinde) görünmez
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
    fwrite(STDOUT, "Firebase konsolu > Proje ayarları > Hizmet hesapları > Yeni özel anahtar oluştur\n");
    fwrite(STDOUT, "İnen JSON dosyasının tüm içeriğini yapıştırın (görünmez; son } satırından sonra Enter):\n");
    $gizli = shell_exec('stty -echo 2> /dev/null && echo tamam') !== null;
};

$kod = FirebaseAnahtari::kur(dirname(__DIR__) . '/config', STDIN, static function (string $s) use ($yaz, $goster): void {
    $goster();
    $yaz($s);
}, $istem);
exit($kod);
