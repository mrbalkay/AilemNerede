#!/usr/bin/env python3
"""App Store Connect'te otomatik yenilenen abonelikleri kurar (App Store Connect API anahtarıyla).

Tanım: app/magaza/abonelikler.json (grup, ürünler, adlar, fiyatlar, deneme, inceleme ekran görüntüsü).

İşlemler:
  durum        salt okunur: grup, abonelikler, fiyatlar, deneme, ekran görüntüsü ve sürüm durumlarını tablo olarak basar
  koruma       incelemede (WAITING_FOR_REVIEW / IN_REVIEW) bir sürüm varsa 1 ile çıkar
  kur          eksik olanı kurar (adım 1-10); var olanı değiştirmez, var olan fiyata asla dokunmaz.
               --urunler'den bağımsız olarak tanımdaki BÜTÜN ürünleri tanım sırasıyla kurar (önce Gold, seviye 1):
               boş grupta seviyeler ardışık kalır, Pro → Gold yükseltme olarak işler
  gonder-ekle  açık inceleme gönderimine (taslağa) uygulama sürümünü (düzenlenebilir durumdaysa), abonelik grubu
               sürümünü ve --urunler ile seçilen abonelik sürümlerini ekler; GÖNDERMEZ
               (gönderim: asc-gonder.yml ya da App Store Connect)

Hepsi tekrar çalıştırılabilir: önce okur, yalnızca eksik olanı yazar.
Fiyatlar, abonelikler.json'da "onaylandi": true olmadıkça kurulmaz. Ücretsiz deneme yalnızca tanımda
"deneme" varsa kurulur (uygulama denemeyi ödeme ekranında göstermeden eklenmemeli: Apple 3.1.2).
Türkiye fiyatı Apple'ın fiyat noktalarıyla birebir eşleşmezse yuvarlanmaz, durulur.
Depo herkese açık: günlüğe anahtar ya da kişisel bilgi yazılmaz.
"""
import argparse
import hashlib
import json
import os
import re
import sys
import time
from decimal import Decimal, InvalidOperation

API = 'https://api.appstoreconnect.apple.com'
BUNDLE = 'net.balkay.ailemnerede'
KOK = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
SPEC_YOLU = os.path.join(KOK, 'app', 'magaza', 'abonelikler.json')

INCELEMEDE = ('WAITING_FOR_REVIEW', 'IN_REVIEW')
# Yeni bir inceleme gönderimine eklenebilen uygulama sürümü durumları (yayındaki/incelemedeki sürüm eklenemez)
SURUM_GONDERILEBILIR = ('PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED')
DUZENLENEBILIR = ('PREPARE_FOR_SUBMISSION', 'READY_FOR_REVIEW', 'REJECTED', 'DEVELOPER_REJECTED')
GONDERILMIS = ('WAITING_FOR_REVIEW', 'IN_REVIEW', 'PENDING_BINARY_APPROVAL', 'APPROVED')
DONEMLER = ('ONE_WEEK', 'ONE_MONTH', 'TWO_MONTHS', 'THREE_MONTHS', 'SIX_MONTHS', 'ONE_YEAR')
DENEME_SURELERI = ('THREE_DAYS', 'ONE_WEEK', 'TWO_WEEKS', 'ONE_MONTH', 'TWO_MONTHS', 'THREE_MONTHS', 'SIX_MONTHS', 'ONE_YEAR')
DILLER = ('tr', 'en-US')

# Apple (App Store Connect Yardım, "In-App Purchase information"): görünen ad 2-30 karakter,
# açıklama en çok 45 karakter, inceleme notu en çok 4000 karakter. Görünen adlarda kontrol karakteri,
# işaretleme, emoji, aksanlı harf ve özel karakter olmamalı; bu yüzden adlar yalnızca İngilizce harf,
# rakam ve birkaç noktalama içerir (açıklamalarda Türkçe harf serbest).
AD_EN_AZ, AD_EN_COK, ACIKLAMA_EN_COK, NOT_EN_COK = 2, 30, 45, 4000
AD_DESENI = re.compile(r"[A-Za-z0-9 .,&()+'-]+")

JWT_OMRU = 15 * 60  # Apple en çok 20 dakika kabul eder; 15 dakikada bir yenilenir


class Durdur(Exception):
    """Kullanıcıya açıklanan, işlemi durduran durum (ör. onaylanmamış fiyat, incelemedeki sürüm)."""


class AscHatasi(RuntimeError):
    def __init__(self, kod, yontem, yol, metin):
        self.kod = kod
        super().__init__(f'{yontem} {yol} -> {kod}: {metin[:1500]}')


# ---------------------------------------------------------------- API istemcisi

def _jwt(iat: int) -> str:
    import jwt  # pyjwt[crypto]; testler sahte anahtar üreticisi kullanır
    return jwt.encode(
        {'iss': os.environ['ASC_ISSUER_ID'], 'iat': iat, 'exp': iat + 1100, 'aud': 'appstoreconnect-v1'},
        os.environ['ASC_P8'], algorithm='ES256', headers={'kid': os.environ['ASC_KEY_ID'], 'typ': 'JWT'})


class Asc:
    """asc_hazirla.py'deki token()/istek() düzeninin yeniden kullanılabilir hali:
    JWT yenileme, sayfalama, 429/5xx'te bekleyip yeniden deneme."""

    def __init__(self, oturum=None, anahtar_uret=_jwt, bekle=time.sleep, saat=time.time, yaz=print):
        if oturum is None:
            import requests
            oturum = requests.Session()
        self.oturum = oturum
        self.anahtar_uret = anahtar_uret
        self.bekle = bekle
        self.saat = saat
        self.yaz = yaz
        self._anahtar = None
        self._anahtar_zamani = 0.0

    def token(self) -> str:
        simdi = self.saat()
        if self._anahtar is None or simdi - self._anahtar_zamani >= JWT_OMRU:
            self._anahtar = self.anahtar_uret(int(simdi))
            self._anahtar_zamani = simdi
        return self._anahtar

    def istek(self, yontem, yol, govde=None, params=None, sessiz=False):
        url = yol if yol.startswith('http') else API + yol
        for deneme in range(6):
            r = self.oturum.request(yontem, url, json=govde, params=params, timeout=60,
                                    headers={'Authorization': 'Bearer ' + self.token(), 'Content-Type': 'application/json'})
            tekrar = r.status_code == 429 or (r.status_code >= 500 and yontem == 'GET')
            if tekrar and deneme < 5:
                try:
                    sure = int((r.headers or {}).get('Retry-After') or 0)
                except ValueError:
                    sure = 0
                sure = sure or min(60, 5 * 2 ** deneme)
                self.yaz(f'  .. {r.status_code}; {sure} sn bekleniyor')
                self.bekle(sure)
                continue
            break
        self._kota(r)
        if r.status_code >= 400:
            if sessiz:
                return r.status_code, None
            raise AscHatasi(r.status_code, yontem, yol.replace(API, ''), r.text or '')
        return r.status_code, (r.json() if r.text else {})

    def _kota(self, r):
        # X-Rate-Limit: user-hour-lim:3600;user-hour-rem:3412;
        m = re.search(r'user-hour-rem:(\d+)', (r.headers or {}).get('X-Rate-Limit', ''))
        if m and int(m.group(1)) < 100:
            self.yaz(f'  .. saatlik istek hakkı azaldı ({m.group(1)}); 60 sn bekleniyor')
            self.bekle(60)

    def hepsi(self, yol, params=None):
        """Sayfalı listeyi sonuna kadar okur: (data, included)."""
        data, dahil = [], []
        url, p = yol, dict(params or {})
        while url:
            _, r = self.istek('GET', url, params=p)
            data.extend(r.get('data') or [])
            dahil.extend(r.get('included') or [])
            url, p = (r.get('links') or {}).get('next'), None
        return data, dahil

    def yukle(self, islem, veri: bytes):
        """Apple'ın verdiği yükleme adresine parça gönderir (Authorization başlığı OLMADAN)."""
        basliklar = {h['name']: h['value'] for h in islem.get('requestHeaders') or []}
        r = self.oturum.request(islem.get('method', 'PUT'), islem['url'], data=veri, headers=basliklar, timeout=120)
        if r.status_code >= 400:
            raise AscHatasi(r.status_code, 'PUT', 'yükleme adresi', r.text or '')


