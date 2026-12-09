#!/usr/bin/env python3
"""guncelle.bat denemesi için sahte GitHub sunucusu (yalnızca CI'da, 127.0.0.1 üzerinde).

Kullanım: guncelleyici_sahte_github.py <port> <klasör> <günlük dosyası>
Beklenen anahtar AN_SAHTE_ANAHTAR ortam değişkeninden okunur (komut satırında görünmesin).

  /repos/<sahip>/<ad>/releases/tags/<etiket>  klasörün kökündeki dosyaları sürüm varlıkları olarak listeler
  /repos/<sahip>/<ad>/releases/assets/<id>    Accept: application/octet-stream ise /indir/<ad> adresine yönlendirir
  /repos/<sahip>/<ad>/zipball/<dal>           /indir/kaynak/<dal>.zip adresine yönlendirir
  /indir/<yol>                                indirme sunucusu (S3 gibi): Authorization başlığı gelirse 400
  /<yol>                                      klasördeki dosya (anahtarsız, herkese açık adres gibi)

API istekleri anahtar ister: anahtar yoksa 404 (GitHub gizli depoda böyle yapar), yanlışsa 401.
Her istek günlüğe "GET <yol> yetki=yok|dogru|yanlis" olarak yazılır; anahtarın kendisi yazılmaz.
"""
import json
import os
import re
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlsplit

PORT = int(sys.argv[1])
KLASOR = os.path.abspath(sys.argv[2])
GUNLUK = sys.argv[3]
ANAHTAR = os.environ.get('AN_SAHTE_ANAHTAR', '')
KILIT = threading.Lock()


def varliklar():
    adlar = sorted(a for a in os.listdir(KLASOR) if os.path.isfile(os.path.join(KLASOR, a)))
    return {i + 1: ad for i, ad in enumerate(adlar)}


class Isleyici(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def yetki(self):
        deger = self.headers.get('Authorization')
        if deger is None:
            return 'yok'
        return 'dogru' if ANAHTAR and deger == 'Bearer ' + ANAHTAR else 'yanlis'

    def yanit(self, kod, govde=b'', tur='application/json; charset=utf-8', ek=None):
        self.send_response(kod)
        self.send_header('Content-Type', tur)
        self.send_header('Content-Length', str(len(govde)))
        for k, v in (ek or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(govde)

    def json(self, kod, veri):
        self.yanit(kod, json.dumps(veri).encode())

    def dosya(self, yol):
        tam = os.path.abspath(os.path.join(KLASOR, yol))
        if not tam.startswith(KLASOR + os.sep) or not os.path.isfile(tam):
            return self.json(404, {'message': 'Not Found'})
        with open(tam, 'rb') as f:
            self.yanit(200, f.read(), 'application/octet-stream')

    def do_GET(self):
        yol = unquote(urlsplit(self.path).path)
        yetki = self.yetki()
        with KILIT, open(GUNLUK, 'a', encoding='utf-8') as g:
            g.write(f'GET {yol} yetki={yetki}\n')

        if yol.startswith('/indir/'):
            if yetki != 'yok':
                return self.yanit(400, b'<Error>Only one auth mechanism allowed</Error>', 'application/xml')
            return self.dosya(yol[len('/indir/'):])

        m = re.fullmatch(r'/repos/[^/]+/[^/]+/(releases/tags/[^/]+|releases/assets/(\d+)|zipball/([^/]+))', yol)
        if not m:
            return self.dosya(yol.lstrip('/'))
        if yetki == 'yok':
            return self.json(404, {'message': 'Not Found'})
        if yetki == 'yanlis':
            return self.json(401, {'message': 'Bad credentials'})

        kok = f'http://127.0.0.1:{PORT}'
        if m.group(3):
            return self.yanit(302, ek={'Location': f'{kok}/indir/kaynak/{m.group(3)}.zip?imza=sahte'})
        if m.group(2):
            ad = varliklar().get(int(m.group(2)))
            if ad is None:
                return self.json(404, {'message': 'Not Found'})
            if self.headers.get('Accept') != 'application/octet-stream':
                return self.json(200, {'id': int(m.group(2)), 'name': ad})
            return self.yanit(302, ek={'Location': f'{kok}/indir/{ad}?imza=sahte'})
        self.json(200, {'tag_name': yol.rsplit('/', 1)[1], 'assets': [
            {'id': i, 'name': ad, 'url': f'{kok}{yol.split("/releases/")[0]}/releases/assets/{i}'}
            for i, ad in varliklar().items()]})


ThreadingHTTPServer(('127.0.0.1', PORT), Isleyici).serve_forever()
