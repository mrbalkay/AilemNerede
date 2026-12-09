<?php
// SQL migration: yalnızca Migrator tarafından okunur, doğrudan istekte çıktı vermez.
return <<<'SQL'
-- Kaza algılama (Gold). Mağazada Gold ürünü yokken yönetim panelinden kişiye beta erişimi verilir (Pro açmaz).
-- Rıza consents tablosunda tutulur (type = 'crash_detection', sürüm AuthController::CRASH_CONSENT_VERSION).
-- crash_detection bayrağı kapalı kalır; bu migration onu açmaz.
ALTER TABLE users ADD COLUMN kaza_beta TINYINT(1) NOT NULL DEFAULT 0;

-- Tetik türü: yanıt yok (geri sayım doldu) ya da kişi "Yardım çağır" dedi. Eski kayıtlarda boş.
ALTER TABLE crash_events ADD COLUMN `trigger` ENUM('no_response','user_help') NULL AFTER speed_kmh;
-- Sunucunun kaydı aldığı an: 30 dk tekrar, saatlik sınır ve 90 gün saklama buna göre (detected_at cihazın saatidir)
ALTER TABLE crash_events ADD COLUMN created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP AFTER detected_at;
ALTER TABLE crash_events ADD KEY ix_crash_user_created (user_id, created_at);
ALTER TABLE crash_events ADD KEY ix_crash_created (created_at);
SQL;