def iliski(oge, ad):
    return ((oge.get('relationships') or {}).get(ad) or {}).get('data') or {}


def en_yeni(surumler):
    return max(surumler, key=lambda s: s['attributes'].get('version') or 0) if surumler else None


# ---------------------------------------------------------------- tanım dosyası

def spec_oku(yol=SPEC_YOLU) -> dict:
    with open(yol, encoding='utf-8') as f:
        return json.load(f)


def _ad_hatalari(yer, ad):
    h = []
    if not isinstance(ad, str) or not (AD_EN_AZ <= len(ad) <= AD_EN_COK):
        h.append(f'{yer}: görünen ad "{ad}" {AD_EN_AZ}-{AD_EN_COK} karakter olmalı (Apple sınırı 30)')
    if isinstance(ad, str) and not AD_DESENI.fullmatch(ad):
        h.append(f'{yer}: görünen ad "{ad}" yalnızca İngilizce harf, rakam, boşluk ve . , & ( ) + \' - içerebilir '
                 '(Apple: aksanlı harf, emoji ve özel karakter yok)')
    return h


def _fiyat_gecerli(f):
    try:
        return isinstance(f, str) and Decimal(f) > 0 and re.fullmatch(r'\d+\.\d{2}', f) is not None
    except InvalidOperation:
        return False


def spec_dogrula(spec) -> list:
    h = []
    if not isinstance(spec.get('onaylandi'), bool):
        h.append('"onaylandi" true ya da false olmalı')
    grup = spec.get('grup') or {}
    if not grup.get('referans'):
        h.append('grup.referans boş')
    for dil in DILLER:
        y = (grup.get('yerellestirme') or {}).get(dil)
        if not y:
            h.append(f'grup.yerellestirme.{dil} yok')
        else:
            h += _ad_hatalari(f'grup {dil}', y.get('ad'))
    d = spec.get('deneme')
    if d is not None and (not isinstance(d, dict) or d.get('sure') not in DENEME_SURELERI or d.get('tur') != 'FREE_TRIAL'
                          or not isinstance(d.get('donem_sayisi'), int)):
        h.append('deneme: sure (ör. ONE_WEEK), tur FREE_TRIAL ve donem_sayisi (tam sayı) olmalı (deneme yoksa alanı hiç yazmayın)')
    kimlikler = set()
    for u in spec.get('urunler') or []:
        k = u.get('kimlik', '?')
        if not re.fullmatch(r'[a-z0-9_.]+', k):
            h.append(f'{k}: ürün kimliği geçersiz')
        if k in kimlikler:
            h.append(f'{k}: iki kez tanımlı')
        kimlikler.add(k)
        if u.get('paket') not in ('pro', 'gold'):
            h.append(f'{k}: paket pro ya da gold olmalı')
        if not isinstance(u.get('seviye'), int) or u['seviye'] < 1:
            h.append(f'{k}: seviye 1 ya da büyük tam sayı olmalı')
        if u.get('donem') not in DONEMLER:
            h.append(f'{k}: donem {"/".join(DONEMLER)} olmalı')
        if not u.get('referans') or len(u['referans']) > 64:
            h.append(f'{k}: referans adı boş ya da 64 karakterden uzun')
        notu = u.get('inceleme_notu') or ''
        if not notu or len(notu) > NOT_EN_COK:
            h.append(f'{k}: inceleme notu boş ya da {NOT_EN_COK} karakterden uzun ({len(notu)})')
        if not u.get('ekran_goruntusu'):
            h.append(f'{k}: ekran_goruntusu yok')
        for bolge in ('TUR', 'USD'):
            if not _fiyat_gecerli((u.get('fiyat') or {}).get(bolge)):
                h.append(f'{k}: fiyat.{bolge} "99.99" biçiminde olmalı')
        for dil in DILLER:
            y = (u.get('yerellestirme') or {}).get(dil)
            if not y:
                h.append(f'{k}: yerellestirme.{dil} yok')
                continue
            h += _ad_hatalari(f'{k} {dil}', y.get('ad'))
            a = y.get('aciklama') or ''
            if not a or len(a) > ACIKLAMA_EN_COK:
                h.append(f'{k} {dil}: açıklama boş ya da {ACIKLAMA_EN_COK} karakterden uzun ({len(a)}): "{a}"')
    if not kimlikler:
        h.append('urunler boş')
    return h


def secilen_urunler(spec, urunler):
    paketler = {'pro': ('pro',), 'pro+gold': ('pro', 'gold')}.get(urunler)
    if not paketler:
        raise Durdur(f'urunler "pro" ya da "pro+gold" olmalı, "{urunler}" değil')
    return [u for u in spec['urunler'] if u['paket'] in paketler]


# ---------------------------------------------------------------- uygulama ve inceleme koruması

def uygulama_bul(asc) -> str:
    _, r = asc.istek('GET', '/v1/apps', params={'filter[bundleId]': BUNDLE})
    if not r.get('data'):
        raise Durdur(f'{BUNDLE} App Store Connect\'te bulunamadı')
    return r['data'][0]['id']


def surum_durumu(s):
    a = s['attributes']
    return a.get('appStoreState') or a.get('appVersionState') or '?'


