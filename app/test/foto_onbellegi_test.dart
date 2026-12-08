import 'dart:typed_data';

import 'package:ailemnerede/services/foto_onbellegi.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<String> istekler;
  setUp(() {
    FotoOnbellegi.sifirla();
    istekler = [];
    FotoOnbellegi.indir = (yol) async {
      istekler.add(yol);
      return Uint8List.fromList([yol.length]);
    };
  });
  tearDown(FotoOnbellegi.sifirla);

  test('sürüm yoksa istek yapılmaz', () async {
    expect(await FotoOnbellegi.getir(1, null), isNull);
    expect(istekler, isEmpty);
  });

  test('aynı sürüm bir kez indirilir', () async {
    final s = await Future.wait([FotoOnbellegi.getir(1, 5), FotoOnbellegi.getir(1, 5)]);
    expect(s[0], isNotNull);
    expect(s[1], same(s[0]));
    expect(await FotoOnbellegi.getir(1, 5), same(s[0]));
    expect(istekler, ['/users/1/photo?v=5']);
    expect(FotoOnbellegi.hazir(1, 5), same(s[0]));
    expect(FotoOnbellegi.hazir(1, 6), isNull);
  });

  test('yeni sürüm yeniden indirilir', () async {
    await FotoOnbellegi.getir(1, 5);
    await FotoOnbellegi.getir(1, 6);
    expect(istekler, ['/users/1/photo?v=5', '/users/1/photo?v=6']);
  });

  test('hata önbelleğe alınmaz', () async {
    var ilk = true;
    FotoOnbellegi.indir = (yol) async {
      istekler.add(yol);
      if (ilk) {
        ilk = false;
        throw Exception('ağ yok');
      }
      return Uint8List(3);
    };
    expect(await FotoOnbellegi.getir(2, 1), isNull);
    expect(await FotoOnbellegi.getir(2, 1), hasLength(3));
    expect(istekler, hasLength(2));
  });

  test('bulunamayan fotoğraf önbelleğe alınmaz', () async {
    FotoOnbellegi.indir = (yol) async {
      istekler.add(yol);
      return null;
    };
    expect(await FotoOnbellegi.getir(3, 1), isNull);
    expect(await FotoOnbellegi.getir(3, 1), isNull);
    expect(istekler, hasLength(2));
  });

  test('önbellek en fazla 64 fotoğraf tutar, en eskisi düşer', () async {
    for (var i = 1; i <= 65; i++) {
      await FotoOnbellegi.getir(i, 1);
    }
    expect(FotoOnbellegi.hazir(1, 1), isNull);
    expect(FotoOnbellegi.hazir(65, 1), isNotNull);
    expect(FotoOnbellegi.hazir(2, 1), isNotNull);
  });
}
