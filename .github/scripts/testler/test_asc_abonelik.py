"""asc_abonelik.py birim testleri: sahte App Store Connect'e karşı, ağ yok.

Çalıştırma (depo kökünden): python3 -m unittest discover -s .github/scripts/testler -v
"""
import copy
import hashlib
import json
import os
import sys
import tempfile
import unittest

BURASI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(BURASI))
sys.path.insert(0, BURASI)

import asc_abonelik as aa  # noqa: E402
from sahte_asc import SahteAsc, SahteYanit  # noqa: E402

PNG = b'\x89PNG\r\n\x1a\n' + b'sahte-gorsel' * 50


def ornek_spec(onaylandi=True):
    def urun(kimlik, paket, seviye, donem, ad_tr, ad_en, usd, tl):
        return {
            'kimlik': kimlik, 'paket': paket, 'seviye': seviye, 'donem': donem, 'referans': kimlik,
            'inceleme_notu': 'Me > Plans; tek abonelik bütün çemberi kapsar.',
            'ekran_goruntusu': f'gorsel/{paket}.png',
            'fiyat': {'TUR': tl, 'USD': usd},
            'yerellestirme': {'tr': {'ad': ad_tr, 'aciklama': 'Çemberin tamamı için Pro özellikleri'},
                              'en-US': {'ad': ad_en, 'aciklama': 'Pro features for your whole circle'}},
        }
    return {
        'onaylandi': onaylandi,
        'grup': {'referans': 'AilemNerede Paketler',
                 'yerellestirme': {'tr': {'ad': 'Ailem Nerede Paketler'}, 'en-US': {'ad': 'Ailem Nerede Plans'}}},
        'deneme': {'sure': 'ONE_WEEK', 'tur': 'FREE_TRIAL', 'donem_sayisi': 1},
        'uygulama': {
            'bildirim_adresi': 'https://ornek.example/api/v1/subscriptions/webhook/apple',
            'ek_sure': {'optIn': True, 'sandboxOptIn': True, 'duration': 'SIXTEEN_DAYS', 'renewalType': 'ALL_RENEWALS'},
        },
        'urunler': [
            urun('ailemnerede_gold_aylik', 'gold', 1, 'ONE_MONTH', 'Gold 1 Ay', 'Gold Monthly', '4.99', '149.99'),
            urun('ailemnerede_gold_yillik', 'gold', 1, 'ONE_YEAR', 'Gold 12 Ay', 'Gold Yearly', '34.99', '999.99'),
            urun('ailemnerede_pro_aylik', 'pro', 2, 'ONE_MONTH', 'Pro 1 Ay', 'Pro Monthly', '2.99', '99.99'),
            urun('ailemnerede_pro_yillik', 'pro', 2, 'ONE_YEAR', 'Pro 12 Ay', 'Pro Yearly', '19.99', '699.99'),
        ],
    }


class Temel(unittest.TestCase):
    def setUp(self):
        self.kok = tempfile.mkdtemp()
        os.makedirs(os.path.join(self.kok, 'gorsel'))
        for ad in ('pro', 'gold'):
            with open(os.path.join(self.kok, 'gorsel', f'{ad}.png'), 'wb') as f:
                f.write(PNG)
        self.sahte = SahteAsc()
        # Her abonelik için ayrı fiyat noktaları (gerçekte de abonelik başına)
        self.sahte.fiyat_tablosu('2.99', '99.99')
        self.sahte.fiyat_tablosu('19.99', '699.99', tur_secenekleri=[])
        self.anahtarlar = 0
        self.saat = [1_000_000.0]
        self.beklemeler = []
        self.asc = aa.Asc(oturum=self.sahte, anahtar_uret=self._anahtar, bekle=self.beklemeler.append, saat=lambda: self.saat[0])
        self.cikti = []

    def _anahtar(self, iat):
        self.anahtarlar += 1
        return f'jwt-{self.anahtarlar}'

    def yaz(self, *a):
        self.cikti.append(' '.join(str(x) for x in a))

    def metin(self):
        return '\n'.join(self.cikti)

    def kurulum(self, spec=None, urunler='pro'):
        spec = spec or ornek_spec()
        return aa.Kurulum(self.asc, spec, 'APP1', aa.secilen_urunler(spec, urunler), kok=self.kok, yaz=self.yaz)

    def yazmalar(self):
        return [(m, y) for m, y in self.sahte.yollar() if m in ('POST', 'PATCH', 'DELETE', 'PUT')]


