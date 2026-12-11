#!/usr/bin/env python3
"""App Store Connect'te sürümü incelemeye hazırlar (App Store Connect API anahtarıyla).

Yaptıkları (hepsi tekrar çalıştırılabilir; zaten doğru olanı değiştirmez):
  - en yeni geçerli build'i sürüme bağlar, şifreleme beyanını (yok) yazar
  - yaş derecelendirmesi sorularını yanıtlar
  - fiyatı ücretsiz yapar, tüm ülkelerde satışa açar
  - içerik hakları beyanını yazar
  - inceleme bilgisi: demo hesap, notlar; secret'lar varsa şifre ve ilgili kişi
  - Header / Search Results görsellerinin API'de olup olmadığını yoklar
  - sonucu üç başlıkta raporlar:
      ENGEL        gönderimi durdurur; iş akışı kırmızı biter (çıkış 1): sürüm yok, pubspec sürümünün işlenmiş
                   (VALID) build'i yok (geri çekilen sürümün eski build'i bağlı kalmasın), bir adım hata verdi
      EKSİK        gönderimden önce giderilmeli (ör. inceleme bilgisinde boş alan); iş akışı yeşil kalır
      HER ÇALIŞTIRMADA  API'nin yapamadığı, App Store Connect'te bir kez elle yapılan işler (App Privacy, Header
                   görselleri); her çalıştırmada görünür, engel değildir

İncelemeye GÖNDERMEZ. Depo herkese açık: günlüğe şifre ya da kişisel bilgi yazılmaz.
"""
import json
import os
import sys
import time

import jwt
import requests

API = 'https://api.appstoreconnect.apple.com'
BUNDLE = 'net.balkay.ailemnerede'
KOK = os.path.join(os.path.dirname(__file__), '..', '..')
ENGEL: list[str] = []
EKSIK: list[str] = []
HER_SEFER: list[str] = []
YAPILAN: list[str] = []


def token() -> str:
    simdi = int(time.time())
    return jwt.encode(
        {'iss': os.environ['ASC_ISSUER_ID'], 'iat': simdi, 'exp': simdi + 1100, 'aud': 'appstoreconnect-v1'},
        os.environ['ASC_P8'], algorithm='ES256', headers={'kid': os.environ['ASC_KEY_ID'], 'typ': 'JWT'})


OTURUM = requests.Session()


def istek(yontem: str, yol: str, govde=None, params=None, sessiz=False):
    url = yol if yol.startswith('http') else API + yol
    r = OTURUM.request(yontem, url, json=govde, params=params,
                       headers={'Authorization': 'Bearer ' + token(), 'Content-Type': 'application/json'}, timeout=60)
    if r.status_code >= 400:
        if sessiz:
            return r.status_code, None
        hata = r.text[:1500]
        raise RuntimeError(f'{yontem} {yol} -> {r.status_code}: {hata}')
    return r.status_code, (r.json() if r.text else {})


def oku(dosya: str) -> str:
    with open(os.path.join(KOK, dosya), encoding='utf-8') as f:
        return f.read().strip()


def adim(ad: str, fn):
    print(f'\n== {ad}')
    try:
        fn()
    except Exception as e:  # bir adım düşerse diğerleri yine denensin
        print(f'!! {ad} başarısız: {e}')
        ENGEL.append(f'{ad}: hata (günlüğe bakın)')


def rapor():
    print('\n==== YAPILDI')
    for x in YAPILAN:
        print(' +', x)
    for baslik, liste in (('ENGEL', ENGEL), ('EKSİK (gönderimden önce giderilmeli)', EKSIK),
                          ('HER ÇALIŞTIRMADA (bir kez elle yapılır, engel değil)', HER_SEFER)):
        print(f'==== {baslik}')
        for x in liste:
            print(' -', x)
    if ENGEL:
        print('\nEngel var: iş akışı başarısız sayıldı. Giderip yeniden çalıştırın (tekrar çalıştırmak güvenlidir).')
    sys.exit(1 if ENGEL else 0)


# ---------------------------------------------------------------- uygulama ve sürüm
_, r = istek('GET', '/v1/apps', params={'filter[bundleId]': BUNDLE})
APP = r['data'][0]
APP_ID = APP['id']
print('Uygulama:', APP['attributes']['name'], APP_ID)

