import 'dart:math';

import 'package:maplibre_gl/maplibre_gl.dart';

import '../api/models.dart';
import '../services/hareket.dart';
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

/// Kutuyu haritanın kullanılabilir alanına sığdıran kamera: merkez ve yakınlık (512 piksellik
/// döşeme düzeyi). Boşluklar piksel; alttaki boşluk büyükse kamera merkezi kutunun güneyine
/// kayar ki kutu üstteki açık alanda görünsün. Yön (derece) boşluk kaydırmasını döndürür.
/// Eğim hesaba katılmaz: eğik görünümde ekranın üstü daha geniş alan gösterir, kutu yine sığar.
/// Yakınlık [enFazlaYakinlik] ile sınırlanır (yakın noktalar sokak düzeyini aşmasın); kutunun
/// genişliği ve yüksekliği sıfırsa ve sınır verilmemişse yakınlık sonsuzdur.
({LatLng merkez, double yakinlik}) sigdirma(
  LatLngBounds kutu, {
  required double genislik,
  required double yukseklik,
  double sol = 0,
  double ust = 0,
  double sag = 0,
  double alt = 0,
  double yon = 0,
  double enFazlaYakinlik = double.infinity,
}) {
  double x(double boylam) => (boylam + 180) / 360;
  double y(double enlem) {
    final s = sin(enlem.clamp(-85.05, 85.05) * pi / 180);
    return 0.5 - log((1 + s) / (1 - s)) / (4 * pi);
  }

  final x1 = x(kutu.southwest.longitude), x2 = x(kutu.northeast.longitude);
  final y1 = y(kutu.northeast.latitude), y2 = y(kutu.southwest.latitude);
  final g = max(1.0, genislik - sol - sag), h = max(1.0, yukseklik - ust - alt);
  final dx = x2 - x1, dy = y2 - y1;
  final sigan = dx <= 0 && dy <= 0 ? double.infinity : log(min(dx > 0 ? g / (dx * 512) : double.infinity, dy > 0 ? h / (dy * 512) : double.infinity)) / ln2;
  final yakinlik = min(sigan, enFazlaYakinlik);

  // Kullanılabilir alanın ortası ekran ortasından ((sag - sol) / 2, (alt - ust) / 2) piksel uzakta
  final ox = (sag - sol) / 2, oy = (alt - ust) / 2;
  final b = yon * pi / 180;
  // Sonsuz yakınlıkta (tek nokta, sınırsız) kaydırma sıfıra iner
  final dunya = 512 * pow(2, yakinlik).toDouble();
  final mx = (x1 + x2) / 2 + (ox * cos(b) - oy * sin(b)) / dunya;
  final my = (y1 + y2) / 2 + (ox * sin(b) + oy * cos(b)) / dunya;
  final enlem = atan(_sinh(pi * (1 - 2 * my))) * 180 / pi;
  return (merkez: LatLng(enlem, mx * 360 - 180), yakinlik: yakinlik);
}

double _sinh(double v) => (exp(v) - exp(-v)) / 2;

/// Üye işaretinin resim adı: aynı görünen üyeler aynı resmi paylaşır.
String uyeIkonAdi(Member m) {
  final eski = m.location == null || isStale(m.location!.recordedAt);
  final renk = m.avatarColor.replaceAll('#', '').toLowerCase();
  // Fotoğraf kişiye özeldir: adda kişi ve sürüm; fotoğrafsızlar aynı görünümü paylaşır
  final foto = m.photoVersion == null ? 'p-' : 'p${m.id}_${m.photoVersion}';
  return 'uye-${m.initial.codeUnits.join('_')}-$renk-${eski ? 'e' : 't'}-${m.sosId != null ? 's' : 'n'}-$foto-${hareketRozeti(m)?.kisaltma ?? '-'}';
}

/// İşaretin köşesindeki hareket rozeti: konum tazeyse (15 dk) ve kişi hareket ediyorsa
Hareket? hareketRozeti(Member m, {DateTime? simdi}) {
  final l = m.location;
  if (l == null || !konumTaze(l, simdi: simdi)) return null;
  final h = l.activity;
  return h != null && h.hareketli ? h : null;
}

extension on Hareket {
  String get kisaltma => switch (this) {
        Hareket.driving => 'a',
        Hareket.walking => 'y',
        Hareket.running => 'k',
        Hareket.cycling => 'b',
        _ => '-',
      };
}

/// İki nokta arası metre (haversine)
double mesafeM(LatLng a, LatLng b) {
  const r = 6371008.8;
  final f1 = a.latitude * pi / 180, f2 = b.latitude * pi / 180;
  final df = f2 - f1, dl = (b.longitude - a.longitude) * pi / 180;
  final h = sin(df / 2) * sin(df / 2) + cos(f1) * cos(f2) * sin(dl / 2) * sin(dl / 2);
  return 2 * r * asin(min(1, sqrt(h)));
}

/// Doğruluğu 30 m'den kötü üyelerin çevresindeki soluk halka (2000 m ile sınırlı)
GeoJson dogrulukHalkalari(List<Member> uyeler) => _koleksiyon([
      for (final m in uyeler)
        if (m.location case final l? when (l.accuracy ?? 0) > 30)
          {
            'type': 'Feature',
            'id': m.id,
            'properties': const <String, dynamic>{},
            'geometry': {
              'type': 'Polygon',
              'coordinates': [cemberHalkasi(l.lat, l.lng, min(l.accuracy!, 2000))],
            },
          },
    ]);

/// Gidiş yönü (derece): yalnızca araçta, 10 km/sa ve üstünde, konum tazeyken. Sunucu rızası
/// olmayanın yönünü göndermez; yön yoksa ok da yoktur.
double? gidisYonu(Member m, {DateTime? simdi}) {
  final l = m.location;
  if (l == null || !konumTaze(l, simdi: simdi)) return null;
  if (l.activity != Hareket.driving || l.heading == null || (l.speed ?? 0) < 10 / 3.6) return null;
  return l.heading;
}

/// Yön oku noktaları
GeoJson yonNoktalari(List<Member> uyeler, {DateTime? simdi}) => _koleksiyon([
      for (final m in uyeler)
        if (gidisYonu(m, simdi: simdi) case final yon?) _nokta(m.location!.lat, m.location!.lng, {'yon': yon}, id: m.id),
    ]);

/// İşaret eski yerinden yenisine kaydırılsın mı: ilk konumda, 2 km'den büyük sıçramada ve yerinde duranda hayır
bool kaydirilsinMi(LatLng? a, LatLng b) {
  if (a == null) return false;
  final d = mesafeM(a, b);
  return d >= 1 && d <= 2000;
}

/// Kayan işaretlerin t anındaki (0-1) konumları: kaydırılacak üyeler başlangıçla hedef arasında,
/// diğerleri doğrudan hedefte.
List<Member> araKonumlar(Map<int, LatLng> baslangic, List<Member> hedef, double t) => [
      for (final m in hedef)
        if (m.location case final l? when kaydirilsinMi(baslangic[m.id], LatLng(l.lat, l.lng)))
          m.konumla(l.konumla(
            baslangic[m.id]!.latitude + (l.lat - baslangic[m.id]!.latitude) * t,
            baslangic[m.id]!.longitude + (l.lng - baslangic[m.id]!.longitude) * t,
          ))
        else
          m,
    ];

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
