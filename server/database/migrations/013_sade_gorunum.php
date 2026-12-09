<?php
// SQL migration: yalnızca Migrator tarafından okunur, doğrudan istekte çıktı vermez.
return <<<'SQL'
-- Sade görünüm (yaşlı ebeveynler için tek ekran) ve "Ben iyiyim" (POST /circles/{id}/checkin, olay türü checkin).
-- Görünüm cihaza özeldir, sunucuda tutulmaz. Bayrak kapatılırsa Ben'deki seçenek gizlenir, sade görünümdeki
-- cihazlar normal görünüme döner ve check-in uç noktası feature_disabled verir (acil durumda geri alma).
INSERT INTO feature_flags (flag_key, enabled, premium_only, description) VALUES
  ('sade_gorunum', 1, 0, 'Sade görünüm: büyük düğmeli tek ekran ve "Ben iyiyim" bildirimi')
ON DUPLICATE KEY UPDATE flag_key = flag_key;
SQL;
