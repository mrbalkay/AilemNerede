import 'dart:async';
import 'dart:math' as math;

import 'package:hareket_algilama/kaza_penceresi.dart';

/// Kaza algılamanın kararı. Saf Dart: saat ve konum geçmişi dışarıdan verilir, platformdan
/// bağımsız test edilir. Eşikler tasarım belgesindeki (docs/superpowers/specs/2026-12-09-kaza-algilama-design.md)
/// beta değerleridir.
///
/// Akış: yerel örnekleyicinin ön tetik penceresi ([pencere]) ölçülür; darbe yeterliyse ve son
/// 10 sn'de araç hızı görüldüyse darbe "doğrulama bekliyor" olur. 20 sn içinde geçerli bir konum
/// aracın durduğunu (hız < 5 km/sa) ve darbe yerinden 50 m'den az uzaklaştığını gösterirse
/// [KazaAdayi] çıkar. Konum gelmezse (tünel, otopark) tetiklenmez. Adaydan sonra 10 dk yeni aday yok.
///
/// Darbe yeri bilinmez: darbeden önceki son konum Android'de 5 sn'ye kadar eski olabilir. Bu yüzden
/// 50 m'ye, araç o noktadan darbeye kadar gidebileceği yol eklenir. Serbest düşüşün ardından gelen
/// darbe (telefon düştü) kaza sayılmaz; düşüşten önce ayrı bir darbe varsa o ölçülür. Doğrulama
/// bekleyen birden çok darbe olabilir; sonradan gelen zayıf darbe öncekini silmez.

/// m/sn²
const yercekimi = 9.80665;

/// Hız kapısı: darbeden önceki [kapiSuresi] içinde bu hız (doğruluğu [gecerliDogruluk] içinde)
const kapiHizi = 30 / 3.6;
const kapiSuresi = Duration(seconds: 10);

/// Konum doğruluğu (m): bundan kötüsü ne kapıda ne doğrulamada sayılır
const gecerliDogruluk = 30.0;

/// Darbe: yerçekimi çıkarılmış ivmenin tepesi (g)
const darbeEsigiG = 4.0;

/// Darbenin kesin sayılması: bu ivmenin (g) en az [surekliEnAz] sürmesi ya da hız değişiminin
/// [darbeHizDegisimi]'ni geçmesi (ivmeden ya da GPS'ten)
const surekliEsikG = 2.5;
const surekliEnAz = Duration(milliseconds: 60);
const darbeHizDegisimi = 15 / 3.6;

/// Doğrulama: darbeden sonra bu süre içinde araç durmalı
const dogrulamaSuresi = Duration(seconds: 20);
const durmaHizi = 5 / 3.6;

/// Doğrulama: durulan yer darbe yerinden bu kadar (m) yakın. Darbe yeri bilinmediğinden darbeden
/// önceki son konumdan ölçülür ve araç o konumdan darbeye kadar gidebileceği yol eklenir.
const durmaMesafesi = 50.0;

/// Kesin olmayan darbe: darbeden sonraki ilk geçerli konum bu süre içinde gelmeli ve hızın en az
/// [darbeHizDegisimi] düştüğünü göstermeli (sarsıntıdan sonra yola devam edip ışıkta durmak sayılmaz)
const darbeHizSuresi = Duration(seconds: 6);

/// Aynı anda doğrulama bekleyebilecek en çok darbe
const _enCokBekleyen = 4;

/// Bir adaydan (geri sayımdan) sonra yeni aday çıkmaz
const kazaBeklemesi = Duration(minutes: 10);

/// Serbest düşüş: tepeden önceki 1 sn içinde ivme büyüklüğü bu değerin (g) altında, en az bu kadar
const _serbestDusmeG = 0.3;
const _serbestDusmeSuresi = Duration(milliseconds: 100);

/// Konum geçmişinin tutulduğu süre
const _gecmisSuresi = Duration(seconds: 60);

/// Dedektörün kullandığı konum
class KazaKonumu {
  const KazaKonumu({required this.zaman, required this.lat, required this.lng, required this.dogruluk, this.hizMs});

