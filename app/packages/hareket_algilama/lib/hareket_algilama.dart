import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Telefonun algıladığı son durum ve o duruma geçiş zamanı
typedef CihazHareketi = ({String durum, DateTime zaman});

/// Telefonun kendi hareket algılaması. Android: Activity Transition API (Google Play hizmetleri),
/// iOS: Core Motion. Son algılanan durumu verir: still, walking, running, cycling, driving, unknown.
///
/// Android'de son geçiş uygulamanın kendi tercih dosyasında saklanır; konum paylaşımının ayrı Flutter
/// motorunda (ön plan servisi) çalışan kod da aynı değeri okur. Web'de ve desteklenmeyen cihazda
/// tüm çağrılar sessizce false/null döner.
abstract final class HareketAlgilama {
  static const _kanal = MethodChannel('net.balkay/hareket_algilama');

  static bool get _platformVar =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  static Future<T?> _cagir<T>(String yontem) async {
    if (!_platformVar) return null;
    try {
      return await _kanal.invokeMethod<T>(yontem);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('Hareket algılama ($yontem): ${e.code} ${e.message}');
      return null;
    } catch (e) {
      // Hareket algılama yardımcıdır: hiçbir hatası konum paylaşımını durdurmamalı
      debugPrint('Hareket algılama ($yontem): $e');
      return null;
    }
  }

  /// Cihaz hareket algılamayı destekliyor mu (Android'de Google Play hizmetleri, iOS'ta hareket işlemcisi)
  static Future<bool> destekleniyor() async => await _cagir<bool>('destekleniyor') ?? false;

  /// Hareket izni verilmiş mi (Android 9 ve öncesinde izin gerekmez)
  static Future<bool> izinVar() async => await _cagir<bool>('izinVar') ?? false;

  /// iOS: sistem izin penceresini açar ve sonucu döner. Android'de izin permission_handler ile
  /// istenir (Permission.activityRecognition); burada yalnızca güncel durumu döner.
  static Future<bool> izinIste() async => await _cagir<bool>('izinIste') ?? false;

  /// Hareket geçişlerini dinlemeye başlar (izin yoksa bir şey yapmaz)
  static Future<void> baslat() => _cagir<void>('baslat');

  static Future<void> durdur() => _cagir<void>('durdur');

  /// Son algılanan durum ve geçiş zamanı. İzin yoksa, hiç algılanmadıysa ya da geçiş son
  /// kayıttan (ör. yeniden başlatmadan) önceyse null. Eskiliğe çağıran karar verir.
  static Future<CihazHareketi?> son() async => cozumle(await _cagir<Object>('son'));

  /// Yerel yanıtı ({durum, zaman: ms}) çözer
  @visibleForTesting
  static CihazHareketi? cozumle(Object? yanit) {
    if (yanit is! Map) return null;
    final durum = yanit['durum'], zaman = yanit['zaman'];
    if (durum is! String || zaman is! num) return null;
    return (durum: durum, zaman: DateTime.fromMillisecondsSinceEpoch(zaman.toInt(), isUtc: true));
  }
}
