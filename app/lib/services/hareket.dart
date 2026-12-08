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

/// m/sn: araçta "yavaş" sayılan hız (kırmızı ışık, trafik). Cihaz "araç" diyorsa trafikte
/// sürünmek de araç sayılır (düşük eşik, uzun süre); demiyorsa hızlı yürüyüş de yavaştır.
const _aracYavas = 8 / 3.6;
const _aracYavasCihazAracta = 1.4;

/// m/sn: izin yokken eşikler
const _duruyorUst = 0.3;
const _yuruyusUst = 7 / 3.6;

/// Araçtan çıkmak için gereken kesintisiz yavaşlık (cihaz "araç" diyorsa daha uzun)
const _aracCikisSuresi = Duration(seconds: 180);
const _aracCikisSuresiCihazAracta = Duration(seconds: 300);

/// Araçtayken bu kadar süre nokta gelmezse (mesafe süzgeci: 20 m bile gidilmedi) araç bitti sayılır
const _aracSessizlik = Duration(seconds: 180);

/// Cihaz "araç" dediğinde, bu süre içinde 15 km/sa görülmüş olmalı
const _aracHizPenceresi = Duration(seconds: 120);

/// Cihaz yürüyor/koşuyor derken 15 km/sa üstü bu kadar sürerse araç (tek GPS sıçraması sayılmaz)
const _surekliHiz = Duration(seconds: 20);

/// Cihaz etiketi geçişte bir kez gelir; bu süreden eski etiket kendi başına güvenilir sayılmaz
const _etiketGecerlilik = Duration(minutes: 10);

/// Telefonun hareket algılaması (cihaz) ile GPS hızını birleştirir. Araçtayken kısa duruşlar
/// (kırmızı ışık, trafik) durumu bozmaz; araçtan çıkmak için sürüş başladıktan sonra gelen kesin
/// yürüyüş/koşu/bisiklet algılaması, kesintisiz yavaşlık ya da 3 dk nokta gelmemesi gerekir.
class HareketBirlestirici {
  Hareket _durum = Hareket.unknown;
  DateTime? _sonHizli;
  DateTime? _hizliBas;
  DateTime? _yavasBas;
  DateTime? _aracBas;
  DateTime? _sonOrnek;

  Hareket get durum => _durum;

  /// [cihaz]: telefonun algıladığı durum (izin yoksa null), [cihazZamani]: o duruma geçiş zamanı
  /// (bilinmiyorsa şimdi sayılır). [hizMs]: GPS hızı (bilinmiyorsa null).
  Hareket guncelle({Hareket? cihaz, DateTime? cihazZamani, double? hizMs, required DateTime zaman}) {
    final onceki = _sonOrnek;
    _sonOrnek = zaman;
    final etiketZamani = cihazZamani ?? zaman;
    final etiketEski = zaman.difference(etiketZamani) > _etiketGecerlilik;

    if (hizMs != null && hizMs >= aracHizi) {
      _sonHizli = zaman;
      _hizliBas ??= zaman;
    } else if (hizMs != null) {
      _hizliBas = null;
    }
    final yakindaHizli = _sonHizli != null && zaman.difference(_sonHizli!) <= _aracHizPenceresi;
    final surekliHizli = _hizliBas != null && zaman.difference(_hizliBas!) >= _surekliHiz;

    if (_durum == Hareket.driving) {
      final yavas = hizMs == null || hizMs < aracHizi;
      // Uzun sessizlikten sonra gelen yavaş nokta: araç çoktan durmuş
      if (onceki != null && zaman.difference(onceki) > _aracSessizlik && hizMs != null && yavas) {
        _cik(_siniflandir(_aracDisi(cihaz, etiketEski, hizMs), hizMs) ?? Hareket.still);
        return _durum;
      }
      // Sürüş başladıktan sonra gelen kesin başka etiket (araçtan inip yürümek)
      final kesinBaska = cihaz == Hareket.walking || cihaz == Hareket.running || cihaz == Hareket.cycling;
      if (kesinBaska && (_aracBas == null || etiketZamani.isAfter(_aracBas!)) && yavas) {
        _cik(cihaz!);
        return _durum;
      }
      if (hizMs != null) {
        final cihazAracta = cihaz == Hareket.driving;
        if (hizMs < (cihazAracta ? _aracYavasCihazAracta : _aracYavas)) {
          _yavasBas ??= zaman;
          if (zaman.difference(_yavasBas!) > (cihazAracta ? _aracCikisSuresiCihazAracta : _aracCikisSuresi)) {
            _cik(_siniflandir(_aracDisi(cihaz, etiketEski, hizMs), hizMs) ?? Hareket.still);
          }
        } else {
          _yavasBas = null;
        }
      }
      return _durum;
    }

    final etiket = _gecerliEtiket(cihaz, etiketEski, hizMs);
    if (_aracMi(etiket, hizMs, yakindaHizli, surekliHizli)) {
      _durum = Hareket.driving;
      _yavasBas = null;
      _aracBas = zaman;
      return _durum;
    }
    final yeni = _siniflandir(etiket == Hareket.driving ? null : etiket, hizMs, cihazAracDedi: etiket == Hareket.driving);
    if (yeni != null) _durum = yeni;
    return _durum;
  }

  /// Araçtayken uzun süre nokta gelmediyse (park edildi) araçtan çıkar; çıktıysa true
  bool zamanAsimi(DateTime simdi) {
    final son = _sonOrnek;
    if (_durum != Hareket.driving || son == null || simdi.difference(son) <= _aracSessizlik) return false;
    _cik(Hareket.still);
    return true;
  }

  void _cik(Hareket yeni) {
    _durum = yeni;
    _yavasBas = null;
    _hizliBas = null;
    _aracBas = null;
  }

  /// Araç dışı bir sınıflandırmada kullanılacak etiket (araç etiketi ve eski etiketler sayılmaz)
  static Hareket? _aracDisi(Hareket? cihaz, bool eski, double? hiz) {
    final e = _gecerliEtiket(cihaz, eski, hiz);
    return e == Hareket.driving ? null : e;
  }

  /// Eski etiket kendi başına güvenilmez: hız konuşur. Yalnızca bisiklet etiketi, kişi hareket
  /// ettikçe geçerli kalır (uzun bisiklet sürüşü hızdan araç sanılmasın).
  static Hareket? _gecerliEtiket(Hareket? cihaz, bool eski, double? hiz) {
    if (!eski) return cihaz;
    if (cihaz == Hareket.cycling && hiz != null && hiz >= _duruyorUst && hiz < bisikletUstHizi) return cihaz;
    return null;
  }

  static bool _aracMi(Hareket? cihaz, double? hiz, bool yakindaHizli, bool surekliHizli) {
    final h = hiz ?? -1;
    switch (cihaz) {
      case Hareket.driving:
        return yakindaHizli;
      case Hareket.cycling:
        return h >= bisikletUstHizi;
      case Hareket.walking:
      case Hareket.running:
        return h >= kesinAracHizi || (h >= aracHizi && surekliHizli);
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
