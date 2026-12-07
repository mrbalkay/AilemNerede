<?php
declare(strict_types=1);

namespace AilemNerede\Core;

final class App
{
    public static function handle(Request $req): Response
    {
        // Hata iletileri ve akış metinleri istek dilinde üretilir
        Dil::istekten($req->headers['accept-language'] ?? null);
        $router = new Router();
        (require dirname(__DIR__) . '/routes.php')($router);

        try {
            $match = $router->match($req);
            if ($match === null) {
                throw HttpException::notFound(Dil::t('Uç nokta bulunamadı.', 'Endpoint not found.'));
            }
            [$handler, $needsAuth] = $match;
            if ($needsAuth) {
                Auth::authenticate($req);
            }
            return $handler($req);
        } catch (HttpException $e) {
            return new Response(array_filter([
                'error' => ['code' => $e->errorCode, 'message' => $e->getMessage()] + ($e->details ? ['details' => $e->details] : []),
            ]), $e->status);
        } catch (\Throwable $e) {
            error_log('[ailemnerede] ' . get_class($e) . ': ' . $e->getMessage() . ' @ ' . $e->getFile() . ':' . $e->getLine());
            $msg = Config::get('app.debug') ? $e->getMessage() : Dil::t('Beklenmeyen bir hata oluştu.', 'Something went wrong. Please try again.');
            return new Response(['error' => ['code' => 'server_error', 'message' => $msg]], 500);
        }
    }

    /** HTTP giriş noktası (public/api.php) */
    public static function run(): void
    {
        try {
            $req = Request::fromGlobals();
            $resp = self::handle($req);
        } catch (HttpException $e) {
            $resp = new Response(['error' => ['code' => $e->errorCode, 'message' => $e->getMessage()]], $e->status);
        }
        $resp->send();

        if (function_exists('fastcgi_finish_request')) {
            fastcgi_finish_request();
        } else {
            @ob_end_flush();
            @flush();
        }
        Deferred::run();
    }
}
