<?php
declare(strict_types=1);

namespace AilemNerede\Core;

/** Sabit pencereli basit hız sınırlayıcı (MySQL tablosu üzerinde). */
final class RateLimiter
{
    /** @param bool $always test ortamında da uygula (ör. yönetici girişi) */
    public static function hit(string $bucket, int $max, int $windowSeconds, bool $always = false): void
    {
        if (!$always && Config::get('app.env') === 'test' && !str_starts_with($bucket, 'test:')) {
            return;
        }
        $now = time();
        $window = $now - ($now % $windowSeconds);
        $key = substr(hash('sha256', $bucket), 0, 40) . ':' . $windowSeconds;

        Db::run(
            'INSERT INTO rate_limits (bucket, window_start, hits) VALUES (?, ?, 1)
             ON DUPLICATE KEY UPDATE hits = IF(window_start = VALUES(window_start), hits + 1, 1),
                                     window_start = VALUES(window_start)',
            [$key, $window]
        );
        $hits = (int) Db::value('SELECT hits FROM rate_limits WHERE bucket = ?', [$key]);
        if ($hits > $max) {
            throw HttpException::tooMany();
        }
    }

    /** Kovanın sayacını sıfırlar (ör. başarılı girişten sonra). */
    public static function reset(string $bucket, int $windowSeconds): void
    {
        Db::run('DELETE FROM rate_limits WHERE bucket = ?', [substr(hash('sha256', $bucket), 0, 40) . ':' . $windowSeconds]);
    }
}
