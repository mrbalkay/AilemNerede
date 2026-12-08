<?php
declare(strict_types=1);

namespace AilemNerede\Core;

final class Response
{
    /** @param array<string,mixed>|list<mixed> $data */
    public function __construct(
        public readonly array $data = [],
        public readonly int $status = 200,
        public readonly ?string $raw = null,
        public readonly string $contentType = '',
        public readonly int $maxAge = 0,
    ) {
    }

    /** JSON olmayan yanıt (ör. profil fotoğrafı). maxAge > 0 ise yalnızca istemci önbelleğe alır. */
    public static function binary(string $bytes, string $contentType, int $maxAge = 0): self
    {
        return new self([], 200, $bytes, $contentType, $maxAge);
    }

    public function send(): void
    {
        http_response_code($this->status);
        header('X-Content-Type-Options: nosniff');
        if ($this->raw !== null) {
            header('Content-Type: ' . $this->contentType);
            header('Cache-Control: ' . ($this->maxAge > 0 ? 'private, max-age=' . $this->maxAge : 'no-store'));
            header('Content-Length: ' . strlen($this->raw));
            echo $this->raw;
            return;
        }
        header('Content-Type: application/json; charset=utf-8');
        header('Cache-Control: no-store');
        if ($this->status === 204) {
            return;
        }
        echo json_encode($this->data, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_PRESERVE_ZERO_FRACTION);
    }
}
