import '../api/api.dart';

/// Mağazada yeni bir sürüm olduğunda kullanıcıya "Güncelle" barı gösterilir.
///
/// Uygulama her açılışta ve öne her gelişte (en çok saatte bir) sunucuya mağazadaki son
/// sürümü sorar (`GET /app/version?platform=ios|android`). Sunucu sürümü App Store'dan
/// (iTunes Lookup) ya da yönetici ayarından öğrenir. Kurulu sürüm eskiyse bar çıkar,
/// "Güncelle" mağaza sayfasını açar. Denetim hiçbir hatada kullanıcıyı rahatsız etmez.
class GuncellemeBilgisi {
  const GuncellemeBilgisi({required this.surum, required this.adres});

  /// Mağazadaki sürüm, ör. "1.1.0"
  final String surum;

  /// Mağaza sayfası
  final String adres;
}

class Guncelleme {
  static Future<GuncellemeBilgisi?> denetle(Api api, {required String platform, required String kurulu}) async {
    try {
      final r = await api.get('/app/version?platform=$platform');
      final son = r['latest'];
      final adres = r['url'];
      if (son is! String || adres is! String || adres.isEmpty) return null;
      return surumDahaYeni(son, kurulu) ? GuncellemeBilgisi(surum: son, adres: adres) : null;
    } catch (_) {
      // Çevrimdışı, eski sunucu (404) vb.: bar gösterilmez
      return null;
    }
  }
}

/// "1.0.0 (35)" → [1, 0, 0]. Okunamazsa null.
List<int>? surumAyikla(String s) {
  final m = RegExp(r'^\s*(\d+)(?:\.(\d+))?(?:\.(\d+))?').firstMatch(s);
  if (m == null) return null;
  return [for (var i = 1; i <= 3; i++) int.parse(m.group(i) ?? '0')];
}

/// [aday] sürümü [kurulu] sürümden yeniyse true.
bool surumDahaYeni(String aday, String kurulu) {
  final a = surumAyikla(aday), k = surumAyikla(kurulu);
  if (a == null || k == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != k[i]) return a[i] > k[i];
  }
  return false;
}
