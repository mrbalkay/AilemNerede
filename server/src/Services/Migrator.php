<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Db;

/** database/migrations/NNN_ad.php dosyalarını sırayla ve yalnızca bir kez uygular. */
final class Migrator
{
    /** 1050 tablo var, 1060 sütun var, 1061 dizin adı var, 1068 birincil anahtar var, 1826 kısıt adı var */
    private const ALREADY_DONE = [1050, 1060, 1061, 1068, 1826];

    private static function dir(): string
    {
        return AN_KOK . '/database/migrations';
    }

    private static function ensureTable(): void
    {
        Db::pdo()->exec('CREATE TABLE IF NOT EXISTS schema_migrations (
            version VARCHAR(100) NOT NULL PRIMARY KEY,
            applied_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4');
    }

    /** @return array<string,string> sürüm => dosya */
    private static function files(): array
    {
        $files = glob(self::dir() . '/*.php') ?: [];
        sort($files);
        $out = [];
        foreach ($files as $f) {
            $out[basename($f, '.php')] = $f;
        }
        return $out;
    }

    /** @return string[] henüz uygulanmamış sürümler */
    public static function pending(): array
    {
        self::ensureTable();
        $applied = array_column(Db::all('SELECT version FROM schema_migrations'), 'version');
        return array_values(array_diff(array_keys(self::files()), $applied));
    }

    /** @return string[] bu çağrıda uygulanan sürümler */
    public static function apply(): array
    {
        $files = self::files();
        $done = [];
        foreach (self::pending() as $version) {
            $sql = (string) (require $files[$version]);
            // Yorum satırlarını at, satır sonundaki ';' ile böl
            $sql = preg_replace('/^\s*--.*$/m', '', $sql) ?? $sql;
            foreach (array_filter(array_map('trim', preg_split('/;\s*$/m', $sql) ?: [])) as $stmt) {
                try {
                    Db::pdo()->exec($stmt);
                } catch (\PDOException $e) {
                    // MySQL'de DDL geri alınamaz: yarıda kalmış bir migration yeniden çalışınca
                    // zaten yapılmış adımlar (tablo/sütun/dizin var) atlanır
                    if (!in_array((int) ($e->errorInfo[1] ?? 0), self::ALREADY_DONE, true)) {
                        throw $e;
                    }
                }
            }
            Db::run('INSERT INTO schema_migrations (version) VALUES (?)', [$version]);
            $done[] = $version;
        }
        return $done;
    }
}
