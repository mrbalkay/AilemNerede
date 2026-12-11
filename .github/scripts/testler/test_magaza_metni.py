"""Mağaza metinleri ile uygulama sürümünün uyumu (ağ yok).

app/magaza/metadata elle çalıştırılan magaza.yml ile pubspec sürümüne olduğu gibi yüklenir: inceleme notu
o sürümün gerçekte yaptığını anlatmalı. Aboneliksiz sürümlerin (1.1.0, 1.2.0) notu satın alma yolu anlatmaz;
abonelikli sürümün (1.2.5 ve sonrası) notu app/magaza/abonelik/inceleme-notu-planlar.txt'deki satın alma
metnini taşır. Sürüm notları yalnızca açık özellikleri anlatır (kaza algılama ve Gold bayrakları kapalı).
"""
import os
import sys
import unittest

BURASI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(BURASI))

import asc_abonelik as aa  # noqa: E402

# Uygulama içi satın alması olmayan (Pro'nun "Çok yakında" göründüğü) sürümler
ABONELIKSIZ_SURUMLER = ('1.1.0', '1.2.0')
# Pro aboneliğinin ve sade görünümün ilk geldiği sürüm: notu bunları anlatır (sonraki sürümler yenilikleri)
PRO_ILK_SURUM = '1.2.5'

# App Store Connect sınırı: inceleme notu ve "What's New" en çok 4000 karakter
APPLE_SINIRI = 4000

DILLER = ('tr', 'en-US')


def oku(*yol):
    with open(os.path.join(aa.KOK, *yol), encoding='utf-8') as f:
        return f.read()


def surum():
    return aa.pubspec_surumu(os.path.join(aa.KOK, 'app', 'pubspec.yaml'))


def inceleme_notu():
    return oku('app', 'magaza', 'metadata', 'review_information', 'notes.txt')


def surum_notu(dil):
    return oku('app', 'magaza', 'metadata', dil, 'release_notes.txt')


def taslak_metni():
    """inceleme-notu-planlar.txt, # ile başlayan açıklama satırları olmadan"""
    satirlar = oku('app', 'magaza', 'abonelik', 'inceleme-notu-planlar.txt').splitlines()
    return '\n'.join(s for s in satirlar if not s.startswith('#')).strip()


class IncelemeNotuTesti(unittest.TestCase):
    def test_aboneliksiz_surumun_notu_satin_alma_anlatmaz(self):
        notu = inceleme_notu()
        if surum() not in ABONELIKSIZ_SURUMLER:
            self.skipTest(f'{surum()} abonelikli sürüm')
        self.assertNotIn('Restore purchases', notu)
        self.assertNotIn('auto-renewable subscription, monthly', notu)
        self.assertIn('cannot be bought', notu)
        self.assertIn('no in-app purchases', notu)

    def test_abonelikli_surumun_notu_hazir(self):
        taslak = taslak_metni()
        self.assertIn('Restore purchases', taslak)
        self.assertIn('Manage subscription', taslak)

    def test_abonelikli_surumun_notu_satin_alma_yolunu_anlatir(self):
        if surum() in ABONELIKSIZ_SURUMLER:
            self.skipTest(f'{surum()} aboneliksiz sürüm')
        notu = inceleme_notu()
        # Satın alma yolu, sandbox, geri yükleme, yönetim ve çemberin tamamını kapsama
        self.assertIn('auto-renewable subscription', notu)
        self.assertIn('Me > Plans > Pro', notu)
        self.assertIn('sandbox', notu)
        self.assertIn('Restore purchases', notu)
        self.assertIn('Manage subscription', notu)
        self.assertIn('whole family circle', notu)
        # Aboneliksiz sürümün cümleleri kalmamalı
        self.assertNotIn('no in-app purchases', notu)
        self.assertNotIn('Pro is coming soon', notu)
        self.assertNotIn('Coming very soon', notu)
        self.assertNotIn('Everything in this build is free', notu)
        # Gold bu sürümde satılmaz
        self.assertIn('Gold is shown as "Coming soon" and cannot be bought', notu)

    def test_abonelikli_surumun_notu_taslak_paragraflarini_tasir(self):
        if surum() in ABONELIKSIZ_SURUMLER:
            self.skipTest(f'{surum()} aboneliksiz sürüm')
        notu = inceleme_notu()
        for paragraf in taslak_metni().split('\n\n'):
            baslik = paragraf.splitlines()[0]
            self.assertIn(baslik, notu, f'taslağın "{baslik}" bölümü notta yok')

    def test_abonelikli_surumun_notu_taslakla_ayni(self):
        if surum() in ABONELIKSIZ_SURUMLER:
            self.skipTest(f'{surum()} aboneliksiz sürüm')
        notu = inceleme_notu()
        for paragraf in taslak_metni().split('\n\n'):
            self.assertIn(paragraf, notu, 'notes.txt ile inceleme-notu-planlar.txt aynı metni taşımalı')

    def test_pro_ozelliklerinin_nerede_gorulecegi_yazili(self):
        # İncelemeci Pro'yu alınca vaat edilenleri (sürüş raporu) nerede göreceğini ve demo verisinin sınırını bilmeli
        taslak = taslak_metni()
        self.assertIn('Driving report', taslak)
        self.assertIn('tap Emma or Leo', taslak)
        self.assertIn('sample trips', taslak)
        self.assertIn('90 days', taslak)

    def test_baska_hesapta_geri_yukleme_aciklanir(self):
        # Abonelik onu satın alan hesaba bağlı (409 subscription_in_use): yeni hesapta geri yükleme bunu söyler
        taslak = taslak_metni()
        self.assertIn('linked to the Ailem Nerede? account that bought it', taslak)

    def test_demo_hesap_ve_hesap_silme_bilgisi_korunur(self):
        notu = inceleme_notu()
        for metin in ('DEMO ACCOUNT', '"Alex"', '"Demo Family"', 'Emma and Leo', 'ACCOUNT DELETION', 'Delete my account'):
            self.assertIn(metin, notu)

    def test_sade_gorunume_nasil_ulasilacagi_yazili(self):
        notu = inceleme_notu()
        self.assertIn('SIMPLE VIEW', notu)
        self.assertIn('Me > Simple view', notu)
        self.assertIn('Back to normal view', notu)

    def test_inceleme_notu_apple_sinirinda(self):
        # Karakter de bayt da: App Store Connect'in hangisini saydığına bağlı kalmayalım
        self.assertLessEqual(len(inceleme_notu()), APPLE_SINIRI)
        self.assertLessEqual(len(inceleme_notu().encode('utf-8')), APPLE_SINIRI)


