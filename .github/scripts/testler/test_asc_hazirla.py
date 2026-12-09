"""asc_hazirla.py birim testleri: betik sahte requests/jwt modülleriyle çalıştırılır, ağ yok.

Hazırlık bir engelle karşılaşırsa (sürüm yok, pubspec sürümünün VALID build'i yok, bir adım hata verdi) iş akışı
kırmızı biter: geri çekilen sürüme bağlı eski build'le devam edilmesin. Her çalıştırmada görünen elle yapılacaklar
(App Privacy, Header görselleri) engel değildir ve ayrı başlıkta yazılır.
"""
import contextlib
import io
import os
import runpy
import sys
import types
import unittest
from unittest import mock
from urllib.parse import urlsplit

BURASI = os.path.dirname(os.path.abspath(__file__))
BETIK = os.path.join(os.path.dirname(BURASI), 'asc_hazirla.py')
sys.path.insert(0, os.path.dirname(BURASI))
sys.path.insert(0, BURASI)

import asc_abonelik as aa  # noqa: E402
from sahte_asc import SahteYanit  # noqa: E402

SURUM = aa.pubspec_surumu(os.path.join(aa.KOK, 'app', 'pubspec.yaml'))


class SahteHazirlik:
    """asc_hazirla.py'nin kullandığı uç noktalar (requests.Session yerine)."""

    def __init__(self):
        self.surum_var = True
        self.buildler = []          # {'id', 'version', 'surum', 'processingState'}
        self.bagli = 'B1'           # sürüme bağlı build
        self.app_infos_hatasi = False
        self.cagrilar = []

    def request(self, yontem, url, json=None, params=None, headers=None, timeout=None):
        yol = urlsplit(url).path
        q = {k: str(v) for k, v in (params or {}).items()}
        self.cagrilar.append((yontem, yol, q, json))
        if yontem == 'GET' and yol == '/v1/apps':
            return SahteYanit(200, {'data': [{'id': 'APP1', 'attributes': {
                'name': 'Ailem Nerede?', 'contentRightsDeclaration': 'USES_THIRD_PARTY_CONTENT'}}]})
        if yontem == 'GET' and yol == '/v1/apps/APP1/appStoreVersions':
            veri = [{'id': 'VER1', 'attributes': {'versionString': q.get('filter[versionString]'),
                                                  'appStoreState': 'DEVELOPER_REJECTED'}}] if self.surum_var else []
            return SahteYanit(200, {'data': veri})
        if yontem == 'GET' and yol == '/v1/builds':
            veri = [{'id': b['id'], 'attributes': {'version': b['version'], 'processingState': b['processingState'],
                                                   'expired': False, 'usesNonExemptEncryption': False, 'uploadedDate': 'x'}}
                    for b in self.buildler if b['surum'] == q.get('filter[preReleaseVersion.version]')]
            return SahteYanit(200, {'data': veri})
        if yol == '/v1/appStoreVersions/VER1/relationships/build':
            if yontem == 'PATCH':
                self.bagli = json['data']['id']
                return SahteYanit(204)
            return SahteYanit(200, {'data': {'type': 'builds', 'id': self.bagli} if self.bagli else None})
        if yontem == 'GET' and yol == '/v1/apps/APP1/appInfos':
            if self.app_infos_hatasi:
                return SahteYanit(500, {'errors': [{'code': 'UNEXPECTED_ERROR'}]})
            return SahteYanit(200, {'data': [{'id': 'INFO1', 'attributes': {'appStoreState': 'PREPARE_FOR_SUBMISSION'}}]})
        if yontem == 'GET' and yol == '/v1/appInfos/INFO1/ageRatingDeclaration':
            return SahteYanit(200, {'data': {'id': 'AGE1', 'attributes': {'gambling': False, 'violenceRealistic': 'NONE'}}})
        if yontem == 'GET' and yol == '/v1/apps/APP1/appPriceSchedule':
            return SahteYanit(200, {'data': {'id': 'PS1'}, 'included': [{'type': 'appPrices', 'id': 'P1'}]})
        if yontem == 'GET' and yol == '/v1/apps/APP1/appAvailabilityV2':
            return SahteYanit(200, {'data': {'id': 'AV1'}})
        if yontem == 'GET' and yol == '/v2/appAvailabilities/AV1/territoryAvailabilities':
            return SahteYanit(200, {'data': [{'attributes': {'available': True}}]})
        if yontem == 'GET' and yol == '/v1/appStoreVersions/VER1/appStoreReviewDetail':
            return SahteYanit(200, {'data': {'id': 'RD1', 'attributes': {
                'demoAccountPassword': 'x', 'contactFirstName': 'x', 'contactLastName': 'x', 'contactPhone': 'x', 'contactEmail': 'x'}}})
        if yontem == 'PATCH' and yol == '/v1/appStoreReviewDetails/RD1':
            return SahteYanit(200, {'data': {'id': 'RD1'}})
        return SahteYanit(404, {'errors': [{'detail': f'yok: {yontem} {yol}'}]})


