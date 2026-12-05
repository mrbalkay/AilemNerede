<?php
declare(strict_types=1);

namespace AilemNerede\Core;

/**
 * Yanıt istemciye gönderildikten sonra çalışacak işler (ör. push bildirimleri).
 * PHP-FPM altında fastcgi_finish_request() ile istemci beklemez.
 */
final class Deferred
{
    /** @var list<callable():void> */
    private static array $jobs = [];

    /** @param callable():void $job */
    public static function add(callable $job): void
    {
        self::$jobs[] = $job;
    }

    public static function run(): void
    {
        $jobs = self::$jobs;
        self::$jobs = [];
        foreach ($jobs as $job) {
            try {
                $job();
            } catch (\Throwable $e) {
                error_log('[ailemnerede] ertelenen iş hatası: ' . $e->getMessage());
            }
        }
    }
}
