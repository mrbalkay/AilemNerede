#!/usr/bin/env python3
"""TestFlight: bir build'i uygulamanın test gruplarına dağıtır (App Store Connect API anahtarıyla).

Uygulama iş akışı build'i TestFlight'a yalnızca YÜKLER; hiçbir gruba eklemez. İç (internal) grupta "otomatik
dağıtım" (hasAccessToAllBuilds) kapalıysa ya da test eden dış (external) gruptaysa yeni build TestFlight
uygulamasında görünmez. Bu betik:
  - build'i seçer: BUILD ortam değişkeni (ör. 215) ya da pubspec sürümünün en yeni VALID build'i
  - build'in TestFlight durumunu yazar (iç / dış: READY_FOR_BETA_TESTING, MISSING_EXPORT_COMPLIANCE ...)
  - şifreleme beyanı boşsa 'yok' yazar (boşken build test edilemez)
  - her gruba bakar: otomatik dağıtımlı iç grup zaten görür; diğerlerine build'i ekler
  - dış grup varsa ve build beta incelemesine gönderilmemişse gönderir (aynı sürümün sonraki build'leri
    genellikle hemen onaylanır)
Tekrar çalıştırılabilir; zaten doğru olanı değiştirmez. App Store sürümüne ve incelemedeki gönderime dokunmaz.
Depo herkese açık: günlüğe test eden e-postası ya da kişisel bilgi yazılmaz (yalnızca grup adı ve sayılar).
"""
import os
import re
import sys
import time

import jwt
import requests

API = 'https://api.appstoreconnect.apple.com'
BUNDLE = 'net.balkay.ailemnerede'
KOK = os.path.join(os.path.dirname(__file__), '..', '..')
OTURUM = requests.Session()


def token() -> str:
    simdi = int(time.time())
    return jwt.encode(
        {'iss': os.environ['ASC_ISSUER_ID'], 'iat': simdi, 'exp': simdi + 1100, 'aud': 'appstoreconnect-v1'},
        os.environ['ASC_P8'], algorithm='ES256', headers={'kid': os.environ['ASC_KEY_ID'], 'typ': 'JWT'})


def istek(yontem: str, yol: str, govde=None, params=None):
    url = yol if yol.startswith('http') else API + yol
    r = OTURUM.request(yontem, url, json=govde, params=params,
                       headers={'Authorization': 'Bearer ' + token(), 'Content-Type': 'application/json'}, timeout=60)
    if r.status_code >= 400:
        raise RuntimeError(f'{yontem} {yol} -> {r.status_code}: {r.text[:1200]}')
    return r.json() if r.text else {}


def hepsi(yol: str, params=None):
    veri, sonraki = [], yol
    while sonraki:
        r = istek('GET', sonraki, params=params)
        veri += r.get('data', [])
        sonraki, params = (r.get('links') or {}).get('next'), None
    return veri


def pubspec_surumu() -> str:
    with open(os.path.join(KOK, 'app', 'pubspec.yaml'), encoding='utf-8') as f:
        m = re.search(r'^version:\s*([0-9.]+)', f.read(), re.M)
    return m.group(1)


def main() -> int:
    hata = False
    app = istek('GET', '/v1/apps', params={'filter[bundleId]': BUNDLE})['data'][0]
    istenen = (os.environ.get('BUILD') or '').strip()
    params = {'filter[app]': app['id'], 'sort': '-uploadedDate', 'limit': 20, 'include': 'buildBetaDetail'}
    if istenen:
        params['filter[version]'] = istenen
    else:
        params['filter[preReleaseVersion.version]'] = pubspec_surumu()
    r = istek('GET', '/v1/builds', params=params)
    adaylar = [b for b in r['data'] if b['attributes'].get('processingState') == 'VALID' and not b['attributes'].get('expired')]
    if not adaylar:
        print(f"!! VALID build yok ({istenen or pubspec_surumu()}). TestFlight işlemesini bekleyip yeniden çalıştırın.")
        for b in r['data'][:5]:
            print(f"   build {b['attributes'].get('version')} {b['attributes'].get('processingState')}")
        return 1
    b = adaylar[0]
    no = b['attributes']['version']
    detay = {d['id']: d['attributes'] for d in r.get('included', []) if d['type'] == 'buildBetaDetails'}
    bd = detay.get(((b.get('relationships') or {}).get('buildBetaDetail') or {}).get('data', {}).get('id'), {})
    print(f"Build {no} ({b['attributes'].get('uploadedDate')})")
    print(f"  iç test durumu : {bd.get('internalBuildState')}")
    print(f"  dış test durumu: {bd.get('externalBuildState')}")

    if b['attributes'].get('usesNonExemptEncryption') is None:
        istek('PATCH', f"/v1/builds/{b['id']}",
              {'data': {'type': 'builds', 'id': b['id'], 'attributes': {'usesNonExemptEncryption': False}}})
        print("  + şifreleme beyanı 'yok' yazıldı (boşken TestFlight'ta 'Eksik uyumluluk' görünür)")

    gruplar = hepsi(f"/v1/apps/{app['id']}/betaGroups", params={'limit': 200})
    if not gruplar:
        print('!! Uygulamada hiç TestFlight grubu yok. App Store Connect > TestFlight > İç Test (Internal Testing) > + ile '
              'bir grup açıp kendinizi ekleyin, sonra bu iş akışını yeniden çalıştırın.')
        return 1
    dis_var = False
    for g in gruplar:
        a = g['attributes']
        ic = a.get('isInternalGroup')
        tum = a.get('hasAccessToAllBuilds')
        kisi = len(hepsi(f"/v1/betaGroups/{g['id']}/relationships/betaTesters", params={'limit': 200}))
        icinde = any(x['id'] == b['id'] for x in hepsi(f"/v1/betaGroups/{g['id']}/relationships/builds", params={'limit': 200}))
        tur = 'iç' if ic else 'dış'
        print(f"Grup '{a.get('name')}' ({tur}, {kisi} kişi, otomatik dağıtım: {'açık' if tum else 'kapalı'}): ", end='')
        if ic and tum:
            print('tüm build\'leri zaten görür')
            continue
        if icinde:
            print(f'build {no} zaten grupta')
        else:
            try:
                istek('POST', f"/v1/betaGroups/{g['id']}/relationships/builds", {'data': [{'type': 'builds', 'id': b['id']}]})
                print(f'+ build {no} eklendi')
            except RuntimeError as e:
                print(f'!! eklenemedi: {e}')
                hata = True
                continue
        if not ic:
            dis_var = True

    if dis_var:
        mevcut = istek('GET', '/v1/betaAppReviewSubmissions', params={'filter[build]': b['id']}).get('data', [])
        if mevcut:
            print(f"Beta incelemesi: {mevcut[0]['attributes'].get('betaReviewState')}")
        else:
            try:
                istek('POST', '/v1/betaAppReviewSubmissions',
                      {'data': {'type': 'betaAppReviewSubmissions',
                                'relationships': {'build': {'data': {'type': 'builds', 'id': b['id']}}}}})
                print(f'+ build {no} dış test için beta incelemesine gönderildi')
            except RuntimeError as e:
                print(f'!! beta incelemesine gönderilemedi: {e}')
                hata = True
    print('TestFlight uygulamasında görünmesi birkaç dakika sürebilir; listeyi aşağı çekip yenileyin.')
    return 1 if hata else 0


if __name__ == '__main__':
    sys.exit(main())