def inceleme_korumasi(asc, app_id):
    surumler, _ = asc.hepsi(f'/v1/apps/{app_id}/appStoreVersions', {'filter[platform]': 'IOS', 'limit': 200})
    for s in surumler:
        a = s['attributes']
        durumlar = {a.get('appStoreState'), a.get('appVersionState')}
        for d in INCELEMEDE:
            if d in durumlar:
                raise Durdur(f'Sürüm {a.get("versionString")} incelemede ({d}). İnceleme sürerken abonelik kurulmaz ve '
                             'gönderime eklenmez; inceleme bitince yeniden çalıştırın ya da sürümü önce "App Store sürümünü '
                             'geri çek" iş akışıyla geri çekin (durum işlemi her zaman çalışır).')


# ---------------------------------------------------------------- kurulum (adım 1-10)

class Kurulum:
    def __init__(self, asc, spec, app_id, secilen, kok=KOK, yaz=print):
        self.asc, self.spec, self.app_id, self.secilen, self.kok, self.yaz = asc, spec, app_id, secilen, kok, yaz
        self.yapilan, self.eksik, self.hatalar = [], [], []
        self._bolgeler = None
        # True: Apple'da UPLOAD_COMPLETE'te takılı kalan inceleme görseli silinip yeniden yüklenir
        self.ekran_yenile = False

    def adim(self, ad, fn, *args):
        self.yaz(f'\n== {ad}')
        try:
            return fn(*args)
        except (Durdur, AscHatasi) as e:
            self.yaz(f'!! {ad}: {e}')
            self.hatalar.append(f'{ad}: {e}')
        except Exception as e:  # bir adım düşerse diğerleri yine denensin
            self.yaz(f'!! {ad} beklenmeyen hata: {e!r}')
            self.hatalar.append(f'{ad}: {e!r}')
        return None

    def calistir(self):
        gid = self.adim('1. Abonelik grubu', self.grup)
        if not gid:
            return self
        gv = self.adim('2. Grup sürümü', self.grup_surumu, gid)
        if gv:
            self.adim('2. Grup yerelleştirmeleri', self.grup_yerellestirme, gv)
        for u in self.secilen:
            k = u['kimlik']
            sid = self.adim(f'3. {k}: abonelik', self.abonelik, gid, u)
            if not sid:
                continue
            sv = self.adim(f'4. {k}: sürüm', self.abonelik_surumu, sid)
            if sv:
                self.adim(f'4. {k}: yerelleştirmeler', self.abonelik_yerellestirme, sv, u)
            self.adim(f'5. {k}: satış ülkeleri', self.satis_bolgeleri, sid)
            if self.spec.get('onaylandi') is True:
                self.adim(f'6. {k}: fiyatlar', self.fiyatlar, sid, u)
                if self.spec.get('deneme'):
                    self.adim(f'7. {k}: ücretsiz deneme', self.deneme, sid, u)
            else:
                self.yaz(f'\n== 6-7. {k}: fiyat ve deneme atlandı')
                self.eksik.append(f'{k}: fiyat ve deneme kurulmadı; fiyatlar onaylanınca abonelikler.json içinde '
                                  '"onaylandi": true yapıp yeniden çalıştırın')
            self.adim(f'8. {k}: inceleme ekran görüntüsü', self.ekran_goruntusu, sid, u)
        self.adim('9. Uygulama ayarları (sunucu bildirimi, ek süre)', self.uygulama_ayarlari)
        for u in self.secilen:
            self.adim(f'10. {u["kimlik"]}: doğrulama', self.dogrula, gid, u)
        return self

    def ozet(self):
        self.yaz('\n==================== ÖZET')
        for x in self.yapilan:
            self.yaz('  YAPILDI:', x)
        for x in self.eksik:
            self.yaz('  EKSİK:  ', x)
        for x in self.hatalar:
            self.yaz('  HATA:   ', x)
        if not (self.yapilan or self.eksik or self.hatalar):
            self.yaz('  Her şey zaten kurulu.')

    # ---- 1-2: grup
    def grup(self):
        ref = self.spec['grup']['referans']
        data, _ = self.asc.hepsi(f'/v1/apps/{self.app_id}/subscriptionGroups', {'filter[referenceName]': ref, 'limit': 200})
        es = [g for g in data if g['attributes'].get('referenceName') == ref]
        if es:
            self.yaz(f'  var: {ref}')
            return es[0]['id']
        _, r = self.asc.istek('POST', '/v1/subscriptionGroups', {'data': {
            'type': 'subscriptionGroups', 'attributes': {'referenceName': ref},
            'relationships': {'app': {'data': {'type': 'apps', 'id': self.app_id}}}}})
        self.yapilan.append(f'Abonelik grubu kuruldu: {ref}')
        return r['data']['id']

    def _surum(self, liste_yolu, tur, iliski_adi, iliski_turu, sahip):
        data, _ = self.asc.hepsi(liste_yolu, {'limit': 200})
        s = en_yeni(data)
        if s:
            self.yaz(f'  var: sürüm {s["attributes"].get("version")} ({s["attributes"].get("state")})')
            return s
        _, r = self.asc.istek('POST', f'/v1/{tur}', {'data': {
            'type': tur, 'relationships': {iliski_adi: {'data': {'type': iliski_turu, 'id': sahip}}}}})
        self.yapilan.append(f'{tur}: yeni sürüm')
        return r['data']

    def grup_surumu(self, gid):
        return self._surum(f'/v1/subscriptionGroups/{gid}/versions', 'subscriptionGroupVersions', 'subscriptionGroup', 'subscriptionGroups', gid)

    def _yerellestirmeler(self, surum, liste_yolu, tur, iliski_turu, istenen, baslik):
        data, _ = self.asc.hepsi(liste_yolu, {'limit': 200})
        var = {l['attributes'].get('locale'): l['attributes'] for l in data}
        duzenlenebilir = (surum.get('attributes') or {}).get('state', 'PREPARE_FOR_SUBMISSION') in DUZENLENEBILIR
        for dil, nitelik in istenen.items():
            if dil in var:
                farkli = {k: v for k, v in nitelik.items() if var[dil].get(k) != v}
                self.yaz(f'  var: {dil}' + (f' (App Store Connect\'teki metin farklı, değiştirilmedi: {sorted(farkli)})' if farkli else ''))
                continue
            if not duzenlenebilir:
                self.eksik.append(f'{baslik} {dil}: sürüm düzenlenemez durumda, yerelleştirme eklenmedi')
                continue
            self.asc.istek('POST', f'/v2/{tur}', {'data': {
                'type': tur, 'attributes': dict(nitelik, locale=dil),
                'relationships': {'version': {'data': {'type': iliski_turu, 'id': surum['id']}}}}})
            self.yapilan.append(f'{baslik}: {dil} yerelleştirmesi eklendi')

    def grup_yerellestirme(self, gv):
        istenen = {dil: {'name': y['ad']} for dil, y in self.spec['grup']['yerellestirme'].items()}
        self._yerellestirmeler(gv, f'/v1/subscriptionGroupVersions/{gv["id"]}/localizations', 'subscriptionGroupLocalizations',
                               'subscriptionGroupVersions', istenen, 'Grup')

    # ---- 3-4: abonelik
    def _abonelik_bul(self, gid, kimlik):
        data, _ = self.asc.hepsi(f'/v1/subscriptionGroups/{gid}/subscriptions', {'filter[productId]': kimlik, 'limit': 200})
        return next((s for s in data if s['attributes'].get('productId') == kimlik), None)

    def abonelik(self, gid, u):
        s = self._abonelik_bul(gid, u['kimlik'])
        if s:
            a = s['attributes']
            self.yaz(f'  var: {u["kimlik"]} ({a.get("state")})')
            for alan, istenen in (('groupLevel', u['seviye']), ('subscriptionPeriod', u['donem'])):
                if a.get(alan) not in (None, istenen):
                    self.eksik.append(f'{u["kimlik"]}: {alan} App Store Connect\'te {a.get(alan)}, tanımda {istenen} (değiştirilmedi)')
            return s['id']
        _, r = self.asc.istek('POST', '/v1/subscriptions', {'data': {
            'type': 'subscriptions',
            'attributes': {'name': u['referans'], 'productId': u['kimlik'], 'subscriptionPeriod': u['donem'],
                           'groupLevel': u['seviye'], 'familySharable': False, 'reviewNote': u['inceleme_notu']},
            'relationships': {'group': {'data': {'type': 'subscriptionGroups', 'id': gid}}}}})
        self.yapilan.append(f'Abonelik kuruldu: {u["kimlik"]}')
        return r['data']['id']

    def abonelik_surumu(self, sid):
        return self._surum(f'/v1/subscriptions/{sid}/versions', 'subscriptionVersions', 'subscription', 'subscriptions', sid)

    def abonelik_yerellestirme(self, sv, u):
        istenen = {dil: {'name': y['ad'], 'description': y['aciklama']} for dil, y in u['yerellestirme'].items()}
        self._yerellestirmeler(sv, f'/v1/subscriptionVersions/{sv["id"]}/localizations', 'subscriptionLocalizations',
                               'subscriptionVersions', istenen, u['kimlik'])

    # ---- 5: satış ülkeleri
    def bolgeler(self):
        if self._bolgeler is None:
            data, _ = self.asc.hepsi('/v1/territories', {'limit': 200})
            self._bolgeler = [t['id'] for t in data]
        return self._bolgeler

    def _satistaki_ulkeler(self, sid):
        """Aboneliğin peşin (UPFRONT) satış kaydındaki ülkeler; kayıt yoksa None."""
        data, _ = self.asc.hepsi(f'/v1/subscriptions/{sid}/planAvailabilities', {'limit': 50})
        for a in data:
            if a['attributes'].get('planType') in (None, 'UPFRONT'):
                ulkeler, _ = self.asc.hepsi(f'/v1/subscriptionPlanAvailabilities/{a["id"]}/availableTerritories', {'limit': 200})
                return {t['id'] for t in ulkeler}
        return None

    @staticmethod
    def _sirala(bolgeler):
        """Türkiye ve ABD önce (asıl fiyatlar), sonra alfabetik."""
        return sorted(bolgeler, key=lambda b: (b not in ('TUR', 'USA'), b != 'TUR', b))

    def _ulke_ulke(self, baslik, bolgeler, yaz_fn):
        """Her ülke için ayrı yazar; bir ülkedeki hata kalanları durdurmaz, sonunda topluca bildirilir."""
        hatali = []
        for b in bolgeler:
            try:
                yaz_fn(b)
            except AscHatasi as e:
                hatali.append(f'{b} ({e.kod})')
                self.yaz(f'  !! {b}: {e}')
        if hatali:
            raise Durdur(f'{baslik}: {len(hatali)} ülkede yazılamadı: {", ".join(hatali)}')

    def satis_bolgeleri(self, sid):
        data, _ = self.asc.hepsi(f'/v1/subscriptions/{sid}/planAvailabilities', {'limit': 50})
        for a in data:
            if a['attributes'].get('planType') in (None, 'UPFRONT'):
                ulkeler, _ = self.asc.hepsi(f'/v1/subscriptionPlanAvailabilities/{a["id"]}/availableTerritories', {'limit': 200})
                self.yaz(f'  var: {len(ulkeler)} ülkede satışta')
                if not ulkeler:
                    self.eksik.append(f'{sid}: satış kaydı var ama hiçbir ülke seçili değil; App Store Connect\'te elle seçin')
                return
        bolgeler = self.bolgeler()
        self.asc.istek('POST', '/v1/subscriptionPlanAvailabilities', {'data': {
            'type': 'subscriptionPlanAvailabilities',
            'attributes': {'planType': 'UPFRONT', 'availableInNewTerritories': True},
            'relationships': {'subscription': {'data': {'type': 'subscriptions', 'id': sid}},
                              'availableTerritories': {'data': [{'type': 'territories', 'id': b} for b in bolgeler]}}}})
        self.yapilan.append(f'{sid}: {len(bolgeler)} ülkede satışa açıldı')

    # ---- 6: fiyatlar
    def _tam_nokta(self, sid, bolge, fiyat):
        # Yalnızca peşin (UPFRONT) noktalar: 12 ay taahhütlü aylık (MONTHLY) noktaları da aynı listede gelebilir
        data, _ = self.asc.hepsi(f'/v1/subscriptions/{sid}/pricePoints',
                                 {'filter[territory]': bolge, 'filter[planType]': 'UPFRONT', 'limit': 200})
        hedef = Decimal(fiyat)
        for p in data:
            try:
                if Decimal(p['attributes'].get('customerPrice') or 'NaN') == hedef:
                    return p['id']
            except InvalidOperation:
                continue
        yakin = sorted((p['attributes'].get('customerPrice') for p in data if p['attributes'].get('customerPrice')),
                       key=lambda f: abs(Decimal(f) - hedef))[:4]
        raise Durdur(f'{bolge} için tam {fiyat} fiyat noktası yok; yuvarlanmadı, hiçbir fiyat yazılmadı. '
                     f'En yakın noktalar: {", ".join(yakin) or "-"}. abonelikler.json\'daki fiyatı bunlardan birine çekin.')

    def _var_olan_fiyatlar(self, sid):
        data, dahil = self.asc.hepsi(f'/v1/subscriptions/{sid}/prices',
                                     {'include': 'territory,subscriptionPricePoint', 'filter[planType]': 'UPFRONT', 'limit': 200})
        noktalar = {i['id']: i['attributes'].get('customerPrice') for i in dahil if i.get('type') == 'subscriptionPricePoints'}
        return {iliski(p, 'territory').get('id'): noktalar.get(iliski(p, 'subscriptionPricePoint').get('id')) for p in data}

    def fiyatlar(self, sid, u):
        if self.spec.get('onaylandi') is not True:
            raise Durdur('Fiyatlar onaylanmadı: app/magaza/abonelikler.json içinde "onaylandi": true yapılmadan fiyat kurulmaz.')
        k = u['kimlik']
        # Önce bütün hedef noktalar bulunur; biri eksikse hiçbir şey yazılmaz
        usd = self._tam_nokta(sid, 'USA', u['fiyat']['USD'])
        tur = self._tam_nokta(sid, 'TUR', u['fiyat']['TUR'])
        esler, _ = self.asc.hepsi(f'/v1/subscriptionPricePoints/{usd}/equalizations',
                                  {'include': 'territory', 'filter[planType]': 'UPFRONT', 'limit': 200})
        hedef = {'USA': usd}
        for e in esler:
            b = iliski(e, 'territory').get('id')
            if b:
                hedef[b] = e['id']
        hedef['TUR'] = tur  # Türkiye USD karşılığı değil, tanımdaki TL fiyatı
        var = self._var_olan_fiyatlar(sid)
        if 'TUR' in var and var['TUR'] is not None and Decimal(var['TUR']) != Decimal(u['fiyat']['TUR']):
            self.yaz(f'  !! {k}: Türkiye fiyatı App Store Connect\'te {var["TUR"]}, tanımda {u["fiyat"]["TUR"]}; '
                     'var olan fiyat değiştirilmez (fiyat değişikliği ayrı ve elle yapılır)')
            self.eksik.append(f'{k}: Türkiye fiyatı {var["TUR"]} (tanımda {u["fiyat"]["TUR"]}); değiştirilmedi')
        # Fiyat yalnızca satışta olunan ülkeye yazılabilir (yoksa Apple UNSUPPORTED_TERRITORY verir)
        satista = self._satistaki_ulkeler(sid)
        disarida = sorted(b for b in hedef if b not in var and satista is not None and b not in satista)
        if disarida:
            self.yaz(f'  {len(disarida)} ülke satışta değil, fiyat yazılmadı: {", ".join(disarida[:20])}'
                     + (' ...' if len(disarida) > 20 else ''))
        eklenecek = self._sirala(b for b in hedef if b not in var and b not in disarida)
        self.yaz(f'  {len(var)} ülkede fiyat var, {len(eklenecek)} ülkeye eklenecek')
        yazilan = []

        def yaz(b):
            self.asc.istek('POST', '/v1/subscriptionPrices', {'data': {
                'type': 'subscriptionPrices',
                'attributes': {'startDate': None, 'planType': 'UPFRONT'},
                'relationships': {'subscription': {'data': {'type': 'subscriptions', 'id': sid}},
                                  'territory': {'data': {'type': 'territories', 'id': b}},
                                  'subscriptionPricePoint': {'data': {'type': 'subscriptionPricePoints', 'id': hedef[b]}}}}})
            yazilan.append(b)
        try:
            self._ulke_ulke(f'{k} fiyat', eklenecek, yaz)
        finally:
            if yazilan:
                self.yapilan.append(f'{k}: {len(yazilan)} ülkeye fiyat eklendi (TR {u["fiyat"]["TUR"]} TL, taban {u["fiyat"]["USD"]} USD)')

    # ---- 7: ücretsiz deneme
    def deneme(self, sid, u):
        d = self.spec['deneme']
        fiyatli = {b for b in self._var_olan_fiyatlar(sid) if b}
        data, _ = self.asc.hepsi(f'/v1/subscriptions/{sid}/introductoryOffers', {'include': 'territory', 'limit': 200})
        var = {iliski(o, 'territory').get('id') for o in data}
        eklenecek = self._sirala(fiyatli - var)
        self.yaz(f'  {len(var)} ülkede deneme var, {len(eklenecek)} ülkeye eklenecek')
        if not fiyatli:
            self.eksik.append(f'{u["kimlik"]}: fiyat olmadığı için deneme eklenmedi')
        yazilan = []

        def yaz(b):
            self.asc.istek('POST', '/v1/subscriptionIntroductoryOffers', {'data': {
                'type': 'subscriptionIntroductoryOffers',
                'attributes': {'duration': d['sure'], 'offerMode': d['tur'], 'numberOfPeriods': d['donem_sayisi']},
                'relationships': {'subscription': {'data': {'type': 'subscriptions', 'id': sid}},
                                  'territory': {'data': {'type': 'territories', 'id': b}}}}})
            yazilan.append(b)
        try:
            self._ulke_ulke(f'{u["kimlik"]} deneme', eklenecek, yaz)
        finally:
            if yazilan:
                self.yapilan.append(f'{u["kimlik"]}: {len(yazilan)} ülkeye {d["sure"]} {d["tur"]} eklendi')

    # ---- 8: inceleme ekran görüntüsü
    def ekran_goruntusu(self, sid, u):
        yol = os.path.join(self.kok, u['ekran_goruntusu'])
        with open(yol, 'rb') as f:
            veri = f.read()
        md5 = hashlib.md5(veri).hexdigest()
        _, r = self.asc.istek('GET', f'/v1/subscriptions/{sid}/appStoreReviewScreenshot', sessiz=True)
        var = (r or {}).get('data')
        if var:
            a = var['attributes']
            if (a.get('assetDeliveryState') or {}).get('state') == 'COMPLETE':
                if a.get('sourceFileChecksum') == md5:
                    self.yaz('  aynı ekran görüntüsü zaten yüklü')
                else:
                    self.yaz(f'  App Store Connect\'teki ekran görüntüsü depodakinden farklı; değiştirilmedi ({u["ekran_goruntusu"]})')
                    self.eksik.append(f'{u["kimlik"]}: inceleme ekran görüntüsü depodakinden farklı (değiştirmek için App Store Connect\'te elle)')
                return
            if (a.get('assetDeliveryState') or {}).get('state') == 'UPLOAD_COMPLETE' and not self.ekran_yenile:
                # Yüklendi, Apple hâlâ işliyor: silinmez (yoksa her çalıştırma işlemeyi baştan başlatır).
                # Saatlerce böyle kalırsa kur --ekran-yenile ile silinip yeniden yüklenir.
                self.yaz('  ekran görüntüsü yüklendi, Apple işliyor; dokunulmadı')
                self.eksik.append(f'{u["kimlik"]}: inceleme ekran görüntüsü Apple\'da işleniyor (biraz sonra durum ile bakın;'
                                  ' saatlerce böyle kalırsa kur ve ekran_yenile ile yeniden yükleyin)')
                return
            # Yarım kalmış (AWAITING_UPLOAD), başarısız (FAILED) ya da istenince takılı (UPLOAD_COMPLETE)
            # yükleme: silinip yeniden yüklenir
            if (a.get('assetDeliveryState') or {}).get('state') == 'UPLOAD_COMPLETE':
                self.yaz('  Apple\'da takılı kalan ekran görüntüsü siliniyor, yeniden yüklenecek')
            self.asc.istek('DELETE', f'/v1/subscriptionAppStoreReviewScreenshots/{var["id"]}')
        _, r = self.asc.istek('POST', '/v1/subscriptionAppStoreReviewScreenshots', {'data': {
            'type': 'subscriptionAppStoreReviewScreenshots',
            'attributes': {'fileName': os.path.basename(yol), 'fileSize': len(veri)},
            'relationships': {'subscription': {'data': {'type': 'subscriptions', 'id': sid}}}}})
        ss = r['data']
        for islem in ss['attributes'].get('uploadOperations') or []:
            bas = islem.get('offset', 0)
            self.asc.yukle(islem, veri[bas:bas + islem.get('length', len(veri))])
        self.asc.istek('PATCH', f'/v1/subscriptionAppStoreReviewScreenshots/{ss["id"]}', {'data': {
            'type': 'subscriptionAppStoreReviewScreenshots', 'id': ss['id'],
            'attributes': {'uploaded': True, 'sourceFileChecksum': md5}}})
        for _ in range(30):
            _, r = self.asc.istek('GET', f'/v1/subscriptionAppStoreReviewScreenshots/{ss["id"]}')
            durum = (r['data']['attributes'].get('assetDeliveryState') or {})
            if durum.get('state') == 'COMPLETE':
                self.yapilan.append(f'{u["kimlik"]}: inceleme ekran görüntüsü yüklendi')
                return
            if durum.get('state') == 'FAILED':
                raise Durdur(f'ekran görüntüsü işlenemedi: {json.dumps(durum.get("errors"), ensure_ascii=False)}')
            self.asc.bekle(2)
        self.eksik.append(f'{u["kimlik"]}: ekran görüntüsü yüklendi, Apple\'da işleniyor (durum ile bakın)')

    # ---- 9: uygulama düzeyi
    def uygulama_ayarlari(self):
        ayar = self.spec['uygulama']
        _, r = self.asc.istek('GET', f'/v1/apps/{self.app_id}')
        a = r['data']['attributes']
        istenen = {'subscriptionStatusUrl': ayar['bildirim_adresi'], 'subscriptionStatusUrlVersion': 'V2',
                   'subscriptionStatusUrlForSandbox': ayar['bildirim_adresi'], 'subscriptionStatusUrlVersionForSandbox': 'V2'}
        fark = {}
        for k, v in istenen.items():
            if a.get(k) == v:
                continue
            if a.get(k):
                self.eksik.append(f'Uygulama: {k} App Store Connect\'te "{a.get(k)}", tanımda "{v}" (dolu alan değiştirilmez)')
            else:
                fark[k] = v
        if fark:
            self.asc.istek('PATCH', f'/v1/apps/{self.app_id}', {'data': {'type': 'apps', 'id': self.app_id, 'attributes': fark}})
            self.yapilan.append('Uygulama: App Store sunucu bildirimi adresi (V2) yazıldı')
        else:
            self.yaz('  sunucu bildirimi adresi zaten ayarlı')
        _, r = self.asc.istek('GET', f'/v1/apps/{self.app_id}/subscriptionGracePeriod')
        g = r['data']
        fark = {k: v for k, v in ayar['ek_sure'].items() if g['attributes'].get(k) != v}
        if fark:
            self.asc.istek('PATCH', f'/v1/subscriptionGracePeriods/{g["id"]}', {'data': {
                'type': 'subscriptionGracePeriods', 'id': g['id'], 'attributes': fark}})
            self.yapilan.append(f'Uygulama: faturalama ek süresi {ayar["ek_sure"].get("duration")}')
        else:
            self.yaz('  faturalama ek süresi zaten ayarlı')

    # ---- 10: doğrulama
    def dogrula(self, gid, u):
        s = self._abonelik_bul(gid, u['kimlik'])
        if not s:
            self.eksik.append(f'{u["kimlik"]}: kurulmadı')
            return
        durum = s['attributes'].get('state')
        if durum == 'READY_TO_SUBMIT' or durum in GONDERILMIS:
            self.yaz(f'  {u["kimlik"]}: {durum}')
            return
        _, r = self.asc.istek('GET', f'/v1/subscriptions/{s["id"]}')
        ek = (r or {}).get('meta') or {}
        self.eksik.append(f'{u["kimlik"]}: durum {durum}' + (f' {json.dumps(ek, ensure_ascii=False)[:1500]}' if ek else '')
                          + ' (READY_TO_SUBMIT olmalı; App Store Connect\'te eksik alanlara bakın)')


