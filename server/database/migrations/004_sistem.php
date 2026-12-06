<?php
// SQL migration: yalnızca Migrator tarafından okunur, doğrudan istekte çıktı vermez.
return <<<'SQL'
-- Sistem durumu: ör. gece temizlik görevinin son çalışma zamanı.
-- Kişisel veri içermez.

CREATE TABLE system_state (
  k VARCHAR(64) CHARACTER SET ascii NOT NULL,
  v VARCHAR(255) NOT NULL DEFAULT '',
  updated_at DATETIME NOT NULL,
  PRIMARY KEY (k)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
SQL;
