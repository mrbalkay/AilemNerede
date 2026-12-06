<?php
// SQL migration: yalnızca Migrator tarafından okunur, doğrudan istekte çıktı vermez.
return <<<'SQL'
-- Ailem Nerede? — Tam paket altyapısı
-- Sürüş raporları, kaza algılama, aile içi sohbet, premium abonelik.
-- Tablolar hazır; özellikler feature_flags ile kapalı gelir.

CREATE TABLE feature_flags (
  flag_key VARCHAR(40) NOT NULL,
  enabled TINYINT(1) NOT NULL DEFAULT 0,
  premium_only TINYINT(1) NOT NULL DEFAULT 0,
  description VARCHAR(200) NULL,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (flag_key)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO feature_flags (flag_key, enabled, premium_only, description) VALUES
  ('driving', 0, 1, 'Sürüş raporları: yolculuk, hız, sert fren'),
  ('crash_detection', 0, 1, 'Kaza algılama ve otomatik çember uyarısı'),
  ('chat', 0, 0, 'Çember içi sohbet'),
  ('premium', 0, 0, 'Ücretli abonelik satın alma ekranı');

-- Yolculuklar (sürüş raporu)
CREATE TABLE trips (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  started_at DATETIME NOT NULL,
  ended_at DATETIME NOT NULL,
  start_lat DOUBLE NULL,
  start_lng DOUBLE NULL,
  end_lat DOUBLE NULL,
  end_lng DOUBLE NULL,
  distance_m INT UNSIGNED NOT NULL DEFAULT 0,
  max_speed_kmh FLOAT NULL,
  avg_speed_kmh FLOAT NULL,
  hard_brakes SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  rapid_accels SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  speeding_events SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  phone_usage_s INT UNSIGNED NOT NULL DEFAULT 0,
  score TINYINT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY ix_trips_user_time (user_id, started_at),
  CONSTRAINT fk_trips_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE drive_events (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  trip_id BIGINT UNSIGNED NOT NULL,
  type ENUM('hard_brake','rapid_accel','speeding','phone_usage') NOT NULL,
  lat DOUBLE NULL,
  lng DOUBLE NULL,
  value FLOAT NULL,
  occurred_at DATETIME NOT NULL,
  PRIMARY KEY (id),
  KEY ix_drive_events_trip (trip_id),
  CONSTRAINT fk_drive_events_trip FOREIGN KEY (trip_id) REFERENCES trips (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Kaza algılama
CREATE TABLE crash_events (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  lat DOUBLE NULL,
  lng DOUBLE NULL,
  g_force FLOAT NULL,
  speed_kmh FLOAT NULL,
  status ENUM('pending','confirmed','false_alarm','responded') NOT NULL DEFAULT 'pending',
  detected_at DATETIME NOT NULL,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY ix_crash_user (user_id, detected_at),
  CONSTRAINT fk_crash_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Çember içi sohbet
CREATE TABLE messages (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  circle_id BIGINT UNSIGNED NOT NULL,
  sender_id BIGINT UNSIGNED NOT NULL,
  body VARCHAR(2000) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  deleted_at DATETIME NULL,
  PRIMARY KEY (id),
  KEY ix_messages_circle (circle_id, id),
  CONSTRAINT fk_messages_circle FOREIGN KEY (circle_id) REFERENCES circles (id) ON DELETE CASCADE,
  CONSTRAINT fk_messages_sender FOREIGN KEY (sender_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE message_reads (
  circle_id BIGINT UNSIGNED NOT NULL,
  user_id BIGINT UNSIGNED NOT NULL,
  last_read_id BIGINT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (circle_id, user_id),
  CONSTRAINT fk_reads_circle FOREIGN KEY (circle_id) REFERENCES circles (id) ON DELETE CASCADE,
  CONSTRAINT fk_reads_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Premium abonelik (çember bazlı: bir üye alır, tüm çember yararlanır)
CREATE TABLE subscriptions (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  circle_id BIGINT UNSIGNED NULL,
  platform ENUM('apple','google') NOT NULL,
  product_id VARCHAR(120) NOT NULL,
  original_transaction_id VARCHAR(190) NULL,
  status ENUM('pending_verification','active','grace','expired','cancelled','refunded') NOT NULL DEFAULT 'pending_verification',
  expires_at DATETIME NULL,
  receipt MEDIUMTEXT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY ix_subs_circle (circle_id, status),
  KEY ix_subs_user (user_id),
  UNIQUE KEY uq_subs_txn (platform, original_transaction_id),
  CONSTRAINT fk_subs_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE,
  CONSTRAINT fk_subs_circle FOREIGN KEY (circle_id) REFERENCES circles (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
SQL;
