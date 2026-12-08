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

Member _uye(int id, {Map<String, dynamic>? konum, int? sos, String renk = '#17A398', String ad = 'Ayşe', int? foto}) => Member.fromJson({
      'id': id,
      'name': ad,
      'avatar_color': renk,
      'photo_version': foto,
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

  group('sigdirma', () {
    LatLngBounds s(double g, double b, double k, double d) => LatLngBounds(southwest: LatLng(g, b), northeast: LatLng(k, d));

    test('yakınlık, kutu kullanılabilir alana tam sığacak düzey (512 piksellik döşeme)', () {
      // Ekvatorda 1 derece boylam: dünya 360 kutu eder; 512 piksel genişlikte log2(360)
      final r = sigdirma(s(0, 0, 0.0001, 1), genislik: 512, yukseklik: 4000);
      expect(r.yakinlik, closeTo(log(360) / ln2, 0.01));
      // Dar kenar belirler: yükseklik yarıya inerse ve enlem boyu baskınsa bir düzey düşer
      final dikey = sigdirma(s(0, 0, 1, 0.0001), genislik: 4000, yukseklik: 512);
      final dikeyYarim = sigdirma(s(0, 0, 1, 0.0001), genislik: 4000, yukseklik: 256);
      expect(dikey.yakinlik - dikeyYarim.yakinlik, closeTo(1, 0.001));
    });

    test('boşluk verilmezse merkez kutunun ortası (Mercator)', () {
      final r = sigdirma(s(40.9, 28.9, 41.1, 29.1), genislik: 400, yukseklik: 400);
      expect(r.merkez.longitude, closeTo(29.0, 1e-9));
      expect(r.merkez.latitude, closeTo(41.0, 0.002));
    });

    test('alttaki boşluk büyükse kamera merkezi güneye kayar, kutu üstteki alana oturur', () {
      final bos = sigdirma(s(40.99, 28.99, 41.01, 29.01), genislik: 400, yukseklik: 800);
      final r = sigdirma(s(40.99, 28.99, 41.01, 29.01), genislik: 400, yukseklik: 800, ust: 100, alt: 300);
      expect(r.merkez.latitude, lessThan(bos.merkez.latitude));
      // Kaydırma (alt - üst) / 2 = 100 piksel: o yakınlıktaki piksel boyuyla
      final mPiksel = 40075016.7 * cos(41 * pi / 180) / (512 * pow(2, r.yakinlik));
      expect(_metre([29, bos.merkez.latitude], [29, r.merkez.latitude]), closeTo(100 * mPiksel, 100 * mPiksel * 0.02));
    });

    test('harita ters döndüyse (yön 180) alt boşluk kamerayı kuzeye kaydırır; 90 derecede doğuya', () {
      final kutu = s(40.99, 28.99, 41.01, 29.01);
      final duz = sigdirma(kutu, genislik: 400, yukseklik: 800);
      final ters = sigdirma(kutu, genislik: 400, yukseklik: 800, ust: 100, alt: 300, yon: 180);
      expect(ters.merkez.latitude, greaterThan(duz.merkez.latitude));
      expect(ters.merkez.longitude, closeTo(duz.merkez.longitude, 1e-9));
      final dogu = sigdirma(kutu, genislik: 400, yukseklik: 800, ust: 100, alt: 300, yon: 90);
      // Yön 90: ekranın üstü doğu; alt boşluk kamerayı batıya, kutuyu ekranın üstüne (doğusuna) iter
      expect(dogu.merkez.longitude, lessThan(duz.merkez.longitude));
      expect(dogu.merkez.latitude, closeTo(duz.merkez.latitude, 1e-6));
    });

    test('tek nokta ya da sıfır genişlikte yakınlık sonsuz', () {
      expect(sigdirma(s(41, 29, 41, 29), genislik: 400, yukseklik: 400).yakinlik, double.infinity);
    });

    test('üst sınır yakınlığı keser; boşluk kaydırması sınırlanmış düzeyde hesaplanır', () {
      final r = sigdirma(s(41, 29, 41.0005, 29.0005), genislik: 400, yukseklik: 800, ust: 100, alt: 300, enFazlaYakinlik: 15.5);
      expect(r.yakinlik, 15.5);
      final mPiksel = 40075016.7 * cos(41 * pi / 180) / (512 * pow(2, 15.5));
      expect(_metre([29, 41.00025], [29, r.merkez.latitude]), closeTo(100 * mPiksel, 100 * mPiksel * 0.03));
      final tek = sigdirma(s(41, 29, 41, 29), genislik: 400, yukseklik: 800, ust: 100, alt: 300, enFazlaYakinlik: 15.5);
      expect(tek.yakinlik, 15.5);
      expect(_metre([29, 41], [29, tek.merkez.latitude]), closeTo(100 * mPiksel, 100 * mPiksel * 0.03));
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

  test('fotoğraf sürümü işaret adını değiştirir', () {
    final taze = DateTime.now().toUtc().toIso8601String();
    final k = {'lat': 41, 'lng': 29, 'recorded_at': taze};
    final yok = uyeIkonAdi(_uye(1, konum: k));
    final v1 = uyeIkonAdi(_uye(1, konum: k, foto: 1700000000001));
    final v2 = uyeIkonAdi(_uye(1, konum: k, foto: 1700000000002));
    expect({yok, v1, v2}, hasLength(3));
    expect(uyeIkonAdi(_uye(2, konum: k, foto: 1700000000001)), isNot(v1), reason: 'fotoğraf kişiye özeldir');
    expect(uyeIkonAdi(_uye(2, konum: k)), yok, reason: 'fotoğrafsız aynı görünüm aynı resmi paylaşır');
  });

  group('uyeIkonAdi hareket rozeti', () {
    test('taze konumda hareket durumu ikon adına girer, eskide girmez', () {
      final taze = DateTime.now().toUtc().toIso8601String();
      final eski = DateTime.now().toUtc().subtract(const Duration(minutes: 20)).toIso8601String();
      String ad(String? h, String t) => uyeIkonAdi(_uye(1, konum: {'lat': 41, 'lng': 29, 'recorded_at': t, 'activity': h}));
      expect(ad('driving', taze), endsWith('-a'));
      expect(ad('walking', taze), endsWith('-y'));
      expect(ad('running', taze), endsWith('-k'));
      expect(ad('cycling', taze), endsWith('-b'));
      expect(ad('still', taze), endsWith('--'));
      expect(ad(null, taze), endsWith('--'));
      expect(ad('driving', eski), ad('walking', eski), reason: '15 dk\'dan eski konumda rozet yok');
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

  group('doğruluk, yön, kaydırma', () {
    final simdi = DateTime.utc(2026, 12, 8, 10);
    Map<String, dynamic> konum({double lat = 41, double lng = 29, double? acc, double? hiz, double? yon, String? etk, Duration once = const Duration(minutes: 1)}) => {
          'lat': lat,
          'lng': lng,
          'accuracy': ?acc,
          'speed': ?hiz,
          'heading': ?yon,
          'activity': ?etk,
          'recorded_at': simdi.subtract(once).toIso8601String(),
        };

    test("doğruluğu 30 m'den iyi olana halka yok", () {
      final g = dogrulukHalkalari([_uye(1, konum: konum(acc: 25)), _uye(2, konum: konum(acc: 30)), _uye(3, konum: konum())]);
      expect(g['features'], isEmpty);
    });

    test("kötü doğrulukta metre ölçekli halka (2000 m ile sınırlı)", () {
      final g = dogrulukHalkalari([_uye(1, konum: konum(acc: 120)), _uye(2, konum: konum(acc: 5000))]);
      final f = (g['features'] as List).cast<Map<String, dynamic>>();
      expect(f.map((x) => x['id']), [1, 2]);
      final h1 = ((f[0]['geometry'] as Map)['coordinates'] as List).first as List;
      final h2 = ((f[1]['geometry'] as Map)['coordinates'] as List).first as List;
      expect(_metre([29, 41], (h1.first as List).cast<double>()), closeTo(120, 2));
      expect(_metre([29, 41], (h2.first as List).cast<double>()), closeTo(2000, 20));
    });

    test('araçta ve hızlıyken yön oku', () {
      final m = _uye(1, konum: konum(hiz: 12, yon: 87, etk: 'driving'));
      expect(gidisYonu(m, simdi: simdi), 87);
      final g = yonNoktalari([m], simdi: simdi);
      expect(((g['features'] as List).single as Map)['properties'], {'yon': 87.0});
    });

    test('yön yoksa ok yok', () {
      expect(gidisYonu(_uye(1, konum: konum(hiz: 12, etk: 'driving')), simdi: simdi), isNull);
      expect(gidisYonu(_uye(1, konum: konum(etk: 'driving', yon: 90)), simdi: simdi), isNull);
    });

    test("yürürken ya da 10 km/sa altında ok yok", () {
      expect(gidisYonu(_uye(1, konum: konum(hiz: 12, yon: 10, etk: 'walking')), simdi: simdi), isNull);
      expect(gidisYonu(_uye(1, konum: konum(hiz: 2.7, yon: 10, etk: 'driving')), simdi: simdi), isNull);
      expect(gidisYonu(_uye(1, konum: konum(hiz: 2.8, yon: 10, etk: 'driving')), simdi: simdi), 10);
    });

    test('eski konumda ok yok', () {
      expect(gidisYonu(_uye(1, konum: konum(hiz: 12, yon: 10, etk: 'driving', once: const Duration(minutes: 20))), simdi: simdi), isNull);
    });

    test("2 km'den büyük sıçrama kaydırılmaz", () {
      expect(kaydirilsinMi(null, const LatLng(41, 29)), isFalse);
      expect(kaydirilsinMi(const LatLng(41, 29), const LatLng(41.01, 29)), isTrue); // ~1.1 km
      expect(kaydirilsinMi(const LatLng(41, 29), const LatLng(41.02, 29)), isFalse); // ~2.2 km
      expect(kaydirilsinMi(const LatLng(41, 29), const LatLng(41, 29)), isFalse);
    });

    test('ara konum doğrusal', () {
      final hedef = [_uye(1, konum: konum(lat: 41.01, lng: 29.01, acc: 50)), _uye(2, konum: konum(lat: 42, lng: 30))];
      final ara = araKonumlar({1: const LatLng(41, 29), 2: const LatLng(40, 28)}, hedef, 0.5);
      expect(ara[0].location!.lat, closeTo(41.005, 1e-9));
      expect(ara[0].location!.lng, closeTo(29.005, 1e-9));
      expect(ara[0].location!.accuracy, 50);
      expect(ara[0].name, 'Ayşe');
      // 2 km'den uzak: doğrudan hedefte
      expect(ara[1].location!.lat, 42);
      expect(araKonumlar({1: const LatLng(41, 29)}, hedef, 1)[0].location!.lat, 41.01);
    });

    test('kaydırma ortasında yeni hedef ara konumdan başlar', () {
      final ilk = [_uye(1, konum: konum(lat: 41.01, lng: 29))];
      final yarim = araKonumlar({1: const LatLng(41, 29)}, ilk, 0.5);
      final gosterilen = {for (final m in yarim) m.id: LatLng(m.location!.lat, m.location!.lng)};
      final yeni = [_uye(1, konum: konum(lat: 41.012, lng: 29))];
      expect(araKonumlar(gosterilen, yeni, 0)[0].location!.lat, closeTo(41.005, 1e-9));
      expect(araKonumlar(gosterilen, yeni, 1)[0].location!.lat, 41.012);
    });
  });
}
