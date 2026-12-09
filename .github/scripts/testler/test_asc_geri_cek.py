"""asc_geri_cek.py birim testleri: sahte App Store Connect'e karşı, ağ yok.

Senaryo: 1.2.0 incelemeyi bekliyor (WAITING_FOR_REVIEW); geri çekilip 1.2.5 olarak yeniden adlandırılır.
"""
import json
import os
import sys
import tempfile
import unittest

BURASI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(BURASI))
sys.path.insert(0, BURASI)

import asc_abonelik as aa  # noqa: E402
import asc_geri_cek  # noqa: E402
from sahte_asc import SahteAsc, SahteYanit  # noqa: E402
from test_asc_abonelik import hazir_magaza, ornek_spec  # noqa: E402

YAYINDA = {'id': 'V110', 'versionString': '1.1.0', 'appStoreState': 'READY_FOR_SALE', 'build': 'B0'}


class GeriCekTesti(unittest.TestCase):
    def setUp(self):
        self.sahte = SahteAsc()
        self.beklemeler = []
        self.asc = aa.Asc(oturum=self.sahte, anahtar_uret=lambda iat: 'jwt', bekle=self.beklemeler.append)
        self.cikti = []

    # ------------------------------------------------------------ yardımcılar
    def bekleyen(self, durum='WAITING_FOR_REVIEW', surum='1.2.0', gonderim_durumu='WAITING_FOR_REVIEW'):
        self.sahte.surumler = [dict(YAYINDA), {'id': 'VER1', 'versionString': surum, 'appStoreState': durum, 'build': 'B1'}]
        if gonderim_durumu:
            self.sahte.gonderimler['RS9'] = {'state': gonderim_durumu}
            self.sahte.gonderim_ogeleri['IT9'] = {'gonderim': 'RS9', 'tur': 'appStoreVersion', 'hedef': 'VER1'}

    def yaz(self, *a):
        self.cikti.append(' '.join(str(x) for x in a))

    def metin(self):
        return '\n'.join(self.cikti)

    def calistir(self, islem='geri-cek', hedef='1.2.5', **kw):
        return asc_geri_cek.geri_cek(self.asc, hedef, islem=islem, yaz=self.yaz, **kw)

    def yazmalar(self):
        return [(m, y) for m, y in self.sahte.yollar() if m in ('POST', 'PATCH', 'DELETE', 'PUT')]

    def surum(self, kimlik='VER1'):
        return next(s for s in self.sahte.surumler if s['id'] == kimlik)

    # ------------------------------------------------------------ senaryolar
    def test_bekleyen_surum_geri_cekilir_ve_yeniden_adlandirilir(self):
        self.bekleyen()
        self.sahte.iptal_gecikmesi = 2  # Apple iptali birkaç sorguda tamamlar
        self.assertEqual(self.calistir(), 0, self.metin())
        self.assertEqual(self.yazmalar(), [('PATCH', '/v1/reviewSubmissions/RS9'), ('PATCH', '/v1/appStoreVersions/VER1')])
        iptal = [g for m, y, _, g in self.sahte.cagrilar if m == 'PATCH' and y == '/v1/reviewSubmissions/RS9'][0]
        self.assertEqual(iptal, {'data': {'type': 'reviewSubmissions', 'id': 'RS9', 'attributes': {'canceled': True}}})
        ad = [g for m, y, _, g in self.sahte.cagrilar if m == 'PATCH' and y == '/v1/appStoreVersions/VER1'][0]
        self.assertEqual(ad, {'data': {'type': 'appStoreVersions', 'id': 'VER1', 'attributes': {'versionString': '1.2.5'}}})
        self.assertEqual(self.surum()['versionString'], '1.2.5')
        self.assertEqual(self.surum()['appStoreState'], 'DEVELOPER_REJECTED')
        self.assertTrue(self.beklemeler, 'iptal tamamlanana kadar beklenmeli')
        m = self.metin()
        self.assertIn('geri çekildi', m)
        self.assertIn('1.2.0 → 1.2.5', m)
        # Yayındaki sürüme hiç dokunulmaz
        self.assertEqual(self.surum('V110'), YAYINDA)

    def test_varsayilan_durum_kipi_hicbir_sey_yazmaz(self):
        self.bekleyen()
        self.assertEqual(self.calistir(islem='durum'), 0, self.metin())
        self.assertEqual(self.yazmalar(), [])
        m = self.metin()
        self.assertIn('RS9', m)
        self.assertIn('1.2.0 → 1.2.5', m)
        self.assertIn('yalnızca okundu', m)
        self.assertEqual(self.surum()['appStoreState'], 'WAITING_FOR_REVIEW')

    def test_zaten_duzenlenebilirse_yalniz_yeniden_adlandirilir(self):
        self.bekleyen(durum='DEVELOPER_REJECTED', gonderim_durumu=None)
        self.assertEqual(self.calistir(), 0, self.metin())
        self.assertEqual(self.yazmalar(), [('PATCH', '/v1/appStoreVersions/VER1')])
        self.assertEqual(self.surum()['versionString'], '1.2.5')

    def test_ikinci_calistirma_hicbir_sey_yapmaz(self):
        self.bekleyen()
        self.assertEqual(self.calistir(), 0, self.metin())
        self.sahte.cagrilar.clear()
        self.cikti.clear()
        self.assertEqual(self.calistir(), 0, self.metin())
        self.assertEqual(self.yazmalar(), [])
        self.assertIn('Yapılacak bir şey yok', self.metin())

    def test_zaten_yeniden_adlandirilmissa_hicbir_sey_yapmaz(self):
        self.bekleyen(durum='PREPARE_FOR_SUBMISSION', surum='1.2.5', gonderim_durumu=None)
        self.assertEqual(self.calistir(), 0, self.metin())
        self.assertEqual(self.yazmalar(), [])

    def test_incelemedeyse_reddedilir(self):
        self.bekleyen(durum='IN_REVIEW', gonderim_durumu='IN_REVIEW')
        self.assertEqual(self.calistir(), 1)
        self.assertEqual(self.yazmalar(), [])
        m = self.metin()
        self.assertIn('IN_REVIEW', m)
        self.assertIn('incelemedeyken_de', m)

    def test_incelemedeyken_de_acikca_istenirse_geri_cekilir(self):
        self.bekleyen(durum='IN_REVIEW', gonderim_durumu='IN_REVIEW')
        self.assertEqual(self.calistir(incelemedeyken_de=True), 0, self.metin())
        self.assertEqual(self.yazmalar(), [('PATCH', '/v1/reviewSubmissions/RS9'), ('PATCH', '/v1/appStoreVersions/VER1')])
        self.assertEqual(self.surum()['versionString'], '1.2.5')

    def test_yayindaki_surumlere_dokunulmaz(self):
        for durum in ('READY_FOR_SALE', 'PENDING_DEVELOPER_RELEASE', 'PROCESSING_FOR_APP_STORE', 'REPLACED_WITH_NEW_VERSION'):
            self.sahte.cagrilar.clear()
            self.cikti.clear()
            self.sahte.surumler = [dict(YAYINDA), {'id': 'VER1', 'versionString': '1.2.0', 'appStoreState': durum}]
            self.assertEqual(self.calistir(), 1, durum)
            self.assertEqual(self.yazmalar(), [], durum)
            self.assertEqual(self.surum()['versionString'], '1.2.0')
            self.assertIn('Bekleyen', self.metin())

    def test_bekleyen_surum_yoksa_acik_mesaj(self):
        self.sahte.surumler = [dict(YAYINDA)]
        self.assertEqual(self.calistir(), 1)
        self.assertEqual(self.yazmalar(), [])
        self.assertIn('Bekleyen (yayımlanmamış) iOS sürümü yok', self.metin())

    def test_iptal_zamaninda_bitmezse_tekrar_calistirmasi_soylenir(self):
        self.bekleyen()
        self.sahte.iptal_gecikmesi = 1000
        self.assertEqual(self.calistir(), 1)
        self.assertEqual(self.yazmalar(), [('PATCH', '/v1/reviewSubmissions/RS9')])
        self.assertIn('yeniden çalıştırın', self.metin())
        # İptal sürerken (CANCELING) yeniden çalıştırmak ikinci bir iptal göndermez
        self.sahte.cagrilar.clear()
        self.sahte.iptal_gecikmesi = 0
        self.sahte.iptal_bekleyen['RS9'] = 1
        self.assertEqual(self.calistir(), 0, self.metin())
        self.assertEqual(self.yazmalar(), [('PATCH', '/v1/appStoreVersions/VER1')])

    def test_gecersiz_hedef_surum_reddedilir(self):
        self.bekleyen()
        for hedef in ('1.2', 'v1.2.5', '', '1.0.9'):
            self.assertEqual(self.calistir(hedef=hedef), 1, hedef)
        self.assertEqual(self.yazmalar(), [])
        self.assertIn('1.1.0', self.metin())  # yayındaki sürümden büyük olmalı

    def test_gonderim_incelemedeyse_surum_beklemede_gorunse_de_reddedilir(self):
        # Sürüm ve gönderim durumu Apple'da ayrı güncellenir: sürüm WAITING_FOR_REVIEW iken gönderim IN_REVIEW olabilir
        self.bekleyen(durum='WAITING_FOR_REVIEW', gonderim_durumu='IN_REVIEW')
        self.assertEqual(self.calistir(), 1, self.metin())
        self.assertEqual(self.yazmalar(), [])
        m = self.metin()
        self.assertIn('IN_REVIEW', m)
        self.assertIn('incelemedeyken_de', m)
        self.cikti.clear()
        self.assertEqual(self.calistir(incelemedeyken_de=True), 0, self.metin())
        self.assertEqual(self.yazmalar(), [('PATCH', '/v1/reviewSubmissions/RS9'), ('PATCH', '/v1/appStoreVersions/VER1')])

    def test_iptal_bitti_surum_durumu_gecikirse_yeniden_calistirma_bekler(self):
        self.bekleyen()
        self.sahte.surum_gecikmesi = 1000  # gönderim COMPLETE olur, sürüm WAITING_FOR_REVIEW görünmeyi sürdürür
        self.assertEqual(self.calistir(), 1, self.metin())
        self.assertEqual(self.sahte.gonderimler['RS9']['state'], 'COMPLETE')
        self.assertEqual(self.surum()['appStoreState'], 'WAITING_FOR_REVIEW')
        self.sahte.cagrilar.clear()
        self.cikti.clear()
        self.sahte.surum_bekleyen['VER1'] = 2
        self.assertEqual(self.calistir(islem='durum'), 0, self.metin())
        self.assertNotIn('Remove from Review', self.metin())
        self.assertIn('RS9', self.metin())
        self.assertEqual(self.calistir(), 0, self.metin())
        self.assertNotIn('Remove from Review', self.metin())
        self.assertEqual(self.yazmalar(), [('PATCH', '/v1/appStoreVersions/VER1')])
        self.assertEqual(self.surum()['versionString'], '1.2.5')

    def test_gonderimdeki_ogeler_listelenir(self):
        self.bekleyen()
        self.assertEqual(self.calistir(islem='durum'), 0, self.metin())
        self.assertIn('appStoreVersion VER1', self.metin())

    def test_gonderimde_surumden_baska_oge_varsa_onaysiz_reddedilir(self):
        self.bekleyen()
        self.sahte.gonderim_ogeleri['IT8'] = {'gonderim': 'RS9', 'tur': 'subscriptionVersion', 'hedef': 'SV5'}
        for islem in ('durum', 'geri-cek'):
            self.cikti.clear()
            self.assertEqual(self.calistir(islem=islem), 1, self.metin())
            m = self.metin()
            self.assertIn('subscriptionVersion SV5', m)
            self.assertIn('diger_ogelerle_de', m)
        self.assertEqual(self.yazmalar(), [])
        self.cikti.clear()
        self.assertEqual(self.calistir(diger_ogelerle_de=True), 0, self.metin())
        self.assertEqual(self.yazmalar(), [('PATCH', '/v1/reviewSubmissions/RS9'), ('PATCH', '/v1/appStoreVersions/VER1')])

    def test_reddedilen_surumun_acik_gonderimi_de_iptal_edilir(self):
        # 1.2.0 geri çekilmeden önce reddedildiyse açık (UNRESOLVED_ISSUES) gönderim kalır; Apple ikinci gönderim açtırmaz
        self.bekleyen(durum='REJECTED', gonderim_durumu='UNRESOLVED_ISSUES')
        self.assertEqual(self.calistir(islem='durum'), 0, self.metin())
        self.assertIn('UNRESOLVED_ISSUES', self.metin())
        self.assertEqual(self.yazmalar(), [])
        self.assertEqual(self.calistir(), 0, self.metin())
        self.assertEqual(self.yazmalar(), [('PATCH', '/v1/reviewSubmissions/RS9'), ('PATCH', '/v1/appStoreVersions/VER1')])
        self.assertEqual(self.sahte.gonderimler['RS9']['state'], 'COMPLETE')
        self.assertEqual(self.surum()['versionString'], '1.2.5')

    def test_gonderim_bulunamazsa_durur(self):
        self.bekleyen(gonderim_durumu=None)
        self.assertEqual(self.calistir(), 1)
        self.assertEqual(self.yazmalar(), [])
        self.assertIn('App Store Connect', self.metin())


