<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Controllers\AuthController;
use AilemNerede\Core\Db;
use AilemNerede\Core\Dil;
use AilemNerede\Core\HttpException;

/**
 * Kaza algılamanın kime açık olduğu. Koşullar: crash_detection bayrağı açık, kişi bir Gold çemberinde
 * ya da yönetim panelinden beta erişimi almış (users.kaza_beta; Pro yetmez) ve güncel kaza algılama
 * rızasını vermiş. Bu bir acil çağrı hizmeti değildir; her kazayı algılamaz, 112'nin yerini tutmaz.
 */
final class Kaza
{
    /** consents.type */
    public const RIZA = 'crash_detection';

    /** Aynı kişiden bu süre içinde gelen ikinci bildirim yeni olay açmaz, açık kaydı günceller */
    public const TEKRAR_DK = 30;

    /** Kişi başına son bir saatte açılabilecek en çok kaza kaydı */
    public const SAATLIK_SINIR = 5;

    public const SAKLAMA_GUN = 90;

    public static function bayrakAcik(): bool
    {
        return (bool) (Features::all()['crash_detection']['enabled'] ?? false);
    }

    /** Yönetim panelinden verilen beta erişimi. Sütun yoksa (migration uygulanmamış) kapalı sayılır. */
    public static function beta(int $userId): bool
    {
        try {
            return (bool) Db::value('SELECT kaza_beta FROM users WHERE id = ?', [$userId]);
        } catch (\PDOException $e) {
            if (!Accounts::sutunYok($e)) {
                throw $e;
            }
            Accounts::migrationUyarisi('users.kaza_beta');
            return false;
        }
    }

    /** Paket ya da beta yönünden uygun mu (bayrak ve rıza hariç) */
    public static function paketUygun(int $userId): bool
    {
        return Plans::userIsGold($userId) || self::beta($userId);
    }

    /**
     * Uygulamanın okuduğu durum (GET /features > crash_detection).
     * eligible: bayrak açık ve kişi Gold ya da beta; active: ayrıca güncel rıza verilmiş (dedektör çalışır).
     * consent: true/false, sorulmamış ya da eski metne verilmişse null (uygulama rızayı sorar).
     * @return array{eligible:bool,active:bool,beta:bool,consent:?bool,consent_version:string}
     */
    public static function durum(int $userId): array
    {
        $beta = self::beta($userId);
        $eligible = self::bayrakAcik() && ($beta || Plans::userIsGold($userId));
        $consent = AuthController::consentState($userId, self::RIZA);
        return [
            'eligible' => $eligible,
            'active' => $eligible && $consent === true,
            'beta' => $beta,
            'consent' => $consent,
            'consent_version' => AuthController::CRASH_CONSENT_VERSION,
        ];
    }

    /** Kaza bildirimi için erişim denetimi: 403 feature_disabled, 402 plan_required, 403 consent_required */
    public static function erisimGerekli(int $userId): void
    {
        if (!self::bayrakAcik()) {
            throw HttpException::featureDisabled('crash_detection');
        }
        if (!self::paketUygun($userId)) {
            throw new HttpException(402, 'plan_required', Dil::t('Kaza algılama Gold pakette.', 'Crash detection is part of Gold.'), ['plan' => Plans::GOLD, 'feature' => 'crash_detection']);
        }
        if (AuthController::consentState($userId, self::RIZA) !== true) {
            throw new HttpException(403, 'consent_required', Dil::t(
                'Kaza algılama için önce izin vermelisin.',
                'Please allow crash detection first.'
            ), ['consent' => self::RIZA, 'version' => AuthController::CRASH_CONSENT_VERSION]);
        }
    }
}