# ---------------------------------------------------------------- durum (salt okunur)

def _tablo(satirlar, yaz):
    genislik = [max(len(str(s[i])) for s in satirlar) for i in range(len(satirlar[0]))]
    for n, s in enumerate(satirlar):
        yaz('  ' + '  '.join(str(h).ljust(genislik[i]) for i, h in enumerate(s)))
        if n == 0:
            yaz('  ' + '  '.join('-' * g for g in genislik))


def durum(asc, spec, app_id, kok=KOK, yaz=print):
    yaz('== Uygulama sürümleri (iOS)')
    surumler, _ = asc.hepsi(f'/v1/apps/{app_id}/appStoreVersions', {'filter[platform]': 'IOS', 'limit': 10})
    if surumler:
        _tablo([('Sürüm', 'Durum')] + [(s['attributes'].get('versionString'), surum_durumu(s)) for s in surumler[:5]], yaz)
    if any(surum_durumu(s) in INCELEMEDE for s in surumler):
        yaz('  !! Bir sürüm incelemede: kur ve gonder-ekle şu an reddedilir.')

    yaz('\n== Abonelik grupları')
    gruplar, _ = asc.hepsi(f'/v1/apps/{app_id}/subscriptionGroups', {'limit': 200})
    for g in gruplar:
        yaz(f'  {g["attributes"].get("referenceName")} ({g["id"]})')
    if not gruplar:
        yaz('  yok')
    ref = spec['grup']['referans']
    grup = next((g for g in gruplar if g['attributes'].get('referenceName') == ref), None)
    k = Kurulum(asc, spec, app_id, [], kok=kok, yaz=lambda *a: None)
    if grup:
        gs, _ = asc.hepsi(f'/v1/subscriptionGroups/{grup["id"]}/versions', {'limit': 200})
        gv = en_yeni(gs)
        yerel = ''
        if gv:
            ys, _ = asc.hepsi(f'/v1/subscriptionGroupVersions/{gv["id"]}/localizations', {'limit': 200})
            yerel = ','.join(sorted(y['attributes'].get('locale') for y in ys))
        yaz(f'  Grup "{ref}": sürüm {gv["attributes"].get("state") if gv else "yok"}; dil: {yerel or "yok"}')
    else:
        yaz(f'  Grup "{ref}": yok')

    yaz('\n== Abonelikler')
    satirlar = [('Ürün', 'Durum', 'Sürüm', 'Dil', 'Satış', 'Fiyat (ülke)', 'TR fiyatı', 'Deneme', 'Ekran')]
    for u in spec['urunler']:
        s = k._abonelik_bul(grup['id'], u['kimlik']) if grup else None
        if not s:
            satirlar.append((u['kimlik'], 'yok', '-', '-', '-', '-', f'(tanım {u["fiyat"]["TUR"]})', '-', '-'))
            continue
        sid = s['id']
        vs, _ = asc.hepsi(f'/v1/subscriptions/{sid}/versions', {'limit': 200})
        sv = en_yeni(vs)
        diller = '-'
        if sv:
            ys, _ = asc.hepsi(f'/v1/subscriptionVersions/{sv["id"]}/localizations', {'limit': 200})
            diller = ','.join(sorted(y['attributes'].get('locale') for y in ys)) or '-'
        sa, _ = asc.hepsi(f'/v1/subscriptions/{sid}/planAvailabilities', {'limit': 50})
        fiyatlar = k._var_olan_fiyatlar(sid)
        dn, _ = asc.hepsi(f'/v1/subscriptions/{sid}/introductoryOffers', {'include': 'territory', 'limit': 200})
        _, ek = asc.istek('GET', f'/v1/subscriptions/{sid}/appStoreReviewScreenshot', sessiz=True)
        ekran = ((((ek or {}).get('data') or {}).get('attributes') or {}).get('assetDeliveryState') or {}).get('state', 'yok')
        satirlar.append((u['kimlik'], s['attributes'].get('state'), sv['attributes'].get('state') if sv else 'yok', diller,
                         'var' if sa else 'yok', len(fiyatlar), fiyatlar.get('TUR') or f'yok (tanım {u["fiyat"]["TUR"]})',
                         len(dn), ekran))
    _tablo(satirlar, yaz)

    yaz('\n== Uygulama ayarları')
    _, r = asc.istek('GET', f'/v1/apps/{app_id}')
    a = r['data']['attributes']
    yaz(f'  Sunucu bildirimi: {a.get("subscriptionStatusUrl") or "yok"} ({a.get("subscriptionStatusUrlVersion") or "-"}); '
        f'sandbox: {a.get("subscriptionStatusUrlForSandbox") or "yok"}')
    _, r = asc.istek('GET', f'/v1/apps/{app_id}/subscriptionGracePeriod', sessiz=True)
    g = ((r or {}).get('data') or {}).get('attributes') or {}
    yaz(f'  Faturalama ek süresi: {"açık" if g.get("optIn") else "kapalı"} {g.get("duration") or ""}')
    yaz(f'\n  Fiyatlar onaylı mı (abonelikler.json "onaylandi"): {"evet" if spec.get("onaylandi") is True else "hayır"}')


