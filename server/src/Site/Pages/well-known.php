<?php
declare(strict_types=1);

// /.well-known/assetlinks.json ve /.well-known/apple-app-site-association
// Davet bağlantılarının (https://ailemnerede.balkay.net/davet/KOD) doğrudan uygulamada açılması için.

// Yalnızca ön denetleyiciden (Site\Router) çağrılır; doğrudan istekte çıktı vermez.
defined('AN_SAYFA') || exit;

use AilemNerede\Core\Config;

header('Content-Type: application/json');
$file = basename((string) ($_GET['f'] ?? ''));

if ($file === 'assetlinks.json') {
    $fps = (array) Config::get('mobile.android_sha256_fingerprints', []);
    echo json_encode($fps === [] ? [] : [[
        'relation' => ['delegate_permission/common.handle_all_urls'],
        'target' => [
            'namespace' => 'android_app',
            'package_name' => Config::get('mobile.android_package'),
            'sha256_cert_fingerprints' => array_values($fps),
        ],
    ]], JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES);
    exit;
}

if ($file === 'apple-app-site-association') {
    $team = (string) Config::get('mobile.ios_team_id');
    $appId = $team . '.' . Config::get('mobile.ios_bundle_id');
    echo json_encode([
        'applinks' => ['details' => $team === '' ? [] : [[
            'appIDs' => [$appId],
            'components' => [['/' => '/davet/*', 'comment' => 'Çember davet bağlantıları']],
        ]]],
    ], JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES);
    exit;
}

http_response_code(404);
echo '{}';
