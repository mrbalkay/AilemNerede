// Kaza dedektörü: yapay ivme izleri (yerçekimi dahil, telefon eğik tutucuda) ve GPS akışıyla
// pozitif darbeler ve bilinen yanlış alarm durumları.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ailemnerede/services/kaza_dedektoru.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hareket_algilama/kaza_penceresi.dart';

const _g = 9.80665;

/// Telefonun tutucudaki duruşu: yerçekimi vektörü (m/sn²), ekranı sürücüye dönük ve eğik
const _yercekimi = (x: 0.9, y: 8.3, z: 5.15);

final _t0 = DateTime.utc(2026, 12, 9, 10);

DateTime _sn(num s) => _t0.add(Duration(microseconds: (s * 1e6).round()));

/// Yapay ivme izi kurucusu: [hz] örnekleme, yerçekimi + yol titreşimi + eklenen darbeler
class _Iz {
  _Iz({this.hz = 100, this.bas = -2, this.son = 2, this.titresim = 0.6, int tohum = 7, ({double x, double y, double z})? yercekimi})
      : _rnd = math.Random(tohum),
        _gv = yercekimi ?? _yercekimi;

  final double hz;
  final double bas;
  final double son;
  final double titresim;
  final math.Random _rnd;
  final ({double x, double y, double z}) _gv;

  /// Darbeler: (merkez sn, tepe g, süre ms, yön) yarım sinüs
  final _darbeler = <(double, double, double, ({double x, double y, double z}))>[];

  /// Serbest düşüş aralıkları (sn): ivme ~0
  final _dususler = <(double, double)>[];

  /// Uzun süreli ivme (fren): (başlangıç, bitiş, g, yön)
  final _surekli = <(double, double, double, ({double x, double y, double z}))>[];

  /// Telefonun döndüğü an: sonrasında yerçekimi başka eksende (tutucudan çıkarma)
  double? donme;

  void darbe(double merkez, double tepeG, double sureMs, {({double x, double y, double z}) yon = (x: 0.2, y: -0.3, z: -0.93)}) =>
      _darbeler.add((merkez, tepeG, sureMs, _birim(yon)));

  void dusus(double bas, double son) => _dususler.add((bas, son));

  void surekli(double bas, double son, double g, {({double x, double y, double z}) yon = (x: 0, y: 0, z: -1)}) =>
      _surekli.add((bas, son, g, _birim(yon)));

  static ({double x, double y, double z}) _birim(({double x, double y, double z}) v) {
    final n = math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
    return (x: v.x / n, y: v.y / n, z: v.z / n);
  }

  KazaPenceresi pencere({DateTime? tetik, double? tavan}) {
    final ornekler = <IvmeOrnegi>[];
    final adim = 1 / hz;
    for (var t = bas; t <= son + 1e-9; t += adim) {
      final dusuyor = _dususler.any((d) => t >= d.$1 && t <= d.$2);
      final dondu = donme != null && t >= donme!;
      var gx = dondu ? _gv.z : _gv.x, gy = dondu ? _gv.x : _gv.y, gz = dondu ? _gv.y : _gv.z;
      if (dusuyor) {
        gx = gy = gz = 0;
      }
      double n() => (_rnd.nextDouble() * 2 - 1) * (dusuyor ? 0.1 : titresim);
      var x = gx + n(), y = gy + n(), z = gz + n();
      for (final (m, tepe, ms, yon) in _darbeler) {
        final yarim = ms / 2000;
        if ((t - m).abs() < yarim) {
          final a = tepe * _g * math.sin(math.pi * (t - (m - yarim)) / (2 * yarim));
          x += a * yon.x;
          y += a * yon.y;
          z += a * yon.z;
        }
      }
      for (final (b, s, gg, yon) in _surekli) {
        if (t >= b && t <= s) {
          x += gg * _g * yon.x;
          y += gg * _g * yon.y;
          z += gg * _g * yon.z;
        }
      }
      if (tavan != null) {
        x = x.clamp(-tavan, tavan);
        y = y.clamp(-tavan, tavan);
        z = z.clamp(-tavan, tavan);
      }
      ornekler.add(IvmeOrnegi(_sn(t), x, y, z));
    }
    return KazaPenceresi(tetik: tetik ?? _sn(0), ornekler: ornekler, tavan: tavan);
  }
}

