<?php
// SQL migration: yalnızca Migrator tarafından okunur, doğrudan istekte çıktı vermez.
return <<<'SQL'
-- İki aşamalı doğrulama: son kabul edilen zaman adımı. Aynı kod ikinci kez kullanılamaz.
ALTER TABLE admin_users ADD COLUMN totp_last_counter BIGINT NULL AFTER totp_secret;
SQL;
