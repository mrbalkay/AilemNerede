<?php
// Ailem Nerede? sunucu ayarları.
// Bu dosyayı config.php adıyla kopyalayın ve değerleri doldurun.
// config.php git'e eklenmez (.gitignore). Ortam değişkenleri (AN_DB_HOST vb.) bu değerlerin üzerine yazar.

return [
    'app' => [
        'name' => 'Ailem Nerede?',
        'base_url' => 'https://ailemnerede.balkay.net',
        'env' => 'production',        // production | development | test
        'timezone' => 'Europe/Istanbul', // Günlük geçmişin "gün" sınırları için
        'debug' => false,
    ],

    'db' => [
        'host' => '127.0.0.1',
        'port' => 3306,
        'name' => 'ailemnerede',
        'user' => 'ailemnerede',
        'pass' => 'DEGISTIRIN',
    ],

    // Veri saklama (KVKK: amaçla sınırlı ve ölçülü işleme)
    'retention' => [
        'history_days' => 30,   // Konum geçmişi kaç gün tutulur
        'events_days' => 90,    // Çember akışı
        'session_days' => 180,  // Oturum hareketsizlik süresi
    ],

    // Firebase Cloud Messaging (Android + iOS bildirimleri)
    // Firebase konsolu > Proje ayarları > Hizmet hesapları > Yeni özel anahtar oluştur
    'fcm' => [
        'enabled' => false,
        // İndirilen JSON'u PHP dosyasına çevirin (docs/KURULUM.md): JSON dosyası public_html altında indirilebilir olurdu
        'service_account_file' => __DIR__ . '/firebase-hizmet-hesabi.php',
    ],

    // Şifre sıfırlama e-postaları. host boşsa PHP mail() kullanılır.
    'mail' => [
        'from' => 'noreply@balkay.net',
        'from_name' => 'Ailem Nerede?',
        'smtp_host' => '',
        'smtp_port' => 587,
        'smtp_user' => '',
        'smtp_pass' => '',
        'smtp_secure' => 'tls', // tls | ssl | none
    ],

    // Yasal sayfalarda görünen veri sorumlusu bilgileri
    'legal' => [
        'controller_name' => '[Veri sorumlusu adı / unvanı]',
        'controller_address' => '[Açık adres]',
        'contact_email' => '[kvkk iletişim e-postası]',
        // Uygulamadaki harita görüntülerinin (tile) alındığı sağlayıcı. Kendi tile sunucunuzu kurarsanız güncelleyin.
        'map_provider' => 'OpenFreeMap (Hyperknot Software Kft., Macaristan)',
    ],

    // Mobil uygulama bağlantıları (davet sayfası ve app links)
    'mobile' => [
        'android_package' => 'net.balkay.ailemnerede',
        'android_sha256_fingerprints' => [], // Play App Signing SHA-256 parmak izleri
        'ios_team_id' => '',
        'ios_bundle_id' => 'net.balkay.ailemnerede',
        'play_store_url' => '',
        'app_store_url' => '',
        // Uygulamadaki "Güncelle" barı (GET /api/v1/app/version). iOS'ta boş bırakılırsa sürüm
        // App Store'dan kendiliğinden öğrenilir; Android'de Play sürümü elle yazılır (ör. '1.0.1').
        // Bu sürümden eski uygulamalar güncelleme barını görür.
        'ios_latest_version' => '',
        'android_latest_version' => '',
        'app_store_country' => 'tr',
    ],
];