# ---------------------------------------------------------------- inceleme gönderimine ekleme

ELLE_YOL = ('Elle yapın: App Store Connect > Uygulamalar > Ailem Nerede? > iOS sürüm sayfası > '
            '"Uygulama İçi Satın Alımlar ve Abonelikler" (In-App Purchases and Subscriptions) bölümünde '
            'abonelikleri seçin, sonra "İncelemeye Gönder". İlk abonelikler bir uygulama sürümüyle birlikte gönderilmelidir.')


def _grup_bul(asc, app_id, spec):
    ref = spec['grup']['referans']
    data, _ = asc.hepsi(f'/v1/apps/{app_id}/subscriptionGroups', {'filter[referenceName]': ref, 'limit': 200})
    g = next((g for g in data if g['attributes'].get('referenceName') == ref), None)
    if not g:
        raise Durdur(f'Abonelik grubu "{ref}" yok; önce kur işlemini çalıştırın.')
    return g


def gonderime_ekle(asc, app_id, gonderim_id, spec, secilen, yaz=print):
    """Gönderime abonelik grubu sürümünü ve seçilen abonelik sürümlerini ekler; var olanı atlar.
    Eklenenleri [(tür, kimlik)] olarak döndürür. Hazır olmayan abonelik varsa hiçbir şey eklemeden durur."""
    grup = _grup_bul(asc, app_id, spec)
    k = Kurulum(asc, spec, app_id, secilen, yaz=lambda *a: None)
    istenen, sorunlar = [], []

    gs, _ = asc.hepsi(f'/v1/subscriptionGroups/{grup["id"]}/versions', {'limit': 200})
    gv = en_yeni(gs)
    if gv and gv['attributes'].get('state') in DUZENLENEBILIR:
        istenen.append(('subscriptionGroupVersion', gv['id']))
    elif not gv:
        sorunlar.append('abonelik grubunun sürümü yok (kur işlemini çalıştırın)')

    for u in secilen:
        s = k._abonelik_bul(grup['id'], u['kimlik'])
        if not s:
            sorunlar.append(f'{u["kimlik"]}: kurulmamış')
            continue
        d = s['attributes'].get('state')
        if d in GONDERILMIS:
            yaz(f'  {u["kimlik"]}: {d}; eklenmedi')
            continue
        if d != 'READY_TO_SUBMIT':
            sorunlar.append(f'{u["kimlik"]}: durum {d} (READY_TO_SUBMIT olmalı)')
            continue
        vs, _ = asc.hepsi(f'/v1/subscriptions/{s["id"]}/versions', {'limit': 200})
        sv = en_yeni(vs)
        if not sv or sv['attributes'].get('state') not in DUZENLENEBILIR:
            sorunlar.append(f'{u["kimlik"]}: gönderilebilir sürümü yok ({sv["attributes"].get("state") if sv else "sürüm yok"})')
            continue
        istenen.append(('subscriptionVersion', sv['id']))
    if sorunlar:
        raise Durdur('Abonelikler gönderime eklenmedi:\n  - ' + '\n  - '.join(sorunlar))

    ogeler, _ = asc.hepsi(f'/v1/reviewSubmissions/{gonderim_id}/items',
                          {'include': 'appStoreVersion,subscriptionVersion,subscriptionGroupVersion', 'limit': 200})
    mevcut = {(tur, iliski(o, tur).get('id')) for o in ogeler for tur in ('appStoreVersion', 'subscriptionVersion', 'subscriptionGroupVersion')}
    eklenen = []
    for tur, kimlik in istenen:
        if (tur, kimlik) in mevcut:
            yaz(f'  zaten gönderimde: {tur} {kimlik}')
            continue
        try:
            asc.istek('POST', '/v1/reviewSubmissionItems', {'data': {'type': 'reviewSubmissionItems', 'relationships': {
                'reviewSubmission': {'data': {'type': 'reviewSubmissions', 'id': gonderim_id}},
                tur: {'data': {'type': tur + 's', 'id': kimlik}}}}})
        except AscHatasi as e:
            raise Durdur(f'Apple abonelikleri API ile gönderime eklemedi ({e}).\n{ELLE_YOL}') from e
        yaz(f'  eklendi: {tur} {kimlik}')
        eklenen.append((tur, kimlik))
    return eklenen