  final DateTime zaman;
  final double lat;
  final double lng;

  /// Yatay doğruluk (m)
  final double dogruluk;

  /// GPS hızı (m/sn); bilinmiyorsa null
  final double? hizMs;

  bool get gecerli => dogruluk >= 0 && dogruluk <= gecerliDogruluk;
}

/// Bir pencerenin ölçümü
class KazaDarbesi {
  const KazaDarbesi({
    required this.zaman,
    required this.tepeG,
    required this.surekliMs,
    required this.hizDegisimiKmsa,
    required this.serbestDusme,
    required this.tavanaVurdu,
    this.dususBasi,
  });

  /// Tepenin anı
  final DateTime zaman;

  /// Yerçekimi çıkarılmış ivmenin tepesi (g)
  final double tepeG;

  /// [surekliEsikG] üstünde kesintisiz geçen en uzun süre (ms)
  final double surekliMs;

  /// Darbe boyunca ivmeden bulunan hız değişimi (km/sa)
  final double hizDegisimiKmsa;

  /// Darbeden hemen önce serbest düşüş (telefon düştü)
  final bool serbestDusme;

  /// Serbest düşüşün başladığı an (varsa)
  final DateTime? dususBasi;

  /// Sensör ölçebildiğinin sınırına vurdu
  final bool tavanaVurdu;

  /// Darbe eşiği geçildi
  bool get darbeVar => tepeG >= darbeEsigiG || tavanaVurdu;

  /// İvme kendi başına yeterli; değilse GPS'ten hız değişimi aranır. Düşen telefonda ivmeye güvenilmez.
  bool get kesin =>
      darbeVar && !serbestDusme && (surekliMs >= surekliEnAz.inMilliseconds || hizDegisimiKmsa >= darbeHizDegisimi * 3.6);
}

/// Doğrulanmış kaza adayı: geri sayım başlar
class KazaAdayi {
  const KazaAdayi({required this.darbeZamani, required this.tepeG, this.hizKmsa, this.lat, this.lng});

  final DateTime darbeZamani;
  final double tepeG;

  /// Darbeden önceki hız (km/sa)
  final double? hizKmsa;

  /// Aracın durduğu yer
  final double? lat;
  final double? lng;

  /// Sunucuya giden alanlar (POST /crash-events, trigger hariç). Ham sensör verisi yok.
  Map<String, Object> toJson() => {
        'lat': ?_yuvarla(lat, 6),
        'lng': ?_yuvarla(lng, 6),
        'g_force': _yuvarla(tepeG, 1)!,
        'speed_kmh': ?_yuvarla(hizKmsa, 1),
        'detected_at': darbeZamani.toUtc().toIso8601String(),
      };

  static KazaAdayi? fromJson(Object? j) {
    if (j is! Map) return null;
    final zaman = DateTime.tryParse(j['detected_at']?.toString() ?? '');
    final g = j['g_force'];
    if (zaman == null || g is! num) return null;
    double? sayi(Object? v) => v is num ? v.toDouble() : null;
    return KazaAdayi(darbeZamani: zaman, tepeG: g.toDouble(), hizKmsa: sayi(j['speed_kmh']), lat: sayi(j['lat']), lng: sayi(j['lng']));
  }

  static double? _yuvarla(double? v, int basamak) => v == null ? null : double.parse(v.toStringAsFixed(basamak));
}

/// Doğrulama bekleyen darbe
class _Bekleyen {
  _Bekleyen(this.darbe, this.onceki, this.pay);

  final KazaDarbesi darbe;

  /// Darbeden önceki son geçerli konum
  final KazaKonumu onceki;

  /// Araç [onceki]'den darbeye kadar en çok bu kadar (m) yol almış olabilir
  final double pay;

  /// Kesin olmayan darbe: darbeden sonraki ilk konum hızın düştüğünü gösterdi
  bool hizDustu = false;
}

class KazaDedektoru {
  KazaDedektoru({DateTime Function()? saat}) : _saat = saat ?? DateTime.now;

  final DateTime Function() _saat;
  final _konumlar = <KazaKonumu>[];
  final _bekleyenler = <_Bekleyen>[];

