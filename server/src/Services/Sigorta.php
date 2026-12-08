<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Config;

/** Gold ön gösterimi: sigorta teklif talebinin açık olup olmadığı ve acente bilgileri. */
final class Sigorta
{
    /** Teklif istenebilecek sigorta türleri */
    public const TYPES = ['trafik', 'kasko', 'konut', 'dask', 'saglik', 'tamamlayici_saglik', 'seyahat', 'ferdi_kaza', 'diger'];

    /** Türlerin e-postadaki adları */
    public const NAMES = [
        'trafik' => ['Zorunlu trafik sigortası', 'Compulsory traffic insurance'],
        'kasko' => ['Kasko', 'Comprehensive car insurance (kasko)'],
        'konut' => ['Konut sigortası', 'Home insurance'],
        'dask' => ['DASK (zorunlu deprem sigortası)', 'DASK (compulsory earthquake insurance)'],
        'saglik' => ['Özel sağlık sigortası', 'Private health insurance'],
        'tamamlayici_saglik' => ['Tamamlayıcı sağlık sigortası', 'Supplementary health insurance'],
        'seyahat' => ['Seyahat sağlık sigortası', 'Travel health insurance'],
        'ferdi_kaza' => ['Ferdi kaza sigortası', 'Personal accident insurance'],
        'diger' => ['Diğer', 'Other'],
    ];

    /** Bilgilerin acenteye aktarılmasına açık rıza metninin sürümü */
    public const CONSENT_VERSION = '2026-12-v1';

    public static function agencyName(): string
    {
        return trim((string) Config::get('insurance.agency_name', ''));
    }

    public static function agencyEmail(): string
    {
        $e = trim((string) Config::get('insurance.agency_email', ''));
        return filter_var($e, FILTER_VALIDATE_EMAIL) !== false ? $e : '';
    }

    /** Teklif talebi açık mı: bayraklar ve acente bilgileri */
    public static function available(): bool
    {
        $f = Features::all();
        return ($f['gold_preview']['enabled'] ?? false) && ($f['insurance_requests']['enabled'] ?? false)
            && self::agencyName() !== '' && self::agencyEmail() !== '';
    }

    /** @return array<string,mixed> */
    public static function config(): array
    {
        $on = self::available();
        return [
            'available' => $on,
            'agency_name' => $on ? self::agencyName() : null,
            'agency_license' => $on ? (trim((string) Config::get('insurance.agency_license', '')) ?: null) : null,
            'agency_phone' => $on ? (trim((string) Config::get('insurance.agency_phone', '')) ?: null) : null,
            'types' => self::TYPES,
            'consent_version' => self::CONSENT_VERSION,
        ];
    }
}
