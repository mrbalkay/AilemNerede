import 'package:geolocator/geolocator.dart';
import 'package:hareket_algilama/hareket_algilama.dart';

import 'hareket.dart';

/// Konum akışındaki her noktada hareket durumunu belirler ve gönderim ayarının (mesafe süzgeci,
/// aralık) ne zaman değişmesi gerektiğini söyler. Akış sık sık yeniden kurulmasın diye ayar
/// değişikliği en az [enAzAra] arayla bildirilir.
class HareketTakibi {
  HareketTakibi({Future<String?> Function()? cihaz}) : _cihaz = cihaz ?? HareketAlgilama.son;

  static const enAzAra = Duration(seconds: 60);

  final Future<String?> Function() _cihaz;
  final _birlestirici = HareketBirlestirici();
  GonderimAyari _uygulanan = gonderimAyari(Hareket.unknown);
  DateTime? _sonDegisiklik;

  Hareket get durum => _birlestirici.durum;

  /// Şu an uygulanan gönderim ayarı
  GonderimAyari get ayar => _uygulanan;

  Future<Hareket> nokta(Position p) async {
    Hareket? cihaz;
    try {
      cihaz = Hareket.apiden(await _cihaz());
    } catch (_) {
      cihaz = null;
    }
    return _birlestirici.guncelle(cihaz: cihaz, hizMs: p.speed >= 0 ? p.speed : null, zaman: p.timestamp);
  }

  /// Duruma uygun ayar uygulanandan farklıysa ve son değişiklikten bu yana [enAzAra] geçtiyse true
  /// döner ve yeni ayarı uygulanmış sayar (çağıran akışı yeniden kurar).
  bool ayarDegisti(DateTime simdi) {
    final hedef = gonderimAyari(_birlestirici.durum);
    if (hedef == _uygulanan) return false;
    if (_sonDegisiklik != null && simdi.difference(_sonDegisiklik!) < enAzAra) return false;
    _uygulanan = hedef;
    _sonDegisiklik = simdi;
    return true;
  }
}
