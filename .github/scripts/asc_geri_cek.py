#!/usr/bin/env python3
"""İncelemeyi bekleyen iOS sürümünü incelemeden geri çeker ve sürüm numarasını değiştirir (ör. 1.2.0 → 1.2.5).

İşlemler (ISLEM ortam değişkeni ya da --islem):
  durum     (varsayılan) salt okunur: bekleyen sürümü, gönderimini, gönderimdeki tüm öğeleri ve yapılacakları yazar
  geri-cek  1) sürüm WAITING_FOR_REVIEW ise içinde bulunduğu inceleme gönderimini iptal eder
               (PATCH /v1/reviewSubmissions/{id} attributes.canceled = true); sürüm düzenlenebilir olana
               (DEVELOPER_REJECTED) ve gönderim kapanana kadar bekler. Sürüm reddedilmişse (REJECTED vb.) ve
               açık (UNRESOLVED_ISSUES) gönderimi kalmışsa onu da iptal eder: Apple ikinci gönderim açtırmaz;
            2) sürüm numarası istenenden farklıysa PATCH /v1/appStoreVersions/{id} versionString ile değiştirir.
            Build, metinler, abonelik tanımları ve yayındaki sürümler olduğu gibi kalır.

İptal gönderimin TAMAMINI geri çeker (sürümle birlikte gönderilmiş abonelikler, etkinlikler vb. de çıkar). Gönderimde
sürümden başka öğe varsa reddeder; bilerek yapmak için DIGER_OGELERLE_DE=true (--diger-ogelerle-de).

Tekrar çalıştırılabilir: zaten geri çekilmiş ve zaten yeniden adlandırılmış sürümde hiçbir şey yazmaz; iptal
sürerken (CANCELING) ya da iptal bitip sürüm durumu henüz güncellenmemişken (gönderim COMPLETE, sürüm hâlâ
WAITING_FOR_REVIEW) yeniden çalıştırılırsa ikinci bir iptal göndermez, yalnızca bekler.

Sürüm ya da gönderimi IN_REVIEW ise (Apple incelemeye başladıysa; iki durum ayrı güncellenir) reddeder: Apple o
durumda da geri çekmeye izin verir ama inceleme yarıda kalır ve sıra baştan başlar. Yine de istenirse
INCELEMEDEYKEN_DE=true (--incelemedeyken-de).

Hedef sürüm app/pubspec.yaml sürümüyle aynı olmalı (sonraki adımlar App Store sürümünü onunla bulur).
Yalnızca yayımlanmamış (bekleyen ya da düzenlenebilir) sürüme dokunulur; READY_FOR_SALE, PENDING_DEVELOPER_RELEASE
gibi yayındaki/onaylanmış sürümler hiçbir zaman değiştirilmez. Depo herkese açık: günlüğe anahtar yazılmaz.
"""
import argparse
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc_abonelik import KOK, Asc, AscHatasi, Durdur, iliski, pubspec_surumu, surum_durumu, uygulama_bul  # noqa: E402

INCELEMEDE = ('WAITING_FOR_REVIEW', 'IN_REVIEW')
# Sürüm numarası değiştirilebilen (yayımlanmamış, incelemede olmayan) durumlar
DUZENLENEBILIR = ('PREPARE_FOR_SUBMISSION', 'READY_FOR_REVIEW', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED',
                  'INVALID_BINARY', 'WAITING_FOR_EXPORT_COMPLIANCE')
BEKLEYEN = INCELEMEDE + DUZENLENEBILIR
# Sürümün içinde olabileceği, iptal edilebilen (ya da iptali süren) inceleme gönderimi durumları
ACIK_GONDERIM = ('WAITING_FOR_REVIEW', 'IN_REVIEW', 'UNRESOLVED_ISSUES', 'CANCELING')
# Düzenlenebilir (ör. reddedilmiş) sürümde kalmış, yeni gönderimi engelleyen açık gönderim durumları
KALAN_GONDERIM = ('UNRESOLVED_ISSUES', 'CANCELING')
# Kapanmış gönderim: iptal bitmiş, sürüm durumu henüz güncellenmemiş olabilir
KAPANAN_GONDERIM = ('COMPLETING', 'COMPLETE')
SURUM_DESENI = re.compile(r'\d+\.\d+\.\d+')

DENEME, ARALIK = 30, 10  # iptal sonrası en çok 30 × 10 sn beklenir


