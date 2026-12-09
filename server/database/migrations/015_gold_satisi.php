<?php
// SQL migration: yalnızca Migrator tarafından okunur, doğrudan istekte çıktı vermez.
return <<<'SQL'
-- Gold satışı: açıkken GET /features store.items Gold ürünlerini (ailemnerede_gold_aylik, _yillik) de verir ve
-- yeni Gold satın alımı doğrulanır. Kapalı başlar; Gold mağazada onaylanınca yönetim panelinden açılır.
-- Herkese açık bir bayraktır, Pro'ya bağlanamaz (Features::HEP_UCRETSIZ). Gold kaza algılamayı açar
-- (Plans::userIsGold); crash_detection bayrağı ayrıca açılmalıdır, bu migration ona dokunmaz.
INSERT INTO feature_flags (flag_key, enabled, premium_only, description) VALUES
  ('gold_sale', 0, 0, 'Gold satışı: Gold ürünleri uygulamada satılır (mağazada Gold onaylanınca açın)')
ON DUPLICATE KEY UPDATE flag_key = flag_key;
SQL;
