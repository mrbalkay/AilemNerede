<?php
declare(strict_types=1);

namespace AilemNerede\Controllers;

use AilemNerede\Core\Auth;
use AilemNerede\Core\Db;
use AilemNerede\Core\Dil;
use AilemNerede\Core\HttpException;
use AilemNerede\Core\RateLimiter;
use AilemNerede\Core\Request;
use AilemNerede\Core\Response;
use AilemNerede\Services\Photos;

final class PhotoController
{
    public static function upload(Request $req): Response
    {
        $uid = Auth::id();
        RateLimiter::hit('photo:' . $uid, 20, 3600);
        $b64 = $req->body['photo'] ?? null;
        $bytes = is_string($b64) ? base64_decode($b64, true) : false;
        if ($bytes === false) {
            throw new HttpException(400, 'invalid_image', Dil::t('Fotoğraf okunamadı.', "The photo couldn't be read."));
        }
        $jpeg = Photos::normalize($bytes);
        Db::run(
            'INSERT INTO user_photos (user_id, data, version, updated_at) VALUES (?, ?, ?, UTC_TIMESTAMP())
             ON DUPLICATE KEY UPDATE data = VALUES(data), version = VALUES(version), updated_at = VALUES(updated_at)',
            [$uid, $jpeg, (int) floor(microtime(true) * 1000)]
        );
        return AuthController::me($req);
    }

    public static function delete(Request $req): Response
    {
        Db::run('DELETE FROM user_photos WHERE user_id = ?', [Auth::id()]);
        return AuthController::me($req);
    }

    /** Yalnızca aynı çemberdekilere; yetkisiz ve fotoğrafsız aynı 404'ü alır */
    public static function show(Request $req): Response
    {
        $owner = $req->intParam('id');
        $data = Photos::canView(Auth::id(), $owner)
            ? Db::value('SELECT data FROM user_photos WHERE user_id = ?', [$owner])
            : null;
        if ($data === null) {
            throw HttpException::notFound(Dil::t('Fotoğraf bulunamadı.', 'Photo not found.'));
        }
        return Response::binary((string) $data, 'image/jpeg', 86400);
    }
}
