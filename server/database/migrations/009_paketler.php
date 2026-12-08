<?php
// SQL migration: yalnızca Migrator tarafından okunur, doğrudan istekte çıktı vermez.
return <<<'SQL'
-- Ücretli paketler: Pro (satın alınabilir) ve Gold (yakında, sigorta ön gösterimi)
ALTER TABLE subscriptions ADD COLUMN tier VARCHAR(10) NOT NULL DEFAULT 'pro' AFTER product_id;
ALTER TABLE subscriptions ADD COLUMN environment VARCHAR(12) NULL AFTER tier;
ALTER TABLE subscriptions ADD COLUMN auto_renew TINYINT(1) NULL AFTER expires_at;
ALTER TABLE subscriptions ADD COLUMN last_checked_at DATETIME NULL AFTER auto_renew;
-- Google aboneliğinin satın alma jetonu (RTDN bildirimi bununla gelir); jetonun kendisi receipt'te
ALTER TABLE subscriptions ADD COLUMN token_hash CHAR(64) CHARACTER SET ascii NULL AFTER original_transaction_id;
ALTER TABLE subscriptions ADD KEY ix_subs_token (token_hash);
ALTER TABLE subscriptions ADD KEY ix_subs_check (status, last_checked_at);

-- Sigorta teklif talepleri: kişinin açık rızasıyla acenteye iletilir. Konum ya da sürüş verisi içermez.
CREATE TABLE insurance_requests (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  type VARCHAR(20) NOT NULL,
  phone VARCHAR(30) NOT NULL,
  note VARCHAR(1000) NULL,
  lang CHAR(2) NOT NULL DEFAULT 'tr',
  status ENUM('new','contacted','closed') NOT NULL DEFAULT 'new',
  emailed_at DATETIME NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY ix_insurance_user (user_id),
  KEY ix_insurance_status (status, created_at),
  CONSTRAINT fk_insurance_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- "Gold çıkınca haber ver"
CREATE TABLE gold_interest (
  user_id BIGINT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id),
  CONSTRAINT fk_gold_interest_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO feature_flags (flag_key, enabled, premium_only, description) VALUES
  ('gold_preview', 1, 0, 'Gold paketin ön gösterimi: sigorta önerileri ve "haber ver"'),
  ('insurance_requests', 1, 0, 'Sigorta teklif talebi (config.php > insurance acente bilgileri de gerekir)'),
  ('driving_score', 0, 1, 'Güvenli sürüş puanı (Gold, yakında): cihazdan gelen fren, hızlanma, telefon kullanımı')
ON DUPLICATE KEY UPDATE flag_key = flag_key;

-- Sürüş raporu Pro paketin parçası: bayrak açık, erişimi çemberin paketi belirler
UPDATE feature_flags SET enabled = 1, description = 'Sürüş raporu (Pro paket: yolculuklar, toplam km, en yüksek hız)' WHERE flag_key = 'driving';
SQL;
