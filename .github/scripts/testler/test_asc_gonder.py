"""asc_gonder.py birim testleri: sahte App Store Connect'e karşı, ağ yok."""
import os
import sys
import tempfile
import unittest

BURASI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(BURASI))
sys.path.insert(0, BURASI)

import asc_abonelik as aa  # noqa: E402
import asc_gonder  # noqa: E402
from sahte_asc import SahteAsc, SahteYanit  # noqa: E402
from test_asc_abonelik import hazir_magaza, ornek_spec  # noqa: E402


class GonderTesti(unittest.TestCase):
    def setUp(self):
        self.sahte = SahteAsc()
        self.asc = aa.Asc(oturum=self.sahte, anahtar_uret=lambda iat: 'jwt', bekle=lambda s: None)
        self.cikti = []
        d = tempfile.mkdtemp()
        self.pubspec = os.path.join(d, 'pubspec.yaml')
        with open(self.pubspec, 'w') as f:
            f.write('name: x\nversion: 1.2.0+7\n')

    def yaz(self, *a):
        self.cikti.append(' '.join(str(x) for x in a))

    def gonder(self, abonelikler='yok', islem='gonder'):
        return asc_gonder.gonder(self.asc, islem=islem, abonelikler=abonelikler, spec=ornek_spec(), pubspec=self.pubspec, yaz=self.yaz)

    def ogeler(self):
        return sorted((v['tur'], v['hedef']) for v in self.sahte.gonderim_ogeleri.values())

    def test_aboneliksiz_eskisi_gibi_yalniz_surum_gonderilir(self):
        hazir_magaza(self.sahte)
        self.sahte.gonderimler.clear()
        self.sahte.gonderim_ogeleri.clear()
        self.assertEqual(self.gonder('yok'), 0)
        self.assertEqual(self.ogeler(), [('appStoreVersion', 'VER1')])
        self.assertEqual([v['state'] for v in self.sahte.gonderimler.values()], ['WAITING_FOR_REVIEW'])

    def test_pro_abonelikleri_surumle_birlikte_gonderilir(self):
        hazir_magaza(self.sahte)
        self.sahte.gonderim_ogeleri.clear()
        self.assertEqual(self.gonder('pro'), 0, '\n'.join(self.cikti))
        self.assertEqual(self.ogeler(), [('appStoreVersion', 'VER1'), ('subscriptionGroupVersion', 'GV1'),
                                         ('subscriptionVersion', 'SV0'), ('subscriptionVersion', 'SV1')])
        self.assertEqual(self.sahte.gonderimler['RS1']['state'], 'WAITING_FOR_REVIEW')
        # Öğeler gönderimden (submitted) önce eklenir
        yollar = [(m, y) for m, y, _, g in self.sahte.cagrilar if m in ('POST', 'PATCH')]
        self.assertEqual(yollar[-1], ('PATCH', '/v1/reviewSubmissions/RS1'))

    def test_var_olan_abonelik_ogeleri_tekrar_eklenmez(self):
        hazir_magaza(self.sahte)
        self.sahte.gonderim_ogeleri['ITX'] = {'gonderim': 'RS1', 'tur': 'subscriptionVersion', 'hedef': 'SV0'}
        self.assertEqual(self.gonder('pro'), 0, '\n'.join(self.cikti))
        self.assertEqual(len(self.sahte.postlar('/v1/reviewSubmissionItems')), 2)  # grup + SV1

    def test_bagli_build_baska_surumunse_gonderilmez(self):
        hazir_magaza(self.sahte)
        self.sahte.build_surumleri = {'B1': '1.1.0'}
        self.assertEqual(self.gonder('pro'), 1)
        self.assertEqual(self.sahte.gonderimler['RS1']['state'], 'READY_FOR_REVIEW')
        m = '\n'.join(self.cikti)
        self.assertIn('1.1.0', m)
        self.assertIn('GÖNDERİLMEDİ', m)

    def test_build_bagli_degilse_gonderilmez(self):
        hazir_magaza(self.sahte)
        self.sahte.surumler[0]['build'] = None
        self.assertEqual(self.gonder('yok'), 1)
        self.assertEqual(self.sahte.gonderimler['RS1']['state'], 'READY_FOR_REVIEW')
        self.assertIn('build', '\n'.join(self.cikti))

    def test_hazir_olmayan_abonelikle_gonderilmez(self):
        hazir_magaza(self.sahte)
        self.sahte.abonelikler['S0']['state'] = 'MISSING_METADATA'
        self.assertEqual(self.gonder('pro'), 1)
        self.assertEqual(self.sahte.gonderimler['RS1']['state'], 'READY_FOR_REVIEW')
        self.assertIn('MISSING_METADATA', '\n'.join(self.cikti))

    def test_apple_reddederse_gonderilmez_elle_yol_yazilir(self):
        hazir_magaza(self.sahte)

        def kural(m, y, g):
            if m == 'POST' and y == '/v1/reviewSubmissionItems' and 'subscriptionVersion' in g['data']['relationships']:
                return SahteYanit(500, {'errors': [{'code': 'UNEXPECTED_ERROR'}]})
            return None
        self.sahte.hata_kurali = kural
        self.assertEqual(self.gonder('pro'), 1)
        self.assertEqual(self.sahte.gonderimler['RS1']['state'], 'READY_FOR_REVIEW')
        m = '\n'.join(self.cikti)
        self.assertIn('UNEXPECTED_ERROR', m)
        self.assertIn('Uygulama İçi Satın Alımlar ve Abonelikler', m)

    def test_yayindaki_surum_eklenmez_yalniz_abonelikler_gonderilir(self):
        # Pro onaylandı, 1.2.0 yayında; Gold sonradan uygulama sürümü olmadan tek başına gönderilir
        hazir_magaza(self.sahte)
        self.sahte.surumler[0]['appStoreState'] = 'READY_FOR_SALE'
        for k in ('S0', 'S1'):
            self.sahte.abonelikler[k]['state'] = 'APPROVED'
        self.sahte.grup_surumleri['GV1']['state'] = 'APPROVED'
        self.sahte.gonderim_ogeleri.clear()
        self.assertEqual(self.gonder('pro+gold'), 0, '\n'.join(self.cikti))
        self.assertEqual(self.ogeler(), [('subscriptionVersion', 'SV2'), ('subscriptionVersion', 'SV3')])
        self.assertEqual(self.sahte.gonderimler['RS1']['state'], 'WAITING_FOR_REVIEW')

    def test_gonderilecek_bir_sey_yoksa_hicbir_sey_yazilmaz(self):
        hazir_magaza(self.sahte)
        self.sahte.surumler[0]['appStoreState'] = 'READY_FOR_SALE'
        self.sahte.gonderimler.clear()
        self.sahte.gonderim_ogeleri.clear()
        self.assertEqual(self.gonder('yok'), 1)
        self.assertEqual([(m, y) for m, y in self.sahte.yollar() if m != 'GET'], [])
        self.assertIn('READY_FOR_SALE', '\n'.join(self.cikti))

    def test_iptal(self):
        self.sahte.gonderimler['RS9'] = {'state': 'WAITING_FOR_REVIEW'}
        self.assertEqual(self.gonder(islem='iptal'), 0)
        self.assertEqual(self.sahte.gonderimler['RS9']['state'], 'CANCELING')

    def test_zaten_incelemedeyse_dokunmaz(self):
        self.sahte.gonderimler['RS9'] = {'state': 'IN_REVIEW'}
        self.assertEqual(self.gonder('pro'), 0)
        self.assertEqual([(m, y) for m, y in self.sahte.yollar() if m != 'GET'], [])
        self.assertIn('Zaten incelemede', '\n'.join(self.cikti))


if __name__ == '__main__':
    unittest.main()
