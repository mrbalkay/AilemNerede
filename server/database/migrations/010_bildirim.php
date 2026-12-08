<?php
// SQL migration: yalnızca Migrator tarafından okunur, doğrudan istekte çıktı vermez.
return <<<'SQL'
-- Uygulamanın bildirim kanalı şeması (POST /devices > channel_schema). 2: özgün sesli kanallar
-- (varis, ayrilis, surus, uyari, acil); NULL: eski uygulama ('alerts', 'sos', 'chat').
ALTER TABLE devices ADD COLUMN channel_schema TINYINT UNSIGNED NULL AFTER app_version;
SQL;