class SpecTesti(unittest.TestCase):
    def test_depodaki_abonelikler_json_gecerli(self):
        spec = aa.spec_oku()
        self.assertEqual(aa.spec_dogrula(spec), [])
        kimlikler = [u['kimlik'] for u in spec['urunler']]
        self.assertEqual(sorted(kimlikler), ['ailemnerede_gold_aylik', 'ailemnerede_gold_yillik',
                                             'ailemnerede_pro_aylik', 'ailemnerede_pro_yillik'])
        # Fiyatlar 2026-12-09'da onaylandı; onaylanan değerler dışında bir fiyat kurulmasın
        self.assertIs(spec['onaylandi'], True)
        fiyatlar = {u['kimlik']: u['fiyat'] for u in spec['urunler']}
        self.assertEqual(fiyatlar, {
            'ailemnerede_pro_aylik': {'TUR': '99.99', 'USD': '2.99'},
            'ailemnerede_pro_yillik': {'TUR': '699.99', 'USD': '19.99'},
            'ailemnerede_gold_aylik': {'TUR': '149.99', 'USD': '4.99'},
            'ailemnerede_gold_yillik': {'TUR': '999.99', 'USD': '34.99'},
        })
        # Ücretsiz deneme, uygulamanın ödeme ekranı ve koşullar denemeyi (süresi, sonra alınacak ücret)
        # gösterene kadar kurulmaz (Apple 3.1.2); bkz. docs/MAGAZA.md
        self.assertNotIn('deneme', spec)
        # Pro kimlikleri sunucudakiyle aynı olmalı (server/src/Services/Magaza.php)
        with open(os.path.join(aa.KOK, 'server/src/Services/Magaza.php'), encoding='utf-8') as f:
            php = f.read()
        for k in ('ailemnerede_pro_aylik', 'ailemnerede_pro_yillik'):
            self.assertIn(f"'{k}'", php)
        for u in spec['urunler']:
            self.assertTrue(os.path.isfile(os.path.join(aa.KOK, u['ekran_goruntusu'])), u['ekran_goruntusu'])

    def test_apple_sinirlari(self):
        s = ornek_spec()
        self.assertEqual(aa.spec_dogrula(s), [])
        s['urunler'][0]['yerellestirme']['tr']['ad'] = 'x' * 31
        s['urunler'][1]['yerellestirme']['en-US']['aciklama'] = 'y' * 46
        s['urunler'][2]['yerellestirme']['tr']['ad'] = 'Pro Aylık'  # Apple: görünen adda aksanlı harf yok
        s['urunler'][3]['inceleme_notu'] = 'z' * 4001
        s['grup']['yerellestirme']['tr']['ad'] = 'Ailem Nerede?'
        hatalar = '\n'.join(aa.spec_dogrula(s))
        self.assertIn('30', hatalar)
        self.assertIn('45', hatalar)
        self.assertIn('Pro Aylık', hatalar)
        self.assertIn('4000', hatalar)
        self.assertIn('Ailem Nerede?', hatalar)

    def test_deneme_istege_bagli(self):
        s = ornek_spec()
        del s['deneme']
        self.assertEqual(aa.spec_dogrula(s), [])
        s['deneme'] = {'sure': 'ONE_WEEK'}
        self.assertTrue(any('deneme' in h for h in aa.spec_dogrula(s)))

    def test_urun_secimi(self):
        s = ornek_spec()
        self.assertEqual([u['kimlik'] for u in aa.secilen_urunler(s, 'pro')], ['ailemnerede_pro_aylik', 'ailemnerede_pro_yillik'])
        self.assertEqual(len(aa.secilen_urunler(s, 'pro+gold')), 4)
        with self.assertRaises(aa.Durdur):
            aa.secilen_urunler(s, 'gold')


