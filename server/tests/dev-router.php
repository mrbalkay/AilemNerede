<?php
// Yalnızca geliştirme/test: php -S 127.0.0.1:8080 -t public tests/dev-router.php
// Üretimde aynı kuralları public/.htaccess veya deploy/nginx.conf.example uygular.
$path = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH) ?: '/';
$pub = dirname(__DIR__) . '/public';
if (str_starts_with($path, '/api/')) {
    require $pub . '/api.php';
    return true;
}
if (preg_match('#^/davet/([A-Za-z0-9]{4,10})/?$#', $path, $m)) {
    $_GET['kod'] = $m[1];
    require $pub . '/davet.php';
    return true;
}
if (preg_match('#^/\.well-known/(assetlinks\.json|apple-app-site-association)$#', $path, $m)) {
    $_GET['f'] = $m[1];
    require $pub . '/well-known.php';
    return true;
}
if (preg_match('#^/([a-z\-]+)/?$#', $path, $m) && is_file("$pub/{$m[1]}.php")) {
    require "$pub/{$m[1]}.php";
    return true;
}
if (str_starts_with($path, '/app/') && !is_file($pub . $path)) {
    readfile($pub . '/app/index.html');
    return true;
}
return false;