def pubspec_surumu(yol):
    with open(yol, encoding='utf-8') as f:
        return f.read().split('version:')[1].split()[0].split('+')[0]


def build_denetle(asc, ver, surum):
    """Sürüme bağlı build'in o sürüm için derlendiğini doğrular; değilse Durdur.

    Geri çekilip yeniden adlandırılan sürüm (1.2.0 → 1.2.5) eski build'ini taşır: Apple bunu ya reddeder ya da
    inceleme ekibi eski ikiliyi görür. Doğru build'i asc-hazirla bağlar (TestFlight'ta VALID olunca).
    """
    bid = iliski(ver, 'build').get('id')
    if not bid:
        raise Durdur(f'Sürüm {surum} için build bağlı değil; {surum} build\'i TestFlight\'ta işlenince (VALID) '
                     'asc-hazirla iş akışını çalıştırın.')
    _, r = asc.istek('GET', f'/v1/builds/{bid}/preReleaseVersion')
    build_surumu = ((r.get('data') or {}).get('attributes') or {}).get('version')
    if build_surumu != surum:
        raise Durdur(f'Sürüm {surum}\'e bağlı build {build_surumu or "?"} sürümü için derlenmiş (geri çekilen sürümden kalmış '
                     f'olabilir); {surum} ile gönderilemez. {surum} build\'i TestFlight\'ta işlenince (VALID) asc-hazirla '
                     'iş akışını yeniden çalıştırın; o build\'i bağlar.')
    return bid


