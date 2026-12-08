<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Db;
use AilemNerede\Core\Dil;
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
            throw new HttpException(400, 'invalid_image', Dil::t('Fotoğraf çok büyük.', 'The photo is too large.'));
        }
        $src = $bytes === '' ? false : @imagecreatefromstring($bytes);
        if ($src === false) {
            throw new HttpException(400, 'invalid_image', Dil::t('Fotoğraf okunamadı.', "The photo couldn't be read."));
        }
        $src = self::orient($src, self::orientation($bytes));
        $w = imagesx($src);
        $h = imagesy($src);
        if (min($w, $h) < self::MIN_SIZE) {
            imagedestroy($src);
            throw new HttpException(400, 'invalid_image', Dil::t('Fotoğraf okunamadı.', "The photo couldn't be read."));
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

    /**
     * JPEG'in EXIF Orientation değeri (1-8; yoksa 1). Telefonlar pikselleri yan kaydedip yönü bu
     * etiketle bildirir; GD etiketi okumaz, yeniden kodlama da siler. exif eklentisi her
     * barındırmada olmadığı için APP1 bölümü elle okunur.
     */
    public static function orientation(string $bytes): int
    {
        if (!str_starts_with($bytes, "\xFF\xD8")) {
            return 1;
        }
        $n = strlen($bytes);
        $i = 2;
        while ($i + 4 <= $n && $bytes[$i] === "\xFF") {
            $marker = ord($bytes[$i + 1]);
            if ($marker === 0xDA || $marker === 0xD9) {
                break; // görüntü verisi başladı
            }
            $len = unpack('n', substr($bytes, $i + 2, 2))[1];
            if ($len < 2) {
                break;
            }
            if ($marker === 0xE1 && substr($bytes, $i + 4, 6) === "Exif\0\0") {
                return self::tiffOrientation(substr($bytes, $i + 10, $len - 8));
            }
            $i += 2 + $len;
        }
        return 1;
    }

    private static function tiffOrientation(string $t): int
    {
        if (strlen($t) < 8) {
            return 1;
        }
        $le = substr($t, 0, 2) === 'II';
        $u16 = static fn (int $o): int => strlen($t) >= $o + 2 ? unpack($le ? 'v' : 'n', substr($t, $o, 2))[1] : 0;
        $u32 = static fn (int $o): int => strlen($t) >= $o + 4 ? unpack($le ? 'V' : 'N', substr($t, $o, 4))[1] : 0;
        $ifd = $u32(4);
        $count = $u16($ifd);
        for ($k = 0; $k < min($count, 200); $k++) {
            $e = $ifd + 2 + 12 * $k;
            if ($u16($e) === 0x0112) {
                $v = $u16($e + 8);
                return $v >= 1 && $v <= 8 ? $v : 1;
            }
        }
        return 1;
    }

    /** Resmi EXIF yönüne göre döndürür/çevirir (imagerotate saat yönünün tersine döndürür) */
    private static function orient(\GdImage $im, int $o): \GdImage
    {
        $rot = static function (\GdImage $src, int $deg): \GdImage {
            $r = imagerotate($src, $deg, 0);
            if ($r === false) {
                return $src;
            }
            imagedestroy($src);
            return $r;
        };
        switch ($o) {
            case 2:
                imageflip($im, IMG_FLIP_HORIZONTAL);
                return $im;
            case 3:
                return $rot($im, 180);
            case 4:
                imageflip($im, IMG_FLIP_VERTICAL);
                return $im;
            case 5:
                $im = $rot($im, -90);
                imageflip($im, IMG_FLIP_HORIZONTAL);
                return $im;
            case 6:
                return $rot($im, -90);
            case 7:
                $im = $rot($im, 90);
                imageflip($im, IMG_FLIP_HORIZONTAL);
                return $im;
            case 8:
                return $rot($im, 90);
            default:
                return $im;
        }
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
