<?php
declare(strict_types=1);

use AilemNerede\Controllers\AfetController as D;
use AilemNerede\Controllers\AppController;
use AilemNerede\Controllers\AuthController as A;
use AilemNerede\Controllers\CircleController as C;
use AilemNerede\Controllers\LocationController as L;
use AilemNerede\Controllers\PhotoController as F;
use AilemNerede\Controllers\PlaceController as P;
use AilemNerede\Controllers\PremiumController as X;
use AilemNerede\Controllers\SafetyController as S;
use AilemNerede\Controllers\SigortaController as G;
use AilemNerede\Core\Response;
use AilemNerede\Core\Router;
use AilemNerede\Core\Surum;
use AilemNerede\Services\Migrator;

return static function (Router $r): void {
    // Genel
    // Mağazadaki son sürüm (uygulamanın "Güncelle" barı); oturum gerekmez
    $r->add('GET', '/app/version', [AppController::class, 'version'], false);
    // db: 'ok', 'migration_pending' (güncelleme yarım kalmış) ya da 'error' (veritabanına ulaşılamıyor)
    $r->add('GET', '/health', static function (): Response {
        try {
            $db = Migrator::pending() === [] ? 'ok' : 'migration_pending';
        } catch (\Throwable) {
            $db = 'error';
        }
        return new Response(['ok' => true, 'version' => Surum::metin(), 'db' => $db, 'time' => gmdate('c')]);
    }, false);

    // Hesap
    $r->add('POST', '/auth/register', [A::class, 'register'], false);
    $r->add('POST', '/auth/login', [A::class, 'login'], false);
    $r->add('POST', '/auth/password/forgot', [A::class, 'forgot'], false);
    $r->add('POST', '/auth/password/reset', [A::class, 'reset'], false);
    $r->add('POST', '/auth/logout', [A::class, 'logout']);
    $r->add('GET', '/me', [A::class, 'me']);
    $r->add('PATCH', '/me', [A::class, 'updateMe']);
    $r->add('DELETE', '/me', [A::class, 'deleteMe']);
    $r->add('GET', '/me/export', [A::class, 'export']);
    $r->add('PUT', '/me/consents', [A::class, 'updateConsents']);
    $r->add('POST', '/me/email', [A::class, 'requestEmailChange']);
    $r->add('POST', '/me/email/verify', [A::class, 'verifyEmailChange']);
    $r->add('POST', '/me/photo', [F::class, 'upload']);
    $r->add('DELETE', '/me/photo', [F::class, 'delete']);
    $r->add('GET', '/users/{id}/photo', [F::class, 'show']);
    $r->add('POST', '/devices', [A::class, 'registerDevice']);
    // Bildirim denemesi: kendi cihazlarına eşzamanlı gönderim, cihaz başına sonuç (10 dakikada 5)
    $r->add('POST', '/me/push-test', [A::class, 'pushTest']);

    // Çemberler
    $r->add('GET', '/circles', [C::class, 'index']);
    $r->add('POST', '/circles', [C::class, 'create']);
    $r->add('POST', '/circles/join', [C::class, 'join']);
    $r->add('GET', '/circles/{id}', [C::class, 'show']);
    $r->add('PATCH', '/circles/{id}', [C::class, 'update']);
    $r->add('POST', '/circles/{id}/invite', [C::class, 'regenerateInvite']);
    $r->add('PUT', '/circles/{id}/sharing', [C::class, 'setSharing']);
    $r->add('PATCH', '/circles/{id}/members/{uid}', [C::class, 'updateMember']);
    $r->add('DELETE', '/circles/{id}/members/{uid}', [C::class, 'removeMember']);
    $r->add('POST', '/circles/{id}/members/{uid}/ping', [C::class, 'ping']);

    // Konum
    $r->add('POST', '/locations', [L::class, 'upload']);
    $r->add('GET', '/circles/{id}/members/{uid}/history', [L::class, 'history']);

    // Yerler
    $r->add('GET', '/circles/{id}/places', [P::class, 'index']);
    $r->add('POST', '/circles/{id}/places', [P::class, 'create']);
    $r->add('PATCH', '/places/{pid}', [P::class, 'update']);
    $r->add('DELETE', '/places/{pid}', [P::class, 'delete']);
    $r->add('PUT', '/places/{pid}/alerts', [P::class, 'alerts']);

    // Güvenlik ve akış
    $r->add('POST', '/sos', [S::class, 'sos']);
    $r->add('GET', '/sos/active', [S::class, 'active']);
    $r->add('GET', '/sos/incoming', [S::class, 'incoming']);
    $r->add('POST', '/sos/{sid}/resolve', [S::class, 'resolve']);
    $r->add('GET', '/circles/{id}/events', [S::class, 'events']);
    // Sade görünüm "Ben iyiyim" (sade_gorunum bayrağıyla açılır; herkese ücretsiz)
    $r->add('POST', '/circles/{id}/checkin', [S::class, 'checkin']);

    // Afet modu ve hazırlık (afet_modu ve toplanma_alanlari bayraklarıyla açılır; herkese ücretsiz)
    $r->add('GET', '/circles/{id}/disaster', [D::class, 'show']);
    $r->add('POST', '/circles/{id}/disaster', [D::class, 'start']);
    $r->add('POST', '/disaster/{did}/respond', [D::class, 'respond']);
    $r->add('POST', '/disaster/{did}/end', [D::class, 'end']);
    $r->add('GET', '/circles/{id}/meeting-points', [D::class, 'meetingPoints']);
    $r->add('POST', '/circles/{id}/meeting-points', [D::class, 'createMeetingPoint']);
    $r->add('PATCH', '/meeting-points/{mid}', [D::class, 'updateMeetingPoint']);
    $r->add('DELETE', '/meeting-points/{mid}', [D::class, 'deleteMeetingPoint']);
    $r->add('GET', '/assembly-areas', [D::class, 'assemblyAreas']);
    $r->add('GET', '/earthquakes', [D::class, 'earthquakes']);

    // Tam paket (özellik bayraklarıyla korunur)
    $r->add('GET', '/features', [X::class, 'features']);
    $r->add('POST', '/trips', [X::class, 'createTrip']);
    $r->add('GET', '/circles/{id}/members/{uid}/trips', [X::class, 'trips']);
    $r->add('POST', '/crash-events', [X::class, 'crash']);
    $r->add('POST', '/crash-events/{cid}/status', [X::class, 'crashStatus']);
    $r->add('GET', '/circles/{id}/messages', [X::class, 'messages']);
    $r->add('POST', '/circles/{id}/messages', [X::class, 'sendMessage']);
    $r->add('POST', '/subscriptions/verify', [X::class, 'verifySubscription']);
    $r->add('GET', '/subscriptions/status', [X::class, 'subscriptionStatus']);
    // Mağaza bildirimleri: oturum yok; içerik yalnızca yeniden sorgulamayı tetikler
    $r->add('POST', '/subscriptions/webhook/apple', [X::class, 'appleWebhook'], false);
    $r->add('POST', '/subscriptions/webhook/google', [X::class, 'googleWebhook'], false);

    // Gold ön gösterimi
    $r->add('GET', '/insurance/config', [G::class, 'config']);
    $r->add('GET', '/insurance/requests', [G::class, 'index']);
    $r->add('POST', '/insurance/requests', [G::class, 'create']);
    $r->add('POST', '/gold/interest', [G::class, 'interest']);
    $r->add('DELETE', '/gold/interest', [G::class, 'removeInterest']);
};