  /// Son adayın darbe anı (bekleme bundan sayılır)
  DateTime? _sonAday;

  final _adaylar = StreamController<KazaAdayi>.broadcast(sync: true);

  /// Doğrulanan adaylar
  Stream<KazaAdayi> get adaylar => _adaylar.stream;

  /// Doğrulama bekleyen bir darbe var (çağıran bu sürede konum istemeli: araç durunca mesafe
  /// süzgeci yeni nokta göndermez)
  bool get bekliyor => _bekleyenler.isNotEmpty;

  /// Bekleyen darbelerin en geç doğrulama süresi sonu
  DateTime? get dogrulamaBitisi {
    DateTime? son;
    for (final b in _bekleyenler) {
      final t = b.darbe.zaman.add(dogrulamaSuresi);
      if (son == null || t.isAfter(son)) son = t;
    }
    return son;
  }

  /// Yeni konum. Bekleyen darbeyi doğrularsa adayı döner (ve [adaylar]'a yayar).
  KazaAdayi? konum(KazaKonumu k) {
    var i = _konumlar.length;
    while (i > 0 && _konumlar[i - 1].zaman.isAfter(k.zaman)) {
      i--;
    }
    _konumlar.insert(i, k);
    final sinir = _konumlar.last.zaman.subtract(_gecmisSuresi);
    _konumlar.removeWhere((e) => e.zaman.isBefore(sinir));
    return _dogrula(k);
  }

  /// Ön tetik penceresi. Darbe ve hız kapısı geçerse doğrulama bekler (bekleyen başka darbeler
  /// silinmez); pencereden önce gelmiş konumlar onu zaten doğruluyorsa adayı döner.
  KazaAdayi? pencere(KazaPenceresi p) {
    final o = _kazaDarbesi(p);
    if (o == null) return null;
    final son = _sonAday;
    if (son != null && o.zaman.isBefore(son.add(kazaBeklemesi))) return null;
    final kapiBasi = o.zaman.subtract(kapiSuresi);
    KazaKonumu? onceki;
    var kapiHizlisi = 0.0;
    for (final k in _konumlar) {
      if (k.zaman.isAfter(o.zaman) || !k.gecerli) continue;
      onceki = k;
      final h = k.hizMs ?? 0;
      if (!k.zaman.isBefore(kapiBasi) && h >= kapiHizi) kapiHizlisi = math.max(kapiHizlisi, h);
    }
    if (kapiHizlisi == 0 || onceki == null) return null;
    // Darbe yeri bilinmez: araç son konumdan darbeye kadar en çok bu hızla gitmiş olabilir
    final gecen = o.zaman.difference(onceki.zaman).inMicroseconds.clamp(0, kapiSuresi.inMicroseconds) / 1e6;
    _bekleyenler.add(_Bekleyen(o, onceki, (onceki.hizMs ?? kapiHizlisi) * gecen));
    if (_bekleyenler.length > _enCokBekleyen) _bekleyenler.removeAt(0);
    for (final k in _konumlar.where((k) => k.zaman.isAfter(o.zaman)).toList()) {
      final a = _dogrula(k);
      if (a != null) return a;
    }
    return null;
  }

  /// Pencerenin kaza sayılabilecek darbesi. Serbest düşüşün ardından gelen darbe telefonun
  /// düşmesidir; düşüşten önce ayrı bir darbe (kaza, ardından fırlayan telefon) varsa o ölçülür.
  static KazaDarbesi? _kazaDarbesi(KazaPenceresi p) {
    final o = darbeOlc(p);
    if (o == null) return null;
    if (o.serbestDusme) {
      final bas = o.dususBasi;
      if (bas == null) return null;
      final once = darbeOlc(KazaPenceresi(tetik: p.tetik, ornekler: [for (final e in p.ornekler) if (e.zaman.isBefore(bas)) e], tavan: p.tavan));
      return once != null && once.darbeVar && !once.serbestDusme ? once : null;
    }
    return o.darbeVar ? o : null;
  }

