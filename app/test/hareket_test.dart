import 'package:ailemnerede/services/hareket.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 8, 9);
  DateTime sn(int s) => t0.add(Duration(seconds: s));

  group('izin yokken hızdan sınıflar', () {
    test('eşikler', () {
      expect((HareketBirlestirici()..guncelle(hizMs: 0.1, zaman: t0)).durum, Hareket.still);
      expect((HareketBirlestirici()..guncelle(hizMs: 1.2, zaman: t0)).durum, Hareket.walking);
      expect((HareketBirlestirici()..guncelle(hizMs: 3.0, zaman: t0)).durum, Hareket.running);
      expect((HareketBirlestirici()..guncelle(hizMs: 5.0, zaman: t0)).durum, Hareket.driving);
    });

    test('hız yoksa önceki durum korunur', () {
      final b = HareketBirlestirici()..guncelle(hizMs: 1.2, zaman: t0);
      expect(b.guncelle(zaman: sn(10)), Hareket.walking);
    });

    test('başlangıçta bilinmiyor', () {
      expect(HareketBirlestirici().durum, Hareket.unknown);
    });
  });

  group('cihazın algılaması', () {
    test('cihaz yürüyor, hız 1,3 → yürüyor', () {
      expect(HareketBirlestirici().guncelle(cihaz: Hareket.walking, hizMs: 1.3, zaman: t0), Hareket.walking);
    });

    test('cihaz araç diyor ama hiç 15 km/sa görülmedi → önceki durum korunur', () {
      final b = HareketBirlestirici()..guncelle(cihaz: Hareket.still, hizMs: 0, zaman: t0);
      expect(b.guncelle(cihaz: Hareket.driving, hizMs: 2.0, zaman: sn(5)), Hareket.still);
    });

    test('cihaz araç + hız 6 → araçta', () {
      expect(HareketBirlestirici().guncelle(cihaz: Hareket.driving, hizMs: 6, zaman: t0), Hareket.driving);
    });

    test('cihaz araç, 2 dk içinde hızlı görülmüş, şimdi yavaş → araçta', () {
      final b = HareketBirlestirici()..guncelle(cihaz: Hareket.still, hizMs: 5, zaman: t0);
      expect(b.guncelle(cihaz: Hareket.driving, hizMs: 2, zaman: sn(90)), Hareket.driving);
    });

    test('cihaz bisiklet, hız 4 → bisiklette; hız 8 → yine bisiklette', () {
      final b = HareketBirlestirici();
      expect(b.guncelle(cihaz: Hareket.cycling, hizMs: 4, zaman: t0), Hareket.cycling);
      expect(b.guncelle(cihaz: Hareket.cycling, hizMs: 8, zaman: sn(10)), Hareket.cycling);
    });

    test('cihaz bisiklet ama 40 km/sa üstü → araçta', () {
      expect(HareketBirlestirici().guncelle(cihaz: Hareket.cycling, hizMs: 12, zaman: t0), Hareket.driving);
    });

    test('cihaz duruyor ama hız 15 km/sa üstü → araçta', () {
      expect(HareketBirlestirici().guncelle(cihaz: Hareket.still, hizMs: 6, zaman: t0), Hareket.driving);
    });

    test('cihaz yürüyor, hız 5 m/sn → araç sayılmaz (30 km/sa altı)', () {
      expect(HareketBirlestirici().guncelle(cihaz: Hareket.walking, hizMs: 5, zaman: t0), Hareket.walking);
    });
  });

  group('araçtan çıkış', () {
    HareketBirlestirici aracta() => HareketBirlestirici()..guncelle(cihaz: Hareket.driving, hizMs: 14, zaman: t0);

    test('trafik ışığında araçta kalır', () {
      final b = aracta();
      for (var s = 10; s <= 130; s += 10) {
        expect(b.guncelle(cihaz: Hareket.still, hizMs: 0, zaman: sn(s)), Hareket.driving, reason: '$s. sn');
      }
      expect(b.guncelle(cihaz: Hareket.still, hizMs: 0, zaman: sn(10 + 181)), Hareket.still);
    });

    test('yeniden hızlanınca yavaşlama sayacı sıfırlanır', () {
      final b = aracta();
      b.guncelle(hizMs: 0, zaman: sn(10));
      b.guncelle(hizMs: 10, zaman: sn(150));
      expect(b.guncelle(hizMs: 0, zaman: sn(200)), Hareket.driving);
      expect(b.guncelle(hizMs: 0, zaman: sn(300)), Hareket.driving);
      expect(b.guncelle(hizMs: 0, zaman: sn(381)), Hareket.still);
    });

    test('araçtan inip yürüyünce hemen yürüyor', () {
      final b = aracta();
      expect(b.guncelle(cihaz: Hareket.walking, hizMs: 1.4, zaman: sn(20)), Hareket.walking);
    });

    test('izin yokken araçtan sonra yürüme hızı trafik sayılır, 3 dk sonra yürüyor', () {
      final b = HareketBirlestirici()..guncelle(hizMs: 14, zaman: t0);
      expect(b.guncelle(hizMs: 1.2, zaman: sn(60)), Hareket.driving);
      expect(b.guncelle(hizMs: 1.2, zaman: sn(241)), Hareket.walking);
    });
  });

  group('gönderim ayarı', () {
    test('duruma göre', () {
      expect(gonderimAyari(Hareket.driving).mesafeM, 20);
      expect(gonderimAyari(Hareket.driving).aralik, const Duration(seconds: 5));
      expect(gonderimAyari(Hareket.driving).yukleme, const Duration(seconds: 5));
      expect(gonderimAyari(Hareket.walking).mesafeM, 10);
      expect(gonderimAyari(Hareket.walking).aralik, const Duration(seconds: 10));
      expect(gonderimAyari(Hareket.cycling).yukleme, const Duration(seconds: 10));
      expect(gonderimAyari(Hareket.still).mesafeM, 30);
      expect(gonderimAyari(Hareket.still).aralik, const Duration(seconds: 30));
      expect(gonderimAyari(Hareket.still).yukleme, const Duration(seconds: 15));
      expect(gonderimAyari(Hareket.unknown), gonderimAyari(Hareket.still));
    });
  });

  test('API adları', () {
    expect(Hareket.driving.api, 'driving');
    expect(Hareket.apiden('cycling'), Hareket.cycling);
    expect(Hareket.apiden('ucuyor'), isNull);
    expect(Hareket.apiden(null), isNull);
  });

  group('gözden geçirme bulguları', () {
    final t0 = DateTime.utc(2026, 12, 8, 9);
    DateTime sn(int s) => t0.add(Duration(seconds: s));

    test('arabaya yürüyüp binince eski yürüyüş etiketi kırmızı ışıkta yürüyor yapmaz', () {
      final b = HareketBirlestirici();
      expect(b.guncelle(cihaz: Hareket.walking, cihazZamani: t0, hizMs: 1.3, zaman: sn(0)), Hareket.walking);
      b.guncelle(cihaz: Hareket.walking, cihazZamani: t0, hizMs: 5, zaman: sn(60));
      expect(b.guncelle(cihaz: Hareket.walking, cihazZamani: t0, hizMs: 6, zaman: sn(85)), Hareket.driving, reason: '15 km/sa üstü 20 sn sürdü');
      for (final (s, v) in [(100, 0.0), (130, 5.0), (150, 0.5), (170, 10.0), (200, 0.0)]) {
        expect(b.guncelle(cihaz: Hareket.walking, cihazZamani: t0, hizMs: v, zaman: sn(s)), Hareket.driving, reason: '$s. sn');
      }
    });

    test('tek hızlı örnek (GPS sıçraması) yürüyüşü araç yapmaz', () {
      final b = HareketBirlestirici()..guncelle(cihaz: Hareket.walking, cihazZamani: t0, hizMs: 1.3, zaman: sn(0));
      expect(b.guncelle(cihaz: Hareket.walking, cihazZamani: t0, hizMs: 6, zaman: sn(10)), Hareket.walking);
      expect(b.guncelle(cihaz: Hareket.walking, cihazZamani: t0, hizMs: 1.2, zaman: sn(17)), Hareket.walking);
      expect(b.guncelle(cihaz: Hareket.walking, cihazZamani: t0, hizMs: 6, zaman: sn(40)), Hareket.walking);
    });

    test('sürüş başladıktan sonra gelen yürüyüş etiketi araçtan çıkarır', () {
      final b = HareketBirlestirici()..guncelle(cihaz: Hareket.driving, cihazZamani: t0, hizMs: 14, zaman: sn(10));
      expect(b.guncelle(cihaz: Hareket.walking, cihazZamani: sn(300), hizMs: 1.4, zaman: sn(310)), Hareket.walking);
    });

    test("10 dk'dan uzun bisiklet sürüşü araç olmaz", () {
      final b = HareketBirlestirici()..guncelle(cihaz: Hareket.cycling, cihazZamani: t0, hizMs: 5, zaman: sn(5));
      expect(b.guncelle(cihaz: Hareket.cycling, cihazZamani: t0, hizMs: 6, zaman: sn(900)), Hareket.cycling);
      expect(b.guncelle(cihaz: Hareket.cycling, cihazZamani: t0, hizMs: 6, zaman: sn(930)), Hareket.cycling);
    });

    test('eski duruş etiketi yürüyüşü engellemez', () {
      final b = HareketBirlestirici();
      expect(b.guncelle(cihaz: Hareket.still, cihazZamani: t0, hizMs: 1.4, zaman: sn(1800)), Hareket.walking);
    });

    test('eski araç etiketi durumu dondurmaz', () {
      final b = HareketBirlestirici()..guncelle(hizMs: 0, zaman: sn(1700));
      expect(b.guncelle(cihaz: Hareket.driving, cihazZamani: t0, hizMs: 1.4, zaman: sn(1800)), Hareket.walking);
    });

    test('park edince nokta gelmese de 3 dk sonra araçtan çıkar', () {
      final b = HareketBirlestirici()..guncelle(hizMs: 14, zaman: sn(0));
      expect(b.zamanAsimi(sn(120)), isFalse);
      expect(b.durum, Hareket.driving);
      expect(b.zamanAsimi(sn(181)), isTrue);
      expect(b.durum, Hareket.still);
      expect(b.zamanAsimi(sn(400)), isFalse);
    });

    test('uzun boşluktan sonraki yavaş nokta araçtan çıkarır', () {
      final b = HareketBirlestirici()..guncelle(hizMs: 14, zaman: sn(0));
      expect(b.guncelle(hizMs: 0.2, zaman: sn(600)), Hareket.still);
    });

    test('izin yokken hızlı yürüyüş (1,5 m/sn) 3 dk sonra araçtan çıkarır', () {
      final b = HareketBirlestirici()..guncelle(hizMs: 14, zaman: sn(0));
      for (var s = 20; s <= 180; s += 20) {
        b.guncelle(hizMs: 1.5, zaman: sn(s));
      }
      expect(b.guncelle(hizMs: 1.5, zaman: sn(205)), Hareket.walking);
    });

    test('cihaz araç derken trafikte sürünmek 5 dk boyunca araçta tutar', () {
      final b = HareketBirlestirici()..guncelle(cihaz: Hareket.driving, cihazZamani: t0, hizMs: 14, zaman: sn(0));
      for (var s = 20; s <= 300; s += 20) {
        expect(b.guncelle(cihaz: Hareket.driving, cihazZamani: t0, hizMs: 1.0, zaman: sn(s)), Hareket.driving, reason: '$s. sn');
      }
      expect(b.guncelle(cihaz: Hareket.driving, cihazZamani: t0, hizMs: 1.0, zaman: sn(340)), Hareket.walking);
    });
  });
}
