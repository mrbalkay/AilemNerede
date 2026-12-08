import 'dart:async';

import 'package:ailemnerede/map/resim_kaydi.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('eklenmiş resim yeniden eklenmez', () async {
    final k = ResimKaydi();
    var n = 0;
    await k.ekle('a', () async => n++);
    await k.ekle('a', () async => n++);
    expect(n, 1);
  });

  test('eklenemeyen resim kayda girmez, sonraki çağrı yeniden dener', () async {
    final k = ResimKaydi();
    var n = 0;
    await expectLater(k.ekle('a', () async {
      n++;
      throw Exception('yok');
    }), throwsException);
    await k.ekle('a', () async => n++);
    expect(n, 2);
  });

  test('aynı anda istenen resim bir kez eklenir', () async {
    final k = ResimKaydi();
    final bitir = Completer<void>();
    var n = 0;
    final a = k.ekle('a', () {
      n++;
      return bitir.future;
    });
    final b = k.ekle('a', () async => n++);
    bitir.complete();
    await Future.wait([a, b]);
    expect(n, 1);
  });

  test('stil yeniden yüklenince kayıt sıfırlanır, resimler yeniden eklenir', () async {
    final k = ResimKaydi();
    var n = 0;
    await k.ekle('a', () async => n++);
    k.sifirla();
    await k.ekle('a', () async => n++);
    expect(n, 2);
  });

  test('sıfırlamadan önce başlayan ekleme yeni stilin kaydına girmez', () async {
    final k = ResimKaydi();
    final eski = Completer<void>();
    var n = 0;
    final a = k.ekle('a', () {
      n++;
      return eski.future;
    });
    k.sifirla(); // stil yeniden yüklendi; eski ekleme önceki stile gidiyordu
    eski.complete();
    await a;
    await k.ekle('a', () async => n++);
    expect(n, 2, reason: 'yeni stile resim yeniden eklenmeli');
  });

  test('sıfırlamadan önce başlayan ekleme, sonradan başlayanın süren kaydını silmez', () async {
    final k = ResimKaydi();
    final eski = Completer<void>(), yeni = Completer<void>();
    var n = 0;
    final a = k.ekle('a', () {
      n++;
      return eski.future;
    });
    k.sifirla();
    final b = k.ekle('a', () {
      n++;
      return yeni.future;
    });
    eski.complete();
    await a;
    var cBitti = false;
    final c = k.ekle('a', () async => n++).then((_) => cBitti = true); // yeni ekleme sürüyor: ona katılmalı
    await Future<void>.delayed(Duration.zero);
    expect(cBitti, isFalse, reason: 'resim yeni stile henüz eklenmedi');
    yeni.complete();
    await Future.wait([b, c]);
    expect(n, 2);
  });

  test('geçici eklenen resim (ör. fotoğraf alınamadı) kayda girmez, sonra yeniden eklenir', () async {
    final k = ResimKaydi();
    var n = 0;
    await k.ekle('a', () async {
      n++;
      throw const GeciciResim();
    });
    await k.ekle('a', () async => n++);
    await k.ekle('a', () async => n++);
    expect(n, 2);
  });
}