  /// Süresi dolan doğrulamaları bırakır (çağıran düzenli aralıkla çağırır)
  void zaman() {
    final simdi = _saat();
    _bekleyenler.removeWhere((b) => simdi.isAfter(b.darbe.zaman.add(dogrulamaSuresi)));
  }

  /// Bekleyen darbeler, bekleme süresi ve konum geçmişi silinir (algılama kapanınca)
  void sifirla() {
    _bekleyenler.clear();
    _sonAday = null;
    _konumlar.clear();
  }

  Future<void> kapat() => _adaylar.close();

  /// Bekleyen darbeleri (geliş sırasıyla) konumla doğrular; ilk doğrulananın adayını döner
  KazaAdayi? _dogrula(KazaKonumu k) {
    for (final b in [..._bekleyenler]) {
      final a = _dogrulaBir(b, k);
      if (a != null) return a;
    }
    return null;
  }

  KazaAdayi? _dogrulaBir(_Bekleyen b, KazaKonumu k) {
    if (!k.zaman.isAfter(b.darbe.zaman)) return null;
    if (k.zaman.isAfter(b.darbe.zaman.add(dogrulamaSuresi))) {
      _bekleyenler.remove(b);
      return null;
    }
    if (!k.gecerli) return null;
    final hiz = k.hizMs;
    if (!b.darbe.kesin && !b.hizDustu) {
      // İvme tek başına yetmiyor: hız darbeden hemen sonra düşmüş olmalı
      final oncekiHiz = b.onceki.hizMs;
      final dustu = hiz != null &&
          hiz >= 0 &&
          oncekiHiz != null &&
          k.zaman.difference(b.darbe.zaman) <= darbeHizSuresi &&
          oncekiHiz - hiz >= darbeHizDegisimi;
      if (!dustu) {
        _bekleyenler.remove(b);
        return null;
      }
      b.hizDustu = true;
    }
    if (hiz == null || hiz < 0 || hiz >= durmaHizi) return null;
    if (mesafe(b.onceki.lat, b.onceki.lng, k.lat, k.lng) >= durmaMesafesi + b.pay) return null;
    final a = KazaAdayi(
      darbeZamani: b.darbe.zaman,
      tepeG: b.darbe.tepeG,
      hizKmsa: b.onceki.hizMs == null ? null : b.onceki.hizMs! * 3.6,
      lat: k.lat,
      lng: k.lng,
    );
    _bekleyenler.clear();
    _sonAday = b.darbe.zaman;
    _adaylar.add(a);
    return a;
  }

  /// İki nokta arası (m), kısa mesafeler için eşdikdörtgen yaklaşım
  static double mesafe(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371000.0;
    final f = (lat1 + lat2) / 2 * math.pi / 180;
    final dx = (lng2 - lng1) * math.pi / 180 * math.cos(f);
    final dy = (lat2 - lat1) * math.pi / 180;
    return r * math.sqrt(dx * dx + dy * dy);
  }

