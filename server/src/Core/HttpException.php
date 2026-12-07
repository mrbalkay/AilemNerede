<?php
declare(strict_types=1);

namespace AilemNerede\Core;

/** API hatası. İletiler istek dilinde (Dil) üretilir. */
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

    public static function unauthorized(?string $message = null): self
    {
        return new self(401, 'unauthorized', $message ?? Dil::t('Oturum açmanız gerekiyor.', 'Please sign in to continue.'));
    }

    public static function forbidden(?string $message = null): self
    {
        return new self(403, 'forbidden', $message ?? Dil::t('Bu işlem için yetkiniz yok.', "You don't have permission to do this."));
    }

    public static function suspended(): self
    {
        $mail = (string) Config::get('legal.contact_email', '');
        return new self(403, 'account_suspended', Dil::t(
            'Hesabın askıya alındı.' . ($mail !== '' ? " Destek için: $mail" : ''),
            'Your account has been suspended.' . ($mail !== '' ? " For support: $mail" : '')
        ));
    }

    public static function notFound(?string $message = null): self
    {
        return new self(404, 'not_found', $message ?? Dil::t('Kayıt bulunamadı.', 'Not found.'));
    }

    public static function conflict(string $code, string $message): self
    {
        return new self(409, $code, $message);
    }

    public static function tooMany(): self
    {
        return new self(429, 'rate_limited', Dil::t(
            'Çok fazla deneme yaptınız. Lütfen biraz sonra tekrar deneyin.',
            'Too many attempts. Please try again in a little while.'
        ));
    }

    public static function featureDisabled(string $feature): self
    {
        return new self(403, 'feature_disabled', Dil::t('Bu özellik henüz kullanıma açılmadı.', "This feature isn't available yet."), ['feature' => $feature]);
    }
}
