<?php
declare(strict_types=1);

namespace AilemNerede\Core;

final class Router
{
    /** @var list<array{0:string,1:string,2:callable,3:bool}> */
    private array $routes = [];

    /** @param callable(Request):Response $handler */
    public function add(string $method, string $pattern, callable $handler, bool $auth = true): void
    {
        $regex = '#^' . preg_replace('#\{([a-z_]+)\}#', '(?P<$1>[^/]+)', $pattern) . '$#';
        $this->routes[] = [$method, $regex, $handler, $auth];
    }

    /** @return array{0:callable,1:bool}|null */
    public function match(Request $req): ?array
    {
        $pathMatched = false;
        foreach ($this->routes as [$method, $regex, $handler, $auth]) {
            if (!preg_match($regex, $req->path, $m)) {
                continue;
            }
            $pathMatched = true;
            if ($method !== $req->method) {
                continue;
            }
            foreach ($m as $k => $v) {
                if (is_string($k)) {
                    $req->params[$k] = $v;
                }
            }
            return [$handler, $auth];
        }
        if ($pathMatched) {
            throw new HttpException(405, 'method_not_allowed', Dil::t('Bu yöntem desteklenmiyor.', 'This method is not supported.'));
        }
        return null;
    }
}
