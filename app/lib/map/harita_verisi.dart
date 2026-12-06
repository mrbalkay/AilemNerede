import 'dart:math';

import 'package:maplibre_gl/maplibre_gl.dart';

import '../api/models.dart';
import '../widgets/common.dart';

/// Haritaya verilen GeoJSON verileri. Saf Dart: platformdan bağımsız, test edilir.

typedef GeoJson = Map<String, dynamic>;

GeoJson _koleksiyon(List<GeoJson> ozellikler) => {'type': 'FeatureCollection', 'features': ozellikler};

GeoJson _nokta(double lat, double lng, Map<String, dynamic> ozellik, {Object? id}) => {
      'type': 'Feature',
      'id': ?id,
      'properties': ozellik,
      'geometry': {
        'type': 'Point',
        'coordinates': [lng, lat],
      },
    };

/// Merkez ve metre cinsinden yarıçaptan kapalı halka ([boylam, enlem] köşeleri).
/// Yerel düzlem yaklaşımı: 1000 m'ye kadar olan yer çemberlerinde hata metrenin altında kalır.
List<List<double>> cemberHalkasi(double lat, double lng, double yaricapM, {int kose = 64}) {
  const r = 6371008.8;
  final f = lat * pi / 180;
  final dEnlem = yaricapM / r * 180 / pi;
  final dBoylam = dEnlem / cos(f);
  final halka = <List<double>>[
    for (var i = 0; i < kose; i++) [lng + dBoylam * cos(2 * pi * i / kose), lat + dEnlem * sin(2 * pi * i / kose)],
  ];
  halka.add(List.of(halka.first));
  return halka;
}

/// Noktaları kapsayan sınırlar; nokta yoksa ya da tek noktaysa null (o zaman noktaya yakınlaştırılır).
LatLngBounds? sinirlar(List<LatLng> noktalar) {
  if (noktalar.length < 2) return null;
  var g = noktalar.first.latitude, k = g, b = noktalar.first.longitude, d = b;
  for (final n in noktalar.skip(1)) {
    g = min(g, n.latitude);
    k = max(k, n.latitude);
    b = min(b, n.longitude);
    d = max(d, n.longitude);
  }
  return LatLngBounds(southwest: LatLng(g, b), northeast: LatLng(k, d));
}

/// Noktaları kapsayan alanın köşegeni (metre). Küçükse sınırlara sığdırmak yerine
/// merkeze sabit yakınlıkta bakılır: birbirine yakın iki üye haritayı aşırı büyütmez.
double yayilimMetre(List<LatLng> noktalar) {
  final s = sinirlar(noktalar);
  if (s == null) return 0;
  const r = 6371008.8;
  final f1 = s.southwest.latitude * pi / 180, f2 = s.northeast.latitude * pi / 180;
  final df = f2 - f1, dl = (s.northeast.longitude - s.southwest.longitude) * pi / 180;
  final h = sin(df / 2) * sin(df / 2) + cos(f1) * cos(f2) * sin(dl / 2) * sin(dl / 2);
  return 2 * r * asin(sqrt(h));
}

/// Üye işaretinin resim adı: aynı görünen üyeler aynı resmi paylaşır.
String uyeIkonAdi(Member m) {
  final eski = m.location == null || isStale(m.location!.recordedAt);
  final renk = m.avatarColor.replaceAll('#', '').toLowerCase();
  return 'uye-${m.initial.codeUnits.join('_')}-$renk-${eski ? 'e' : 't'}-${m.sosId != null ? 's' : 'n'}';
}

/// Konumu bilinen üyeler. Özellik kimliği üye kimliğidir: dokunulan işaretten üye bulunur.
GeoJson uyeNoktalari(List<Member> uyeler) => _koleksiyon([
      for (final m in uyeler)
        if (m.location != null)
          _nokta(m.location!.lat, m.location!.lng, {'ad': m.name, 'ikon': uyeIkonAdi(m), 'sos': m.sosId != null}, id: m.id),
    ]);

/// Yerlerin bildirim alanları (yarıçaplı çokgen)
GeoJson yerAlanlari(List<Place> yerler) => _koleksiyon([
      for (final y in yerler)
        {
          'type': 'Feature',
          'id': y.id,
          'properties': {'ad': y.name},
          'geometry': {
            'type': 'Polygon',
            'coordinates': [cemberHalkasi(y.lat, y.lng, y.radiusM.toDouble())],
          },
        },
    ]);

/// Yerlerin simgeleri
GeoJson yerNoktalari(List<Place> yerler) =>
    _koleksiyon([for (final y in yerler) _nokta(y.lat, y.lng, {'ad': y.name, 'ikon': 'yer-${y.icon}'}, id: y.id)]);

/// Günlük rota: noktalardan geçen çizgi, başlangıç ve bitiş işaretleri
GeoJson rotaVerisi(List<HistoryPoint> noktalar) {
  if (noktalar.isEmpty) return _koleksiyon(const []);
  return _koleksiyon([
    if (noktalar.length > 1)
      {
        'type': 'Feature',
        'properties': {'uc': 'cizgi'},
        'geometry': {
          'type': 'LineString',
          'coordinates': [for (final p in noktalar) [p.lng, p.lat]],
        },
      },
    _nokta(noktalar.first.lat, noktalar.first.lng, {'uc': 'bas'}),
    if (noktalar.length > 1) _nokta(noktalar.last.lat, noktalar.last.lng, {'uc': 'son'}),
  ]);
}