class KurulumTesti(Temel):
    def test_bos_magazada_her_seyi_kurar(self):
        self.kurulum().calistir()
        s = self.sahte
        self.assertEqual(len(s.gruplar), 1)
        self.assertEqual({v['locale'] for v in s.grup_yerel.values()}, {'tr', 'en-US'})
        self.assertEqual(sorted(v['productId'] for v in s.abonelikler.values()), ['ailemnerede_pro_aylik', 'ailemnerede_pro_yillik'])
        aylik = next(v for v in s.abonelikler.values() if v['productId'] == 'ailemnerede_pro_aylik')
        self.assertEqual((aylik['subscriptionPeriod'], aylik['groupLevel'], aylik['familySharable']), ('ONE_MONTH', 2, False))
        self.assertEqual(len(s.ab_yerel), 4)
        self.assertEqual(len(s.satis), 2)
        for v in s.satis.values():
            self.assertEqual(sorted(v['bolgeler']), sorted(s.bolgeler))
            self.assertEqual(v['planType'], 'UPFRONT')
        # 2 abonelik x 5 ülke; TUR tam eşleşmeyle, denklikteki 89.99 değil
        self.assertEqual(len(s.fiyatlar), 10)
        aylik_id = next(k for k, v in s.abonelikler.items() if v['productId'] == 'ailemnerede_pro_aylik')
        tur = [s.fiyat_noktalari[v['nokta']]['customerPrice'] for v in s.fiyatlar.values() if v['abonelik'] == aylik_id and v['bolge'] == 'TUR']
        self.assertEqual(tur, ['99.99'])
        usa = [s.fiyat_noktalari[v['nokta']]['customerPrice'] for v in s.fiyatlar.values() if v['abonelik'] == aylik_id and v['bolge'] == 'USA']
        self.assertEqual(usa, ['2.99'])
        for g in s.postlar('/v1/subscriptionPrices'):
            self.assertIsNone(g['data']['attributes']['startDate'])
        # 7 günlük ücretsiz deneme, her ülke için
        self.assertEqual(len(s.denemeler), 10)
        for v in s.denemeler.values():
            self.assertEqual((v['duration'], v['offerMode'], v['numberOfPeriods']), ('ONE_WEEK', 'FREE_TRIAL', 1))
        # inceleme ekran görüntüsü: yüklendi, sağlama MD5, yükleme isteğinde Apple anahtarı yok
        self.assertEqual(len(s.ekranlar), 2)
        for v in s.ekranlar.values():
            self.assertEqual(v['sourceFileChecksum'], hashlib.md5(PNG).hexdigest())
            self.assertEqual(v['durum'], 'COMPLETE')
        self.assertEqual(len(s.yuklemeler), 2)
        for _, boy, basliklar in s.yuklemeler:
            self.assertEqual(boy, len(PNG))
            self.assertNotIn('Authorization', basliklar)
        # uygulama düzeyi
        self.assertEqual(s.app['subscriptionStatusUrl'], 'https://ornek.example/api/v1/subscriptions/webhook/apple')
        self.assertEqual(s.app['subscriptionStatusUrlVersion'], 'V2')
        self.assertEqual(s.app['subscriptionStatusUrlForSandbox'], 'https://ornek.example/api/v1/subscriptions/webhook/apple')
        self.assertEqual(s.app['subscriptionStatusUrlVersionForSandbox'], 'V2')
        self.assertEqual((s.ek_sure['optIn'], s.ek_sure['sandboxOptIn'], s.ek_sure['duration']), (True, True, 'SIXTEEN_DAYS'))

    def test_ikinci_calistirma_hicbir_sey_yazmaz(self):
        self.kurulum().calistir()
        once = len(self.sahte.cagrilar)
        self.sahte.cagrilar.clear()
        self.cikti.clear()
        self.kurulum().calistir()
        self.assertEqual(self.yazmalar(), [], self.metin())
        self.assertGreater(once, 0)
        self.assertEqual(len(self.sahte.yuklemeler), 2)

    def test_var_olanlar_atlanir_eksik_olan_tamamlanir(self):
        # Grup ve Pro aylık önceden elle kurulmuş; yalnızca eksikler eklenmeli
        s = self.sahte
        s.gruplar['GRPX'] = {'referenceName': 'AilemNerede Paketler'}
        s.grup_surumleri['GVX'] = {'grup': 'GRPX', 'state': 'PREPARE_FOR_SUBMISSION', 'version': 1}
        s.grup_yerel['GLX'] = {'surum': 'GVX', 'locale': 'tr', 'name': 'Elle yazılmış'}
        s.abonelikler['SUBX'] = {'productId': 'ailemnerede_pro_aylik', 'name': 'x', 'grup': 'GRPX', 'state': 'MISSING_METADATA'}
        self.kurulum().calistir()
        self.assertEqual(len(s.gruplar), 1)
        self.assertEqual(len(s.grup_surumleri), 1)
        self.assertEqual(s.grup_yerel['GLX']['name'], 'Elle yazılmış')  # var olan değiştirilmez
        self.assertEqual(sorted(v['locale'] for v in s.grup_yerel.values()), ['en-US', 'tr'])
        self.assertEqual(sorted(v['productId'] for v in s.abonelikler.values()), ['ailemnerede_pro_aylik', 'ailemnerede_pro_yillik'])
        self.assertEqual(len(s.postlar('/v1/subscriptions')), 1)

    def test_var_olan_fiyat_asla_degistirilmez(self):
        s = self.sahte
        s.gruplar['GRPX'] = {'referenceName': 'AilemNerede Paketler'}
        s.abonelikler['SUBX'] = {'productId': 'ailemnerede_pro_aylik', 'name': 'x', 'grup': 'GRPX', 'state': 'MISSING_METADATA'}
        eski = next(k for k, v in s.fiyat_noktalari.items() if v['bolge'] == 'TUR' and v['customerPrice'] == '79.99')
        s.fiyatlar['PRX'] = {'abonelik': 'SUBX', 'nokta': eski, 'bolge': 'TUR'}
        self.kurulum().calistir()
        tur = [v for v in s.fiyatlar.values() if v['abonelik'] == 'SUBX' and v['bolge'] == 'TUR']
        self.assertEqual(len(tur), 1)
        self.assertEqual(tur[0]['nokta'], eski)
        self.assertEqual(len([v for v in s.fiyatlar.values() if v['abonelik'] == 'SUBX']), 5)
        self.assertNotIn(('DELETE', '/v1/subscriptionPrices/PRX'), s.yollar())
        self.assertIn('79.99', self.metin())  # fark raporlanır

    def test_onaylanmamis_fiyat_kurulmaz(self):
        k = self.kurulum(spec=ornek_spec(onaylandi=False))
        with self.assertRaises(aa.Durdur) as h:
            k.fiyatlar('SUB1', k.secilen[0])
        self.assertIn('onaylandi', str(h.exception))
        self.assertEqual(self.sahte.cagrilar, [])  # Apple'a hiç sorulmadan durur
        k.calistir()
        self.assertEqual(self.sahte.postlar('/v1/subscriptionPrices'), [])
        self.assertEqual(self.sahte.postlar('/v1/subscriptionIntroductoryOffers'), [])
        self.assertTrue(any('onaylandi' in e for e in k.eksik), k.eksik)
        # fiyat dışındaki adımlar yine yapılır
        self.assertEqual(len(self.sahte.abonelikler), 2)
        self.assertEqual(len(self.sahte.satis), 2)

    def test_tur_fiyati_tam_eslesmezse_durur(self):
        spec = ornek_spec()
        spec['urunler'][2]['fiyat']['TUR'] = '99.98'  # Apple'da böyle bir nokta yok; yuvarlanmamalı
        k = self.kurulum(spec=spec)
        k.calistir()
        aylik = next(kk for kk, v in self.sahte.abonelikler.items() if v['productId'] == 'ailemnerede_pro_aylik')
        self.assertEqual([v for v in self.sahte.fiyatlar.values() if v['abonelik'] == aylik], [])  # USA dahil hiçbiri
        self.assertTrue(any('99.98' in e for e in k.hatalar), k.hatalar)
        with self.assertRaises(aa.Durdur):
            k.fiyatlar(aylik, k.secilen[0])

    def test_usd_tabani_tam_eslesmezse_durur(self):
        spec = ornek_spec()
        spec['urunler'][3]['fiyat']['USD'] = '19.95'
        k = self.kurulum(spec=spec)
        k.calistir()
        yillik = next(kk for kk, v in self.sahte.abonelikler.items() if v['productId'] == 'ailemnerede_pro_yillik')
        self.assertEqual([v for v in self.sahte.fiyatlar.values() if v['abonelik'] == yillik], [])
        self.assertTrue(any('19.95' in e for e in k.hatalar), k.hatalar)

    def test_sayfalama_tum_ulkeleri_toplar(self):
        self.sahte.sayfa_boyu = 2
        self.kurulum().calistir()
        for v in self.sahte.satis.values():
            self.assertEqual(sorted(v['bolgeler']), sorted(self.sahte.bolgeler))
        self.assertEqual(len(self.sahte.fiyatlar), 10)
        self.assertEqual(len(self.sahte.denemeler), 10)

    def test_denemesiz_tanimda_deneme_kurulmaz(self):
        spec = ornek_spec()
        del spec['deneme']
        k = self.kurulum(spec=spec)
        k.calistir()
        self.assertEqual(self.sahte.postlar('/v1/subscriptionIntroductoryOffers'), [])
        self.assertEqual(len(self.sahte.fiyatlar), 10)
        self.assertEqual(k.hatalar, [])

    def test_fiyat_sorgulari_yalniz_pesin_plan_turunde(self):
        # Aboneliklerde 12 ay taahhütlü aylık ödeme (MONTHLY) noktaları da var; yıllık ürün UPFRONT noktasıyla kurulmalı
        self.kurulum().calistir()
        sorgular = [(y, q) for m, y, q, _ in self.sahte.cagrilar if m == 'GET'
                    and (y.endswith('/pricePoints') or y.endswith('/equalizations') or y.endswith('/prices'))]
        self.assertTrue(sorgular)
        for y, q in sorgular:
            self.assertEqual(q.get('filter[planType]'), 'UPFRONT', y)

    def test_fiyat_yalniz_satistaki_ulkelere_turkiye_ve_abd_once(self):
        # Pro aylık App Store Connect'te elle yalnızca Türkiye'de satışa açılmış
        s = self.sahte
        s.gruplar['GRPX'] = {'referenceName': 'AilemNerede Paketler'}
        s.abonelikler['SUBX'] = {'productId': 'ailemnerede_pro_aylik', 'name': 'x', 'grup': 'GRPX', 'state': 'MISSING_METADATA'}
        s.satis['AVX'] = {'abonelik': 'SUBX', 'planType': 'UPFRONT', 'bolgeler': ['TUR']}
        k = self.kurulum()
        k.calistir()
        self.assertEqual([v['bolge'] for v in s.fiyatlar.values() if v['abonelik'] == 'SUBX'], ['TUR'])
        self.assertFalse([h for h in k.hatalar if 'pro_aylik: fiyat' in h], k.hatalar)
        self.assertIn('satışta değil', self.metin())
        yillik = [s.fiyat_noktalari[g['data']['relationships']['subscriptionPricePoint']['data']['id']]['bolge']
                  for g in s.postlar('/v1/subscriptionPrices')][1:]
        self.assertEqual(yillik[:2], ['TUR', 'USA'])

    def test_bir_ulkedeki_hata_digerlerini_durdurmaz(self):
        def kural(m, y, g):
            if m == 'POST' and y == '/v1/subscriptionPrices':
                nokta = g['data']['relationships']['subscriptionPricePoint']['data']['id']
                if self.sahte.fiyat_noktalari[nokta]['bolge'] == 'DEU':
                    return SahteYanit(409, {'errors': [{'code': 'ENTITY_ERROR', 'detail': 'DEU olmadı'}]})
            return None
        self.sahte.hata_kurali = kural
        k = self.kurulum()
        k.calistir()
        self.assertEqual(len(self.sahte.fiyatlar), 8)  # 2 abonelik x 4 ülke (DEU hariç)
        self.assertTrue(any('DEU' in h for h in k.hatalar), k.hatalar)
        # Deneme fiyatı olan her ülkeye kurulur
        self.assertEqual(len(self.sahte.denemeler), 8)

    def test_islenmekte_olan_ekran_goruntusu_silinmez(self):
        s = self.sahte
        s.gruplar['GRPX'] = {'referenceName': 'AilemNerede Paketler'}
        s.abonelikler['SUBX'] = {'productId': 'ailemnerede_pro_aylik', 'name': 'x', 'grup': 'GRPX', 'state': 'MISSING_METADATA'}
        s.ekranlar['SSX'] = {'abonelik': 'SUBX', 'fileName': 'pro.png', 'fileSize': len(PNG), 'durum': 'UPLOAD_COMPLETE',
                             'sourceFileChecksum': hashlib.md5(PNG).hexdigest()}
        k = self.kurulum()
        k.calistir()
        self.assertNotIn(('DELETE', '/v1/subscriptionAppStoreReviewScreenshots/SSX'), s.yollar())
        self.assertEqual([g for g in s.postlar('/v1/subscriptionAppStoreReviewScreenshots')
                          if g['data']['relationships']['subscription']['data']['id'] == 'SUBX'], [])
        self.assertTrue(any('işleniyor' in e for e in k.eksik), k.eksik)
        # Yarım kalmış (FAILED) yükleme silinip yeniden yüklenir
        s.ekranlar['SSX']['durum'] = 'FAILED'
        self.kurulum().calistir()
        self.assertIn(('DELETE', '/v1/subscriptionAppStoreReviewScreenshots/SSX'), s.yollar())
        self.assertEqual(next(v for v in s.ekranlar.values() if v['abonelik'] == 'SUBX')['durum'], 'COMPLETE')

    def test_takili_ekran_goruntusu_istenince_yeniden_yuklenir(self):
        # Apple'da saatlerce UPLOAD_COMPLETE'te kalan görsel yalnızca açıkça istenince silinip yeniden yüklenir;
        # işlenmiş (COMPLETE) görsellere dokunulmaz
        s = self.sahte
        s.gruplar['GRPX'] = {'referenceName': 'AilemNerede Paketler'}
        s.abonelikler['SUBX'] = {'productId': 'ailemnerede_pro_aylik', 'name': 'x', 'grup': 'GRPX', 'state': 'MISSING_METADATA'}
        s.abonelikler['SUBY'] = {'productId': 'ailemnerede_pro_yillik', 'name': 'y', 'grup': 'GRPX', 'state': 'READY_TO_SUBMIT'}
        md5 = hashlib.md5(PNG).hexdigest()
        s.ekranlar['SSX'] = {'abonelik': 'SUBX', 'fileName': 'pro.png', 'fileSize': len(PNG), 'durum': 'UPLOAD_COMPLETE',
                             'sourceFileChecksum': md5}
        s.ekranlar['SSY'] = {'abonelik': 'SUBY', 'fileName': 'pro.png', 'fileSize': len(PNG), 'durum': 'COMPLETE',
                             'sourceFileChecksum': md5}
        k = self.kurulum()
        k.ekran_yenile = True
        k.calistir()
        self.assertIn(('DELETE', '/v1/subscriptionAppStoreReviewScreenshots/SSX'), s.yollar())
        self.assertNotIn(('DELETE', '/v1/subscriptionAppStoreReviewScreenshots/SSY'), s.yollar())
        self.assertEqual(next(v for v in s.ekranlar.values() if v['abonelik'] == 'SUBX')['durum'], 'COMPLETE')
        self.assertTrue(any('ailemnerede_pro_aylik: inceleme ekran görüntüsü yüklendi' in y for y in k.yapilan), k.yapilan)

    def test_ekran_yenile_secenegi_komut_satirindan_gecer(self):
        spec_yolu = os.path.join(self.kok, 'spec.json')
        with open(spec_yolu, 'w', encoding='utf-8') as f:
            json.dump(ornek_spec(), f)
        s = self.sahte
        s.gruplar['GRPX'] = {'referenceName': 'AilemNerede Paketler'}
        s.abonelikler['SUBX'] = {'productId': 'ailemnerede_pro_aylik', 'name': 'x', 'grup': 'GRPX', 'state': 'MISSING_METADATA'}
        s.ekranlar['SSX'] = {'abonelik': 'SUBX', 'fileName': 'pro.png', 'fileSize': len(PNG), 'durum': 'UPLOAD_COMPLETE',
                             'sourceFileChecksum': hashlib.md5(PNG).hexdigest()}
        aa.main(['kur', '--spec', spec_yolu, '--ekran-yenile'], asc=self.asc, kok=self.kok, yaz=self.yaz)
        self.assertIn(('DELETE', '/v1/subscriptionAppStoreReviewScreenshots/SSX'), s.yollar())

    def test_ayni_ekran_goruntusu_yeniden_yuklenmez_farkli_olan_bildirilir(self):
        self.kurulum().calistir()
        with open(os.path.join(self.kok, 'gorsel', 'pro.png'), 'wb') as f:
            f.write(PNG + b'yeni')
        self.sahte.cagrilar.clear()
        self.kurulum().calistir()
        self.assertEqual(self.yazmalar(), [])
        self.assertIn('farklı', self.metin())


