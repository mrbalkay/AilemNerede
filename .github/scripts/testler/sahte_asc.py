"""Testler için bellek içi sahte App Store Connect API'si (ağ yok).

requests.Session.request ile aynı imzayı taşır; Asc sınıfına oturum olarak verilir.
Yalnızca asc_abonelik.py, asc_gonder.py ve asc_geri_cek.py'nin kullandığı uç noktaları taklit eder.
Her istek `cagrilar` listesine (yöntem, yol, sorgu, gövde) olarak yazılır.
"""
import json
import re
from urllib.parse import parse_qsl, urlencode, urlsplit

API = 'https://api.appstoreconnect.apple.com'


class SahteYanit:
    def __init__(self, kod, govde=None, basliklar=None):
        self.status_code = kod
        self.text = json.dumps(govde) if govde is not None else ''
        self.headers = basliklar or {}

    def json(self):
        return json.loads(self.text)


def _oge(tur, kimlik, nitelikler=None, iliskiler=None):
    o = {'type': tur, 'id': kimlik, 'attributes': dict(nitelikler or {})}
    if iliskiler:
        o['relationships'] = {k: {'data': v} for k, v in iliskiler.items()}
    return o


class SahteAsc:
    def __init__(self, bolgeler=('USA', 'TUR', 'DEU', 'GBR', 'JPN'), sayfa_boyu=1000):
        self.cagrilar = []
        self.yuklemeler = []  # (url, bayt sayısı, başlıklar)
        self.sayfa_boyu = sayfa_boyu
        self.sayac = 0
        self.hata_kurali = None  # fn(yontem, yol, govde) -> SahteYanit | None
        self.app = {'id': 'APP1', 'bundleId': 'net.balkay.ailemnerede', 'name': 'Ailem Nerede?',
                    'subscriptionStatusUrl': None, 'subscriptionStatusUrlVersion': None,
                    'subscriptionStatusUrlForSandbox': None, 'subscriptionStatusUrlVersionForSandbox': None}
        self.surumler = [{'id': 'VER1', 'versionString': '1.2.0', 'appStoreState': 'PREPARE_FOR_SUBMISSION', 'build': 'B1'}]
        self.bolgeler = list(bolgeler)
        self.gruplar = {}          # id -> {referenceName}
        self.grup_surumleri = {}   # id -> {grup, state, version}
        self.grup_yerel = {}       # id -> {surum, locale, name, customAppName}
        self.abonelikler = {}      # id -> {...nitelikler, grup}
        self.ab_surumleri = {}     # id -> {abonelik, state, version}
        self.ab_yerel = {}         # id -> {surum, locale, name, description}
        self.satis = {}            # id -> {abonelik, planType, bolgeler}
        self.fiyat_noktalari = {}  # id -> {bolge, customerPrice}
        self.denklikler = {}       # nokta id -> [nokta id]
        self.fiyatlar = {}         # id -> {abonelik, bolge, nokta}
        self.denemeler = {}        # id -> {abonelik, bolge, ...}
        self.ekranlar = {}         # id -> {abonelik, ...}
        self.ek_sure = {'id': 'GRACE1', 'optIn': False, 'sandboxOptIn': False, 'duration': 'THREE_DAYS', 'renewalType': 'ALL_RENEWALS'}
        self.gonderimler = {}      # id -> {state}
        self.gonderim_ogeleri = {}  # id -> {gonderim, tur, hedef}
        # İncelemeden geri çekme Apple'da anında bitmez: gönderim CANCELING olur, sürüm birkaç sorgu sonra
        # DEVELOPER_REJECTED olur. iptal_gecikmesi: bu geçiş için gereken tek sürüm sorgusu (GET) sayısı.
        self.iptal_gecikmesi = 1
        self.iptal_bekleyen = {}   # gonderim id -> kalan sorgu
        # İptal bitip gönderim COMPLETE olduktan sonra sürüm durumunun güncellenmesi için gereken ek sürüm sorgusu
        # (Apple'da iki kaynak ayrı güncellenir); 0: aynı anda
        self.surum_gecikmesi = 0
        self.surum_bekleyen = {}   # sürüm id -> kalan sorgu
        # Build'in TestFlight sürümü (preReleaseVersion.version). Verilmeyen build, bağlı olduğu sürümün numarasını taşır.
        self.build_surumleri = {}  # build id -> '1.2.5'

    # ------------------------------------------------------------ kurulum yardımcıları
    def yeni_id(self, on):
        self.sayac += 1
        return f'{on}{self.sayac}'

    def fiyat_noktasi(self, bolge, fiyat):
        for k, v in self.fiyat_noktalari.items():
            if v['bolge'] == bolge and v['customerPrice'] == fiyat:
                return k
        k = self.yeni_id(f'PP-{bolge}-')
        self.fiyat_noktalari[k] = {'bolge': bolge, 'customerPrice': fiyat}
        return k

    def fiyat_tablosu(self, usd, tur, tur_secenekleri=None):
        """USD taban noktası, ona denk diğer ülke noktaları ve TUR seçenekleri kurar."""
        # USA: birkaç komşu nokta (yuvarlama yapılmadığını görmek için)
        for f in ('1.99', '2.99', '3.99', '4.99', '19.99', '34.99'):
            self.fiyat_noktasi('USA', f)
        taban = next(k for k, v in self.fiyat_noktalari.items() if v['bolge'] == 'USA' and v['customerPrice'] == usd)
        esler = []
        for b in self.bolgeler:
            if b == 'USA':
                continue
            if b == 'TUR':
                esler.append(self.fiyat_noktasi('TUR', '89.99'))  # denklik TUR'u da içerir; kullanılmamalı
            else:
                esler.append(self.fiyat_noktasi(b, f'{b}-{usd}'))
        self.denklikler[taban] = esler
        for f in (tur_secenekleri or ['79.99', '99.99', '129.99', '149.99', '599.99', '699.99', '899.99', '999.99']):
            self.fiyat_noktasi('TUR', f)

    # ------------------------------------------------------------ istek
    def request(self, yontem, url, params=None, json=None, data=None, headers=None, timeout=None):
        p = urlsplit(url)
        sorgu = dict(parse_qsl(p.query))
        sorgu.update({k: str(v) for k, v in (params or {}).items()})
        if p.netloc != urlsplit(API).netloc:
            self.yuklemeler.append((url, len(data or b''), dict(headers or {})))
            return SahteYanit(200)
        self.cagrilar.append((yontem, p.path, sorgu, json))
        if self.hata_kurali:
            y = self.hata_kurali(yontem, p.path, json)
            if y is not None:
                return y
        try:
            return self._yonlendir(yontem, p.path, sorgu, json or {})
        except KeyError as e:
            return SahteYanit(404, {'errors': [{'detail': f'yok: {e}'}]})

    def yollar(self, yontem=None):
        return [(m, y) for m, y, _, _ in self.cagrilar if yontem is None or m == yontem]

    def postlar(self, yol):
        return [g for m, y, _, g in self.cagrilar if m == 'POST' and y == yol]

    def _liste(self, yol, sorgu, ogeler, dahil=None):
        bas = int(sorgu.get('sayfa', 0))
        parca = ogeler[bas:bas + self.sayfa_boyu]
        govde = {'data': parca, 'links': {}}
        if bas + self.sayfa_boyu < len(ogeler):
            s = {k: v for k, v in sorgu.items() if k != 'sayfa'}
            s['sayfa'] = bas + self.sayfa_boyu
            govde['links']['next'] = API + yol + '?' + urlencode(s)
        if dahil:
            govde['included'] = dahil
        return SahteYanit(200, govde)

    def _surum_ogesi(self, s):
        return _oge('appStoreVersions', s['id'], {'versionString': s['versionString'], 'appStoreState': s['appStoreState'],
                                                  'appVersionState': s['appStoreState']},
                    {'build': {'type': 'builds', 'id': s['build']} if s.get('build') else None})

    def _iptali_ilerlet(self):
        for vid in list(self.surum_bekleyen):
            self.surum_bekleyen[vid] -= 1
            if self.surum_bekleyen[vid] <= 0:
                del self.surum_bekleyen[vid]
                for s in self.surumler:
                    if s['id'] == vid:
                        s['appStoreState'] = 'DEVELOPER_REJECTED'
        for gid in list(self.iptal_bekleyen):
            self.iptal_bekleyen[gid] -= 1
            if self.iptal_bekleyen[gid] > 0:
                continue
            del self.iptal_bekleyen[gid]
            self.gonderimler[gid]['state'] = 'COMPLETE'
            for o in self.gonderim_ogeleri.values():
                if o['gonderim'] == gid and o['tur'] == 'appStoreVersion':
                    if self.surum_gecikmesi:
                        self.surum_bekleyen[o['hedef']] = self.surum_gecikmesi
                        continue
                    for s in self.surumler:
                        if s['id'] == o['hedef']:
                            s['appStoreState'] = 'DEVELOPER_REJECTED'

    def _rel(self, govde, ad):
        return govde['data']['relationships'][ad]['data']

    def _yonlendir(self, m, yol, q, g):
        A = self
        def es(desen):
            return re.fullmatch(desen, yol)

        # ---- uygulama ve sürümler
        if m == 'GET' and yol == '/v1/apps':
            return SahteYanit(200, {'data': [_oge('apps', 'APP1', A.app)] if q.get('filter[bundleId]') == A.app['bundleId'] else []})
        if es(r'/v1/apps/APP1') and m == 'GET':
            return SahteYanit(200, {'data': _oge('apps', 'APP1', A.app)})
        if es(r'/v1/apps/APP1') and m == 'PATCH':
            A.app.update(g['data']['attributes'])
            return SahteYanit(200, {'data': _oge('apps', 'APP1', A.app)})
        if es(r'/v1/apps/APP1/appStoreVersions'):
            ogeler = [A._surum_ogesi(s) for s in A.surumler
                      if not q.get('filter[versionString]') or q['filter[versionString]'] == s['versionString']]
            return A._liste(yol, q, ogeler)
        r = es(r'/v1/appStoreVersions/(\w+)')
        if r and m == 'GET':
            A._iptali_ilerlet()
            return SahteYanit(200, {'data': A._surum_ogesi(next(s for s in A.surumler if s['id'] == r[1]))})
        if r and m == 'PATCH':
            s = next(s for s in A.surumler if s['id'] == r[1])
            at = g['data']['attributes']
            # Apple: yalnızca düzenlenebilir sürümün adı değişir; aynı adda ikinci sürüm olamaz
            if s['appStoreState'] not in ('PREPARE_FOR_SUBMISSION', 'READY_FOR_REVIEW', 'DEVELOPER_REJECTED', 'REJECTED',
                                          'METADATA_REJECTED', 'INVALID_BINARY'):
                return SahteYanit(409, {'errors': [{'code': 'ENTITY_ERROR.ATTRIBUTE.INVALID', 'detail': s['appStoreState']}]})
            if any(o['versionString'] == at.get('versionString') and o['id'] != s['id'] for o in A.surumler):
                return SahteYanit(409, {'errors': [{'code': 'ENTITY_ERROR.ATTRIBUTE.INVALID.DUPLICATE'}]})
            s.update({k: v for k, v in at.items() if k == 'versionString'})
            return SahteYanit(200, {'data': A._surum_ogesi(s)})
        r = es(r'/v1/builds/(\w+)/preReleaseVersion')
        if r and m == 'GET':
            surum = A.build_surumleri.get(r[1]) or next(s['versionString'] for s in A.surumler if s.get('build') == r[1])
            return SahteYanit(200, {'data': _oge('preReleaseVersions', 'PRV-' + r[1], {'version': surum, 'platform': 'IOS'})})
        if es(r'/v1/territories'):
            return A._liste(yol, q, [_oge('territories', b, {'currency': 'X'}) for b in A.bolgeler])

        # ---- grup
        if es(r'/v1/apps/APP1/subscriptionGroups'):
            ad = q.get('filter[referenceName]')
            return A._liste(yol, q, [_oge('subscriptionGroups', k, v) for k, v in A.gruplar.items()
                                    if not ad or v['referenceName'] == ad])
        if m == 'POST' and yol == '/v1/subscriptionGroups':
            k = A.yeni_id('GRP')
            A.gruplar[k] = {'referenceName': g['data']['attributes']['referenceName']}
            return SahteYanit(201, {'data': _oge('subscriptionGroups', k, A.gruplar[k])})
        r = es(r'/v1/subscriptionGroups/(\w+)/versions')
        if r:
            ogeler = [_oge('subscriptionGroupVersions', k, {'state': v['state'], 'version': v['version']})
                      for k, v in A.grup_surumleri.items() if v['grup'] == r[1]
                      and (not q.get('filter[state]') or v['state'] in q['filter[state]'].split(','))]
            return A._liste(yol, q, ogeler)
        if m == 'POST' and yol == '/v1/subscriptionGroupVersions':
            k = A.yeni_id('GV')
            grup = A._rel(g, 'subscriptionGroup')['id']
            A.grup_surumleri[k] = {'grup': grup, 'state': 'PREPARE_FOR_SUBMISSION',
                                   'version': 1 + sum(1 for v in A.grup_surumleri.values() if v['grup'] == grup)}
            return SahteYanit(201, {'data': _oge('subscriptionGroupVersions', k, {'state': 'PREPARE_FOR_SUBMISSION'})})
        r = es(r'/v1/subscriptionGroupVersions/(\w+)/localizations')
        if r:
            return A._liste(yol, q, [_oge('subscriptionGroupLocalizations', k, v) for k, v in A.grup_yerel.items() if v['surum'] == r[1]])
        if m == 'POST' and yol == '/v2/subscriptionGroupLocalizations':
            k = A.yeni_id('GL')
            A.grup_yerel[k] = dict(g['data']['attributes'], surum=A._rel(g, 'version')['id'])
            return SahteYanit(201, {'data': _oge('subscriptionGroupLocalizations', k, A.grup_yerel[k])})

        # ---- abonelikler
        r = es(r'/v1/subscriptionGroups/(\w+)/subscriptions')
        if r:
            return A._liste(yol, q, [_oge('subscriptions', k, {x: y for x, y in v.items() if x != 'grup'})
                                    for k, v in A.abonelikler.items() if v['grup'] == r[1]])
        if m == 'POST' and yol == '/v1/subscriptions':
            k = A.yeni_id('SUB')
            A.abonelikler[k] = dict(g['data']['attributes'], grup=A._rel(g, 'group')['id'], state='MISSING_METADATA')
            return SahteYanit(201, {'data': _oge('subscriptions', k, A.abonelikler[k])})
        r = es(r'/v1/subscriptions/(\w+)')
        if r and m == 'GET':
            v = A.abonelikler[r[1]]
            return SahteYanit(200, {'data': _oge('subscriptions', r[1], {x: y for x, y in v.items() if x != 'grup'})})
        r = es(r'/v1/subscriptions/(\w+)/versions')
        if r:
            return A._liste(yol, q, [_oge('subscriptionVersions', k, {'state': v['state'], 'version': v['version']})
                                    for k, v in A.ab_surumleri.items() if v['abonelik'] == r[1]])
        if m == 'POST' and yol == '/v1/subscriptionVersions':
            k = A.yeni_id('SV')
            ab = A._rel(g, 'subscription')['id']
            A.ab_surumleri[k] = {'abonelik': ab, 'state': 'PREPARE_FOR_SUBMISSION',
                                 'version': 1 + sum(1 for v in A.ab_surumleri.values() if v['abonelik'] == ab)}
            return SahteYanit(201, {'data': _oge('subscriptionVersions', k, {'state': 'PREPARE_FOR_SUBMISSION'})})
        r = es(r'/v1/subscriptionVersions/(\w+)/localizations')
        if r:
            return A._liste(yol, q, [_oge('subscriptionLocalizations', k, v) for k, v in A.ab_yerel.items() if v['surum'] == r[1]])
        if m == 'POST' and yol == '/v2/subscriptionLocalizations':
            k = A.yeni_id('SL')
            A.ab_yerel[k] = dict(g['data']['attributes'], surum=A._rel(g, 'version')['id'])
            return SahteYanit(201, {'data': _oge('subscriptionLocalizations', k, A.ab_yerel[k])})

        # ---- satış bölgeleri
        r = es(r'/v1/subscriptions/(\w+)/planAvailabilities')
        if r:
            return A._liste(yol, q, [_oge('subscriptionPlanAvailabilities', k, {'planType': v['planType']})
                                    for k, v in A.satis.items() if v['abonelik'] == r[1]])
        r = es(r'/v1/subscriptionPlanAvailabilities/(\w+)/availableTerritories')
        if r:
            return A._liste(yol, q, [_oge('territories', b) for b in A.satis[r[1]]['bolgeler']])
        if m == 'POST' and yol == '/v1/subscriptionPlanAvailabilities':
            k = A.yeni_id('AV')
            A.satis[k] = {'abonelik': A._rel(g, 'subscription')['id'], 'planType': g['data']['attributes']['planType'],
                          'bolgeler': [t['id'] for t in A._rel(g, 'availableTerritories')]}
            return SahteYanit(201, {'data': _oge('subscriptionPlanAvailabilities', k)})

        # ---- fiyatlar
        r = es(r'/v1/subscriptions/(\w+)/pricePoints')
        if r:
            b = q.get('filter[territory]')
            return A._liste(yol, q, [_oge('subscriptionPricePoints', k, {'customerPrice': v['customerPrice']},
                                          {'territory': {'type': 'territories', 'id': v['bolge']}})
                                     for k, v in A.fiyat_noktalari.items() if v['bolge'] == b])
        r = es(r'/v1/subscriptionPricePoints/([\w.-]+)/equalizations')
        if r:
            return A._liste(yol, q, [_oge('subscriptionPricePoints', k, {'customerPrice': A.fiyat_noktalari[k]['customerPrice']},
                                          {'territory': {'type': 'territories', 'id': A.fiyat_noktalari[k]['bolge']}})
                                     for k in A.denklikler.get(r[1], [])])
        r = es(r'/v1/subscriptions/(\w+)/prices')
        if r:
            ogeler, dahil = [], []
            for k, v in A.fiyatlar.items():
                if v['abonelik'] != r[1]:
                    continue
                ogeler.append(_oge('subscriptionPrices', k, {'planType': 'UPFRONT'},
                                   {'territory': {'type': 'territories', 'id': v['bolge']},
                                    'subscriptionPricePoint': {'type': 'subscriptionPricePoints', 'id': v['nokta']}}))
                dahil.append(_oge('subscriptionPricePoints', v['nokta'], {'customerPrice': A.fiyat_noktalari[v['nokta']]['customerPrice']}))
            return A._liste(yol, q, ogeler, dahil)
        if m == 'POST' and yol == '/v1/subscriptionPrices':
            nokta = A._rel(g, 'subscriptionPricePoint')['id']
            ab, bolge = A._rel(g, 'subscription')['id'], A.fiyat_noktalari[nokta]['bolge']
            satis = [v for v in A.satis.values() if v['abonelik'] == ab]
            # Apple: satışta olmayan ülkeye fiyat yazılamaz
            if satis and not any(bolge in v['bolgeler'] for v in satis):
                return SahteYanit(409, {'errors': [{'code': 'ENTITY_ERROR.UNSUPPORTED_TERRITORY', 'detail': bolge}]})
            k = A.yeni_id('PR')
            A.fiyatlar[k] = {'abonelik': A._rel(g, 'subscription')['id'], 'nokta': nokta,
                             'bolge': A.fiyat_noktalari[nokta]['bolge']}
            return SahteYanit(201, {'data': _oge('subscriptionPrices', k)})

        # ---- deneme
        r = es(r'/v1/subscriptions/(\w+)/introductoryOffers')
        if r:
            return A._liste(yol, q, [_oge('subscriptionIntroductoryOffers', k, {'duration': v['duration']},
                                          {'territory': {'type': 'territories', 'id': v['bolge']}})
                                     for k, v in A.denemeler.items() if v['abonelik'] == r[1]])
        if m == 'POST' and yol == '/v1/subscriptionIntroductoryOffers':
            k = A.yeni_id('IO')
            A.denemeler[k] = dict(g['data']['attributes'], abonelik=A._rel(g, 'subscription')['id'], bolge=A._rel(g, 'territory')['id'])
            return SahteYanit(201, {'data': _oge('subscriptionIntroductoryOffers', k)})

        # ---- inceleme ekran görüntüsü
        r = es(r'/v1/subscriptions/(\w+)/appStoreReviewScreenshot')
        if r:
            k = next((k for k, v in A.ekranlar.items() if v['abonelik'] == r[1]), None)
            if not k:
                return SahteYanit(200, {'data': None})
            return SahteYanit(200, {'data': A._ekran_ogesi(k)})
        if m == 'POST' and yol == '/v1/subscriptionAppStoreReviewScreenshots':
            k = A.yeni_id('SS')
            at = g['data']['attributes']
            A.ekranlar[k] = {'abonelik': A._rel(g, 'subscription')['id'], 'fileName': at['fileName'], 'fileSize': at['fileSize'],
                             'durum': 'AWAITING_UPLOAD', 'sourceFileChecksum': None}
            return SahteYanit(201, {'data': A._ekran_ogesi(k)})
        r = es(r'/v1/subscriptionAppStoreReviewScreenshots/(\w+)')
        if r and m == 'PATCH':
            at = g['data']['attributes']
            A.ekranlar[r[1]]['sourceFileChecksum'] = at.get('sourceFileChecksum')
            if at.get('uploaded'):
                A.ekranlar[r[1]]['durum'] = 'COMPLETE'
            return SahteYanit(200, {'data': A._ekran_ogesi(r[1])})
        if r and m == 'GET':
            return SahteYanit(200, {'data': A._ekran_ogesi(r[1])})
        if r and m == 'DELETE':
            del A.ekranlar[r[1]]
            return SahteYanit(204)

        # ---- uygulama düzeyi
        if es(r'/v1/apps/APP1/subscriptionGracePeriod'):
            return SahteYanit(200, {'data': _oge('subscriptionGracePeriods', A.ek_sure['id'], {k: v for k, v in A.ek_sure.items() if k != 'id'})})
        r = es(r'/v1/subscriptionGracePeriods/(\w+)')
        if r and m == 'PATCH':
            A.ek_sure.update(g['data']['attributes'])
            return SahteYanit(200, {'data': _oge('subscriptionGracePeriods', r[1])})

        # ---- inceleme gönderimi
        if m == 'GET' and yol == '/v1/reviewSubmissions':
            durumlar = q.get('filter[state]', '').split(',')
            return A._liste(yol, q, [_oge('reviewSubmissions', k, {'state': v['state']}) for k, v in A.gonderimler.items()
                                    if not q.get('filter[state]') or v['state'] in durumlar])
        if m == 'POST' and yol == '/v1/reviewSubmissions':
            k = A.yeni_id('RS')
            A.gonderimler[k] = {'state': 'READY_FOR_REVIEW'}
            return SahteYanit(201, {'data': _oge('reviewSubmissions', k, {'state': 'READY_FOR_REVIEW'})})
        r = es(r'/v1/reviewSubmissions/(\w+)/items')
        if r:
            return A._liste(yol, q, [_oge('reviewSubmissionItems', k, {'state': 'READY_FOR_REVIEW'}, {v['tur']: {'type': v['tur'] + 's', 'id': v['hedef']}})
                                    for k, v in A.gonderim_ogeleri.items() if v['gonderim'] == r[1]])
        if m == 'POST' and yol == '/v1/reviewSubmissionItems':
            rel = g['data']['relationships']
            gid = rel['reviewSubmission']['data']['id']
            tur = next(t for t in rel if t != 'reviewSubmission')
            hedef = rel[tur]['data']['id']
            if tur == 'appStoreVersion':
                ver = next((v for v in A.surumler if v['id'] == hedef), None)
                # Apple: yayındaki ya da incelemedeki sürüm yeni gönderime eklenemez
                if ver and ver.get('appStoreState') not in ('PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED'):
                    return SahteYanit(409, {'errors': [{'code': 'STATE_ERROR', 'detail': ver.get('appStoreState')}]})
            if any(v['gonderim'] == gid and v['hedef'] == hedef for v in A.gonderim_ogeleri.values()):
                return SahteYanit(409, {'errors': [{'code': 'ENTITY_ERROR', 'detail': 'zaten var'}]})
            k = A.yeni_id('IT')
            A.gonderim_ogeleri[k] = {'gonderim': gid, 'tur': tur, 'hedef': hedef}
            return SahteYanit(201, {'data': _oge('reviewSubmissionItems', k)})
        r = es(r'/v1/reviewSubmissions/(\w+)')
        if r and m == 'PATCH':
            at = g['data']['attributes']
            if at.get('submitted'):
                A.gonderimler[r[1]]['state'] = 'WAITING_FOR_REVIEW'
            if at.get('canceled'):
                if A.gonderimler[r[1]]['state'] not in ('WAITING_FOR_REVIEW', 'IN_REVIEW', 'UNRESOLVED_ISSUES'):
                    return SahteYanit(409, {'errors': [{'code': 'STATE_ERROR', 'detail': A.gonderimler[r[1]]['state']}]})
                A.gonderimler[r[1]]['state'] = 'CANCELING'
                A.iptal_bekleyen[r[1]] = A.iptal_gecikmesi
            return SahteYanit(200, {'data': _oge('reviewSubmissions', r[1], A.gonderimler[r[1]])})

        raise KeyError(f'{m} {yol}')

    def _ekran_ogesi(self, k):
        v = self.ekranlar[k]
        return _oge('subscriptionAppStoreReviewScreenshots', k, {
            'fileName': v['fileName'], 'fileSize': v['fileSize'], 'sourceFileChecksum': v['sourceFileChecksum'],
            'assetDeliveryState': {'state': v['durum']},
            'uploadOperations': [{'method': 'PUT', 'url': f'https://yukleme.example/{k}', 'offset': 0, 'length': v['fileSize'],
                                  'requestHeaders': [{'name': 'Content-Type', 'value': 'image/png'}]}],
        })
