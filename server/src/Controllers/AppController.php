<?php
declare(strict_types=1);

namespace AilemNerede\Controllers;

use AilemNerede\Core\Config;
use AilemNerede\Core\Request;
use AilemNerede\Core\Response;
use AilemNerede\Core\V;

/**
 * Uygulamanın mağazadaki son sürümü: uygulama açılışta sorar, kurulu sürüm eskiyse
 * kullanıcıya "Güncelle" barı gösterir.
 *
 * iOS: config `mobile.ios_latest_version` doluysa o, değilse App Store'dan (iTunes Lookup,
 * saatte bir önbellekli). Android: Play'in herkese açık bir sürüm sorgusu yoktur, yalnızca
 * `mobile.android_latest_version`. Sürüm bilinmiyorsa `latest: null` döner, bar çıkmaz.
 */
final class AppController
{
    private const ONBELLEK_SN = 3600;
    private const HATA_ONBELLEK_SN = 600;

    public static function version(Request $req): Response
    {
        $platform = V::oneOf($req->query, 'platform', ['ios', 'android']);
        $latest = trim((string) Config::get("mobile.{$platform}_latest_version", ''));
        $url = trim((string) Config::get($platform === 'ios' ? 'mobile.app_store_url' : 'mobile.play_store_url', ''));

        if ($platform === 'ios' && $latest === '' && Config::get('app.env') !== 'test') {
            $magaza = self::appStore();
            $latest = $magaza['version'] ?? '';
            if ($url === '') {
                $url = $magaza['url'] ?? '';
            }
        }
        if ($platform === 'android' && $url === '') {
            $paket = (string) Config::get('mobile.android_package', '');
            $url = $paket !== '' ? 'https://play.google.com/store/apps/details?id=' . rawurlencode($paket) : '';
        }

        return new Response([
            'platform' => $platform,
            'latest' => $latest !== '' ? $latest : null,
            'url' => $url !== '' ? $url : null,
        ]);
    }

    /** @return array{version?:string,url?:string} App Store'daki sürüm ve sayfa (önbellekli) */
    public static function appStore(): array
    {
        if (Config::get('app.env') === 'test') {
            return [];
        }
        $bundle = (string) Config::get('mobile.ios_bundle_id', '');
        if ($bundle === '') {
            return [];
        }
        $ulke = (string) Config::get('mobile.app_store_country', 'tr');
        $dosya = sys_get_temp_dir() . '/ailemnerede-appstore-' . md5($bundle . '|' . $ulke) . '.json';
        if (is_readable($dosya)) {
            $c = json_decode((string) file_get_contents($dosya), true);
            if (is_array($c) && ($c['son'] ?? 0) > time()) {
                return is_array($c['veri'] ?? null) ? $c['veri'] : [];
            }
        }

        $veri = self::itunesSonucu(self::getir(
            'https://itunes.apple.com/lookup?bundleId=' . rawurlencode($bundle) . '&country=' . rawurlencode($ulke)
        ));
        $sure = $veri === [] ? self::HATA_ONBELLEK_SN : self::ONBELLEK_SN;
        @file_put_contents($dosya, json_encode(['son' => time() + $sure, 'veri' => $veri]), LOCK_EX);
        return $veri;
    }

    /** iTunes Lookup yanıtından sürüm ve mağaza adresi; uygulama yayımlanmamışsa boş @return array{version?:string,url?:string} */
    public static function itunesSonucu(?string $govde): array
    {
        $j = $govde !== null ? json_decode($govde, true) : null;
        $r = is_array($j) ? ($j['results'][0] ?? null) : null;
        if (!is_array($r) || !is_string($r['version'] ?? null) || $r['version'] === '') {
            return [];
        }
        $out = ['version' => $r['version']];
        if (is_string($r['trackViewUrl'] ?? null) && str_starts_with($r['trackViewUrl'], 'https://')) {
            // Sorgu izleme parametreleri atılır
            $out['url'] = strtok($r['trackViewUrl'], '?');
        }
        return $out;
    }

    private static function getir(string $url): ?string
    {
        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_CONNECTTIMEOUT => 3,
            CURLOPT_TIMEOUT => 4,
            CURLOPT_HTTPHEADER => ['Accept: application/json'],
        ]);
        $govde = curl_exec($ch);
        $durum = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
        curl_close($ch);
        return $durum === 200 && is_string($govde) ? $govde : null;
    }
}