/// Düz yolda sabit hızla giden araç: her sn bir GPS noktası (kuzeye doğru)
List<KazaKonumu> _yol({required double bas, required double son, required double kmsa, double dogruluk = 8, double baslangicM = 0}) {
  final noktalar = <KazaKonumu>[];
  for (var t = bas; t <= son + 1e-9; t += 1) {
    final m = baslangicM + (t - bas) * kmsa / 3.6;
    noktalar.add(KazaKonumu(zaman: _sn(t), lat: 41.0 + m / 111320, lng: 29.0, dogruluk: dogruluk, hizMs: kmsa / 3.6));
  }
  return noktalar;
}

/// Pencereyi [sn] saniye kaydırır
KazaPenceresi _kaydir(KazaPenceresi p, double sn) {
  final f = Duration(microseconds: (sn * 1e6).round());
  return KazaPenceresi(tetik: p.tetik.add(f), ornekler: [for (final o in p.ornekler) IvmeOrnegi(o.zaman.add(f), o.ax, o.ay, o.az)], tavan: p.tavan);
}

/// [m] metre kuzeydeki nokta
KazaKonumu _nokta(double t, double m, double kmsa, {double dogruluk = 8}) =>
    KazaKonumu(zaman: _sn(t), lat: 41.0 + m / 111320, lng: 29.0, dogruluk: dogruluk, hizMs: kmsa / 3.6);

