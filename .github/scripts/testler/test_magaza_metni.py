"""Mağaza metinleri ile uygulama sürümünün uyumu (ağ yok).

app/magaza/metadata elle çalıştırılan magaza.yml ile pubspec sürümüne olduğu gibi yüklenir: inceleme notu
o sürümün gerçekte yaptığını anlatmalı. Abonelikler bir sürümle birlikte gönderilene kadar not satın alma
yolu anlatmaz; abonelikli sürümün notu app/magaza/abonelik/inceleme-notu-planlar.txt'de hazır bekler.
"""
import os
import sys
import unittest

BURASI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(BURASI))

import asc_abonelik as aa  # noqa: E402

# Uygulama içi satın alması olmayan (Pro'nun "Çok yakında" göründüğü) sürümler
ABONELIKSIZ_SURUMLER = ('1.1.0', '1.2.0')


def oku(*yol):
    with open(os.path.join(aa.KOK, *yol), encoding='utf-8') as f:
        return f.read()


class IncelemeNotuTesti(unittest.TestCase):
    def test_aboneliksiz_surumun_notu_satin_alma_anlatmaz(self):
        surum = aa.pubspec_surumu(os.path.join(aa.KOK, 'app', 'pubspec.yaml'))
        notu = oku('app', 'magaza', 'metadata', 'review_information', 'notes.txt')
        if surum not in ABONELIKSIZ_SURUMLER:
            self.skipTest(f'{surum} abonelikli sürüm')
        self.assertNotIn('Restore purchases', notu)
        self.assertNotIn('auto-renewable subscription, monthly', notu)
        self.assertIn('cannot be bought', notu)
        self.assertIn('no in-app purchases', notu)

    def test_abonelikli_surumun_notu_hazir(self):
        taslak = oku('app', 'magaza', 'abonelik', 'inceleme-notu-planlar.txt')
        self.assertIn('Restore purchases', taslak)
        self.assertIn('Manage subscription', taslak)


if __name__ == '__main__':
    unittest.main()
