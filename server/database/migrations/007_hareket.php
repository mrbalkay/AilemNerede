<?php
// SQL migration: yalnızca Migrator tarafından okunur, doğrudan istekte çıktı vermez.
return <<<'SQL'
-- Hareket durumu: still, walking, running, cycling, driving, unknown (telefon algılar, noktayla gelir)
ALTER TABLE locations ADD COLUMN activity VARCHAR(10) NULL AFTER heading;
ALTER TABLE last_locations ADD COLUMN activity VARCHAR(10) NULL AFTER heading;

-- Yeni özellikler varsayılan açık ve ücretsiz; ücretli pakete taşımak tek UPDATE'tir
INSERT INTO feature_flags (flag_key, enabled, premium_only, description) VALUES
  ('activity_status', 1, 0, 'Hareket durumu: araçta, yürüyor, bisiklette'),
  ('satellite_map', 1, 0, 'Uydu ve hibrit harita görünümü'),
  ('history_timeline', 1, 0, 'Günlük geçmişte saat kaydırma çubuğu ve duraklar')
ON DUPLICATE KEY UPDATE flag_key = flag_key;
SQL;
