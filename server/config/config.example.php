<?php
// Ailem Nerede? sunucu ayarları.
// Bu dosyayı config.php adıyla kopyalayın ve değerleri doldurun.
// config.php git'e eklenmez (.gitignore). Ortam değişkenleri (AN_DB_HOST vb.) bu değerlerin üzerine yazar.

return [
    'app' => [
        'name' => 'Ailem Nerede?',
        'base_url' => 'https://ailemnerede.com.tr',
        // Sitenin eski adresleri: tanıtım/yasal/davet sayfaları base_url'e 301 ile yönlendirilir
        // (API, /app, /yonetim ve .well-known her adreste çalışır). "www." adresi her zaman yönlendirilir.
        'redirect_hosts' => ['ailemnerede.balkay.net'],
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
    // Kurulum: ailemnerede-guncelle --firebase-anahtar (docs/KURULUM.md bölüm 3). Yazdığı config/firebase.php
    // bu iki değerin yerine geçer; config.php'yi elle değiştirmek gerekmez.
    'fcm' => [
        'enabled' => false,
        // JSON metnini döndüren PHP dosyası: JSON dosyası public_html altında indirilebilir olurdu
        'service_account_file' => __DIR__ . '/firebase-hizmet-hesabi.php',
    ],

    // Şifre sıfırlama e-postaları. host boşsa PHP mail() kullanılır.
    'mail' => [
        'from' => 'destek@ailemnerede.com.tr',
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
        'contact_email' => 'destek@ailemnerede.com.tr',
        // Uygulamadaki harita görüntülerinin (tile) alındığı sağlayıcı. Kendi tile sunucunuzu kurarsanız güncelleyin.
        'map_provider' => 'OpenFreeMap (Hyperknot Software Kft., Macaristan)',
    ],

    // Uygulama içi abonelik (Pro ve Gold) doğrulaması. Anahtarlar girilmeden satın alımlar doğrulanmaz (503).
    // Satın alma ekranı yönetim panelindeki "premium" bayrağıyla açılır. Ayrıntı: docs/TAM-PAKET.md
    'store' => [
        // Ürün kimliği => paket. Mağazalarda aynı kimliklerle otomatik yenilenen abonelik oluşturun; dördü de
        // tek abonelik grubunda (Gold üst, Pro alt seviye). Gold ürünleri uygulamada yalnızca gold_sale
        // ve crash_detection bayrakları açıkken satılır. Bu liste Magaza::PRODUCTS varsayılanına eklenir (aynı
        // kimlikte buradaki geçerlidir); eski bir config'te Gold kimlikleri olmasa da Gold tanınır.
        'products' => [
            'ailemnerede_pro_aylik' => 'pro',
            'ailemnerede_pro_yillik' => 'pro',
            'ailemnerede_gold_aylik' => 'gold',
            'ailemnerede_gold_yillik' => 'gold',
        ],
        'apple' => [
            // App Store Connect > Kullanıcılar ve Erişim > Entegrasyonlar > In-App Purchase anahtarı.
            // Elle girmek yerine sunucuda root olarak: ailemnerede-guncelle --apple-anahtar
            // (config/apple-iap.php ve config/apple-iap-anahtari-KEYID.php yazar; apple-iap.php buradaki üç değerin yerine geçer)
            'issuer_id' => '',
            'key_id' => '',
            // .p8 içeriğini döndüren PHP dosyası (public_html altında indirilemesin diye): <?php return '-----BEGIN PRIVATE KEY-----...';
            'private_key_file' => __DIR__ . '/apple-iap-anahtari.php',
            'bundle_id' => 'net.balkay.ailemnerede',
            'environment' => 'auto', // auto: önce canlı, bulunamazsa sandbox (TestFlight ve App Review)
        ],
        'google' => [
            'package_name' => 'net.balkay.ailemnerede',
            // Play Console > Kullanıcılar ve izinler'de "Finansal verileri görüntüleme" ve "Siparişleri yönetme" izni verilen hizmet hesabı
            'service_account_file' => __DIR__ . '/play-hizmet-hesabi.php',
            // Pub/Sub push aboneliğinin adresine ?token=... olarak eklenir
            'rtdn_token' => '',
        ],
    ],

    // Gold ön gösterimi: sigorta teklif talepleri bu acenteye e-postayla iletilir.
    // agency_name ve agency_email boşsa uygulama teklif talebi yerine "yakında" gösterir.
    'insurance' => [
        'agency_name' => '',
        'agency_email' => '',
        'agency_license' => '', // Uygulamada görünür: SEDDK / TOBB levha kayıt numarası
        'agency_phone' => '',
    ],

    // Afet modu ("İyi misin?"). Deprem verisi yalnızca AFAD'dan, yalnızca sunucu sorgular (cron/deprem.php).
    // Bayraklar (afet_modu, toplanma_alanlari) yönetim panelinden açılır.
    'disaster' => [
        // Bu büyüklüğün altındaki depremler yalnızca listelenir (4.5'in altına inmez, yalnızca yükseltilebilir)
        'min_magnitude' => 4.5,
        // AFAD deprem servisi (eski deprem.afad.gov.tr/apiv2/... adresi 302 ile buraya gider)
        'afad_url' => 'https://servisnet.afad.gov.tr/apigateway/deprem/apiv2/event/filter',
        'afad_timeout' => 10, // sn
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
