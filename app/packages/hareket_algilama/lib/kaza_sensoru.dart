import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'kaza_penceresi.dart';

export 'kaza_penceresi.dart';

/// Kaza algılamanın yerel örnekleyicisi (Android: konum ön plan hizmetinin içinde ivmeölçer,
/// donanım toplu iletimi; iOS: CMMotionManager, ayrı kuyrukta). Yerel taraf ~4 sn'lik halka
/// tamponda tutar; yalnızca ön tetikte (yerçekimi çıkarılmış ≥ [esikG] ya da sensör tavanı)
/// öncesi/sonrası pencereyi [pencereler] akışına gönderir. Ham veri telefondan çıkmaz.
///
/// Kanallar (her Flutter motoruna ayrı kaydolur):
/// * Yöntem: `net.balkay/hareket_algilama/kaza`
///   - `destekleniyor` → bool
///   - `baslat` {esikG: double, oncesiMs: int, sonrasiMs: int, hz: int} → null (zaten açıksa bir şey yapmaz)
///   - `durdur` → null
/// * Olay: `net.balkay/hareket_algilama/kaza_pencereleri` → her olay bir pencere,
///   biçimi için bkz. [KazaPenceresi.cozumle].
///
/// Web'de ve desteklenmeyen cihazda çağrılar sessizce false/null döner, akış boş kalır.
abstract final class KazaSensoru {
  static const kanal = MethodChannel('net.balkay/hareket_algilama/kaza');
  static const olayKanali = EventChannel('net.balkay/hareket_algilama/kaza_pencereleri');

  /// Yerel ön tetik eşiği (g)
  static const varsayilanEsikG = 2.5;

  /// Önerilen örnekleme: kısa darbelerin (20–40 ms) tepesi kaçmasın diye 100 Hz
  static const varsayilanHz = 100;

  static bool get _platformVar =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  static Future<T?> _cagir<T>(String yontem, [Object? arg]) async {
    if (!_platformVar) return null;
    try {
      return await kanal.invokeMethod<T>(yontem, arg);
    } on MissingPluginException {
      return null;
    } catch (e) {
      // Kaza algılama yardımcıdır: hiçbir hatası konum paylaşımını durdurmamalı
      debugPrint('Kaza sensörü ($yontem): $e');
      return null;
    }
  }

  static Future<bool> destekleniyor() async => await _cagir<bool>('destekleniyor') ?? false;

  static Future<void> baslat({double esikG = varsayilanEsikG, int oncesiMs = 2000, int sonrasiMs = 2000, int hz = varsayilanHz}) =>
      _cagir<void>('baslat', {'esikG': esikG, 'oncesiMs': oncesiMs, 'sonrasiMs': sonrasiMs, 'hz': hz});

  static Future<void> durdur() => _cagir<void>('durdur');

  /// Ön tetik pencereleri. Çözülemeyen olaylar atlanır; yerel taraf yoksa akış boştur.
  static Stream<KazaPenceresi> get pencereler {
    if (!_platformVar) return const Stream.empty();
    return olayKanali
        .receiveBroadcastStream()
        .handleError((Object e) => debugPrint('Kaza sensörü akışı: $e'))
        .map(KazaPenceresi.cozumle)
        .where((p) => p != null)
        .cast<KazaPenceresi>();
  }
}
