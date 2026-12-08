/// Kişinin hareket durumu: telefonun hareket algılaması ile GPS hızının birleşimi.
/// Saf Dart: platformdan bağımsız, test edilir.
enum Hareket {
  still,
  walking,
  running,
  cycling,
  driving,
  unknown;

  /// Sunucuya giden ad
  String get api => name;

  static Hareket? apiden(String? s) {
    for (final h in values) {
      if (h.name == s) return h;
    }
    return null;
  }

  /// Yürüyüş, koşu, bisiklet ya da araç
  bool get hareketli => this == walking || this == running || this == cycling || this == driving;
}

/// m/sn: 15 km/sa. Sunucudaki yolculuk eşiğiyle (Yolculuk::HAREKET_HIZI) aynı.
const aracHizi = 15 / 3.6;

/// m/sn: 30 km/sa. Cihaz yürüyor/koşuyor dese de bunun üstü araçtır.
const kesinAracHizi = 30 / 3.6;

/// m/sn: 40 km/sa. Cihaz bisiklet dese de bunun üstü araçtır.
const bisikletUstHizi = 40 / 3.6;

/// m/sn: bunun altı araçta "yavaş" sayılır (trafik, kırmızı ışık)
const _aracYavas = 1.4;

/// m/sn: izin yokken eşikler
const _duruyorUst = 0.3;
const _yuruyusUst = 7 / 3.6;

/// Araçtan çıkmak için gereken kesintisiz yavaşlık
const _aracCikisSuresi = Duration(seconds: 180);

/// Cihaz "araç" dediğinde, bu süre içinde 15 km/sa görülmüş olmalı
const _aracHizPenceresi = Duration(seconds: 120);

/// Telefonun hareket algılaması (cihaz) ile GPS hızını birleştirir. Araçtayken kısa duruşlar
/// (kırmızı ışık, trafik) durumu bozmaz; araçtan çıkmak için cihazın kesin yürüyüş/koşu/bisiklet
/// algılaması ya da 3 dakika kesintisiz yavaşlık gerekir.
class HareketBirlestirici {
  Hareket _durum = Hareket.unknown;
  DateTime? _sonHizli;
  DateTime? _yavasBas;

  Hareket get durum => _durum;

  /// [cihaz]: telefonun algıladığı durum (izin yoksa null). [hizMs]: GPS hızı (bilinmiyorsa null).
  Hareket guncelle({Hareket? cihaz, double? hizMs, required DateTime zaman}) {
    if (hizMs != null && hizMs >= aracHizi) _sonHizli = zaman;
    final yakindaHizli = _sonHizli != null && zaman.difference(_sonHizli!) <= _aracHizPenceresi;

    if (_durum == Hareket.driving) {
      final kesinBaska = cihaz == Hareket.walking || cihaz == Hareket.running || cihaz == Hareket.cycling;
      if (kesinBaska && (hizMs == null || hizMs < aracHizi)) {
        _cik(cihaz!);
        return _durum;
      }
      if (hizMs != null) {
        if (hizMs < _aracYavas) {
          _yavasBas ??= zaman;
          if (zaman.difference(_yavasBas!) > _aracCikisSuresi) {
            _cik(_siniflandir(cihaz == Hareket.driving ? null : cihaz, hizMs) ?? Hareket.still);
          }
        } else {
          _yavasBas = null;
        }
      }
      return _durum;
    }

    if (_aracMi(cihaz, hizMs, yakindaHizli)) {
      _durum = Hareket.driving;
      _yavasBas = null;
      return _durum;
    }
    final yeni = _siniflandir(cihaz == Hareket.driving ? null : cihaz, hizMs, cihazAracDedi: cihaz == Hareket.driving);
    if (yeni != null) _durum = yeni;
    return _durum;
  }

  void _cik(Hareket yeni) {
    _durum = yeni;
    _yavasBas = null;
  }

  static bool _aracMi(Hareket? cihaz, double? hiz, bool yakindaHizli) {
    final h = hiz ?? -1;
    switch (cihaz) {
      case Hareket.driving:
        return yakindaHizli;
      case Hareket.cycling:
        return h >= bisikletUstHizi;
      case Hareket.walking:
      case Hareket.running:
        return h >= kesinAracHizi;
      case Hareket.still:
      case Hareket.unknown:
      case null:
        return h >= aracHizi;
    }
  }

  /// Araç dışı sınıflandırma. Cihaz varsa ona, yoksa hıza göre; karar verilemezse null (durum korunur).
  /// Cihaz "araç" deyip hız doğrulamadıysa önceki durum korunur.
  static Hareket? _siniflandir(Hareket? cihaz, double? hiz, {bool cihazAracDedi = false}) {
    if (cihazAracDedi) return null;
    if (cihaz != null && cihaz != Hareket.unknown) return cihaz;
    if (hiz == null) return null;
    if (hiz < _duruyorUst) return Hareket.still;
    if (hiz < _yuruyusUst) return Hareket.walking;
    if (hiz < aracHizi) return Hareket.running;
    return Hareket.driving;
  }
}

/// Konum gönderim ayarı: mesafe süzgeci, en sık konum aralığı (Android), en sık yükleme aralığı
class GonderimAyari {
  const GonderimAyari({required this.mesafeM, required this.aralik, required this.yukleme});

  final int mesafeM;
  final Duration aralik;
  final Duration yukleme;

  @override
  bool operator ==(Object other) =>
      other is GonderimAyari && other.mesafeM == mesafeM && other.aralik == aralik && other.yukleme == yukleme;

  @override
  int get hashCode => Object.hash(mesafeM, aralik, yukleme);
}

GonderimAyari gonderimAyari(Hareket h) => switch (h) {
      Hareket.driving => const GonderimAyari(mesafeM: 20, aralik: Duration(seconds: 5), yukleme: Duration(seconds: 5)),
      Hareket.walking ||
      Hareket.running ||
      Hareket.cycling =>
        const GonderimAyari(mesafeM: 10, aralik: Duration(seconds: 10), yukleme: Duration(seconds: 10)),
      Hareket.still ||
      Hareket.unknown =>
        const GonderimAyari(mesafeM: 30, aralik: Duration(seconds: 30), yukleme: Duration(seconds: 15)),
    };