class HazirlikTesti(unittest.TestCase):
    def setUp(self):
        self.sahte = SahteHazirlik()

    def calistir(self):
        requests = types.ModuleType('requests')
        requests.Session = lambda: self.sahte
        jwt = types.ModuleType('jwt')
        jwt.encode = lambda *a, **k: 'jwt'
        cikti = io.StringIO()
        ortam = {'ASC_ISSUER_ID': 'i', 'ASC_KEY_ID': 'k', 'ASC_P8': 'p'}
        kod = 0
        with mock.patch.dict(sys.modules, {'requests': requests, 'jwt': jwt}), mock.patch.dict(os.environ, ortam), \
                contextlib.redirect_stdout(cikti):
            try:
                runpy.run_path(BETIK, run_name='__main__')
            except SystemExit as e:
                kod = e.code if isinstance(e.code, int) else (0 if e.code is None else 1)
        return kod, cikti.getvalue()

    def bolum(self, metin, baslik):
        """'==== BAŞLIK' satırından sonraki ' - ' maddeleri (bir sonraki başlığa kadar)"""
        satirlar = metin.splitlines()
        if f'==== {baslik}' not in satirlar:
            return None
        maddeler = []
        for s in satirlar[satirlar.index(f'==== {baslik}') + 1:]:
            if s.startswith('===='):
                break
            if s.startswith(' - '):
                maddeler.append(s[3:])
        return maddeler

    def test_valid_build_yoksa_engel_ve_sifir_disi_cikis(self):
        # Geri çekilen sürümün eski build'i (B1, önceki sürüm) bağlı kalmış; pubspec sürümünün build'i henüz işlenmedi
        self.sahte.buildler = [{'id': 'B2', 'version': '41', 'surum': SURUM, 'processingState': 'PROCESSING'}]
        kod, m = self.calistir()
        self.assertEqual(kod, 1, m)
        engel = self.bolum(m, 'ENGEL')
        self.assertTrue(engel and any('Build' in x for x in engel), m)
        self.assertEqual(self.sahte.bagli, 'B1')

    def test_valid_build_baglanir_engel_yok(self):
        self.sahte.buildler = [{'id': 'B2', 'version': '41', 'surum': SURUM, 'processingState': 'VALID'}]
        kod, m = self.calistir()
        self.assertEqual(kod, 0, m)
        self.assertEqual(self.sahte.bagli, 'B2')
        self.assertEqual(self.bolum(m, 'ENGEL'), [], m)
        # Her çalıştırmada görünen hatırlatmalar engel değildir, ayrı başlıkta
        elle = self.bolum(m, 'HER ÇALIŞTIRMADA (bir kez elle yapılır, engel değil)')
        self.assertTrue(elle and any('App Privacy' in x for x in elle) and any('Header' in x for x in elle), m)
        self.assertEqual(self.bolum(m, 'EKSİK (gönderimden önce giderilmeli)'), [], m)

    def test_surum_yoksa_acik_hata(self):
        self.sahte.surum_var = False
        kod, m = self.calistir()
        self.assertEqual(kod, 1, m)
        self.assertIn(f'{SURUM} sürümü yok', m)
        self.assertNotIn('Traceback', m)

    def test_adim_hatasi_engeldir(self):
        self.sahte.buildler = [{'id': 'B2', 'version': '41', 'surum': SURUM, 'processingState': 'VALID'}]
        self.sahte.app_infos_hatasi = True
        kod, m = self.calistir()
        self.assertEqual(kod, 1, m)
        self.assertTrue(any('Yaş derecelendirmesi' in x for x in self.bolum(m, 'ENGEL') or []), m)


if __name__ == '__main__':
    unittest.main()