class AscTesti(Temel):
    def test_jwt_15_dakikada_yenilenir(self):
        self.asc.istek('GET', '/v1/apps', params={'filter[bundleId]': 'net.balkay.ailemnerede'})
        self.asc.istek('GET', '/v1/apps', params={'filter[bundleId]': 'net.balkay.ailemnerede'})
        self.assertEqual(self.anahtarlar, 1)
        self.saat[0] += 14 * 60
        self.asc.istek('GET', '/v1/territories')
        self.assertEqual(self.anahtarlar, 1)
        self.saat[0] += 2 * 60
        self.asc.istek('GET', '/v1/territories')
        self.assertEqual(self.anahtarlar, 2)

    def test_429_bekleyip_tekrar_dener(self):
        kalan = [2]

        def kural(m, yol, g):
            if yol == '/v1/territories' and kalan[0] > 0:
                kalan[0] -= 1
                return SahteYanit(429, {'errors': []}, {'Retry-After': '7'})
            return None
        self.sahte.hata_kurali = kural
        _, r = self.asc.istek('GET', '/v1/territories')
        self.assertEqual(len(r['data']), 5)
        self.assertEqual(self.beklemeler, [7, 7])

    def test_hata_anlasilir_firlatilir(self):
        self.sahte.hata_kurali = lambda m, y, g: SahteYanit(403, {'errors': [{'detail': 'yetki yok'}]})
        with self.assertRaises(aa.AscHatasi) as h:
            self.asc.istek('GET', '/v1/territories')
        self.assertEqual(h.exception.kod, 403)
        self.assertIn('yetki yok', str(h.exception))


