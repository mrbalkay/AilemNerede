<?php
declare(strict_types=1);

namespace AilemNerede\Core;

use PDO;
use PDOStatement;

final class Db
{
    private static ?PDO $pdo = null;

    public static function pdo(): PDO
    {
        if (self::$pdo === null) {
            $dsn = sprintf(
                'mysql:host=%s;port=%d;dbname=%s;charset=utf8mb4',
                Config::get('db.host'),
                (int) Config::get('db.port', 3306),
                Config::get('db.name')
            );
            self::$pdo = new PDO($dsn, (string) Config::get('db.user'), (string) Config::get('db.pass'), [
                PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
                PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
                PDO::ATTR_EMULATE_PREPARES => false,
                PDO::ATTR_STRINGIFY_FETCHES => false,
            ]);
            self::$pdo->exec("SET time_zone = '+00:00'");
        }
        return self::$pdo;
    }

    /**
     * Sunucu boşta kalan bağlantıyı kapattıysa (wait_timeout; 2006 "gone away",
     * 2013 "lost connection") bir kez yeniden bağlanıp dener. İşlem (transaction)
     * içindeyken denemez: yarım kalan işlem yeni bağlantıda sessizce kaybolurdu.
     *
     * @param array<int|string,mixed> $params
     */
    public static function run(string $sql, array $params = []): PDOStatement
    {
        $pdo = self::pdo();
        try {
            // Kopuk bağlantıda mysqlnd ayrıca "Packets out of order" uyarısı basar;
            // hata zaten istisna olarak geliyor, uyarı yalnızca günlüğü kirletir.
            $stmt = @$pdo->prepare($sql);
            @$stmt->execute($params);
            return $stmt;
        } catch (\PDOException $e) {
            if (!self::baglantiKoptu($e) || $pdo->inTransaction()) {
                throw $e;
            }
            self::kapat();
            $stmt = self::pdo()->prepare($sql);
            $stmt->execute($params);
            return $stmt;
        }
    }

    /** Bağlantıyı bırakır; sonraki sorgu yeniden bağlanır. */
    public static function kapat(): void
    {
        self::$pdo = null;
    }

    private static function baglantiKoptu(\PDOException $e): bool
    {
        $kod = (int) ($e->errorInfo[1] ?? 0);
        if ($kod === 0 && preg_match('/General error: (\d+)/', $e->getMessage(), $m) === 1) {
            $kod = (int) $m[1];
        }
        return $kod === 2006 || $kod === 2013;
    }

    /** @param array<int|string,mixed> $params @return array<string,mixed>|null */
    public static function one(string $sql, array $params = []): ?array
    {
        $row = self::run($sql, $params)->fetch();
        return $row === false ? null : $row;
    }

    /** @param array<int|string,mixed> $params @return list<array<string,mixed>> */
    public static function all(string $sql, array $params = []): array
    {
        return self::run($sql, $params)->fetchAll();
    }

    /** @param array<int|string,mixed> $params */
    public static function value(string $sql, array $params = []): mixed
    {
        $v = self::run($sql, $params)->fetchColumn();
        return $v === false ? null : $v;
    }

    /** @param array<string,mixed> $row */
    public static function insert(string $table, array $row): int
    {
        $cols = array_keys($row);
        $sql = sprintf(
            'INSERT INTO %s (%s) VALUES (%s)',
            $table,
            implode(', ', $cols),
            implode(', ', array_fill(0, count($cols), '?'))
        );
        self::run($sql, array_values($row));
        return (int) self::pdo()->lastInsertId();
    }

    /** @template T @param callable():T $fn @return T */
    public static function transaction(callable $fn): mixed
    {
        $pdo = self::pdo();
        try {
            @$pdo->beginTransaction();
        } catch (\PDOException $e) {
            if (!self::baglantiKoptu($e)) {
                throw $e;
            }
            self::kapat();
            $pdo = self::pdo();
            $pdo->beginTransaction();
        }
        try {
            $result = $fn();
            $pdo->commit();
            return $result;
        } catch (\Throwable $e) {
            try {
                $pdo->rollBack();
            } catch (\PDOException $geriAlma) {
                // Bağlantı koptuysa geri alma da başarısız olur; sunucu işlemi zaten
                // geri aldı. Asıl hatayı gizlememek için onu fırlat, bağlantıyı yenile.
                self::kapat();
            }
            throw $e;
        }
    }

    public static function now(): string
    {
        return gmdate('Y-m-d H:i:s');
    }
}
