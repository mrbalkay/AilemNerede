<?php
declare(strict_types=1);

namespace AilemNerede\Setup;

/** config/config.php dosyasını güvenli biçimde yazar: geçici dosya + rename (yarım dosya kalmaz), izin 0640. */
final class ConfigWriter
{
    public static function path(): string
    {
        return AN_KOK . '/config/config.php';
    }

    /** @return array<string,mixed> config.php içindeki değerler (yoksa boş) */
    public static function current(): array
    {
        $file = self::path();
        if (!is_file($file)) {
            return [];
        }
        if (function_exists('opcache_invalidate')) {
            @opcache_invalidate($file, true);
        }
        $data = require $file;
        return is_array($data) ? $data : [];
    }

    /** @param array<string,mixed> $values */
    public static function write(array $values): void
    {
        $file = self::path();
        $dir = dirname($file);
        $tmp = tempnam($dir, '.config-');
        if ($tmp === false) {
            throw new \RuntimeException('config klasörüne yazılamıyor.');
        }
        $php = "<?php\n// Ailem Nerede? sunucu ayarları. Kurulum sihirbazı (setup.php) tarafından yazıldı: "
            . gmdate('Y-m-d H:i') . " UTC\n// Bu dosya doğrudan istendiğinde çıktı vermez.\n\nreturn "
            . var_export($values, true) . ";\n";
        if (file_put_contents($tmp, $php) === false) {
            @unlink($tmp);
            throw new \RuntimeException('config.php yazılamadı.');
        }
        chmod($tmp, 0640);
        if (!rename($tmp, $file)) {
            @unlink($tmp);
            throw new \RuntimeException('config.php yerine konamadı.');
        }
        if (function_exists('opcache_invalidate')) {
            @opcache_invalidate($file, true);
        }
    }

    /** @param array<string,mixed> $values iç içe değerler (ör. ['db' => [...]]) mevcut dosyayla birleştirilir */
    public static function merge(array $values): void
    {
        self::write(array_replace_recursive(self::current(), $values));
    }
}