SURUM = oku('app/pubspec.yaml').split('version:')[1].split()[0].split('+')[0]
_, r = istek('GET', f'/v1/apps/{APP_ID}/appStoreVersions',
             params={'filter[platform]': 'IOS', 'filter[versionString]': SURUM, 'include': 'build'})
if not r.get('data'):
    print(f'!! App Store Connect\'te iOS {SURUM} sürümü yok (app/pubspec.yaml sürümü). Bekleyen sürüm geri çekilip yeniden '
          'adlandırıldı mı ("App Store sürümünü geri çek", surum pubspec ile aynı)? Yeni sürüm gerekiyorsa "Mağaza (App Store '
          'Connect)" iş akışı oluşturur.')
    ENGEL.append(f'Sürüm: {SURUM} sürümü yok')
    rapor()
VER = r['data'][0]
VER_ID = VER['id']
print('Sürüm:', SURUM, VER['attributes'].get('appStoreState') or VER['attributes'].get('appVersionState'))


# ---------------------------------------------------------------- build
def build_sec():
    _, r = istek('GET', '/v1/builds', params={
        'filter[app]': APP_ID, 'filter[preReleaseVersion.version]': SURUM,
        'sort': '-uploadedDate', 'limit': 10})
    gecerli = [b for b in r['data'] if b['attributes'].get('processingState') == 'VALID' and not b['attributes'].get('expired')]
    for b in r['data'][:5]:
        a = b['attributes']
        print(f"  build {a.get('version')} {a.get('processingState')} {a.get('uploadedDate')}")
    if not gecerli:
        ENGEL.append(f'Build: {SURUM} için işlenmiş (VALID) build yok; sürüme bağlı build (varsa) değiştirilmedi ve {SURUM} ile '
                     'gönderilemez. TestFlight işlemesini bekleyip iş akışını yeniden çalıştırın')
        return
    b = gecerli[0]
    if b['attributes'].get('usesNonExemptEncryption') is None:
        istek('PATCH', f"/v1/builds/{b['id']}", {'data': {'type': 'builds', 'id': b['id'], 'attributes': {'usesNonExemptEncryption': False}}})
        YAPILAN.append(f"Build {b['attributes']['version']}: şifreleme beyanı 'yok' yazıldı")
    _, mevcut = istek('GET', f'/v1/appStoreVersions/{VER_ID}/relationships/build')
    if (mevcut.get('data') or {}).get('id') != b['id']:
        istek('PATCH', f'/v1/appStoreVersions/{VER_ID}/relationships/build', {'data': {'type': 'builds', 'id': b['id']}})
        YAPILAN.append(f"Build {b['attributes']['version']} sürüme bağlandı")
    else:
        print('  build zaten bağlı:', b['attributes']['version'])


# ---------------------------------------------------------------- yaş derecelendirmesi
# Uygulamada şiddet, cinsellik, kumar, alkol vb. yok; sınırsız web yok; reklam yok; sohbet kapalı.
# Konum yalnızca davetle katılan aile üyeleriyle paylaşılır (gerçek dünya konum paylaşımı: EVET).
YAS_HEPSI_YOK = {
    'alcoholTobaccoOrDrugUseOrReferences', 'contests', 'gamblingSimulated', 'gunsOrOtherWeapons',
    'horrorOrFearThemes', 'matureOrSuggestiveThemes', 'medicalOrTreatmentInformation',
    'profanityOrCrudeHumor', 'sexualContentGraphicAndNudity', 'sexualContentOrNudity',
    'violenceCartoonOrFantasy', 'violenceRealistic', 'violenceRealisticProlongedGraphicOrSadistic',
}
YAS_HAYIR = {
    'gambling', 'unrestrictedWebAccess', 'lootBox', 'messagingAndChat', 'userGeneratedContent',
    'advertising', 'healthOrWellnessTopics', 'parentalControls', 'ageAssurance', 'socialMedia',
    'socialMediaAgeRestricted', 'datingAndRelationships', 'datingOrRelationships',
}
YAS_EVET = {'sharedLocation', 'locationSharing', 'realWorldLocationSharing'}