def _sayi(surum):
    return tuple(int(x) for x in surum.split('.'))


def _oge_tanimi(o):
    """Gönderim öğesinin türü ve kimliği (ör. "appStoreVersion VER1"); ilişkisi okunamazsa öğe kimliği."""
    for ad, deger in (o.get('relationships') or {}).items():
        d = (deger or {}).get('data')
        if isinstance(d, dict) and d.get('id'):
            return f'{ad} {d["id"]}'
    return f'öğe {o.get("id")} (türü okunamadı)'


def _gonderimi_bul(asc, app_id, ver_id, durumlar=ACIK_GONDERIM):
    """Sürümü içeren, verilen durumlardaki inceleme gönderimi ve öğeleri; yoksa (None, [])."""
    gonderimler, _ = asc.hepsi('/v1/reviewSubmissions', {'filter[app]': app_id, 'filter[platform]': 'IOS',
                                                         'filter[state]': ','.join(durumlar), 'limit': 200})
    for g in gonderimler:
        ogeler, _ = asc.hepsi(f'/v1/reviewSubmissions/{g["id"]}/items', {'include': 'appStoreVersion', 'limit': 200})
        if any(iliski(o, 'appStoreVersion').get('id') == ver_id for o in ogeler):
            return g, ogeler
    return None, []


def _gonderim_acik_mi(asc, app_id, gid):
    gonderimler, _ = asc.hepsi('/v1/reviewSubmissions', {'filter[app]': app_id, 'filter[platform]': 'IOS',
                                                         'filter[state]': ','.join(ACIK_GONDERIM), 'limit': 200})
    return any(g['id'] == gid for g in gonderimler)


def _bekle(asc, app_id, ver_id, gid, yaz, deneme=DENEME, aralik=ARALIK):
    """Sürüm düzenlenebilir olana ve (verildiyse) gönderim kapanana kadar bekler; sürüm durumunu ya da None döndürür."""
    for n in range(deneme):
        _, r = asc.istek('GET', f'/v1/appStoreVersions/{ver_id}')
        d = surum_durumu(r['data'])
        acik = gid is not None and _gonderim_acik_mi(asc, app_id, gid)
        if d in DUZENLENEBILIR and not acik:
            return d
        if n + 1 < deneme:
            yaz(f'  .. sürüm {d}' + (f', gönderim {gid} henüz kapanmadı' if acik else '') + f'; {aralik} sn bekleniyor')
            asc.bekle(aralik)
    return None


