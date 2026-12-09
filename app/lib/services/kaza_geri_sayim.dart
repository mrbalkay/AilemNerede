import 'dart:async';

import 'kaza_dedektoru.dart';

/// "İyi misin?" geri sayımının süresi
const kazaGeriSayimSuresi = Duration(seconds: 30);

/// Geri sayımın durumu
enum KazaDurumu {
  /// Geri sayım yok
  bos,

  /// "İyi misin?" soruluyor
  sayiyor,

  /// Kişi "İyiyim" dedi: sunucuya hiçbir şey gitmez
  iptal,

  /// Kişi "Yardım çağır" dedi
  yardim,

  /// Yanıt gelmedi
  sureDoldu,

  /// Sonuç işlendi; [kazaBeklemesi] boyunca yeni geri sayım başlamaz
  bekleme,
}

/// Geri sayım durum makinesi. Saf Dart; saat dışarıdan verilir.
///
/// bos → sayiyor → (iptal | yardim | sureDoldu) → [tamamla] → bekleme → (10 dk sonra) bos.
/// Süre dolduktan sonra ama [denetle] çağrılmadan gelen yanıt kişinin yanıtı sayılır.
class KazaGeriSayim {
  KazaGeriSayim({DateTime Function()? saat, this.sure = kazaGeriSayimSuresi, this.bekleme = kazaBeklemesi})
      : _saat = saat ?? DateTime.now;

  final DateTime Function() _saat;
  final Duration sure;
  final Duration bekleme;

  KazaDurumu _durum = KazaDurumu.bos;
  KazaAdayi? _aday;
  DateTime? _bitis;
  DateTime? _beklemeBitis;
  final _degisti = StreamController<KazaDurumu>.broadcast(sync: true);

  Stream<KazaDurumu> get degisti => _degisti.stream;

  KazaDurumu get durum {
    if (_durum == KazaDurumu.bekleme && !_saat().isBefore(_beklemeBitis!)) {
      _durum = KazaDurumu.bos;
      _aday = null;
      _bitis = null;
    }
    return _durum;
  }

  KazaAdayi? get aday => _aday;

  /// Geri sayımın biteceği an
  DateTime? get bitis => _bitis;

  Duration get kalan {
    if (durum != KazaDurumu.sayiyor) return Duration.zero;
    final k = _bitis!.difference(_saat());
    return k.isNegative ? Duration.zero : k;
  }

  /// Yalnızca boşken başlar
  bool baslat(KazaAdayi a) {
    if (durum != KazaDurumu.bos) return false;
    _aday = a;
    _bitis = _saat().add(sure);
    _gec(KazaDurumu.sayiyor);
    return true;
  }

  /// Başka motordan devralınan geri sayım ya da sonucu (bkz. KazaAlgilama.surdur). Yalnızca boşken.
  /// [yeni] bekleme ise bekleme [bitis]'ten sayılır.
  bool devral(KazaAdayi a, {required DateTime bitis, KazaDurumu yeni = KazaDurumu.sayiyor}) {
    if (durum != KazaDurumu.bos || yeni == KazaDurumu.bos) return false;
    _aday = a;
    _bitis = bitis;
    if (yeni == KazaDurumu.bekleme) _beklemeBitis = bitis.add(bekleme);
    _gec(yeni);
    return true;
  }

  bool iyiyim() => _sonuc(KazaDurumu.iptal);

  bool yardim() => _sonuc(KazaDurumu.yardim);

  /// Süre dolduysa sureDoldu'ya geçer ve true döner
  bool denetle() {
    if (durum != KazaDurumu.sayiyor || _saat().isBefore(_bitis!)) return false;
    _gec(KazaDurumu.sureDoldu);
    return true;
  }

  /// Sonuç işlendi: bekleme başlar (sonuç yoksa bir şey yapmaz)
  void tamamla() {
    final d = durum;
    if (d != KazaDurumu.iptal && d != KazaDurumu.yardim && d != KazaDurumu.sureDoldu) return;
    _beklemeBitis = _saat().add(bekleme);
    _gec(KazaDurumu.bekleme);
  }

  void sifirla() {
    _aday = null;
    _bitis = null;
    _beklemeBitis = null;
    if (_durum != KazaDurumu.bos) _gec(KazaDurumu.bos);
  }

  Future<void> kapat() => _degisti.close();

  bool _sonuc(KazaDurumu d) {
    if (durum != KazaDurumu.sayiyor) return false;
    _gec(d);
    return true;
  }

  void _gec(KazaDurumu d) {
    _durum = d;
    if (!_degisti.isClosed) _degisti.add(d);
  }
}
