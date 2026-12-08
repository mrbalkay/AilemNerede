<?php
// SQL migration: yalnızca Migrator tarafından okunur, doğrudan istekte çıktı vermez.
return <<<'SQL'
-- Afet modu ("İyi misin?"), aile buluşma noktaları, toplanma alanları, son depremler.
-- Deprem verisinin kaynağı AFAD Deprem Dairesi Başkanlığı. Tüm zamanlar UTC.

-- AFAD'ın yayımladığı depremler (cron/deprem.php yazar). Kişisel veri içermez.
CREATE TABLE earthquakes (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  source VARCHAR(10) CHARACTER SET ascii NOT NULL DEFAULT 'afad',
  source_event_id VARCHAR(40) CHARACTER SET ascii NOT NULL,
  occurred_at DATETIME NOT NULL,
  lat DOUBLE NOT NULL,
  lng DOUBLE NOT NULL,
  depth_km DECIMAL(6,2) NULL,
  magnitude DECIMAL(3,1) NOT NULL,
  mag_type VARCHAR(10) NULL,
  location VARCHAR(160) NOT NULL DEFAULT '',
  province VARCHAR(60) NULL,
  district VARCHAR(60) NULL,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_earthquakes_source (source, source_event_id),
  KEY ix_earthquakes_time (occurred_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Çember başına afet kontrolü. Etkin: ended_at IS NULL ve son 24 saatte açılmış.
CREATE TABLE disaster_checks (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  circle_id BIGINT UNSIGNED NOT NULL,
  `trigger` ENUM('earthquake','manual') NOT NULL,
  is_test TINYINT(1) NOT NULL DEFAULT 0,
  earthquake_id BIGINT UNSIGNED NULL,
  started_by BIGINT UNSIGNED NULL,
  radius_km SMALLINT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  ended_at DATETIME NULL,
  ended_by BIGINT UNSIGNED NULL,
  PRIMARY KEY (id),
  KEY ix_disaster_circle (circle_id, ended_at, created_at),
  KEY ix_disaster_earthquake (earthquake_id),
  KEY ix_disaster_time (created_at),
  CONSTRAINT fk_disaster_circle FOREIGN KEY (circle_id) REFERENCES circles (id) ON DELETE CASCADE,
  CONSTRAINT fk_disaster_earthquake FOREIGN KEY (earthquake_id) REFERENCES earthquakes (id) ON DELETE SET NULL,
  CONSTRAINT fk_disaster_starter FOREIGN KEY (started_by) REFERENCES users (id) ON DELETE SET NULL,
  CONSTRAINT fk_disaster_ender FOREIGN KEY (ended_by) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Üyelerin yanıtları. "Yardım lazım" ve not sağlık verisi sayılabilir: 30 gün sonra silinir (cron/temizlik.php).
CREATE TABLE disaster_responses (
  check_id BIGINT UNSIGNED NOT NULL,
  user_id BIGINT UNSIGNED NOT NULL,
  asked TINYINT(1) NOT NULL DEFAULT 0,
  status ENUM('pending','safe','help') NOT NULL DEFAULT 'pending',
  note VARCHAR(140) NULL,
  lat DOUBLE NULL,
  lng DOUBLE NULL,
  accuracy FLOAT NULL,
  responded_at DATETIME NULL,
  PRIMARY KEY (check_id, user_id),
  KEY ix_disaster_resp_user (user_id),
  CONSTRAINT fk_disaster_resp_check FOREIGN KEY (check_id) REFERENCES disaster_checks (id) ON DELETE CASCADE,
  CONSTRAINT fk_disaster_resp_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Aile buluşma noktaları (çember başına en fazla 3)
CREATE TABLE meeting_points (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  circle_id BIGINT UNSIGNED NOT NULL,
  name VARCHAR(60) NOT NULL,
  lat DOUBLE NOT NULL,
  lng DOUBLE NOT NULL,
  note VARCHAR(200) NULL,
  created_by BIGINT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY ix_meeting_circle (circle_id),
  CONSTRAINT fk_meeting_circle FOREIGN KEY (circle_id) REFERENCES circles (id) ON DELETE CASCADE,
  CONSTRAINT fk_meeting_creator FOREIGN KEY (created_by) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Resmî açık veriden toplanma alanları (cron/toplanma_aktar.php). Kişisel veri içermez.
CREATE TABLE assembly_areas (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  source VARCHAR(30) CHARACTER SET ascii NOT NULL,
  source_id VARCHAR(60) NOT NULL,
  name VARCHAR(160) NOT NULL,
  address VARCHAR(200) NULL,
  district VARCHAR(60) NULL,
  province VARCHAR(60) NULL,
  lat DOUBLE NOT NULL,
  lng DOUBLE NOT NULL,
  license VARCHAR(60) NOT NULL,
  attribution VARCHAR(200) NOT NULL,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_assembly_source (source, source_id),
  KEY ix_assembly_latlng (lat, lng)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Eski uygulamalar (1.2.0) yeni bildirim türlerini tanımaz: bayraklar kapalı gelir, 1.3.0 yayımlanınca açılır
INSERT INTO feature_flags (flag_key, enabled, premium_only, description) VALUES
  ('afet_modu', 1, 0, 'Afet modu: İyi misin?, buluşma noktası, son depremler'),
  ('toplanma_alanlari', 0, 0, 'Resmî açık veriden toplanma alanları (hukuki kontrol sonrası açın)')
ON DUPLICATE KEY UPDATE flag_key = flag_key;
SQL;
