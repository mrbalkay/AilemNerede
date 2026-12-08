<?php
// SQL migration: yalnızca Migrator tarafından okunur, doğrudan istekte çıktı vermez.
return <<<'SQL'
-- Depremin hangi büyüklükle işlendiği (Services/Afet.php > depremIsle). Kayıttan sonra işleme hata verirse
-- NULL ya da eski büyüklükte kalır; cron/deprem.php sonraki turda aynı veri gelse de depremi yeniden işler.
-- Mevcut kayıtlar NULL başlar: son 2,5 saatin depremleri bir kez yeniden işlenir (kontrolü açılmış çemberler
-- atlanır, daha önce sorulana yeniden soru gitmez; 30 dakikadan eski depremler için kontrol açılmaz).
ALTER TABLE earthquakes ADD COLUMN processed_magnitude DECIMAL(3,1) NULL AFTER magnitude;
SQL;