def taslak_gonderim(asc, app_id):
    data, _ = asc.hepsi('/v1/reviewSubmissions', {'filter[app]': app_id, 'filter[platform]': 'IOS', 'filter[state]': 'READY_FOR_REVIEW'})
    if data:
        return data[0]['id']
    _, r = asc.istek('POST', '/v1/reviewSubmissions', {'data': {'type': 'reviewSubmissions', 'attributes': {'platform': 'IOS'},
                                                               'relationships': {'app': {'data': {'type': 'apps', 'id': app_id}}}}})
    return r['data']['id']


def gonder_ekle(asc, app_id, spec, secilen, pubspec, yaz=print):
    surum = pubspec_surumu(pubspec)
    vs, _ = asc.hepsi(f'/v1/apps/{app_id}/appStoreVersions', {'filter[platform]': 'IOS', 'filter[versionString]': surum, 'include': 'build'})
    ver = vs[0] if vs else None
    yeni = ver is not None and surum_durumu(ver) in SURUM_GONDERILEBILIR
    if yeni:
        build_denetle(asc, ver, surum)
    if not yeni:
        grup = _grup_bul(asc, app_id, spec)
        data, _ = asc.hepsi(f'/v1/subscriptionGroups/{grup["id"]}/subscriptions', {'limit': 200})
        if not any(s['attributes'].get('state') == 'APPROVED' for s in data):
            raise Durdur(f'Gönderilebilir {surum} sürümü yok ({surum_durumu(ver) if ver else "sürüm yok"}). '
                         'İlk abonelikler bir uygulama sürümüyle birlikte gönderilmelidir.')
    gid = taslak_gonderim(asc, app_id)
    yaz(f'Taslak gönderim: {gid}')
    if yeni:
        ogeler, _ = asc.hepsi(f'/v1/reviewSubmissions/{gid}/items', {'include': 'appStoreVersion', 'limit': 200})
        if not any(iliski(o, 'appStoreVersion').get('id') == ver['id'] for o in ogeler):
            asc.istek('POST', '/v1/reviewSubmissionItems', {'data': {'type': 'reviewSubmissionItems', 'relationships': {
                'reviewSubmission': {'data': {'type': 'reviewSubmissions', 'id': gid}},
                'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': ver['id']}}}}})
            yaz(f'  eklendi: sürüm {surum}')
    gonderime_ekle(asc, app_id, gid, spec, secilen, yaz=yaz)
    yaz('\nTaslak hazır, GÖNDERİLMEDİ. Göndermek için: Actions > App Store incelemesine gönder '
        '(ya da App Store Connect > İncelemeye Gönder).')


