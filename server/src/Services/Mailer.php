<?php
declare(strict_types=1);

namespace AilemNerede\Services;

use AilemNerede\Core\Config;

/** Bağımlılıksız SMTP istemcisi (STARTTLS/SSL, AUTH LOGIN). SMTP ayarı yoksa mail() kullanır. */
final class Mailer
{
    public static function send(string $to, string $subject, string $text): bool
    {
        if (Config::get('app.env') === 'test') {
            // Testlerde e-posta gönderilmez, dosyaya yazılır
            $file = sys_get_temp_dir() . '/ailemnerede-test-mail.jsonl';
            file_put_contents($file, json_encode(compact('to', 'subject', 'text')) . "\n", FILE_APPEND);
            return true;
        }

        $from = (string) Config::get('mail.from');
        $fromName = (string) Config::get('mail.from_name', 'Ailem Nerede?');
        $encSubject = '=?UTF-8?B?' . base64_encode($subject) . '?=';
        $encFrom = '=?UTF-8?B?' . base64_encode($fromName) . "?= <$from>";
        $headers = [
            "From: $encFrom",
            'MIME-Version: 1.0',
            'Content-Type: text/plain; charset=UTF-8',
            'Content-Transfer-Encoding: base64',
        ];
        $body = chunk_split(base64_encode($text));

        $host = (string) Config::get('mail.smtp_host', '');
        if ($host === '') {
            // Zarf göndereni (Return-Path) From ile aynı alan adında olsun: SPF ve DMARC hizalaması için.
            $zarf = filter_var($from, FILTER_VALIDATE_EMAIL) ? '-f' . $from : '';
            return mail($to, $encSubject, $body, implode("\r\n", $headers), $zarf);
        }

        try {
            return self::smtp($host, $from, $to, array_merge([
                "To: <$to>",
                "Subject: $encSubject",
                'Date: ' . date('r'),
                'Message-ID: <' . bin2hex(random_bytes(12)) . '@' . (parse_url((string) Config::get('app.base_url'), PHP_URL_HOST) ?: 'localhost') . '>',
            ], $headers), $body);
        } catch (\Throwable $e) {
            error_log('[ailemnerede] SMTP hatası: ' . $e->getMessage());
            return false;
        }
    }

    /** @param list<string> $headers */
    private static function smtp(string $host, string $from, string $to, array $headers, string $body): bool
    {
        $port = (int) Config::get('mail.smtp_port', 587);
        $secure = (string) Config::get('mail.smtp_secure', 'tls');
        $remote = ($secure === 'ssl' ? 'ssl://' : 'tcp://') . $host . ':' . $port;
        $fp = stream_socket_client($remote, $errno, $errstr, 10);
        if ($fp === false) {
            throw new \RuntimeException("Bağlantı kurulamadı: $errstr");
        }
        stream_set_timeout($fp, 10);

        $read = static function () use ($fp): string {
            $data = '';
            while (($line = fgets($fp, 515)) !== false) {
                $data .= $line;
                if (isset($line[3]) && $line[3] === ' ') {
                    break;
                }
            }
            return $data;
        };
        $cmd = static function (string $c, array $ok) use ($fp, $read): string {
            fwrite($fp, $c . "\r\n");
            $r = $read();
            if (!in_array((int) substr($r, 0, 3), $ok, true)) {
                throw new \RuntimeException('SMTP: ' . trim($r));
            }
            return $r;
        };

        $read();
        $ehlo = 'EHLO ' . (gethostname() ?: 'localhost');
        $cmd($ehlo, [250]);
        if ($secure === 'tls') {
            $cmd('STARTTLS', [220]);
            if (!stream_socket_enable_crypto($fp, true, STREAM_CRYPTO_METHOD_TLS_CLIENT)) {
                throw new \RuntimeException('STARTTLS başarısız');
            }
            $cmd($ehlo, [250]);
        }
        $user = (string) Config::get('mail.smtp_user', '');
        if ($user !== '') {
            $cmd('AUTH LOGIN', [334]);
            $cmd(base64_encode($user), [334]);
            $cmd(base64_encode((string) Config::get('mail.smtp_pass', '')), [235]);
        }
        $cmd("MAIL FROM:<$from>", [250]);
        $cmd("RCPT TO:<$to>", [250, 251]);
        $cmd('DATA', [354]);
        $cmd(implode("\r\n", $headers) . "\r\n\r\n" . $body . "\r\n.", [250]);
        $cmd('QUIT', [221]);
        fclose($fp);
        return true;
    }
}