class SurumNotuTesti(unittest.TestCase):
    def test_surum_notlari_apple_sinirinda(self):
        for dil in DILLER:
            with self.subTest(dil=dil):
                metin = surum_notu(dil)
                self.assertTrue(metin.strip())
                self.assertLessEqual(len(metin.encode('utf-8')), APPLE_SINIRI)

    def test_kapali_ozellikler_anlatilmaz(self):
        # crash_detection, gold_sale kapalı; Gold ve sigorta ön gösterimi sürüm notunda vaat edilmez
        yasak = ('kaza', 'crash', 'gold', 'sigorta', 'insurance', 'sohbet', 'chat')
        for dil in DILLER:
            metin = surum_notu(dil).lower()
            for kelime in yasak:
                with self.subTest(dil=dil, kelime=kelime):
                    self.assertNotIn(kelime, metin)

    def test_sade_gorunum_anlatilir(self):
        if surum() != PRO_ILK_SURUM:
            self.skipTest(f'sade görünüm {PRO_ILK_SURUM} ile geldi')
        self.assertIn('Sade görünüm', surum_notu('tr'))
        self.assertIn('İyiyim', surum_notu('tr'))
        self.assertIn('Simple view', surum_notu('en-US'))
        self.assertIn("I'm OK", surum_notu('en-US'))

    def test_abonelikli_surumun_notu_pro_anlatir(self):
        if surum() != PRO_ILK_SURUM:
            self.skipTest(f'Pro {PRO_ILK_SURUM} ile geldi')
        tr, en = surum_notu('tr'), surum_notu('en-US')
        self.assertIn('Pro', tr)
        self.assertIn('Ben > Paketler', tr)
        self.assertIn('Pro', en)
        self.assertIn('Me > Plans', en)
        # Ücretsiz özellikler ücretsiz kalır
        self.assertIn('ücretsiz', tr)
        self.assertIn('free', en)

    def test_deprem_dudugu_anlatilir(self):
        if surum() != '1.2.6':
            self.skipTest('deprem düdüğü 1.2.6 ile geldi')
        self.assertIn('Deprem düdüğü', surum_notu('tr'))
        self.assertIn('Earthquake whistle', surum_notu('en-US'))
        # Apple 2.5.4: arka plan sesi kullanımı inceleme notunda açıklanır
        self.assertIn('background audio', oku('app', 'magaza', 'metadata', 'review_information', 'notes.txt'))


class AciklamaTesti(unittest.TestCase):
    """App Store açıklaması: abonelikli sürümde isteğe bağlı Pro aboneliği ve koşulları (Apple 3.1.2)"""

    def aciklama(self, dil):
        return oku('app', 'magaza', 'metadata', dil, 'description.txt')

    def test_aciklama_apple_sinirinda_ve_kosul_baglantisi_var(self):
        for dil, baglanti in (('tr', 'https://ailemnerede.com.tr/kosullar'), ('en-US', 'https://ailemnerede.com.tr/en/terms')):
            with self.subTest(dil=dil):
                metin = self.aciklama(dil)
                self.assertLessEqual(len(metin.encode('utf-8')), APPLE_SINIRI)
                self.assertIn(f'(EULA): {baglanti}', metin)
                for kelime in ('kaza', 'crash', 'gold'):
                    self.assertNotIn(kelime, metin.lower())

    def test_abonelikli_surumun_aciklamasi_proyu_ve_yenilemeyi_anlatir(self):
        if surum() in ABONELIKSIZ_SURUMLER:
            self.skipTest(f'{surum()} aboneliksiz sürüm')
        tr, en = self.aciklama('tr'), self.aciklama('en-US')
        self.assertIn('PRO', tr)
        self.assertIn('kendiliğinden yenilenir', tr)
        self.assertIn('en az 24 saat önce', tr)
        self.assertIn('PRO', en)
        self.assertIn('renews automatically', en)
        self.assertIn('at least 24 hours before', en)


if __name__ == '__main__':
    unittest.main()
