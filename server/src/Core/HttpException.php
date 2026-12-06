<?php
declare(strict_types=1);

namespace AilemNerede\Core;

final class HttpException extends \RuntimeException
{
    /** @param array<string,mixed> $details */
    public function __construct(
        public readonly int $status,
        public readonly string $errorCode,
        string $message,
        public readonly array $details = []
    ) {
        parent::__construct($message);
    }

    public static function badRequest(string $message, array $details = []): self
    {
        return new self(400, 'invalid_request', $message, $details);
    }

    public static function unauthorized(string $message = 'Oturum açmanız gerekiyor.'): self
    {
        return new self(401, 'unauthorized', $message);
    }

    public static function forbidden(string $message = 'Bu işlem için yetkiniz yok.'): self
    {
        return new self(403, 'forbidden', $message);
    }

    public static function suspended(): self
    {
        $mail = (string) Config::get('legal.contact_email', '');
        return new self(403, 'account_suspended', 'Hesabın askıya alındı.' . ($mail !== '' ? " Destek için: $mail" : ''));
    }

    public static function notFound(string $message = 'Kayıt bulunamadı.'): self
    {
        return new self(404, 'not_found', $message);
    }

    public static function conflict(string $code, string $message): self
    {
        return new self(409, $code, $message);
    }

    public static function tooMany(): self
    {
        return new self(429, 'rate_limited', 'Çok fazla deneme yaptınız. Lütfen biraz sonra tekrar deneyin.');
    }

    public static function featureDisabled(string $feature): self
    {
        return new self(403, 'feature_disabled', 'Bu özellik henüz kullanıma açılmadı.', ['feature' => $feature]);
    }
}
