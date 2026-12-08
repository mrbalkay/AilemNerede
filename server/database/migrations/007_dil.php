<?php
// SQL migration: yalnızca Migrator tarafından okunur, doğrudan istekte çıktı vermez.
return <<<'SQL'
-- Kullanıcının dili ('tr' / 'en'): bildirimler ve e-postalar alıcının dilinde gönderilir.
-- Uygulamanın Accept-Language başlığından güncellenir; eski hesaplar Türkçedir.
ALTER TABLE users ADD COLUMN lang CHAR(2) NOT NULL DEFAULT 'tr';
SQL;
