import 'package:flutter/foundation.dart';

/// Profil fotoğrafları oturum jetonuyla indirilir (herkese açık adresleri yoktur) ve bellekte
/// tutulur. Anahtar kişi + sürümdür: fotoğraf değişince sürüm değişir, eskisi kullanılmaz.
abstract final class FotoOnbellegi {
  static const _sinir = 64;

  /// Fotoğrafı indirir; bulunamazsa null (AppState api.bytes'a bağlar)
  @visibleForTesting
  static Future<Uint8List?> Function(String yol) indir = _bagliDegil;

  static Future<Uint8List?> _bagliDegil(String yol) async => null;

  /// AppState'in API istemcisine bağlar
  static void bagla(Future<Uint8List?> Function(String yol) f) => indir = f;

  static final _hazir = <String, Uint8List>{}; // ekleme sırasını korur (en eskisi önce düşer)
  static final _suren = <String, Future<Uint8List?>>{};

  static String _anahtar(int kisi, int surum) => '$kisi:$surum';

  @visibleForTesting
  static void sifirla() {
    _hazir.clear();
    _suren.clear();
    indir = _bagliDegil;
  }

  /// Önbellekteyse hemen döner (ekranda titreme olmasın diye)
  static Uint8List? hazir(int kisi, int? surum) => surum == null ? null : _hazir[_anahtar(kisi, surum)];

  /// Sürüm yoksa (fotoğraf yok) istek yapmadan null. Hata ya da bulunamazsa null; önbelleğe
  /// alınmaz, sonraki çağrıda yeniden denenir.
  static Future<Uint8List?> getir(int kisi, int? surum) async {
    if (surum == null) return null;
    final k = _anahtar(kisi, surum);
    final h = _hazir[k];
    if (h != null) return h;
    return _suren[k] ??= () async {
      try {
        final b = await indir('/users/$kisi/photo?v=$surum');
        if (b != null) {
          _hazir.removeWhere((a, _) => a.startsWith('$kisi:')); // kişinin eski sürümleri
          _hazir[k] = b;
          while (_hazir.length > _sinir) {
            _hazir.remove(_hazir.keys.first);
          }
        }
        return b;
      } catch (e) {
        debugPrint('Profil fotoğrafı alınamadı: $e');
        return null;
      } finally {
        _suren.remove(k);
      }
    }();
  }
}
