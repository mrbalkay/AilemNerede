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
use AilemNerede\Core\V;
use AilemNerede\Services\Circles;
use AilemNerede\Services\Features;
use AilemNerede\Services\Mailer;
use AilemNerede\Services\Sigorta;

/**
 * Gold ön gösterimi: sigorta teklif talebi ve "Gold çıkınca haber ver".
 * Talep yalnızca kişinin yazdığı bilgileri içerir; konum, geçmiş ya da sürüş verisi gönderilmez.
 */
final class SigortaController
{
    public static function config(Request $req): Response
    {
        return new Response(Sigorta::config());
    }

    public static function create(Request $req): Response
    {
        $uid = Auth::id();
        if (!Sigorta::available()) {
            throw HttpException::featureDisabled('insurance_requests');
        }
        $b = $req->body;
        $type = V::oneOf($b, 'type', Sigorta::TYPES);
        $phone = trim((string) V::str($b, 'phone', 7, 30));
        $digits = preg_replace('/\D/', '', $phone) ?? '';
        if (!preg_match('/^\+?[\d\s()\-]+$/', $phone) || strlen($digits) < 10 || strlen($digits) > 15) {
            throw HttpException::badRequest(Dil::t('Telefon numarasını kontrol et.', 'Please check the phone number.'), ['field' => 'phone']);
        }
        $note = V::str($b, 'note', 0, 1000, false);
        $note = $note !== null && trim($note) !== '' ? trim($note) : null;
        if (($b['consent'] ?? false) !== true) {
            throw HttpException::badRequest(Dil::t(
                'Bilgilerinin acenteye iletilmesine açık rıza vermelisin.',
                'Please give your explicit consent to sharing your details with the agency.'
            ), ['field' => 'consent']);
        }
        RateLimiter::hit('insurance:' . $uid, 5, 86400);

        $u = Auth::user();
        $lang = Dil::gecerli($u['lang'] ?? null);
        $id = Db::transaction(static function () use ($uid, $type, $phone, $note, $lang, $req): int {
            Db::insert('consents', [
                'user_id' => $uid,
                'type' => 'insurance_share',
                'version' => Sigorta::CONSENT_VERSION,
                'granted' => 1,
                'ip' => $req->ip,
            ]);
            return Db::insert('insurance_requests', [
                'user_id' => $uid, 'type' => $type, 'phone' => $phone, 'note' => $note, 'lang' => $lang,
            ]);
        });

        $tur = Sigorta::NAMES[$type][0];
        $tarih = (new \DateTimeImmutable('now', new \DateTimeZone('Europe/Istanbul')))->format('d.m.Y H:i');
        $ok = Mailer::send(
            Sigorta::agencyEmail(),
            "Ailem Nerede? sigorta teklif talebi #$id: $tur",
            "Ailem Nerede? uygulamasından yeni bir sigorta teklif talebi geldi.\n\n"
            . "Talep no: $id\nTarih: $tarih\nTür: $tur\nAd: {$u['name']}\nE-posta: {$u['email']}\nTelefon: $phone\n"
            . 'Dil: ' . ($lang === 'en' ? 'İngilizce' : 'Türkçe') . "\n"
            . ($note !== null ? "Not:\n$note\n" : '')
            . "\nKişi, bu bilgilerin teklif hazırlamak amacıyla acentenize iletilmesine uygulamada açık rıza verdi (rıza metni sürümü "
            . Sigorta::CONSENT_VERSION . ").\nBu e-postada konum, geçmiş ya da sürüş verisi yoktur.\n"
        );
        if ($ok) {
            Db::run('UPDATE insurance_requests SET emailed_at = UTC_TIMESTAMP() WHERE id = ?', [$id]);
        }
        $acente = Sigorta::agencyName();
        $turDil = Sigorta::NAMES[$type][$lang === 'en' ? 1 : 0];
        Mailer::send(
            (string) $u['email'],
            Dil::t('Sigorta teklif talebin alındı', 'Your insurance quote request was received', $lang),
            Dil::t(
                "Merhaba {$u['name']},\n\n$turDil için teklif talebini $acente acentesine ilettik. Acente seninle $phone numarasından iletişime geçecek.\n\nAcenteye yalnızca adın, e-posta adresin, telefonun, seçtiğin sigorta türü ve yazdığın not iletildi. Konumun ya da geçmişin paylaşılmadı.\n\nAilem Nerede?",
                "Hi {$u['name']},\n\nWe've passed your quote request for " . lcfirst($turDil) . " to $acente. The agency will contact you at $phone.\n\nOnly your name, email address, phone number, the insurance type you chose and your note were shared with the agency. Your location and history were not shared.\n\nAilem Nerede?",
                $lang
            )
        );
        return new Response(['id' => $id, 'agency_name' => $acente], 201);
    }

    public static function index(Request $req): Response
    {
        $rows = Db::all('SELECT id, type, status, created_at FROM insurance_requests WHERE user_id = ? ORDER BY id DESC LIMIT 50', [Auth::id()]);
        return new Response(['requests' => array_map(static fn ($r) => [
            'id' => (int) $r['id'],
            'type' => $r['type'],
            'status' => $r['status'],
            'created_at' => Circles::iso((string) $r['created_at']),
        ], $rows)]);
    }

    public static function interest(Request $req): Response
    {
        if (!(Features::all()['gold_preview']['enabled'] ?? false)) {
            throw HttpException::featureDisabled('gold_preview');
        }
        Db::run('INSERT IGNORE INTO gold_interest (user_id) VALUES (?)', [Auth::id()]);
        return new Response(['interested' => true]);
    }

    public static function removeInterest(Request $req): Response
    {
        Db::run('DELETE FROM gold_interest WHERE user_id = ?', [Auth::id()]);
        return new Response(['interested' => false]);
    }
}