  /// Pencerenin ölçümü. Yerçekimi, telefonun duruşundan bağımsız olarak tepeden önceki örneklerin
  /// eksen başına ortancasıyla bulunur ve çıkarılır (darbenin kendisi ortancayı bozmaz); tepeden
  /// sonra telefon döndüyse (fırladı, yere düştü) sonraki bölüm kendi ortancasıyla çıkarılır.
  /// En az iki örnek yoksa null.
  static KazaDarbesi? darbeOlc(KazaPenceresi p) {
    final o = p.ornekler;
    if (o.length < 2) return null;
    final araliklar = [for (var i = 1; i < o.length; i++) o[i].zaman.difference(o[i - 1].zaman).inMicroseconds / 1e6]
      ..removeWhere((d) => d <= 0);
    if (araliklar.isEmpty) return null;
    final dt = _ortanca(araliklar);

    // Tepeyi bulmak için yönden bağımsız kaba ölçü: | |a| - g |
    var kaba = 0;
    for (var i = 1; i < o.length; i++) {
      if ((_buyukluk(o[i]) - yercekimi).abs() > (_buyukluk(o[kaba]) - yercekimi).abs()) kaba = i;
    }
    final tKaba = o[kaba].zaman;
    final once = o.where((e) => e.zaman.isBefore(tKaba.subtract(const Duration(milliseconds: 150)))).toList();
    final sonra = o.where((e) => e.zaman.isAfter(tKaba.add(const Duration(milliseconds: 300)))).toList();
    final gOnce = _yercekimi(once.length >= 10 ? once : o);
    final gSonra = sonra.length >= 10 ? _yercekimi(sonra) : gOnce;
    final sinir = tKaba.add(const Duration(milliseconds: 100));

    final dinamik = <(double, double, double)>[
      for (final e in o)
        () {
          final g = e.zaman.isAfter(sinir) ? gSonra : gOnce;
          return (e.ax - g.$1, e.ay - g.$2, e.az - g.$3);
        }(),
    ];
    double boy((double, double, double) v) => math.sqrt(v.$1 * v.$1 + v.$2 * v.$2 + v.$3 * v.$3);
    final boylar = dinamik.map(boy).toList();
    var tepe = 0;
    for (var i = 1; i < boylar.length; i++) {
      if (boylar[i] > boylar[tepe]) tepe = i;
    }

    // Eşik üstünde en uzun kesintisiz süre
    var enUzun = 0, simdiki = 0;
    for (final b in boylar) {
      simdiki = b >= surekliEsikG * yercekimi ? simdiki + 1 : 0;
      enUzun = math.max(enUzun, simdiki);
    }

    // Tepenin çevresinde (≥ 0,5 g) ivmenin toplamı: darbe boyunca hız değişimi
    var bas = tepe, son = tepe;
    const alt = 0.5 * yercekimi;
    while (bas > 0 && boylar[bas - 1] >= alt) {
      bas--;
    }
    while (son < boylar.length - 1 && boylar[son + 1] >= alt) {
      son++;
    }
    var vx = 0.0, vy = 0.0, vz = 0.0;
    for (var i = bas; i <= son; i++) {
      vx += dinamik[i].$1 * dt;
      vy += dinamik[i].$2 * dt;
      vz += dinamik[i].$3 * dt;
    }

    // Tepeden önceki 1 sn içinde serbest düşüş
    final tTepe = o[tepe].zaman;
    final dususBasi = tTepe.subtract(const Duration(seconds: 1));
    var dusus = 0, enUzunDusus = 0;
    DateTime? dususunBasi, enUzunDusununBasi;
    for (final e in o) {
      if (e.zaman.isBefore(dususBasi) || !e.zaman.isBefore(tTepe)) continue;
      if (_buyukluk(e) < _serbestDusmeG * yercekimi) {
        if (dusus == 0) dususunBasi = e.zaman;
        dusus++;
      } else {
        dusus = 0;
      }
      if (dusus > enUzunDusus) {
        enUzunDusus = dusus;
        enUzunDusununBasi = dususunBasi;
      }
    }
    final serbestDusme = enUzunDusus * dt * 1000 >= _serbestDusmeSuresi.inMilliseconds;

    final tavan = p.tavan;
    final tavanaVurdu = tavan != null && o.any((e) => math.max(e.ax.abs(), math.max(e.ay.abs(), e.az.abs())) >= tavan * 0.98);

    return KazaDarbesi(
      zaman: tTepe,
      tepeG: boylar[tepe] / yercekimi,
      surekliMs: enUzun * dt * 1000,
      hizDegisimiKmsa: math.sqrt(vx * vx + vy * vy + vz * vz) * 3.6,
      serbestDusme: serbestDusme,
      tavanaVurdu: tavanaVurdu,
      dususBasi: serbestDusme ? enUzunDusununBasi : null,
    );
  }

  static double _buyukluk(IvmeOrnegi e) => math.sqrt(e.ax * e.ax + e.ay * e.ay + e.az * e.az);

  static (double, double, double) _yercekimi(List<IvmeOrnegi> o) =>
      (_ortanca([for (final e in o) e.ax]), _ortanca([for (final e in o) e.ay]), _ortanca([for (final e in o) e.az]));

  static double _ortanca(List<double> v) {
    final s = [...v]..sort();
    final m = s.length ~/ 2;
    return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
  }
}
