<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Db;
use AilemNerede\Core\HttpException;

/** Profil fotoğrafı: kare 512 px JPEG'e yeniden kodlama ve görme yetkisi. */
final class Photos
{
    public const MAX_BYTES = 700_000;
    public const SIZE = 512;
    private const MIN_SIZE = 64;

    /**
     * Ortadan kare kırpar, en fazla 512 px JPEG'e çevirir. Yeniden kodlama EXIF'i (konum,
     * cihaz bilgisi) atar. Okunamayan ya da çok küçük resim 400 invalid_image.
     */
    public static function normalize(string $bytes): string
    {
        if (strlen($bytes) > self::MAX_BYTES) {
            throw new HttpException(400, 'invalid_image', 'Fotoğraf çok büyük.');
        }
        $src = $bytes === '' ? false : @imagecreatefromstring($bytes);
        if ($src === false) {
            throw new HttpException(400, 'invalid_image', 'Fotoğraf okunamadı.');
        }
        $w = imagesx($src);
        $h = imagesy($src);
        if (min($w, $h) < self::MIN_SIZE) {
            imagedestroy($src);
            throw new HttpException(400, 'invalid_image', 'Fotoğraf okunamadı.');
        }
        $kenar = min($w, $h);
        $hedef = min($kenar, self::SIZE);
        $dst = imagecreatetruecolor($hedef, $hedef);
        imagefill($dst, 0, 0, imagecolorallocate($dst, 255, 255, 255)); // saydam PNG beyaz zeminde
        imagecopyresampled($dst, $src, 0, 0, intdiv($w - $kenar, 2), intdiv($h - $kenar, 2), $hedef, $hedef, $kenar, $kenar);
        imagedestroy($src);
        ob_start();
        imagejpeg($dst, null, 82);
        imagedestroy($dst);
        return (string) ob_get_clean();
    }

    /** Kişinin kendisi ya da onunla en az bir ortak çemberi olan görebilir */
    public static function canView(int $viewerId, int $ownerId): bool
    {
        if ($viewerId === $ownerId) {
            return true;
        }
        return Db::value(
            'SELECT 1 FROM circle_members a JOIN circle_members b ON b.circle_id = a.circle_id
              WHERE a.user_id = ? AND b.user_id = ? LIMIT 1',
            [$viewerId, $ownerId]
        ) !== null;
    }
}
