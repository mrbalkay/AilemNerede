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
}
