<?php
// SQL migration: yalnızca Migrator tarafından okunur, doğrudan istekte çıktı vermez.
return <<<'SQL'
-- Sürüş özeti: kullanıcı başına süren yolculuğun durumu (Yolculuk servisi; JSON).
-- Yolculuk bitince özet trips tablosuna yazılır. Konum geçmişi gibi kendiliğinden silinir.
CREATE TABLE trip_progress (
  user_id BIGINT UNSIGNED NOT NULL,
  state TEXT NOT NULL,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id),
  CONSTRAINT fk_trip_progress_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
SQL;
