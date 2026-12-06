<?php
declare(strict_types=1);

namespace AilemNerede\Core;

/**
 * Çalışan sunucunun sürümü. Paketleme (deploy/paketle.sh) config/surum.php dosyasını yazar;
 * dosya yoksa (geliştirme ortamı) sürüm "geliştirme"dir.
 */
final class Surum
{
    /** @var array{surum: string, commit: string, derlendi: string}|null */
    private static ?array $bilgi = null;

    /** @return array{surum: string, commit: string, derlendi: string} */
    public static function bilgi(): array
    {
        if (self::$bilgi === null) {
            $dosya = dirname(__DIR__, 2) . '/config/surum.php';
            $v = is_file($dosya) ? require $dosya : null;
            self::$bilgi = [
                'surum' => is_array($v) && is_string($v['surum'] ?? null) ? $v['surum'] : 'geliştirme',
                'commit' => is_array($v) && is_string($v['commit'] ?? null) ? $v['commit'] : '',
                'derlendi' => is_array($v) && is_string($v['derlendi'] ?? null) ? $v['derlendi'] : '',
            ];
        }
        return self::$bilgi;
    }

    /** Ör. "1.0.0 (22) · a21802a" */
    public static function metin(): string
    {
        $b = self::bilgi();
        return $b['commit'] === '' ? $b['surum'] : $b['surum'] . ' · ' . substr($b['commit'], 0, 7);
    }
}
