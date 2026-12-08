import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/map/gecmis.dart';
import 'package:ailemnerede/services/hareket.dart';
import 'package:ailemnerede/widgets/common.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime(2026, 12, 8, 8, 0);
DateTime dk(num d) => t0.add(Duration(seconds: (d * 60).round()));

/// Kuzeye metre kadar kaydırılmış nokta (1° enlem ≈ 111 195 m)
HistoryPoint n(num dakika, {double kuzeyM = 0, double doguM = 0, Hareket? etk, double? hiz, double? dogruluk}) => HistoryPoint(
      lat: 41 + kuzeyM / 111195,
      accuracy: dogruluk,
      lng: 29 + doguM / 83900,
      recordedAt: dk(dakika),
      activity: etk,
      speed: hiz,
    );

Place yer(String ad, {double kuzeyM = 0, int r = 150}) => Place(
      id: 1,
      circleId: 1,
      name: ad,
      icon: 'school',
      lat: 41 + kuzeyM / 111195,
      lng: 29,
      radiusM: r,
      notifyArrive: true,
      notifyLeave: true,
    );

void main() {
  group('duraklar', () {
    test('10 dk altı bekleme durak değil', () {
      expect(duraklar([n(0), n(4), n(9), n(10, kuzeyM: 2000)], const []), isEmpty);
    });

    test('seyrek noktalı durak', () {
      final d = duraklar([n(0, kuzeyM: -3000), n(5), n(15), n(16, kuzeyM: 2000)], const []);
      expect(d, hasLength(1));
      expect(d.single.bas, dk(5));
      expect(d.single.son, dk(15));
      expect(d.single.yerAdi, isNull);
    });

    test('saçılma durağı bölmez', () {
      final noktalar = [for (var i = 0; i <= 30; i += 2) n(i, kuzeyM: i.isEven && i % 4 == 0 ? 70 : -20, doguM: i % 6 == 0 ? 60 : 0)];
      final d = duraklar(noktalar, const []);
      expect(d, hasLength(1));
      expect(d.single.bas, dk(0));
      expect(d.single.son, dk(30));
    });

    test('isabetsiz tek nokta durağı bölmez', () {
      // Evde 18:00-18:40, 18:20'deki baz istasyonu konumu 300 m sapmış
      final d = duraklar([n(0), n(10), n(20, kuzeyM: 300, dogruluk: 400), n(30), n(40), n(41, kuzeyM: 3000)], const []);
      expect(d, hasLength(1));
      expect(d.single.bas, dk(0));
      expect(d.single.son, dk(40));
    });

    test('hızla geçilen noktalar durak sayılmaz', () {
      // Seyrek kaydedilmiş araç noktaları birbirine yakın düşse de durak değildir
      expect(duraklar([n(0, hiz: 13), n(11, kuzeyM: 120, hiz: 13), n(12, kuzeyM: 3000)], const []), isEmpty);
      // Durağın sonunda hızlanan nokta durağı bitirir, ona katılmaz
      final d = duraklar([n(0), n(12, kuzeyM: 20), n(13, kuzeyM: 60, hiz: 9), n(14, kuzeyM: 2000)], const []);
      expect(d.single.son, dk(12));
    });

    test('kayıtlı yerdeki durak yer adını alır', () {
      final d = duraklar([n(0, kuzeyM: 50), n(12, kuzeyM: 40), n(20, kuzeyM: 3000)], [yer('Ev', kuzeyM: 5000), yer('Okul')]);
      expect(d.single.yerAdi, 'Okul');
    });

    test('etiket biçimi', () {
      expect(durakEtiketi(Durak(bas: DateTime(2026, 12, 8, 8, 10), son: DateTime(2026, 12, 8, 15, 20), lat: 41, lng: 29, yerAdi: 'Okul')), 'Okul · 08:10-15:20');
      expect(durakEtiketi(Durak(bas: DateTime(2026, 12, 8, 12, 5), son: DateTime(2026, 12, 8, 12, 40), lat: 41, lng: 29)), 'Durak · 12:05-12:40');
    });
  });

  test('parça türleri', () {
    expect(parcaTuru(Hareket.driving), 'arac');
    expect(parcaTuru(Hareket.walking), 'yaya');
    expect(parcaTuru(Hareket.running), 'yaya');
    expect(parcaTuru(Hareket.cycling), 'bisiklet');
    expect(parcaTuru(Hareket.still), 'diger');
    expect(parcaTuru(null), 'diger');
  });

  test('rota parçaları etkinliğe göre bölünür ve uçları paylaşır', () {
    final noktalar = [
      n(0, etk: Hareket.walking),
      n(1, kuzeyM: 50, etk: Hareket.walking),
      n(2, kuzeyM: 500, etk: Hareket.driving),
      n(3, kuzeyM: 1500, etk: Hareket.driving),
      n(4, kuzeyM: 1550, etk: Hareket.walking),
      n(5, kuzeyM: 1600, etk: Hareket.walking),
    ];
    final f = (rotaParcalari(noktalar)['features'] as List).cast<Map<String, dynamic>>();
    final cizgiler = f.where((x) => (x['geometry'] as Map)['type'] == 'LineString').toList();
    expect(cizgiler.map((x) => (x['properties'] as Map)['tur']), ['yaya', 'arac', 'yaya']);
    List koordinat(int i) => (cizgiler[i]['geometry'] as Map)['coordinates'] as List;
    expect(koordinat(0).length, 3); // 0, 1 ve aracın ilk noktası (boşluk kalmaz)
    expect(koordinat(0).last, koordinat(1).first);
    expect(koordinat(1).last, koordinat(2).first);
    final uclar = f.where((x) => (x['geometry'] as Map)['type'] == 'Point').map((x) => (x['properties'] as Map)['uc']);
    expect(uclar, ['bas', 'son']);
    expect(rotaParcalari(const [])['features'], isEmpty);
  });

  test('kaydırma çubuğundaki durum adı', () {
    expect(hareketAdi(Hareket.driving), 'Araçta');
    expect(hareketAdi(Hareket.walking), 'Yürüyor');
    expect(hareketAdi(Hareket.running), 'Koşuyor');
    expect(hareketAdi(Hareket.cycling), 'Bisiklette');
    expect(hareketAdi(Hareket.still), 'Duruyor');
    expect(hareketAdi(Hareket.unknown), isNull);
    expect(hareketAdi(null), isNull);
  });

  test('andaki nokta', () {
    final noktalar = [n(10), n(20), n(30)];
    expect(andakiNokta(noktalar, dk(25))!.recordedAt, dk(20));
    expect(andakiNokta(noktalar, dk(30))!.recordedAt, dk(30));
    expect(andakiNokta(noktalar, dk(5))!.recordedAt, dk(10));
    expect(andakiNokta(const [], dk(5)), isNull);
  });

  test('geçmiş noktası etkinliği okur', () {
    final p = HistoryPoint.fromJson({'lat': 41, 'lng': 29, 'activity': 'driving', 'recorded_at': '2026-12-08T08:00:00Z'});
    expect(p.activity, Hareket.driving);
    expect(HistoryPoint.fromJson({'lat': 41, 'lng': 29}).activity, isNull);
  });
}