def yas():
    _, r = istek('GET', f'/v1/apps/{APP_ID}/appInfos')
    duzenlenebilir = [i for i in r['data'] if i['attributes'].get('appStoreState') not in ('READY_FOR_SALE', 'REPLACED_WITH_NEW_INFO')]
    info = (duzenlenebilir or r['data'])[0]
    _, d = istek('GET', f"/v1/appInfos/{info['id']}/ageRatingDeclaration")
    dec = d['data']
    attr = dec['attributes']
    print('  mevcut alanlar:', json.dumps(attr, ensure_ascii=False, sort_keys=True))
    yeni = {}
    bilinmeyen = []
    for k, v in attr.items():
        if k in YAS_HEPSI_YOK:
            if v != 'NONE':
                yeni[k] = 'NONE'
        elif k in YAS_HAYIR:
            if v is not False:
                yeni[k] = False
        elif k in YAS_EVET:
            if v is not True:
                yeni[k] = True
        elif k in ('kidsAgeBand', 'koreaAgeRatingOverride', 'ageRatingOverride', 'ageRatingOverrideV2', 'koreaAgeRatingOverrideV2', 'developerAgeRatingInfoUrl',
                   # Kore GRAC sınıflandırma numarası: yalnızca orada derecelendirilmiş oyunlar için, isteğe bağlı
                   'gracRatingClassificationNumber'):
            continue
        elif v is None:
            bilinmeyen.append(k)
    if yeni:
        istek('PATCH', f"/v1/ageRatingDeclarations/{dec['id']}", {'data': {'type': 'ageRatingDeclarations', 'id': dec['id'], 'attributes': yeni}})
        YAPILAN.append(f'Yaş derecelendirmesi: {len(yeni)} soru yanıtlandı')
    else:
        print('  yaş soruları zaten yanıtlı')
    if bilinmeyen:
        EKSIK.append('Yaş derecelendirmesi: tanınmayan boş sorular: ' + ', '.join(sorted(bilinmeyen)))


# ---------------------------------------------------------------- fiyat ve ülkeler
def fiyat():
    kod, r = istek('GET', f'/v1/apps/{APP_ID}/appPriceSchedule', params={'include': 'manualPrices'}, sessiz=True)
    if kod == 200 and r and r.get('included'):
        print('  fiyat takvimi zaten var')
        return
    _, pp = istek('GET', f'/v1/apps/{APP_ID}/appPricePoints', params={'filter[territory]': 'USA', 'limit': 200})
    ucretsiz = next(p for p in pp['data'] if float(p['attributes'].get('customerPrice') or 0) == 0.0)
    istek('POST', '/v1/appPriceSchedules', {
        'data': {'type': 'appPriceSchedules', 'relationships': {
            'app': {'data': {'type': 'apps', 'id': APP_ID}},
            'baseTerritory': {'data': {'type': 'territories', 'id': 'USA'}},
            'manualPrices': {'data': [{'type': 'appPrices', 'id': '${ucretsiz}'}]}}},
        'included': [{'type': 'appPrices', 'id': '${ucretsiz}', 'attributes': {'startDate': None},
                      'relationships': {'appPricePoint': {'data': {'type': 'appPricePoints', 'id': ucretsiz['id']}}}}]})
    YAPILAN.append('Fiyat: ücretsiz')


def ulkeler():
    kod, r = istek('GET', f'/v1/apps/{APP_ID}/appAvailabilityV2', sessiz=True)
    if kod == 200 and r and r.get('data'):
        av_id = r['data']['id']
        _, t = istek('GET', f'/v2/appAvailabilities/{av_id}/territoryAvailabilities', params={'limit': 200})
        acik = sum(1 for x in t['data'] if x['attributes'].get('available'))
        print(f'  satış zaten ayarlı: {acik} ülke açık')
        if acik == 0:
            EKSIK.append('Ülkeler: hiçbir ülkede satışa açık değil (Pricing and Availability)')
        return
    _, ter = istek('GET', '/v1/territories', params={'limit': 200})
    kayitlar, bag = [], []
    for i, t in enumerate(ter['data']):
        lid = f'${{t{i}}}'
        bag.append({'type': 'territoryAvailabilities', 'id': lid})
        kayitlar.append({'type': 'territoryAvailabilities', 'id': lid, 'attributes': {'available': True},
                         'relationships': {'territory': {'data': {'type': 'territories', 'id': t['id']}}}})
    istek('POST', '/v2/appAvailabilities', {
        'data': {'type': 'appAvailabilities', 'attributes': {'availableInNewTerritories': True},
                 'relationships': {'app': {'data': {'type': 'apps', 'id': APP_ID}},
                                   'territoryAvailabilities': {'data': bag}}},
        'included': kayitlar})
    YAPILAN.append(f"Satış: {len(kayitlar)} ülkede açık")