def geri_cek(asc, hedef, islem='durum', incelemedeyken_de=False, diger_ogelerle_de=False, yaz=print,
             deneme=DENEME, aralik=ARALIK) -> int:
    if islem not in ('durum', 'geri-cek'):
        yaz(f'!! islem "durum" ya da "geri-cek" olmalı, "{islem}" değil')
        return 1
    if not SURUM_DESENI.fullmatch(hedef or ''):
        yaz(f'!! Hedef sürüm "{hedef}" geçersiz; 1.2.5 biçiminde olmalı.')
        return 1
    uygula = islem == 'geri-cek'
    app = uygulama_bul(asc)
    surumler, _ = asc.hepsi(f'/v1/apps/{app}/appStoreVersions', {'filter[platform]': 'IOS', 'limit': 200})
    yaz('== iOS sürümleri')
    for s in surumler:
        yaz(f'  {s["attributes"].get("versionString")}  {surum_durumu(s)}')

    bekleyen = [s for s in surumler if surum_durumu(s) in BEKLEYEN]
    if not bekleyen:
        yaz(f'!! Bekleyen (yayımlanmamış) iOS sürümü yok; hiçbir şey yapılmadı. Yayındaki sürümlere dokunulmaz. '
            f'{hedef} için yeni bir sürüm gerekiyorsa "Mağaza (App Store Connect)" iş akışı (fastlane deliver) '
            'pubspec sürümüyle onu oluşturur.')
        return 1
    if len(bekleyen) > 1:
        yaz('!! Birden çok bekleyen sürüm var (' + ', '.join(s['attributes'].get('versionString') for s in bekleyen) +
            '); hangisinin değişeceği belirsiz, hiçbir şey yapılmadı. App Store Connect\'te kontrol edin.')
        return 1
    ver = bekleyen[0]
    vid, eski, durum = ver['id'], ver['attributes'].get('versionString'), surum_durumu(ver)

    digerleri = [s['attributes'].get('versionString') for s in surumler if s['id'] != vid
                 and SURUM_DESENI.fullmatch(s['attributes'].get('versionString') or '')]
    if hedef in digerleri:
        yaz(f'!! {hedef} adında başka bir sürüm zaten var; aynı numara iki kez kullanılamaz.')
        return 1
    en_buyuk = max(digerleri, key=_sayi, default=None)
    if en_buyuk and _sayi(hedef) <= _sayi(en_buyuk):
        yaz(f'!! Hedef sürüm {hedef}, önceki sürümden ({en_buyuk}) büyük olmalı (Apple kuralı).')
        return 1

    yaz(f'\nBekleyen sürüm: {eski} ({durum})')
    plan = []
    gonderim, ogeler = None, []
    gecikme = False  # iptal Apple'da bitmiş, sürüm durumu henüz güncellenmemiş
    if durum in INCELEMEDE:
        if durum == 'IN_REVIEW' and not incelemedeyken_de:
            yaz(f'!! Sürüm {eski} incelemede (IN_REVIEW): Apple incelemeye başladı. Apple bu durumda da geri çekmeye '
                'izin verir, ama inceleme yarıda kalır ve yeni gönderim sıranın sonuna girer. Hiçbir şey yapılmadı. '
                'Yine de geri çekmek için iş akışını incelemedeyken_de=true ile çalıştırın.')
            return 1
        gonderim, ogeler = _gonderimi_bul(asc, app, vid)
        if not gonderim:
            kapanan, _ = _gonderimi_bul(asc, app, vid, KAPANAN_GONDERIM)
            if not kapanan:
                yaz(f'!! Sürüm {eski} {durum} ama onu içeren açık inceleme gönderimi bulunamadı; hiçbir şey yapılmadı. '
                    'App Store Connect > uygulama > iOS sürümü > "Remove from Review" ile elle geri çekin, sonra yeniden çalıştırın.')
                return 1
            gecikme = True
            plan.append(f'inceleme gönderimi {kapanan["id"]} zaten kapandı ({kapanan["attributes"].get("state")}); '
                        f'sürüm durumunun ({durum}) güncellenmesi beklenecek')
    else:
        # Reddedilmiş sürümün açık (UNRESOLVED_ISSUES) gönderimi kalmış olabilir: Apple ikinci gönderim açtırmaz
        gonderim, ogeler = _gonderimi_bul(asc, app, vid, KALAN_GONDERIM)
    if gonderim:
        gid, gd = gonderim['id'], gonderim['attributes'].get('state')
        yaz(f'İnceleme gönderimi {gid} ({gd}) öğeleri:')
        for o in ogeler:
            yaz(f'  - {_oge_tanimi(o)}')
        if gd == 'IN_REVIEW' and not incelemedeyken_de:
            yaz(f'!! İnceleme gönderimi {gid} incelemede (IN_REVIEW); sürüm {durum} görünse de Apple incelemeye başlamış '
                'olabilir (iki durum ayrı güncellenir). İptal incelemeyi yarıda bırakır. Hiçbir şey yapılmadı. '
                'Yine de geri çekmek için iş akışını incelemedeyken_de=true ile çalıştırın.')
            return 1
        diger = [_oge_tanimi(o) for o in ogeler if iliski(o, 'appStoreVersion').get('id') != vid]
        if diger and gd != 'CANCELING' and not diger_ogelerle_de:
            yaz(f'!! Gönderimde sürümden başka öğeler de var ({", ".join(diger)}). İptal gönderimin TAMAMINI geri çeker; '
                'bunlar da incelemeden çıkar. Hiçbir şey yapılmadı. Bilerek yapmak için iş akışını diger_ogelerle_de=true '
                'ile çalıştırın.')
            return 1
        plan.append(f'inceleme gönderimi {gid} ({gd}) ' + ('iptali bekleniyor' if gd == 'CANCELING' else 'iptal edilecek'))
    if eski != hedef:
        plan.append(f'sürüm numarası {eski} → {hedef}')
    if not plan:
        yaz(f'Yapılacak bir şey yok: sürüm zaten {hedef} ve düzenlenebilir ({durum}).')
        return 0
    yaz('Yapılacaklar:\n  - ' + '\n  - '.join(plan))
    if not uygula:
        yaz('\nDurum kipi: yalnızca okundu, hiçbir şey değiştirilmedi. Uygulamak için islem=geri-cek.')
        return 0

    if gonderim or gecikme:
        gid = gonderim['id'] if gonderim else None
        if gonderim and gonderim['attributes'].get('state') != 'CANCELING':
            asc.istek('PATCH', f'/v1/reviewSubmissions/{gid}',
                      {'data': {'type': 'reviewSubmissions', 'id': gid, 'attributes': {'canceled': True}}})
            yaz(f'İnceleme gönderimi {gid} iptal edildi; kapanması ve sürümün düzenlenebilir olması bekleniyor.')
        yeni_durum = _bekle(asc, app, vid, gid, yaz, deneme, aralik)
        if not yeni_durum:
            yaz('!! İptal henüz tamamlanmadı ya da sürüm durumu güncellenmedi (Apple birkaç dakika, bazen daha uzun sürebilir). '
                'Birkaç dakika sonra iş akışını yeniden çalıştırın; tekrar çalıştırmak güvenlidir (ikinci iptal gönderilmez).')
            return 1
        if durum in INCELEMEDE:
            yaz(f'Sürüm {eski} incelemeden geri çekildi ({yeni_durum}).')
        else:
            yaz(f'Açık gönderim kapandı; sürüm {eski} düzenlenebilir ({yeni_durum}).')

    if eski != hedef:
        try:
            asc.istek('PATCH', f'/v1/appStoreVersions/{vid}',
                      {'data': {'type': 'appStoreVersions', 'id': vid, 'attributes': {'versionString': hedef}}})
        except AscHatasi as e:
            yaz(f'!! Sürüm numarası değiştirilemedi ({e}). Geri çekme yapıldıysa yerinde kalır; '
                f'App Store Connect\'te sürüm numarasını elle {hedef} yapabilirsiniz.')
            return 1
        yaz(f'Sürüm numarası değişti: {eski} → {hedef}')

    yaz(f'\nÖzet: iOS sürümü artık {hedef} ve düzenlenebilir; incelemeye GÖNDERİLMEDİ.')
    if iliski(ver, 'build').get('id'):
        yaz(f'Not: sürüme bağlı build {eski} için derlenmişti ve {hedef} ile gönderilemez (gonder-ekle ve gönderim bunu '
            f'denetleyip durur). {hedef} build\'i (Uygulama iş akışı, pubspec sürümü {hedef}) TestFlight\'ta işlenince '
            '"App Store Connect hazırlığı" onu bu sürüme bağlar.')
    yaz('Sonraki adımlar: docs/MAGAZA.md > "1.2.5 yayın sırası".')
    return 0


