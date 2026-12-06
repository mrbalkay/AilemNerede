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
}
