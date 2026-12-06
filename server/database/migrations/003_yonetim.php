<?php
// SQL migration: yalnızca Migrator tarafından okunur, doğrudan istekte çıktı vermez.
return <<<'SQL'
-- Ailem Nerede? — Yönetim paneli, ziyaret istatistiği ve aktiflik
-- Yöneticiler kullanıcı konumlarını ve geçmişini hiçbir zaman göremez;
-- bu tablolar konum verisi içermez.

ALTER TABLE users ADD COLUMN suspended_at DATETIME NULL AFTER locale;

CREATE TABLE admin_users (
  id INT UNSIGNED NOT NULL AUTO_INCREMENT,
  username VARCHAR(40) NOT NULL,
  password_hash VARCHAR(255) NOT NULL,
  totp_secret VARCHAR(64) NULL,
  disabled TINYINT(1) NOT NULL DEFAULT 0,
  last_login_at DATETIME NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_admin_users_username (username)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE admin_sessions (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  admin_id INT UNSIGNED NOT NULL,
  token_hash CHAR(64) NOT NULL,
  csrf CHAR(64) NOT NULL,
  last_used_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  expires_at DATETIME NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_admin_sessions_token (token_hash),
  CONSTRAINT fk_admin_sessions_admin FOREIGN KEY (admin_id) REFERENCES admin_users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Yönetici işlem kaydı
CREATE TABLE admin_audit (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  admin_id INT UNSIGNED NULL,
  action VARCHAR(60) NOT NULL,
  target VARCHAR(120) NULL,
  details JSON NULL,
  ip VARCHAR(45) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_admin_audit_created (created_at),
  CONSTRAINT fk_admin_audit_admin FOREIGN KEY (admin_id) REFERENCES admin_users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Günlük aktiflik (DAU/WAU/MAU): yalnızca "bu gün uygulamayı kullandı" bilgisi
CREATE TABLE user_activity_days (
  user_id BIGINT UNSIGNED NOT NULL,
  day DATE NOT NULL,
  PRIMARY KEY (user_id, day),
  KEY idx_user_activity_day (day),
  CONSTRAINT fk_user_activity_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Çerezsiz site ziyaretleri: IP saklanmaz, yalnızca günlük tuzla özetlenmiş ziyaretçi kimliği
CREATE TABLE visits (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  day DATE NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  visitor_hash CHAR(64) NOT NULL,
  view_id CHAR(32) NOT NULL,
  path VARCHAR(255) NOT NULL,
  referrer_host VARCHAR(190) NULL,
  utm_source VARCHAR(80) NULL,
  device ENUM('mobil','tablet','masaustu','diger') NOT NULL DEFAULT 'diger',
  browser VARCHAR(40) NOT NULL DEFAULT '',
  os VARCHAR(40) NOT NULL DEFAULT '',
  bot_name VARCHAR(60) NULL,
  js_confirmed TINYINT(1) NOT NULL DEFAULT 0,
  PRIMARY KEY (id),
  UNIQUE KEY uq_visits_view (view_id),
  KEY idx_visits_day (day),
  KEY idx_visits_day_visitor (day, visitor_hash)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Günlük tuz: gün bitince silinir, böylece ziyaretçi kimliği geriye dönük çözülemez
CREATE TABLE visit_salts (
  day DATE NOT NULL,
  salt CHAR(64) NOT NULL,
  PRIMARY KEY (day)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
SQL;
