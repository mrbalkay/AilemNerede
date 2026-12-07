<?php
declare(strict_types=1);

namespace AilemNerede\Core;

final class Request
{
    /** @var array<string,string> */
    public array $params = [];

    /** @param array<string,mixed> $body @param array<string,string> $query @param array<string,string> $headers */
    public function __construct(
        public readonly string $method,
        public readonly string $path,
        public readonly array $body,
        public readonly array $query,
        public readonly array $headers,
        public readonly string $ip
    ) {
    }

    public static function fromGlobals(): self
    {
        $method = strtoupper($_SERVER['REQUEST_METHOD'] ?? 'GET');
        $uri = $_SERVER['REQUEST_URI'] ?? '/';
        $path = parse_url($uri, PHP_URL_PATH) ?: '/';
        // /api/v1/... → /...
        $path = preg_replace('#^/api(/v1)?#', '', $path) ?? $path;
        $path = '/' . trim($path, '/');

        $headers = [];
        foreach ($_SERVER as $k => $v) {
            if (str_starts_with($k, 'HTTP_')) {
                $headers[strtolower(str_replace('_', '-', substr($k, 5)))] = (string) $v;
            }
        }
        if (isset($_SERVER['CONTENT_TYPE'])) {
            $headers['content-type'] = (string) $_SERVER['CONTENT_TYPE'];
        }
        // Apache bazı kurulumlarda Authorization başlığını düşürür
        if (!isset($headers['authorization']) && isset($_SERVER['REDIRECT_HTTP_AUTHORIZATION'])) {
            $headers['authorization'] = (string) $_SERVER['REDIRECT_HTTP_AUTHORIZATION'];
        }

        $body = [];
        $raw = file_get_contents('php://input') ?: '';
        if ($raw !== '') {
            if (strlen($raw) > 1_000_000) {
                throw new HttpException(413, 'payload_too_large', Dil::t('İstek çok büyük.', 'The request is too large.'));
            }
            $decoded = json_decode($raw, true);
            if (!is_array($decoded)) {
                throw HttpException::badRequest(Dil::t('Geçersiz JSON.', 'Invalid JSON.'));
            }
            $body = $decoded;
        }

        /** @var array<string,string> $query */
        $query = array_map(static fn ($v) => is_string($v) ? $v : '', $_GET);

        return new self($method, $path, $body, $query, $headers, (string) ($_SERVER['REMOTE_ADDR'] ?? '0.0.0.0'));
    }

    public function bearerToken(): ?string
    {
        $h = $this->headers['authorization'] ?? '';
        if (preg_match('/^Bearer\s+([A-Za-z0-9_\-\.]{20,200})$/', trim($h), $m)) {
            return $m[1];
        }
        return null;
    }

    public function param(string $name): string
    {
        return $this->params[$name] ?? '';
    }

    public function intParam(string $name): int
    {
        $v = $this->params[$name] ?? '';
        if (!ctype_digit($v)) {
            throw HttpException::notFound();
        }
        return (int) $v;
    }
}