# ---------------------------------------------------------------- giriş

def main(argv=None, asc=None, kok=KOK, yaz=print, pubspec=None):
    p = argparse.ArgumentParser(description='App Store Connect abonelikleri')
    p.add_argument('islem', choices=['durum', 'koruma', 'kur', 'gonder-ekle'])
    p.add_argument('--urunler', default='pro', choices=['pro', 'pro+gold'])
    p.add_argument('--spec', default=SPEC_YOLU)
    p.add_argument('--ekran-yenile', action='store_true',
                   help='kur: Apple\'da işlenmeden takılı kalan (UPLOAD_COMPLETE) inceleme görsellerini yeniden yükle')
    a = p.parse_args(argv)
    spec = spec_oku(a.spec)
    hatalar = spec_dogrula(spec)
    for h in hatalar:
        yaz('!! tanım:', h)
    if hatalar and a.islem != 'durum':
        yaz('abonelikler.json geçersiz; hiçbir şey yapılmadı.')
        return 1
    try:
        asc = asc or Asc(yaz=yaz)
        app_id = uygulama_bul(asc)
        if a.islem == 'durum':
            durum(asc, spec, app_id, kok=kok, yaz=yaz)
            return 0
        inceleme_korumasi(asc, app_id)
        if a.islem == 'koruma':
            yaz('Koruma: incelemede sürüm yok.')
            return 0
        secilen = secilen_urunler(spec, a.urunler)
        if a.islem != 'kur':
            yaz('Seçilen ürünler:', ', '.join(u['kimlik'] for u in secilen))
        if a.islem == 'kur':
            # Kurulum ürün seçiminden bağımsızdır: hepsi tanım sırasıyla (Gold seviye 1 önce) kurulur;
            # seçim yalnızca hangi aboneliklerin incelemeye gönderileceğini belirler (gonder-ekle)
            yaz('Kurulacak ürünler (hepsi):', ', '.join(u['kimlik'] for u in spec['urunler']))
            k = Kurulum(asc, spec, app_id, spec['urunler'], kok=kok, yaz=yaz)
            k.ekran_yenile = a.ekran_yenile
            k.calistir()
            k.ozet()
            return 1 if k.hatalar else 0
        gonder_ekle(asc, app_id, spec, secilen, pubspec or os.path.join(kok, 'app', 'pubspec.yaml'), yaz=yaz)
        return 0
    except (Durdur, AscHatasi) as e:
        yaz(f'!! {e}')
        return 1


if __name__ == '__main__':
    sys.exit(main())
