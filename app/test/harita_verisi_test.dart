import 'dart:math';

import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/map/harita_verisi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

/// İki nokta arası metre (haversine)
double _metre(List<double> a, List<double> b) {
  const r = 6371008.8;
  final f1 = a[1] * pi / 180, f2 = b[1] * pi / 180;
  final df = (b[1] - a[1]) * pi / 180, dl = (b[0] - a[0]) * pi / 180;
  final h = sin(df / 2) * sin(df / 2) + cos(f1) * cos(f2) * sin(dl / 2) * sin(dl / 2);
  return 2 * r * asin(sqrt(h));
}

Member _uye(int id, {Map<String, dynamic>? konum, int? sos, String renk = '#17A398', String ad = 'Ayşe'}) => Member.fromJson({
      'id': id,
      'name': ad,
      'avatar_color': renk,
      'location': ?konum,
      'sos_id': ?sos,
    });

void main() {
  group('cemberHalkasi', () {
    test('kapalı halka, her köşe merkeze yarıçap kadar uzak', () {
      final halka = cemberHalkasi(41.08, 29.01, 250);
      expect(halka.length, 65);
      expect(halka.first, halka.last);
      for (final k in halka) {
        expect(_metre([29.01, 41.08], k), closeTo(250, 2.5));
      }
    });
  });

  group('sinirlar', () {
    test('boş listede null, tek noktada null (yakınlaştırılır)', () {
      expect(sinirlar(const []), isNull);
      expect(sinirlar(const [LatLng(41, 29)]), isNull);
    });
    test('noktaları kapsayan güneybatı ve kuzeydoğu köşeleri', () {
      final s = sinirlar(const [LatLng(41.1, 29.0), LatLng(40.9, 29.2), LatLng(41.0, 28.9)])!;
      expect(s.southwest, const LatLng(40.9, 28.9));
      expect(s.northeast, const LatLng(41.1, 29.2));
    });
  });

  group('yayilimMetre', () {
    test('boş ya da tek noktada sıfır', () {
      expect(yayilimMetre(const []), 0);
      expect(yayilimMetre(const [LatLng(41, 29)]), 0);
    });
    test('kapsayan alanın köşegeni (metre)', () {
      // 0.001 derece enlem yaklaşık 111 m
      expect(yayilimMetre(const [LatLng(41.0, 29.0), LatLng(41.001, 29.0)]), closeTo(111.2, 1));
      final a = const LatLng(41.0, 29.0), b = const LatLng(41.01, 29.02);
      expect(yayilimMetre([a, const LatLng(41.005, 29.01), b]), closeTo(_metre([29.0, 41.0], [29.02, 41.01]), 5));
    });
  });

  group('uyeIkonAdi', () {
    test('renk, eskime ve SOS durumu ikon adını belirler', () {
      final taze = DateTime.now().toUtc().toIso8601String();
      final a = _uye(1, konum: {'lat': 41, 'lng': 29, 'recorded_at': taze});
      final eski = _uye(1, konum: {'lat': 41, 'lng': 29, 'recorded_at': '2020-01-01T00:00:00Z'});
      final sos = _uye(1, konum: {'lat': 41, 'lng': 29, 'recorded_at': taze}, sos: 9);
      final adlar = {uyeIkonAdi(a), uyeIkonAdi(eski), uyeIkonAdi(sos)};
      expect(adlar.length, 3);
      expect(uyeIkonAdi(a), uyeIkonAdi(_uye(2, konum: {'lat': 40, 'lng': 28, 'recorded_at': taze})), reason: 'aynı görünüm aynı resmi kullanır');
      expect(uyeIkonAdi(_uye(2, ad: 'Zeynep', konum: {'lat': 40, 'lng': 28, 'recorded_at': taze})), isNot(uyeIkonAdi(a)), reason: 'baş harf farklı');
    });
  });

  group('uyeNoktalari', () {
    test('konumu olmayan üye haritaya konmaz; özellik kimliği üye kimliği', () {
      final fc = uyeNoktalari([
        _uye(7, ad: 'Murat', konum: {'lat': 41.08, 'lng': 29.01, 'recorded_at': DateTime.now().toUtc().toIso8601String()}),
        _uye(8, ad: 'Can'),
      ]);
      expect(fc['type'], 'FeatureCollection');
      final f = (fc['features'] as List).single as Map<String, dynamic>;
      expect(f['id'], 7);
      expect((f['geometry'] as Map)['coordinates'], [29.01, 41.08]);
      expect((f['properties'] as Map)['ad'], 'Murat');
      expect((f['properties'] as Map)['ikon'], startsWith('uye-'));
    });
  });

  group('yerAlanlari ve yerNoktalari', () {
    final yer = Place.fromJson({
      'id': 3, 'circle_id': 1, 'name': 'Okul', 'icon': 'school', 'lat': 41.04, 'lng': 29.0, 'radius_m': 200,
      'notify_arrive': true, 'notify_leave': true,
    });
    test('her yer için yarıçaplı çokgen', () {
      final f = (yerAlanlari([yer])['features'] as List).single as Map<String, dynamic>;
      expect((f['geometry'] as Map)['type'], 'Polygon');
      final halka = ((f['geometry'] as Map)['coordinates'] as List).single as List;
      expect(_metre([29.0, 41.04], (halka.first as List).cast<double>()), closeTo(200, 2));
    });
    test('her yer için simgeli nokta', () {
      final f = (yerNoktalari([yer])['features'] as List).single as Map<String, dynamic>;
      expect((f['properties'] as Map)['ikon'], 'yer-school');
      expect((f['geometry'] as Map)['coordinates'], [29.0, 41.04]);
    });
  });

  group('rotaVerisi', () {
    final p = [
      HistoryPoint(lat: 41.0, lng: 29.0),
      HistoryPoint(lat: 41.01, lng: 29.01),
      HistoryPoint(lat: 41.02, lng: 29.03),
    ];
    test('çizgi tüm noktalardan geçer; başlangıç ve bitiş ayrı işaretlenir', () {
      final fc = rotaVerisi(p);
      final f = (fc['features'] as List).cast<Map<String, dynamic>>();
      final cizgi = f.firstWhere((x) => (x['geometry'] as Map)['type'] == 'LineString');
      expect((cizgi['geometry'] as Map)['coordinates'], [[29.0, 41.0], [29.01, 41.01], [29.03, 41.02]]);
      final uclar = f.where((x) => (x['geometry'] as Map)['type'] == 'Point').map((x) => (x['properties'] as Map)['uc']).toList();
      expect(uclar, ['bas', 'son']);
    });
    test('tek noktada çizgi yok, yalnızca başlangıç', () {
      final f = (rotaVerisi(p.take(1).toList())['features'] as List).cast<Map<String, dynamic>>();
      expect(f.map((x) => (x['properties'] as Map)['uc']), ['bas']);
    });
  });
}
