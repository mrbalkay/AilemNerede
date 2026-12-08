<?php
// SQL migration: yalnızca Migrator tarafından okunur, doğrudan istekte çıktı vermez.
return <<<'SQL'
-- Kişinin kendi alacağı anlık bildirimler (olay kaydı ve akış etkilenmez)
ALTER TABLE users ADD COLUMN notify_battery_low TINYINT(1) NOT NULL DEFAULT 1 AFTER locale;
ALTER TABLE users ADD COLUMN notify_trips TINYINT(1) NOT NULL DEFAULT 1 AFTER notify_battery_low;

-- Profil fotoğrafı: sunucuda kare 512 px JPEG'e yeniden kodlanmış (EXIF'siz) hâli.
-- Dosya yerine veritabanında: yayındaki rsync --delete silemez, hesap silinince CASCADE ile gider.
CREATE TABLE user_photos (
  user_id BIGINT UNSIGNED NOT NULL,
  data MEDIUMBLOB NOT NULL,
  version BIGINT UNSIGNED NOT NULL,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id),
  CONSTRAINT fk_user_photos_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- E-posta değiştirme: yeni adrese giden 6 haneli kod (sha256), 15 dk geçerli
CREATE TABLE email_changes (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  new_email VARCHAR(190) NOT NULL,
  code_hash CHAR(64) CHARACTER SET ascii NOT NULL,
  attempts TINYINT UNSIGNED NOT NULL DEFAULT 0,
  expires_at DATETIME NOT NULL,
  used_at DATETIME NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY ix_email_changes_user (user_id),
  CONSTRAINT fk_email_changes_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
SQL;