# ---------------------------------------------------------------- içerik hakları
def icerik_haklari():
    # Harita döşemeleri OpenStreetMap/OpenFreeMap verisi (üçüncü taraf içerik, ODbL ile kullanım hakkı var)
    if APP['attributes'].get('contentRightsDeclaration') != 'USES_THIRD_PARTY_CONTENT':
        istek('PATCH', f'/v1/apps/{APP_ID}', {'data': {'type': 'apps', 'id': APP_ID, 'attributes': {'contentRightsDeclaration': 'USES_THIRD_PARTY_CONTENT'}}})
        YAPILAN.append('İçerik hakları: üçüncü taraf içerik (harita), haklar mevcut')


# ---------------------------------------------------------------- inceleme bilgisi
def inceleme():
    attrs = {
        'demoAccountRequired': True,
        'demoAccountName': oku('app/magaza/metadata/review_information/demo_user.txt'),
        'notes': oku('app/magaza/metadata/review_information/notes.txt')[:4000],
    }
    if os.environ.get('DEMO_REVIEW_PASSWORD'):
        attrs['demoAccountPassword'] = os.environ['DEMO_REVIEW_PASSWORD']
    for env, alan in (('REVIEW_FIRST_NAME', 'contactFirstName'), ('REVIEW_LAST_NAME', 'contactLastName'),
                      ('REVIEW_PHONE', 'contactPhone'), ('REVIEW_EMAIL', 'contactEmail')):
        if os.environ.get(env):
            attrs[alan] = os.environ[env]
    kod, r = istek('GET', f'/v1/appStoreVersions/{VER_ID}/appStoreReviewDetail', sessiz=True)
    mevcut = (r or {}).get('data') if kod == 200 else None
    if mevcut:
        istek('PATCH', f"/v1/appStoreReviewDetails/{mevcut['id']}", {'data': {'type': 'appStoreReviewDetails', 'id': mevcut['id'], 'attributes': attrs}})
        son = {**mevcut['attributes'], **attrs}
    else:
        istek('POST', '/v1/appStoreReviewDetails', {'data': {'type': 'appStoreReviewDetails', 'attributes': attrs,
                                                             'relationships': {'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': VER_ID}}}}})
        son = attrs
    YAPILAN.append('İnceleme bilgisi: demo hesap ve notlar yazıldı')
    for alan, ad in (('demoAccountPassword', 'demo şifresi'), ('contactFirstName', 'ilgili kişi adı'), ('contactLastName', 'ilgili kişi soyadı'),
                     ('contactPhone', 'ilgili kişi telefonu'), ('contactEmail', 'ilgili kişi e-postası')):
        print(f'  {ad}: {"dolu" if son.get(alan) else "BOŞ"}')
        if not son.get(alan):
            EKSIK.append(f'İnceleme bilgisi: {ad} boş')


# ---------------------------------------------------------------- görseller (Header / Search Results)
def gorsel_yokla():
    for yol in (f'/v1/apps/{APP_ID}/appAssetLibraryImages', f'/v1/appStoreVersions/{VER_ID}/placements',
                f'/v1/apps/{APP_ID}/appStoreCreativeAssets'):
        kod, _ = istek('GET', yol, sessiz=True)
        print(f'  {yol.replace(APP_ID, "<app>").replace(VER_ID, "<ver>")}: {kod}')
    HER_SEFER.append('Header / Search Results görselleri: API ile yüklenmedi (App Store Connect\'te bir kez elle)')


adim('Build', build_sec)
adim('Yaş derecelendirmesi', yas)
adim('Fiyat', fiyat)
adim('Ülkeler', ulkeler)
adim('İçerik hakları', icerik_haklari)
adim('İnceleme bilgisi', inceleme)
adim('Görsel API yoklaması', gorsel_yokla)
HER_SEFER.append('App Privacy: Apple API anahtarına kapalı, App Store Connect\'te elle doldurulur (docs/MAGAZA.md tablosu)')
rapor()