void main() {
  late DateTime simdi;
  late KazaDedektoru d;
  late List<KazaAdayi> adaylar;

  setUp(() {
    simdi = _sn(0);
    d = KazaDedektoru(saat: () => simdi);
    adaylar = [];
    d.adaylar.listen(adaylar.add);
  });

  /// [kmsa] ile 15 sn sürüş, t=0'da pencere; sonra [sonrasi] noktaları (her biri işlenmeden önce saat ilerler)
  KazaAdayi? senaryo(KazaPenceresi p, {double kmsa = 50, List<KazaKonumu> sonrasi = const []}) {
    for (final k in _yol(bas: -15, son: -0.4, kmsa: kmsa)) {
      d.konum(k);
    }
    simdi = _sn(2);
    d.pencere(p);
    KazaAdayi? sonuc;
    for (final k in sonrasi) {
      simdi = k.zaman;
      sonuc ??= d.konum(k);
      d.zaman();
    }
    simdi = _sn(30);
    d.zaman();
    return sonuc;
  }

  /// [senaryo]'da darbeden önceki son noktanın (t = -1) yeri (m)
  double onceki(double kmsa) => 14 * kmsa / 3.6;

  /// Araç darbeyle durur: son noktanın [ileri] m ötesinde, hız 0
  List<KazaKonumu> durdu({double kmsa = 50, double ileri = 18}) =>
      [for (var t = 3.0; t <= 18; t += 3) _nokta(t, onceki(kmsa) + ileri, 0)];

  group('yerçekimi ve darbe ölçümü', () {
    test('yalnızca yerçekimi ve titreşim: tepe < 1 g', () {
      final o = KazaDedektoru.darbeOlc(_Iz().pencere());
      expect(o, isNotNull);
      expect(o!.tepeG, lessThan(1));
    });

    test('yerçekimi telefonun duruşundan bağımsız çıkarılır', () {
      for (final g in [(x: 0.0, y: 0.0, z: _g), (x: _g, y: 0.0, z: 0.0), (x: 0.0, y: -6.93, z: 6.93)]) {
        final iz = _Iz(yercekimi: g)..darbe(0, 10, 30);
        final o = KazaDedektoru.darbeOlc(iz.pencere())!;
        expect(o.tepeG, closeTo(10, 1.2), reason: '$g');
      }
    });

    test('darbe yönü ne olursa olsun tepe aynı ölçülür', () {
      for (final yon in [(x: 1.0, y: 0.0, z: 0.0), (x: 0.0, y: 1.0, z: 0.0), (x: 0.0, y: -0.83, z: -0.52)]) {
        final iz = _Iz()..darbe(0, 8, 40, yon: yon);
        expect(KazaDedektoru.darbeOlc(iz.pencere())!.tepeG, closeTo(8, 1), reason: '$yon');
      }
    });

    test('uzun darbe (≥ 2,5 g ≥ 60 ms) kesin sayılır; kısa darbe GPS hız değişimini bekler', () {
      final uzun = KazaDedektoru.darbeOlc((_Iz()..darbe(0, 6, 120)).pencere())!;
      expect(uzun.surekliMs, greaterThanOrEqualTo(60));
      expect(uzun.kesin, isTrue);
      final kisa = KazaDedektoru.darbeOlc((_Iz()..darbe(0, 6, 30)).pencere())!;
      expect(kisa.surekliMs, lessThan(60));
      expect(kisa.kesin, isFalse);
    });

    test('büyük ve kısa darbede ivmeden hız değişimi ≥ 15 km/sa kesin sayılır', () {
      final o = KazaDedektoru.darbeOlc((_Iz()..darbe(0, 20, 40)).pencere())!;
      expect(o.hizDegisimiKmsa, greaterThanOrEqualTo(15));
      expect(o.kesin, isTrue);
    });

    test('serbest düşüşün ardından gelen darbe telefon düşmesi sayılır, kesin olmaz', () {
      final iz = _Iz()
        ..dusus(-0.45, -0.005)
        ..darbe(0, 25, 12);
      final o = KazaDedektoru.darbeOlc(iz.pencere())!;
      expect(o.serbestDusme, isTrue);
      expect(o.kesin, isFalse);
    });

    test('sensör tavanına vuran değer 4 g altında olsa da darbe sayılır', () {
      final iz = _Iz()..darbe(0, 12, 40);
      final o = KazaDedektoru.darbeOlc(iz.pencere(tavan: 2 * _g))!;
      expect(o.tavanaVurdu, isTrue);
      expect(o.darbeVar, isTrue);
    });

    test('boş ya da tek örnekli pencere ölçülmez', () {
      expect(KazaDedektoru.darbeOlc(KazaPenceresi(tetik: _t0, ornekler: const [])), isNull);
      expect(KazaDedektoru.darbeOlc(KazaPenceresi(tetik: _t0, ornekler: [IvmeOrnegi(_t0, 0, 0, _g)])), isNull);
    });
  });

  group('pozitif: sürüşte darbe ve ardından durma', () {
    for (final (tepe, ms) in [(5.0, 40.0), (8.0, 20.0), (8.0, 30.0), (12.0, 25.0), (20.0, 20.0), (20.0, 40.0), (15.0, 35.0)]) {
      test('$tepe g, $ms ms yarım sinüs', () {
        // Kısa darbelerde örnekleme anı tepeyi kaçırmasın diye darbe bir örneğe ortalanır
        final iz = _Iz()..darbe(0, tepe, ms);
        final a = senaryo(iz.pencere(), sonrasi: durdu());
        expect(a, isNotNull);
        expect(adaylar, hasLength(1));
        expect(a!.tepeG, closeTo(tepe, tepe * 0.15 + 0.6));
        expect(a.hizKmsa, closeTo(50, 0.5));
        expect(a.darbeZamani.difference(_t0).inMilliseconds.abs(), lessThan(30));
        expect(a.lat, isNotNull);
      });
    }

    test('farklı örnekleme anlarında 10 g 30 ms darbe kaçmaz', () {
      for (final kayma in [0.0, 0.002, 0.004, 0.006, 0.008]) {
        final dd = KazaDedektoru(saat: () => simdi);
        for (final k in _yol(bas: -15, son: -0.4, kmsa: 50)) {
          dd.konum(k);
        }
        dd.pencere((_Iz()..darbe(kayma, 10, 30)).pencere());
        KazaAdayi? a;
        for (final k in durdu()) {
          a ??= dd.konum(k);
        }
        expect(a, isNotNull, reason: 'kayma $kayma');
      }
    });

    test('uzun (kesin) darbe: GPS hız değişimi olmasa da durma ve yer değişimi yeter', () {
      final iz = _Iz()..darbe(0, 6, 150);
      // Önceki nokta 4 km/sa (son 10 sn'de 50 km/sa vardı), sonra durdu
      for (final k in _yol(bas: -15, son: -6, kmsa: 50)) {
        d.konum(k);
      }
      d.konum(_nokta(-1, 80, 4));
      d.pencere(iz.pencere());
      expect(d.konum(_nokta(4, 82, 0)), isNotNull);
    });

    test('50 Hz örneklemede de (uzun darbe) algılanır', () {
      final iz = _Iz(hz: 50)..darbe(0, 10, 80);
      expect(senaryo(iz.pencere(), sonrasi: durdu()), isNotNull);
    });

    test('sensör tavanına vuran darbe (±2 g sensör) de algılanır', () {
      final iz = _Iz()..darbe(0, 12, 40);
      expect(senaryo(iz.pencere(tavan: 2 * _g), sonrasi: durdu()), isNotNull);
    });

    test('aday sunucuya gidecek alanları taşır', () {
      final a = senaryo((_Iz()..darbe(0, 9, 30)).pencere(), sonrasi: durdu())!;
      final j = a.toJson();
      expect(j['g_force'], isA<double>());
      expect(j['speed_kmh'], closeTo(50, 0.5));
      expect(j['lat'], isA<double>());
      expect(j['lng'], 29.0);
      expect(j['detected_at'], a.darbeZamani.toUtc().toIso8601String());
      expect(KazaAdayi.fromJson(j)!.tepeG, j['g_force']);
    });
  });

  group('negatif', () {
    test('park hâlindeyken telefon düşüyor', () {
      final iz = _Iz(titresim: 0.05)
        ..dusus(-0.45, -0.005)
        ..darbe(0, 30, 8);
      final olcum = KazaDedektoru.darbeOlc(iz.pencere())!;
      expect(olcum.darbeVar, isTrue, reason: 'darbe ölçülür; hız kapısı reddeder');
      expect(olcum.serbestDusme, isTrue);
      for (final k in _yol(bas: -15, son: -0.4, kmsa: 0)) {
        d.konum(k);
      }
      d.pencere(iz.pencere());
      expect(d.bekliyor, isFalse);
      for (final k in durdu(kmsa: 0, ileri: 1)) {
        expect(d.konum(k), isNull);
      }
      expect(d.bekliyor, isFalse);
      expect(adaylar, isEmpty);
    });

    test('yürürken telefon düşüyor', () {
      final iz = _Iz(titresim: 1.5)
        ..dusus(-0.4, -0.005)
        ..darbe(0, 25, 10);
      for (final k in _yol(bas: -15, son: -0.4, kmsa: 5)) {
        d.konum(k);
      }
      d.pencere(iz.pencere());
      expect(d.bekliyor, isFalse);
      for (final k in durdu()) {
        expect(d.konum(k), isNull);
      }
      expect(adaylar, isEmpty);
    });

    test('sürüşte telefonu tutucuya takma/çıkarma: araç yoluna devam eder', () {
      final iz = _Iz()
        ..darbe(-0.3, 3, 80)
        ..darbe(0, 4.5, 50)
        ..donme = 0.1;
      final a = senaryo(iz.pencere(), sonrasi: _yol(bas: 1, son: 20, kmsa: 50, baslangicM: onceki(50) + 28));
      expect(a, isNull);
      expect(adaylar, isEmpty);
    });

    test('dururken telefonu tutucudan çıkarma', () {
      final iz = _Iz(titresim: 0.05)
        ..darbe(0, 4.5, 70)
        ..donme = 0.05;
      for (final k in _yol(bas: -15, son: -0.4, kmsa: 0)) {
        d.konum(k);
      }
      d.pencere(iz.pencere());
      for (final k in durdu()) {
        expect(d.konum(k), isNull);
      }
      expect(adaylar, isEmpty);
    });

    test('hız kasisi: kısa sarsıntı, araç yavaşlayıp devam eder', () {
      final iz = _Iz(titresim: 0.8)
        ..darbe(0, 4.5, 30, yon: (x: 0, y: 0.5, z: 0.86))
        ..darbe(0.35, 3.5, 30, yon: (x: 0, y: 0.5, z: 0.86));
      final sonrasi = [
        for (var t = 1.0; t <= 6; t += 1) _nokta(t, onceki(35) + 10 + t * 5, 18),
        for (var t = 7.0; t <= 20; t += 1) _nokta(t, onceki(35) + 40 + (t - 7) * 11, 40),
      ];
      expect(senaryo(iz.pencere(), kmsa: 35, sonrasi: sonrasi), isNull);
      expect(adaylar, isEmpty);
    });

    test('çukur: sert ve kısa darbe, araç yoluna devam eder', () {
      final iz = _Iz(titresim: 0.8)..darbe(0, 9, 15, yon: (x: 0.1, y: 0.4, z: 0.9));
      expect(KazaDedektoru.darbeOlc(iz.pencere())!.darbeVar, isTrue, reason: 'darbe ölçülür; doğrulama reddeder');
      expect(senaryo(iz.pencere(), kmsa: 60, sonrasi: _yol(bas: 1, son: 20, kmsa: 58, baslangicM: onceki(60) + 33)), isNull);
      expect(adaylar, isEmpty);
    });

    test('sert fren: 60 km/sa → 0, darbe yok', () {
      final iz = _Iz(bas: -2, son: 2)..surekli(-2, 2, 0.9, yon: (x: 0, y: -0.3, z: -0.95));
      final sonrasi = [for (var t = 1.0; t <= 18; t += 1) _nokta(t, onceki(60) + 15 + math.min(t, 3) * 2, t < 3 ? 15 : 0)];
      expect(senaryo(iz.pencere(), kmsa: 60, sonrasi: sonrasi), isNull);
      expect(d.bekliyor, isFalse);
      expect(adaylar, isEmpty);
    });

    test('tünel: darbe sonrası konum gelmez ya da doğruluğu kötü: tetiklenmez', () {
      final iz = _Iz()..darbe(0, 10, 30);
      for (final k in _yol(bas: -15, son: -0.4, kmsa: 50)) {
        d.konum(k);
      }
      d.pencere(iz.pencere());
      expect(d.bekliyor, isTrue, reason: 'darbe doğrulama bekler; konum gelmez');
      d.sifirla();
      final kotu = [for (var t = 3.0; t <= 18; t += 3) _nokta(t, onceki(50) + 18, 0, dogruluk: 250)];
      expect(senaryo(iz.pencere(), sonrasi: kotu), isNull);
      expect(d.bekliyor, isFalse);
      // Tünelden çıkınca (doğrulama süresi geçtikten sonra) gelen durgun nokta da tetiklemez
      simdi = _sn(25);
      expect(d.konum(_nokta(25, onceki(50) + 18, 0)), isNull);
      expect(adaylar, isEmpty);
    });

    test('hız kapısı: son 10 sn içinde 30 km/sa yoksa darbe beklenmez', () {
      for (final k in _yol(bas: -30, son: -12, kmsa: 50)) {
        d.konum(k);
      }
      for (final k in _yol(bas: -11, son: -1, kmsa: 20, baslangicM: 250)) {
        d.konum(k);
      }
      d.pencere((_Iz()..darbe(0, 15, 40)).pencere());
      expect(d.bekliyor, isFalse);
    });

    test('hız kapısı: doğruluğu 30 m\'den kötü hızlı nokta sayılmaz', () {
      for (final k in _yol(bas: -15, son: -0.4, kmsa: 50, dogruluk: 60)) {
        d.konum(k);
      }
      d.pencere((_Iz()..darbe(0, 15, 40)).pencere());
      expect(d.bekliyor, isFalse);
    });

    test('durma 50 m\'den uzakta: araç yoluna devam edip ileride durdu', () {
      final iz = _Iz()..darbe(0, 10, 30);
      final sonrasi = [for (var t = 1.0; t <= 6; t += 1) _nokta(t, onceki(50) + 14 + t * 12, 40), _nokta(9, onceki(50) + 100, 0), _nokta(12, onceki(50) + 100, 0)];
      expect(senaryo(iz.pencere(), sonrasi: sonrasi), isNull);
    });

    test('20 sn içinde durmazsa aday düşer', () {
      final iz = _Iz()..darbe(0, 10, 30);
      final sonrasi = [for (var t = 1.0; t <= 19; t += 3) _nokta(t, onceki(50) + 14 + t, 12), _nokta(22, onceki(50) + 20, 0)];
      expect(senaryo(iz.pencere(), sonrasi: sonrasi), isNull);
      expect(adaylar, isEmpty);
    });

    test('4 g altındaki sarsıntı darbe sayılmaz', () {
      final iz = _Iz()..darbe(0, 3.2, 120);
      expect(senaryo(iz.pencere(), sonrasi: durdu()), isNull);
    });
  });

  group('bekleme ve yeni darbe', () {
    test('adaydan sonra 10 dk yeni aday yok, sonra yeniden algılar', () {
      expect(senaryo((_Iz()..darbe(0, 10, 30)).pencere(), sonrasi: durdu()), isNotNull);
      KazaAdayi? yeniden(double t0) {
        for (final k in _yol(bas: t0 - 15, son: t0 - 0.4, kmsa: 50, baslangicM: 1000 + t0 * 14)) {
          d.konum(k);
        }
        final iz = _Iz(bas: -2, son: 2)..darbe(0, 10, 30);
        final p = iz.pencere();
        final kaydirilmis = KazaPenceresi(
          tetik: p.tetik.add(Duration(milliseconds: (t0 * 1000).round())),
          ornekler: [for (final o in p.ornekler) IvmeOrnegi(o.zaman.add(Duration(milliseconds: (t0 * 1000).round())), o.ax, o.ay, o.az)],
        );
        simdi = _sn(t0 + 2);
        d.pencere(kaydirilmis);
        KazaAdayi? a;
        for (var t = t0 + 3; t <= t0 + 18; t += 3) {
          simdi = _sn(t);
          a ??= d.konum(_nokta(t, 1000 + t0 * 14 + 210, 0));
        }
        return a;
      }

      expect(yeniden(300), isNull, reason: '5 dk sonra');
      expect(yeniden(660), isNotNull, reason: '11 dk sonra');
      expect(adaylar, hasLength(2));
    });

    test('doğrulama beklenirken gelen yeni darbe de doğrulanır (çukurdan sonra asıl kaza)', () {
      for (final k in _yol(bas: -15, son: -0.4, kmsa: 60)) {
        d.konum(k);
      }
      d.pencere((_Iz()..darbe(0, 6, 20)).pencere());
      expect(d.bekliyor, isTrue);
      // Çukurdan sonra yola devam, 10 sn sonra asıl kaza
      for (var t = 1.0; t <= 9.6; t += 1) {
        d.konum(_nokta(t, t * 16.7, 60));
      }
      final iz = _Iz()..darbe(0, 14, 35);
      final p = iz.pencere();
      d.pencere(KazaPenceresi(
        tetik: _sn(10),
        ornekler: [for (final o in p.ornekler) IvmeOrnegi(o.zaman.add(const Duration(seconds: 10)), o.ax, o.ay, o.az)],
      ));
      KazaAdayi? a;
      for (var t = 13.0; t <= 25; t += 3) {
        simdi = _sn(t);
        a ??= d.konum(_nokta(t, 170, 0));
      }
      expect(a, isNotNull);
      expect(a!.tepeG, closeTo(14, 2));
    });

    test('sıfırla: bekleyen darbe ve bekleme süresi silinir', () {
      expect(senaryo((_Iz()..darbe(0, 10, 30)).pencere(), sonrasi: durdu()), isNotNull);
      d.sifirla();
      adaylar.clear();
      expect(senaryo((_Iz()..darbe(0, 10, 30)).pencere(), sonrasi: durdu()), isNotNull);
    });
  });

  group('Android konum aralığı: darbe yeri son noktadan ileride', () {
    /// Her 5 sn'de bir nokta (Android sürüş akışı: 20 m / 5 sn); son nokta [son] sn'de
    List<KazaKonumu> seyrek({required double son, required double kmsa}) => [
          for (var t = son - 25; t <= son + 1e-9; t += 5) _nokta(t, (t - (son - 25)) * kmsa / 3.6, kmsa),
        ];

    test('60 km/sa, son nokta darbeden 4 sn önce: araç darbe yerinde durdu, aday çıkar', () {
      for (final k in seyrek(son: -4, kmsa: 60)) {
        d.konum(k);
      }
      final sonM = 25 * 60 / 3.6;
      d.pencere((_Iz()..darbe(0, 8, 120)).pencere());
      expect(d.bekliyor, isTrue);
      // Darbe yeri son noktadan ~67 m ileride; araç oradan 10 m kayıp durdu
      simdi = _sn(3);
      expect(d.konum(_nokta(3, sonM + 4 * 60 / 3.6 + 10, 0)), isNotNull);
    });

    test('90 km/sa, son nokta darbeden 2,5 sn önce: aday çıkar', () {
      for (final k in seyrek(son: -2.5, kmsa: 90)) {
        d.konum(k);
      }
      final sonM = 25 * 90 / 3.6;
      d.pencere((_Iz()..darbe(0, 10, 120)).pencere());
      simdi = _sn(4);
      expect(d.konum(_nokta(4, sonM + 2.5 * 25 + 8, 0)), isNotNull);
    });

    test('darbe yerinden 50 m\'den fazla ileride durduysa aday yok', () {
      for (final k in seyrek(son: -4, kmsa: 60)) {
        d.konum(k);
      }
      final sonM = 25 * 60 / 3.6;
      d.pencere((_Iz()..darbe(0, 8, 120)).pencere());
      simdi = _sn(8);
      expect(d.konum(_nokta(8, sonM + 4 * 60 / 3.6 + 85, 0)), isNull);
      expect(adaylar, isEmpty);
    });
  });

  group('sürüşte düşen telefon ve kesin olmayan darbe', () {
    test('frende tutucudan düşen telefon, ardından ışıkta duruş: aday yok', () {
      final iz = _Iz()
        ..dusus(-0.4, -0.005)
        ..darbe(0, 25, 10);
      final sonrasi = [for (var t = 1.0; t <= 18; t += 1) _nokta(t, onceki(40) + 20, 0)];
      expect(senaryo(iz.pencere(), kmsa: 40, sonrasi: sonrasi), isNull);
      expect(adaylar, isEmpty);
    });

    test('kazadan sonra fırlayan telefon: düşüşten önceki darbe ölçülür, aday çıkar', () {
      final iz = _Iz()
        ..darbe(-0.6, 8, 120)
        ..dusus(-0.4, -0.005)
        ..darbe(0, 25, 10);
      final a = senaryo(iz.pencere(), sonrasi: durdu());
      expect(a, isNotNull);
      expect(a!.tepeG, closeTo(8, 1.5));
    });

    test('kısa sarsıntı, araç yoluna devam edip sonra ışıkta durur: aday yok', () {
      final iz = _Iz(titresim: 0.8)..darbe(0, 9, 15, yon: (x: 0.1, y: 0.4, z: 0.9));
      final o = onceki(40);
      final sonrasi = [
        _nokta(1, o + 14, 40),
        _nokta(2, o + 25, 35),
        _nokta(3, o + 33, 25),
        _nokta(4, o + 38, 10),
        _nokta(7, o + 40, 0),
        _nokta(10, o + 40, 0),
      ];
      expect(senaryo(iz.pencere(), kmsa: 40, sonrasi: sonrasi), isNull);
      expect(adaylar, isEmpty);
    });
  });

  group('birden çok bekleyen darbe', () {
    test('kesin darbe beklerken gelen zayıf darbe onu silmez (GPS hızı gecikti)', () {
      for (final k in _yol(bas: -15, son: -0.4, kmsa: 60)) {
        d.konum(k);
      }
      final o = onceki(60);
      d.pencere((_Iz()..darbe(0, 8, 120)).pencere());
      // Füzyon sağlayıcısı gecikmeli hız verdi: 12 km/sa (durmuş sayılmaz)
      simdi = _sn(1);
      expect(d.konum(_nokta(1, o + 10, 12)), isNull);
      // 3 sn sonra kısa, kesin olmayan ikinci sarsıntı
      simdi = _sn(5);
      d.pencere(_kaydir((_Iz()..darbe(0, 9, 15)).pencere(), 3));
      simdi = _sn(6);
      final a = d.konum(_nokta(6, o + 12, 0));
      expect(a, isNotNull);
      expect(a!.tepeG, closeTo(8, 1.5));
    });
  });

  group('yerel pencere çözümleme', () {
    test('düz Float64List: [ms, x, y, z, ...] tetiğe göre', () {
      final p = KazaPenceresi.cozumle({
        'tetik': 1765274400000,
        'tavan': 78.4,
        'ornekler': Float64List.fromList([-10, 0, 0, 9.8, 0, 1, 2, 30, 10, 0, 0, 9.8]),
      })!;
      expect(p.tetik, DateTime.fromMillisecondsSinceEpoch(1765274400000, isUtc: true));
      expect(p.tavan, 78.4);
      expect(p.ornekler, hasLength(3));
      expect(p.ornekler[0].zaman, p.tetik.subtract(const Duration(milliseconds: 10)));
      expect(p.ornekler[1].az, 30);
      expect(p.ornekler[2].zaman, p.tetik.add(const Duration(milliseconds: 10)));
    });

    test('kesirli ms ve List<num> da kabul edilir', () {
      final p = KazaPenceresi.cozumle({'tetik': 1765274400000, 'ornekler': [-2.5, 0, 0, 9.8, 2.5, 0, 0, 9.8]})!;
      expect(p.ornekler[0].zaman, p.tetik.subtract(const Duration(microseconds: 2500)));
      expect(p.tavan, isNull);
    });

    test('bozuk yanıtlar null', () {
      expect(KazaPenceresi.cozumle(null), isNull);
      expect(KazaPenceresi.cozumle({'tetik': 'x', 'ornekler': <double>[]}), isNull);
      expect(KazaPenceresi.cozumle({'tetik': 1, 'ornekler': [1, 2, 3]}), isNull);
      expect(KazaPenceresi.cozumle({'tetik': 1}), isNull);
    });
  });
}