def main(argv=None, asc=None, ortam=None, yaz=print, pubspec=None) -> int:
    ortam = os.environ if ortam is None else ortam
    p = argparse.ArgumentParser(description='Bekleyen iOS sürümünü incelemeden geri çeker ve yeniden adlandırır')
    p.add_argument('--islem', default=ortam.get('ISLEM') or 'durum', choices=['durum', 'geri-cek'])
    p.add_argument('--surum', default=ortam.get('SURUM') or '')
    p.add_argument('--incelemedeyken-de', action='store_true', default=(ortam.get('INCELEMEDEYKEN_DE') or '') == 'true')
    p.add_argument('--diger-ogelerle-de', action='store_true', default=(ortam.get('DIGER_OGELERLE_DE') or '') == 'true')
    a = p.parse_args(argv or [])
    # Sonraki adımlar (hazırlık, abonelikler, gönderim) App Store sürümünü pubspec sürümüyle bulur
    beklenen = pubspec_surumu(pubspec or os.path.join(KOK, 'app', 'pubspec.yaml'))
    if a.surum != beklenen:
        yaz(f'!! surum "{a.surum}", app/pubspec.yaml sürümüyle ({beklenen}) aynı olmalı; hiçbir şey yapılmadı. '
            'Sonraki adımlar App Store sürümünü pubspec sürümüyle bulur.')
        return 1
    try:
        return geri_cek(asc or Asc(yaz=yaz), a.surum, islem=a.islem, incelemedeyken_de=a.incelemedeyken_de,
                        diger_ogelerle_de=a.diger_ogelerle_de, yaz=yaz)
    except (AscHatasi, Durdur) as e:
        yaz(f'!! {e}')
        return 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
