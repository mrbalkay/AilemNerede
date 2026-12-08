#!/usr/bin/env python3
"""Ailem Nerede? bildirim seslerini üretir (özgün, sentezlenmiş; dış kaynak yok).

    python3 araclar/bildirim-sesleri.py

Çıktılar (ffmpeg gerekir):
  app/android/app/src/main/res/raw/bildirim_*.ogg   Android bildirim kanalları
  app/ios/Runner/Sesler/bildirim_*.caf              iOS (APNs "sound" ve yerel bildirim)

Hepsi aynı yumuşak çan-tokmak tınısında, Mi majör üzerine kurulu bir ses ailesidir:
  varis    yükselen arpej (Mi–Sol#–Si–Mi): biri bir yere vardı
  ayrilis  aynı notalar aşağı doğru, daha yumuşak: biri bir yerden ayrıldı
  surus    kısa-kısa-uzun ritim ve alttan taban: yolculuk bitti, araç park etti
  genel    iki notalı marka sesi (dörtlü yukarı): diğer çember bildirimleri
  acil     hızlı, parlak, tekrarlayan uyarı: SOS ve kaza
Bu dosya değiştirilip yeniden çalıştırılırsa Android kanal sesleri yalnızca yeni kanal
kimliğiyle değişir (Android kanal sesini sonradan değiştirmez): bkz. notifications.dart.
"""
import math
import os
import struct
import subprocess
import sys
import tempfile
import wave

SR = 44100
KOK = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ANDROID = os.path.join(KOK, 'app/android/app/src/main/res/raw')
IOS = os.path.join(KOK, 'app/ios/Runner/Sesler')


def nota(ad):
    """'E5', 'G#5' gibi nota adından frekans (A4 = 440 Hz)."""
    sira = {'C': -9, 'D': -7, 'E': -5, 'F': -4, 'G': -2, 'A': 0, 'B': 2}
    yari = sira[ad[0]] + (1 if '#' in ad else 0)
    oktav = int(ad[-1])
    return 440.0 * 2 ** ((yari + 12 * (oktav - 4)) / 12)


def can(frek, sure, guc=1.0, parlak=0.0):
    """Çan-tokmak tınısı: hızlı atak, kısmi seslere göre farklı sönümlenme."""
    kismi = [(1.0, 1.0, 3.2), (2.0, 0.32 + 0.25 * parlak, 5.5), (3.01, 0.10 + 0.2 * parlak, 8.0),
             (4.2, 0.05 + 0.12 * parlak, 11.0), (5.43, 0.02 + 0.08 * parlak, 14.0)]
    n = int(sure * SR)
    atak = int(0.004 * SR)
    ornek = []
    for i in range(n):
        t = i / SR
        a = min(1.0, i / atak) if atak else 1.0
        s = 0.0
        for oran, genlik, sonum in kismi:
            f = frek * oran
            if f < SR / 2:
                s += genlik * math.exp(-sonum * t) * math.sin(2 * math.pi * f * t)
        ornek.append(guc * a * s)
    return ornek


def karistir(parcalar, toplam):
    """(başlangıç saniyesi, örnekler) listesini tek kanala karıştırır."""
    out = [0.0] * int(toplam * SR)
    for bas, ornek in parcalar:
        k = int(bas * SR)
        for i, v in enumerate(ornek):
            if k + i < len(out):
                out[k + i] += v
    return out


def bitir(ornek, tepe_db):
    """Tepe seviyesine ölçekle, sona kısa bir sönüm ekle."""
    tepe = max(abs(v) for v in ornek) or 1.0
    hedef = 10 ** (tepe_db / 20)
    sonum = int(0.03 * SR)
    out = []
    for i, v in enumerate(ornek):
        g = hedef / tepe
        kalan = len(ornek) - i
        if kalan < sonum:
            g *= kalan / sonum
        out.append(v * g)
    return out


def varis():
    notalar = ['E5', 'G#5', 'B5', 'E6']
    parca = [(i * 0.085, can(nota(n), 1.2 if i == 3 else 0.5, 0.9 if i == 3 else 0.7)) for i, n in enumerate(notalar)]
    parca.append((0.255, can(nota('B4'), 1.0, 0.25)))  # alttan sıcaklık
    return bitir(karistir(parca, 1.45), -3.0)


def ayrilis():
    notalar = ['B5', 'G#5', 'E5']
    parca = [(i * 0.12, can(nota(n), 1.1 if i == 2 else 0.5, 0.8 if i == 2 else 0.65)) for i, n in enumerate(notalar)]
    parca.append((0.24, can(nota('E4'), 0.9, 0.2)))
    return bitir(karistir(parca, 1.35), -4.0)


def surus():
    parca = [
        (0.00, can(nota('F#5'), 0.35, 0.6)),
        (0.11, can(nota('F#5'), 0.35, 0.6)),
        (0.24, can(nota('B5'), 1.3, 0.85)),
        (0.24, can(nota('D#6'), 1.2, 0.35)),
        (0.24, can(nota('B3'), 1.1, 0.45)),  # taban: motor sustu
    ]
    return bitir(karistir(parca, 1.6), -3.0)


def genel():
    parca = [
        (0.00, can(nota('B5'), 0.5, 0.7)),
        (0.13, can(nota('E6'), 0.9, 0.85)),
    ]
    return bitir(karistir(parca, 1.05), -4.0)


def acil():
    parca = []
    for tekrar in range(2):
        bas = tekrar * 0.95
        for i in range(4):
            n = 'E6' if i % 2 == 0 else 'B5'
            parca.append((bas + i * 0.15, can(nota(n), 0.3, 0.9, parlak=1.0)))
            parca.append((bas + i * 0.15, can(nota(n) / 2, 0.3, 0.4, parlak=1.0)))
    return bitir(karistir(parca, 2.1), -1.0)


SESLER = {'varis': varis, 'ayrilis': ayrilis, 'surus': surus, 'genel': genel, 'acil': acil}


def yaz_wav(yol, ornek):
    with wave.open(yol, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b''.join(struct.pack('<h', max(-32767, min(32767, int(v * 32767)))) for v in ornek))


def main():
    os.makedirs(ANDROID, exist_ok=True)
    os.makedirs(IOS, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        for ad, uret in SESLER.items():
            wav = os.path.join(tmp, f'{ad}.wav')
            yaz_wav(wav, uret())
            ogg = os.path.join(ANDROID, f'bildirim_{ad}.ogg')
            caf = os.path.join(IOS, f'bildirim_{ad}.caf')
            # -bitexact ve meta verisiz: aynı girdi aynı dosyayı üretir
            ortak = ['ffmpeg', '-v', 'error', '-y', '-i', wav, '-map_metadata', '-1', '-fflags', '+bitexact']
            subprocess.run(ortak + ['-c:a', 'libvorbis', '-q:a', '5', '-flags', '+bitexact', ogg], check=True)
            subprocess.run(ortak + ['-c:a', 'pcm_s16le', '-flags', '+bitexact', caf], check=True)
            print(f'{ad}: {os.path.relpath(ogg, KOK)}, {os.path.relpath(caf, KOK)}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