class KorumaTesti(Temel):
    def test_incelemedeki_surum_varken_reddeder(self):
        for durum in ('WAITING_FOR_REVIEW', 'IN_REVIEW'):
            self.sahte.surumler = [{'id': 'V0', 'versionString': '1.2.0', 'appStoreState': durum}]
            with self.assertRaises(aa.Durdur) as h:
                aa.inceleme_korumasi(self.asc, 'APP1')
            self.assertIn(durum, str(h.exception))
        self.sahte.surumler = [{'id': 'V0', 'versionString': '1.1.0', 'appStoreState': 'READY_FOR_SALE'},
                               {'id': 'V1', 'versionString': '1.2.0', 'appStoreState': 'PREPARE_FOR_SUBMISSION'}]
        aa.inceleme_korumasi(self.asc, 'APP1')

    def test_main_kur_incelemedeyken_hicbir_sey_yazmaz(self):
        self.sahte.surumler = [{'id': 'V0', 'versionString': '1.2.0', 'appStoreState': 'WAITING_FOR_REVIEW'}]
        spec_yolu = os.path.join(self.kok, 'spec.json')
        with open(spec_yolu, 'w', encoding='utf-8') as f:
            json.dump(ornek_spec(), f)
        for islem in ('kur', 'gonder-ekle', 'koruma'):
            kod = aa.main([islem, '--urunler', 'pro', '--spec', spec_yolu], asc=self.asc, kok=self.kok, yaz=self.yaz)
            self.assertEqual(kod, 1, islem)
        self.assertEqual(self.yazmalar(), [])
        self.assertIn('incelemede', self.metin())

    def test_kur_urun_seciminden_bagimsiz_hepsini_seviye_sirasiyla_kurar(self):
        # Boş grupta önce Gold (seviye 1), sonra Pro (seviye 2): seviyeler Apple'da ardışık kalır
        spec_yolu = os.path.join(self.kok, 'spec.json')
        with open(spec_yolu, 'w', encoding='utf-8') as f:
            json.dump(ornek_spec(), f)
        kod = aa.main(['kur', '--urunler', 'pro', '--spec', spec_yolu], asc=self.asc, kok=self.kok, yaz=self.yaz)
        self.assertEqual(kod, 0, self.metin())
        kurulan = [(g['data']['attributes']['productId'], g['data']['attributes']['groupLevel'])
                   for g in self.sahte.postlar('/v1/subscriptions')]
        self.assertEqual(kurulan, [('ailemnerede_gold_aylik', 1), ('ailemnerede_gold_yillik', 1),
                                   ('ailemnerede_pro_aylik', 2), ('ailemnerede_pro_yillik', 2)])

    def test_durum_salt_okunur_ve_tablo_basar(self):
        self.kurulum().calistir()
        self.sahte.cagrilar.clear()
        self.cikti.clear()
        spec_yolu = os.path.join(self.kok, 'spec.json')
        with open(spec_yolu, 'w', encoding='utf-8') as f:
            json.dump(ornek_spec(), f)
        self.sahte.surumler = [{'id': 'V0', 'versionString': '1.2.0', 'appStoreState': 'IN_REVIEW'}]
        kod = aa.main(['durum', '--spec', spec_yolu], asc=self.asc, kok=self.kok, yaz=self.yaz)
        self.assertEqual(kod, 0)
        self.assertEqual(self.yazmalar(), [])
        m = self.metin()
        self.assertIn('ailemnerede_pro_aylik', m)
        self.assertIn('ailemnerede_gold_yillik', m)
        self.assertIn('yok', m)  # Gold henüz kurulmadı
        self.assertIn('99.99', m)
        self.assertIn('IN_REVIEW', m)


