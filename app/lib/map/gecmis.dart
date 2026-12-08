import 'package:maplibre_gl/maplibre_gl.dart';

import '../api/models.dart';
import '../services/hareket.dart';
import 'harita_verisi.dart';
import '../l10n/dil.dart';

/// Günlük geçmiş: duraklar, etkinliğe göre rota parçaları, kaydırma çubuğunun gösterdiği nokta.
/// Saf Dart, test edilir. Adres bulmak için konum hiçbir dış servise gönderilmez.

/// m/sn: bu hızdaki nokta durakta sayılmaz (~7 km/sa)
const _hareketHizi = 2.0;

/// 10 dakikadan uzun kalınan yer
class Durak {
  const Durak({required this.bas, required this.son, required this.lat, required this.lng, this.yerAdi});

  final DateTime bas;
  final DateTime son;
  final double lat;
  final double lng;

  /// Kayıtlı bir yerin içindeyse yerin adı
  final String? yerAdi;
}

String _saat(DateTime t) {
  final y = t.toLocal();
  return '${y.hour.toString().padLeft(2, '0')}:${y.minute.toString().padLeft(2, '0')}';
}

/// "Okul · 08:10-15:20" ya da "Durak · 12:05-12:40"
String durakEtiketi(Durak d) => '${d.yerAdi ?? tx('Durak', 'Stop')} · ${_saat(d.bas)}-${_saat(d.son)}';

/// Ardışık noktalar kümenin ortasına [yaricapM] içinde kaldıkça aynı kümededir (GPS saçılması
/// durağı bölmez); kümenin ilk ve son noktası arası en az [enAz] ise durak sayılır. Telefon dururken
/// seyrek nokta gönderdiği için noktaların sayısına değil süreye bakılır.
List<Durak> duraklar(List<HistoryPoint> noktalar, List<Place> yerler,
    {Duration enAz = const Duration(minutes: 10), double yaricapM = 150}) {
  final sonuc = <Durak>[];
  final kume = <HistoryPoint>[];
  var ortaLat = 0.0, ortaLng = 0.0;

  void bitir() {
    if (kume.isEmpty) return;
    final bas = kume.first.recordedAt, son = kume.last.recordedAt;
    if (bas != null && son != null && son.difference(bas) >= enAz) {
      final orta = LatLng(ortaLat, ortaLng);
      final yer = yerler.where((y) => mesafeM(orta, LatLng(y.lat, y.lng)) <= y.radiusM).firstOrNull;
      sonuc.add(Durak(bas: bas, son: son, lat: ortaLat, lng: ortaLng, yerAdi: yer?.name));
    }
    kume.clear();
  }

  for (final p in noktalar.where((p) => p.recordedAt != null)) {
    // Hızla geçilen nokta (araç, koşu) durağın parçası değildir; süren durağı bitirir
    if ((p.speed ?? 0) >= _hareketHizi) {
      bitir();
      continue;
    }
    // İsabetsiz konum (ör. evde baz istasyonundan, yüzlerce metre sapmış) durağı bölmez, yok sayılır
    if ((p.accuracy ?? 0) > yaricapM) continue;
    if (kume.isNotEmpty && mesafeM(LatLng(ortaLat, ortaLng), LatLng(p.lat, p.lng)) > yaricapM) bitir();
    kume.add(p);
    // Kümenin ortası (ortalama): saçılan noktalar ortaya göre ölçülür
    ortaLat += (p.lat - ortaLat) / kume.length;
    ortaLng += (p.lng - ortaLng) / kume.length;
    if (kume.length == 1) {
      ortaLat = p.lat;
      ortaLng = p.lng;
    }
  }
  bitir();
  return sonuc;
}

/// Rota parçasının rengi için tür
String parcaTuru(Hareket? h) => switch (h) {
      Hareket.driving => 'arac',
      Hareket.walking || Hareket.running => 'yaya',
      Hareket.cycling => 'bisiklet',
      _ => 'diger',
    };

GeoJson _uc(HistoryPoint p, String uc) => {
      'type': 'Feature',
      'properties': {'uc': uc},
      'geometry': {
        'type': 'Point',
        'coordinates': [p.lng, p.lat],
      },
    };

/// Günlük rota: aynı etkinlikteki ardışık noktalar bir çizgi; parçalar uç noktayı paylaşır
/// (aralarında boşluk kalmaz). Başlangıç ve bitiş işaretleri.
GeoJson rotaParcalari(List<HistoryPoint> noktalar) {
  if (noktalar.isEmpty) return {'type': 'FeatureCollection', 'features': const <GeoJson>[]};
  final parcalar = <GeoJson>[];
  var parca = <HistoryPoint>[noktalar.first];
  var tur = parcaTuru(noktalar.first.activity);

  void ekle() {
    if (parca.length < 2) return;
    parcalar.add({
      'type': 'Feature',
      'properties': {'tur': tur},
      'geometry': {
        'type': 'LineString',
        'coordinates': [for (final p in parca) [p.lng, p.lat]],
      },
    });
  }

  for (final p in noktalar.skip(1)) {
    final t = parcaTuru(p.activity);
    if (t != tur) {
      parca.add(p); // önceki parça yeni parçanın ilk noktasına kadar uzanır
      ekle();
      parca = [p];
      tur = t;
    } else {
      parca.add(p);
    }
  }
  ekle();
  return {
    'type': 'FeatureCollection',
    'features': [
      ...parcalar,
      _uc(noktalar.first, 'bas'),
      if (noktalar.length > 1) _uc(noktalar.last, 'son'),
    ],
  };
}

/// Kaydırma çubuğunun gösterdiği an: o andan önceki son nokta (öncesi yoksa ilk nokta)
HistoryPoint? andakiNokta(List<HistoryPoint> noktalar, DateTime an) {
  HistoryPoint? sonuc;
  for (final p in noktalar) {
    final t = p.recordedAt;
    if (t == null) continue;
    if (!t.isAfter(an)) {
      sonuc = p;
    } else {
      break;
    }
  }
  return sonuc ?? noktalar.firstOrNull;
}
