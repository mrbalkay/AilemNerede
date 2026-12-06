<?php
// Yalnızca geliştirme/test (depo yerleşimi): php -S 127.0.0.1:8080 -t public tests/dev-router.php
// Üretimde aynı ön denetleyiciyi nginx try_files veya public/.htaccess çağırır.
return require dirname(__DIR__) . '/public/index.php';