def hazir_magaza(sahte, gold=True):
    """Kurulmuş, incelemeye hazır grup ve abonelikler."""
    sahte.gruplar['GRP1'] = {'referenceName': 'AilemNerede Paketler'}
    sahte.grup_surumleri['GV1'] = {'grup': 'GRP1', 'state': 'PREPARE_FOR_SUBMISSION', 'version': 1}
    urunler = ['ailemnerede_pro_aylik', 'ailemnerede_pro_yillik'] + (['ailemnerede_gold_aylik', 'ailemnerede_gold_yillik'] if gold else [])
    for i, pid in enumerate(urunler):
        sahte.abonelikler[f'S{i}'] = {'productId': pid, 'name': pid, 'grup': 'GRP1', 'state': 'READY_TO_SUBMIT'}
        sahte.ab_surumleri[f'SV{i}'] = {'abonelik': f'S{i}', 'state': 'PREPARE_FOR_SUBMISSION', 'version': 1}
    sahte.gonderimler['RS1'] = {'state': 'READY_FOR_REVIEW'}
    sahte.gonderim_ogeleri['IT0'] = {'gonderim': 'RS1', 'tur': 'appStoreVersion', 'hedef': 'VER1'}


class GonderimeEkleTesti(Temel):
    def ekle(self, urunler='pro'):
        spec = ornek_spec()
        return aa.gonderime_ekle(self.asc, 'APP1', 'RS1', spec, aa.secilen_urunler(spec, urunler), yaz=self.yaz)

    def test_grup_ve_secilen_abonelik_surumleri_eklenir(self):
        hazir_magaza(self.sahte)
        eklenen = self.ekle('pro')
        self.assertEqual(eklenen, [('subscriptionGroupVersion', 'GV1'), ('subscriptionVersion', 'SV0'), ('subscriptionVersion', 'SV1')])
        ogeler = sorted((v['tur'], v['hedef']) for v in self.sahte.gonderim_ogeleri.values())
        self.assertEqual(ogeler, [('appStoreVersion', 'VER1'), ('subscriptionGroupVersion', 'GV1'),
                                  ('subscriptionVersion', 'SV0'), ('subscriptionVersion', 'SV1')])
        for g in self.sahte.postlar('/v1/reviewSubmissionItems'):
            self.assertEqual(g['data']['relationships']['reviewSubmission']['data'], {'type': 'reviewSubmissions', 'id': 'RS1'})
        # Gold seçilmedi: Gold sürümleri eklenmez
        self.assertNotIn('SV2', [v['hedef'] for v in self.sahte.gonderim_ogeleri.values()])

    def test_var_olan_ogeler_atlanir(self):
        hazir_magaza(self.sahte)
        self.ekle('pro')
        self.sahte.cagrilar.clear()
        self.assertEqual(self.ekle('pro'), [])
        self.assertEqual(self.sahte.postlar('/v1/reviewSubmissionItems'), [])
        self.assertEqual(len(self.ekle('pro+gold')), 2)

    def test_hazir_olmayan_abonelik_reddedilir(self):
        hazir_magaza(self.sahte)
        self.sahte.abonelikler['S1']['state'] = 'MISSING_METADATA'
        with self.assertRaises(aa.Durdur) as h:
            self.ekle('pro')
        self.assertIn('ailemnerede_pro_yillik', str(h.exception))
        self.assertIn('MISSING_METADATA', str(h.exception))
        self.assertEqual(self.sahte.postlar('/v1/reviewSubmissionItems'), [])

    def test_apple_reddederse_elle_yol_anlatilir(self):
        hazir_magaza(self.sahte)
        self.sahte.hata_kurali = lambda m, y, g: (SahteYanit(409, {'errors': [{'code': 'STATE_ERROR.SUBSCRIPTION_SUBMISSION_REQUIRES_GROUP_VERSION'}]})
                                                  if m == 'POST' and y == '/v1/reviewSubmissionItems' else None)
        with self.assertRaises(aa.Durdur) as h:
            self.ekle('pro')
        mesaj = str(h.exception)
        self.assertIn('STATE_ERROR', mesaj)
        self.assertIn('elle', mesaj.lower())
        self.assertIn('Abonelikler', mesaj)

    def test_main_gonder_ekle_taslak_kurar_gondermez(self):
        hazir_magaza(self.sahte)
        self.sahte.gonderimler.clear()
        self.sahte.gonderim_ogeleri.clear()
        spec_yolu = os.path.join(self.kok, 'spec.json')
        with open(spec_yolu, 'w', encoding='utf-8') as f:
            json.dump(ornek_spec(), f)
        with open(os.path.join(self.kok, 'pubspec.yaml'), 'w') as f:
            f.write('name: x\nversion: 1.2.0+5\n')
        kod = aa.main(['gonder-ekle', '--urunler', 'pro', '--spec', spec_yolu], asc=self.asc, kok=self.kok, yaz=self.yaz,
                      pubspec=os.path.join(self.kok, 'pubspec.yaml'))
        self.assertEqual(kod, 0, self.metin())
        self.assertEqual(len(self.sahte.gonderimler), 1)
        gid = next(iter(self.sahte.gonderimler))
        self.assertEqual(self.sahte.gonderimler[gid]['state'], 'READY_FOR_REVIEW')  # gönderilmedi
        ogeler = sorted((v['tur'], v['hedef']) for v in self.sahte.gonderim_ogeleri.values())
        self.assertEqual(ogeler, [('appStoreVersion', 'VER1'), ('subscriptionGroupVersion', 'GV1'),
                                  ('subscriptionVersion', 'SV0'), ('subscriptionVersion', 'SV1')])


if __name__ == '__main__':
    unittest.main()
