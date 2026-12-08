import 'package:geolocator/geolocator.dart';
import 'package:hareket_algilama/hareket_algilama.dart';

import 'hareket.dart';

/// Konum akışındaki her noktada hareket durumunu belirler ve gönderim ayarının (mesafe süzgeci,
/// aralık) ne zaman değişmesi gerektiğini söyler. Akış sık sık yeniden kurulmasın diye ayar
/// değişikliği en az [enAzAra] arayla bildirilir.
class HareketTakibi {
  HareketTakibi({Future<CihazHareketi?> Function()? cihaz}) : _cihaz = cihaz ?? HareketAlgilama.son;

  static const enAzAra = Duration(seconds: 60);

  final Future<CihazHareketi?> Function() _cihaz;
  final _birlestirici = HareketBirlestirici();
  GonderimAyari _uygulanan = gonderimAyari(Hareket.unknown);
  DateTime? _sonDegisiklik;

  Hareket get durum => _birlestirici.durum;

  /// Şu an uygulanan gönderim ayarı
  GonderimAyari get ayar => _uygulanan;

  Future<Hareket> nokta(Position p) async {
    CihazHareketi? cihaz;
    try {
      cihaz = await _cihaz();
    } catch (_) {
      cihaz = null;
    }
    return _birlestirici.guncelle(
      cihaz: Hareket.apiden(cihaz?.durum),
      cihazZamani: cihaz?.zaman,
      hizMs: p.speed >= 0 ? p.speed : null,
      zaman: p.timestamp,
    );
  }

  /// Araçtayken uzun süre nokta gelmediyse araçtan çıkarır; durum değiştiyse true
  bool zamanAsimi(DateTime simdi) => _birlestirici.zamanAsimi(simdi);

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
