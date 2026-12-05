<?php
declare(strict_types=1);

namespace AilemNerede\Core;

final class Response
{
    /** @param array<string,mixed>|list<mixed> $data */
    public function __construct(public readonly array $data = [], public readonly int $status = 200)
    {
    }

    public function send(): void
    {
        http_response_code($this->status);
        header('Content-Type: application/json; charset=utf-8');
        header('Cache-Control: no-store');
        header('X-Content-Type-Options: nosniff');
        if ($this->status === 204) {
            return;
        }
        echo json_encode($this->data, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_PRESERVE_ZERO_FRACTION);
    }
}
