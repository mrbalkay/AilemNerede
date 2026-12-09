#!/usr/bin/env python3
"""Hazır sürümü App Store incelemesine gönderir ya da (ISLEM=iptal) incelemeden geri çeker.

ABONELIKLER=pro ya da pro+gold verilirse abonelik grubu sürümü ve seçilen abonelik sürümleri de
(app/magaza/abonelikler.json) aynı gönderime eklenir; zaten ekli olanlar atlanır. Abonelikler
READY_TO_SUBMIT değilse ya da Apple eklemeyi reddederse sürüm de GÖNDERİLMEZ ve elle yol yazılır.

Uygulama sürümü yalnızca gönderilebilir durumdaysa (PREPARE_FOR_SUBMISSION, reddedilmiş) ve bağlı build o sürüm için
derlenmişse (preReleaseVersion = pubspec sürümü; değilse hiçbir şey yazılmadan durulur) eklenir. Yayındaki
sürümde (ör. Gold'u sonradan tek başına göndermek) yalnızca taslaktaki abonelik öğeleri gönderilir; taslakta
hiç öğe yoksa hiçbir şey yazılmadan durulur.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc_abonelik import (SURUM_GONDERILEBILIR, AscHatasi, Asc, Durdur, KOK, build_denetle, gonderime_ekle,  # noqa: E402
                          iliski, pubspec_surumu, secilen_urunler, spec_dogrula, spec_oku, surum_durumu, uygulama_bul)


def gonder(asc, islem='gonder', abonelikler='yok', spec=None, pubspec=None, yaz=print) -> int:
    app = uygulama_bul(asc)
    surum = pubspec_surumu(pubspec or os.path.join(KOK, 'app', 'pubspec.yaml'))
    _, r = asc.istek('GET', f'/v1/apps/{app}/appStoreVersions', params={'filter[platform]': 'IOS', 'filter[versionString]': surum,
                                                                       'include': 'build'})
    ver = (r.get('data') or [None])[0]
    surum_durum = surum_durumu(ver) if ver else 'sürüm yok'
    surum_eklenir = ver is not None and surum_durum in SURUM_GONDERILEBILIR
    yaz('Sürüm', surum, surum_durum)

    # Açık (gönderilmemiş) bir inceleme gönderimi varsa onu kullan
    _, r = asc.istek('GET', '/v1/reviewSubmissions', params={'filter[app]': app, 'filter[platform]': 'IOS',
                                                             'filter[state]': 'READY_FOR_REVIEW,WAITING_FOR_REVIEW,IN_REVIEW,UNRESOLVED_ISSUES'})
    acik = r['data']
    if islem == 'iptal':
        for s in acik:
            if s['attributes'].get('state') in ('WAITING_FOR_REVIEW', 'IN_REVIEW', 'UNRESOLVED_ISSUES'):
                _, r = asc.istek('PATCH', f"/v1/reviewSubmissions/{s['id']}", {'data': {'type': 'reviewSubmissions', 'id': s['id'], 'attributes': {'canceled': True}}})
                yaz('GERİ ÇEKİLDİ:', s['id'], r['data']['attributes'].get('state'))
                return 0
        yaz('İncelemede gönderim yok.')
        return 0
    for s in acik:
        yaz('Mevcut gönderim:', s['id'], s['attributes'].get('state'))
        if s['attributes'].get('state') in ('WAITING_FOR_REVIEW', 'IN_REVIEW'):
            yaz('Zaten incelemede.')
            return 0

    if not surum_eklenir and abonelikler == 'yok':
        yaz(f'!! Sürüm {surum} gönderilebilir durumda değil ({surum_durum}) ve abonelik seçilmedi; gönderilecek bir şey yok.')
        return 1
    if surum_eklenir:
        try:
            build_denetle(asc, ver, surum)
        except Durdur as e:
            yaz(f'!! {e}\nSürüm GÖNDERİLMEDİ (hiçbir şey değiştirilmedi).')
            return 1

    secilen = []
    if abonelikler != 'yok':
        spec = spec or spec_oku()
        hatalar = spec_dogrula(spec)
        if hatalar:
            yaz('!! abonelikler.json geçersiz; gönderilmedi:\n  - ' + '\n  - '.join(hatalar))
            return 1
        secilen = secilen_urunler(spec, abonelikler)

    gonderim = next((s for s in acik if s['attributes'].get('state') == 'READY_FOR_REVIEW'), None)
    if not gonderim:
        _, r = asc.istek('POST', '/v1/reviewSubmissions', {'data': {'type': 'reviewSubmissions', 'attributes': {'platform': 'IOS'},
                                                                   'relationships': {'app': {'data': {'type': 'apps', 'id': app}}}}})
        gonderim = r['data']
    gid = gonderim['id']
    _, r = asc.istek('GET', f'/v1/reviewSubmissions/{gid}/items',
                     params={'include': 'appStoreVersion,subscriptionVersion,subscriptionGroupVersion'})
    if not surum_eklenir:
        yaz(f'Sürüm {surum} ({surum_durum}) gönderime eklenmez; yalnızca abonelikler gönderilir.')
    elif not any(iliski(o, 'appStoreVersion').get('id') == ver['id'] for o in r['data']):
        asc.istek('POST', '/v1/reviewSubmissionItems', {'data': {'type': 'reviewSubmissionItems', 'relationships': {
            'reviewSubmission': {'data': {'type': 'reviewSubmissions', 'id': gid}},
            'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': ver['id']}}}}})
    if secilen:
        yaz('Abonelikler ekleniyor:', ', '.join(u['kimlik'] for u in secilen))
        try:
            gonderime_ekle(asc, app, gid, spec, secilen, yaz=yaz)
        except Durdur as e:
            yaz(f'!! {e}\nSürüm GÖNDERİLMEDİ (taslak App Store Connect\'te duruyor).')
            return 1
    if not surum_eklenir:
        _, r = asc.istek('GET', f'/v1/reviewSubmissions/{gid}/items', params={'limit': 200})
        if not r.get('data'):
            yaz('!! Taslak gönderimde öğe yok; GÖNDERİLMEDİ.')
            return 1
    _, r = asc.istek('PATCH', f'/v1/reviewSubmissions/{gid}', {'data': {'type': 'reviewSubmissions', 'id': gid, 'attributes': {'submitted': True}}})
    yaz('GÖNDERİLDİ:', r['data']['attributes'].get('state'))
    return 0


def main() -> int:
    try:
        return gonder(Asc(), islem=os.environ.get('ISLEM', 'gonder'), abonelikler=os.environ.get('ABONELIKLER') or 'yok')
    except (AscHatasi, Durdur) as e:
        print(f'!! {e}')
        return 1


if __name__ == '__main__':
    sys.exit(main())
