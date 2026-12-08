#!/usr/bin/env python3
"""Hazır sürümü App Store incelemesine gönderir ya da (ISLEM=iptal) incelemeden geri çeker."""
import os, sys, time
import jwt, requests

API = 'https://api.appstoreconnect.apple.com'
BUNDLE = 'net.balkay.ailemnerede'


def token():
    t = int(time.time())
    return jwt.encode({'iss': os.environ['ASC_ISSUER_ID'], 'iat': t, 'exp': t + 1100, 'aud': 'appstoreconnect-v1'},
                      os.environ['ASC_P8'], algorithm='ES256', headers={'kid': os.environ['ASC_KEY_ID'], 'typ': 'JWT'})


def istek(m, yol, govde=None, params=None):
    r = requests.request(m, API + yol, json=govde, params=params, timeout=60,
                         headers={'Authorization': 'Bearer ' + token(), 'Content-Type': 'application/json'})
    if r.status_code >= 400:
        print(f'!! {m} {yol} -> {r.status_code}\n{r.text[:4000]}')
        sys.exit(1)
    return r.json() if r.text else {}


app = istek('GET', '/v1/apps', params={'filter[bundleId]': BUNDLE})['data'][0]['id']
surum = open('app/pubspec.yaml').read().split('version:')[1].split()[0].split('+')[0]
ver = istek('GET', f'/v1/apps/{app}/appStoreVersions', params={'filter[platform]': 'IOS', 'filter[versionString]': surum})['data'][0]
print('Sürüm', surum, ver['attributes'].get('appStoreState'))

# Açık (gönderilmemiş) bir inceleme gönderimi varsa onu kullan
acik = istek('GET', '/v1/reviewSubmissions', params={'filter[app]': app, 'filter[platform]': 'IOS',
                                                    'filter[state]': 'READY_FOR_REVIEW,WAITING_FOR_REVIEW,IN_REVIEW,UNRESOLVED_ISSUES'})['data']
if os.environ.get('ISLEM') == 'iptal':
    for s in acik:
        if s['attributes'].get('state') in ('WAITING_FOR_REVIEW', 'IN_REVIEW', 'UNRESOLVED_ISSUES'):
            r = istek('PATCH', f"/v1/reviewSubmissions/{s['id']}", {'data': {'type': 'reviewSubmissions', 'id': s['id'], 'attributes': {'canceled': True}}})
            print('GERİ ÇEKİLDİ:', s['id'], r['data']['attributes'].get('state'))
            sys.exit(0)
    print('İncelemede gönderim yok.')
    sys.exit(0)
for s in acik:
    print('Mevcut gönderim:', s['id'], s['attributes'].get('state'))
    if s['attributes'].get('state') in ('WAITING_FOR_REVIEW', 'IN_REVIEW'):
        print('Zaten incelemede.')
        sys.exit(0)
gonderim = next((s for s in acik if s['attributes'].get('state') == 'READY_FOR_REVIEW'), None)
if not gonderim:
    gonderim = istek('POST', '/v1/reviewSubmissions', {'data': {'type': 'reviewSubmissions', 'attributes': {'platform': 'IOS'},
                                                               'relationships': {'app': {'data': {'type': 'apps', 'id': app}}}}})['data']
gid = gonderim['id']
ogeler = istek('GET', f'/v1/reviewSubmissions/{gid}/items', params={'include': 'appStoreVersion'})['data']
if not any((o.get('relationships', {}).get('appStoreVersion', {}).get('data') or {}).get('id') == ver['id'] for o in ogeler):
    istek('POST', '/v1/reviewSubmissionItems', {'data': {'type': 'reviewSubmissionItems', 'relationships': {
        'reviewSubmission': {'data': {'type': 'reviewSubmissions', 'id': gid}},
        'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': ver['id']}}}}})
r = istek('PATCH', f'/v1/reviewSubmissions/{gid}', {'data': {'type': 'reviewSubmissions', 'id': gid, 'attributes': {'submitted': True}}})
print('GÖNDERİLDİ:', r['data']['attributes'].get('state'))