class GeriCekmedenSonraAbonelikTesti(unittest.TestCase):
    """Geri çekilen sürüm DEVELOPER_REJECTED olur: asc-abonelik koruması geçer, kur ve gonder-ekle çalışır."""

    def setUp(self):
        self.sahte = SahteAsc()
        self.asc = aa.Asc(oturum=self.sahte, anahtar_uret=lambda iat: 'jwt', bekle=lambda s: None)
        self.cikti = []
        self.kok = tempfile.mkdtemp()
        self.spec_yolu = os.path.join(self.kok, 'spec.json')
        with open(self.spec_yolu, 'w', encoding='utf-8') as f:
            json.dump(ornek_spec(), f)
        self.pubspec = os.path.join(self.kok, 'pubspec.yaml')
        with open(self.pubspec, 'w') as f:
            f.write('name: x\nversion: 1.2.5+1\n')
        hazir_magaza(self.sahte)
        self.sahte.surumler = [dict(YAYINDA), {'id': 'VER1', 'versionString': '1.2.0', 'appStoreState': 'WAITING_FOR_REVIEW', 'build': 'B1'}]
        # 1.2.0 aboneliksiz gönderilmişti; hazir_magaza'nın taslağı yerine incelemedeki gönderim
        self.sahte.gonderimler = {'RS9': {'state': 'WAITING_FOR_REVIEW'}}
        self.sahte.gonderim_ogeleri = {'IT9': {'gonderim': 'RS9', 'tur': 'appStoreVersion', 'hedef': 'VER1'}}
        # Sürüme bağlı build 1.2.0 için derlenmişti; yeniden adlandırma onu değiştirmez
        self.sahte.build_surumleri = {'B1': '1.2.0'}

    def yaz(self, *a):
        self.cikti.append(' '.join(str(x) for x in a))

    def hazirla_build_baglar(self):
        """asc-hazirla'nın yaptığı: 1.2.5'in VALID build'i (B2) sürüme bağlanır"""
        self.sahte.build_surumleri['B2'] = '1.2.5'
        self.sahte.surumler[1]['build'] = 'B2'

    def gonder_ekle(self):
        return aa.main(['gonder-ekle', '--urunler', 'pro', '--spec', self.spec_yolu], asc=self.asc, kok=self.kok,
                       yaz=self.yaz, pubspec=self.pubspec)

    def test_eski_surumun_buildiyle_gonder_ekle_durur(self):
        self.assertEqual(asc_geri_cek.geri_cek(self.asc, '1.2.5', islem='geri-cek', yaz=self.yaz), 0, '\n'.join(self.cikti))
        self.cikti.clear()
        self.assertEqual(self.gonder_ekle(), 1, '\n'.join(self.cikti))
        m = '\n'.join(self.cikti)
        self.assertIn('1.2.0', m)
        self.assertIn('asc-hazirla', m)
        # Taslak gönderim açılmaz, öğe eklenmez
        self.assertEqual(self.sahte.postlar('/v1/reviewSubmissions'), [])
        self.assertEqual(self.sahte.postlar('/v1/reviewSubmissionItems'), [])

    def test_eski_surumun_buildiyle_gonderilmez(self):
        import asc_gonder
        self.assertEqual(asc_geri_cek.geri_cek(self.asc, '1.2.5', islem='geri-cek', yaz=self.yaz), 0, '\n'.join(self.cikti))
        self.cikti.clear()
        self.sahte.cagrilar.clear()
        kod = asc_gonder.gonder(self.asc, islem='gonder', abonelikler='pro', spec=ornek_spec(), pubspec=self.pubspec, yaz=self.yaz)
        self.assertEqual(kod, 1, '\n'.join(self.cikti))
        self.assertIn('1.2.0', '\n'.join(self.cikti))
        self.assertEqual([(m, y) for m, y in self.sahte.yollar() if m in ('POST', 'PATCH') and 'reviewSubmission' in y], [])

    def test_koruma_once_reddeder_geri_cekince_gecer_gonder_ekle_calisir(self):
        with self.assertRaises(aa.Durdur) as h:
            aa.inceleme_korumasi(self.asc, 'APP1')
        self.assertIn('App Store sürümünü geri çek', str(h.exception))  # koruma çıkış yolunu söyler
        self.assertEqual(asc_geri_cek.geri_cek(self.asc, '1.2.5', islem='geri-cek', yaz=self.yaz), 0, '\n'.join(self.cikti))
        aa.inceleme_korumasi(self.asc, 'APP1')
        self.hazirla_build_baglar()
        self.assertEqual(self.gonder_ekle(), 0, '\n'.join(self.cikti))
        taslak = [k for k, v in self.sahte.gonderimler.items() if v['state'] == 'READY_FOR_REVIEW']
        self.assertEqual(len(taslak), 1)
        ogeler = sorted((v['tur'], v['hedef']) for v in self.sahte.gonderim_ogeleri.values() if v['gonderim'] == taslak[0])
        self.assertEqual(ogeler, [('appStoreVersion', 'VER1'), ('subscriptionGroupVersion', 'GV1'),
                                  ('subscriptionVersion', 'SV0'), ('subscriptionVersion', 'SV1')])

    def test_main_ortamdan_okur_varsayilan_durum(self):
        kod = asc_geri_cek.main(asc=self.asc, ortam={'SURUM': '1.2.5'}, yaz=self.yaz, pubspec=self.pubspec)
        self.assertEqual(kod, 0, '\n'.join(self.cikti))
        self.assertEqual([(m, y) for m, y in self.sahte.yollar() if m != 'GET'], [])
        kod = asc_geri_cek.main(asc=self.asc, ortam={'SURUM': '1.2.5', 'ISLEM': 'geri-cek'}, yaz=self.yaz, pubspec=self.pubspec)
        self.assertEqual(kod, 0, '\n'.join(self.cikti))
        self.assertEqual(self.sahte.surumler[1]['versionString'], '1.2.5')

    def test_main_surum_pubspec_ile_ayni_olmali(self):
        # Yazım hatası (1.2.6) sürümü yanlış numaraya çevirmesin; sonraki adımlar pubspec sürümünü (1.2.5) arar
        kod = asc_geri_cek.main(asc=self.asc, ortam={'SURUM': '1.2.6', 'ISLEM': 'geri-cek'}, yaz=self.yaz, pubspec=self.pubspec)
        self.assertEqual(kod, 1)
        self.assertEqual([(m, y) for m, y in self.sahte.yollar() if m != 'GET'], [])
        m = '\n'.join(self.cikti)
        self.assertIn('pubspec', m)
        self.assertIn('1.2.5', m)
        self.assertEqual(self.sahte.surumler[1]['versionString'], '1.2.0')


class SahteYanitKullanimi(unittest.TestCase):
    def test_sahte_surum_duzenlenemezken_yeniden_adlandirma_reddedilir(self):
        # Sahte API, Apple gibi incelemedeki sürümün adını değiştirmeyi reddeder (testlerin anlamlı olması için)
        sahte = SahteAsc()
        sahte.surumler = [{'id': 'VER1', 'versionString': '1.2.0', 'appStoreState': 'WAITING_FOR_REVIEW'}]
        y = sahte.request('PATCH', 'https://api.appstoreconnect.apple.com/v1/appStoreVersions/VER1',
                          json={'data': {'type': 'appStoreVersions', 'id': 'VER1', 'attributes': {'versionString': '1.2.5'}}})
        self.assertIsInstance(y, SahteYanit)
        self.assertEqual(y.status_code, 409)


if __name__ == '__main__':
    unittest.main()
