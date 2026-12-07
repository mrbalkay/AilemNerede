import 'dart:async';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../config.dart';
import '../l10n/dil.dart';
import 'uploader.dart';

/// Konum paylaşımının izin durumu
enum LocationAccess { denied, whileInUse, always, serviceOff, unsupported }

/// Arka planda konum paylaşımı.
///
/// * Android: ayrı bir isolate'te çalışan ön plan servisi. Bildirim alanında sürekli
///   "Konumun çemberinle paylaşılıyor" bildirimi görünür (gizli takip yok).
///   Uygulama kapatılsa veya telefon yeniden başlasa da çalışmaya devam eder.
/// * iOS: konum akışı arka planda sürer. "Uygulamayı Kullanırken" izninde iOS ekranın üstünde
///   konum göstergesini her zaman gösterir (uygulama kapatamaz). "Her zaman" izninde gösterge
///   istenmez; paylaşım durumu uygulamanın içinde görünür. İzin değişirse akış yeniden kurulur.
/// * Web: yalnızca görüntüleme; konum gönderilmez.
class LocationService {
  static StreamSubscription<Position>? _iosSub;
  static Timer? _iosHeartbeat;
  static bool _running = false;

  /// Çalışan iOS akışının arka plan göstergesi ayarı
  static bool? _iosGosterge;

  /// iOS'ta başlatma/durdurma sırayla yürür (aynı anda iki akış açılmasın)
  static Future<void> _iosSira = Future.value();

  static Future<void> _sirayla(Future<void> Function() islem) {
    final f = _iosSira.then((_) => islem());
    _iosSira = f.catchError((Object _) {});
    return f;
  }

  /// "Her zaman" izninde gösterge gerekmez; "Uygulamayı Kullanırken" izninde iOS onu zaten
  /// her zaman gösterir, bu yüzden orada açık bırakılır.
  static bool iosGostergeGerekli(LocationAccess a) => a != LocationAccess.always;

  static AppleSettings iosAkisAyari(LocationAccess a) => AppleSettings(
    accuracy: LocationAccuracy.high,
    distanceFilter: AppConfig.distanceFilterMeters,
    activityType: ActivityType.other,
    pauseLocationUpdatesAutomatically: false,
    showBackgroundLocationIndicator: iosGostergeGerekli(a),
    allowBackgroundLocationUpdates: true,
  );

  static bool get supported => !kIsWeb;
  static bool get isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<LocationAccess> access() async {
    if (!supported) return LocationAccess.unsupported;
    if (!await Geolocator.isLocationServiceEnabled()) return LocationAccess.serviceOff;
    final p = await Geolocator.checkPermission();
    switch (p) {
      case LocationPermission.always:
        return LocationAccess.always;
      case LocationPermission.whileInUse:
        return LocationAccess.whileInUse;
      default:
        return LocationAccess.denied;
    }
  }

  /// İzinleri sırayla ister: önce "uygulamayı kullanırken", sonra "her zaman".
  /// Bu çağrıdan ÖNCE kullanıcıya açıklama ekranı gösterilmiş olmalıdır (mağaza kuralı).
  static Future<LocationAccess> requestPermissions() async {
    if (!supported) return LocationAccess.unsupported;
    var status = await Permission.locationWhenInUse.request();
    if (!status.isGranted) return LocationAccess.denied;
    status = await Permission.locationAlways.request();
    await Permission.notification.request();
    if (isAndroid && !await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    }
    return access();
  }

  static Future<bool> get isRunning async {
    if (!supported) return false;
    if (isAndroid) return FlutterForegroundTask.isRunningService;
    return _running;
  }

  /// Paylaşımı başlatır. Zaten çalışıyorsa bir şey yapmaz; iOS'ta izin değiştiyse akışı
  /// yeni izne uygun ayarla yeniden kurar (uygulama öne geldiğinde de çağrılır).
  static Future<void> start() async {
    if (!supported) return;
    if (!isAndroid) return _sirayla(_iosBaslat);
    final a = await access();
    if (a != LocationAccess.always && a != LocationAccess.whileInUse) return;

    _initAndroid();
    if (await FlutterForegroundTask.isRunningService) return;
    await FlutterForegroundTask.startService(
      serviceId: 4242,
      serviceTypes: [ForegroundServiceTypes.location],
      notificationTitle: tx('Konumun çemberinle paylaşılıyor', 'Sharing your location with your circle'),
      notificationText: tx(
        'Ailem Nerede? açık. Paylaşımı uygulamadaki Ben sekmesinden durdurabilirsin.',
        'Ailem Nerede? is on. You can stop sharing from the Me tab in the app.',
      ),
      notificationInitialRoute: '/',
      notificationIcon: const NotificationIcon(
        metaDataName: 'net.balkay.ailemnerede.NOTIFICATION_ICON',
        backgroundColor: Color(0xFF17A398),
      ),
      callback: locationTaskCallback,
    );
  }

  static Future<void> _iosBaslat() async {
    final a = await access();
    if (a != LocationAccess.always && a != LocationAccess.whileInUse) {
      // İzin geri alındı: artık veri gelmeyecek akışı açık tutma
      await _iosDurdur();
      return;
    }
    final gosterge = iosGostergeGerekli(a);
    if (_running && _iosGosterge == gosterge) return;
    // İzin değişti: gösterge ayarı ancak akış yeniden kurulunca uygulanır
    final yenileme = _running;
    await _iosDurdur();
    _running = true;
    _iosGosterge = gosterge;
    _iosSub = Geolocator.getPositionStream(locationSettings: iosAkisAyari(a))
        .listen((p) => LocationUploader.add(p), onError: (Object e) => debugPrint('Konum akışı hatası: $e'));
    _iosHeartbeat = Timer.periodic(const Duration(minutes: AppConfig.heartbeatMinutes), (_) => sendNow());
    if (!yenileme) unawaited(sendNow());
  }

  static Future<void> _iosDurdur() async {
    final sub = _iosSub;
    _iosSub = null;
    _iosHeartbeat?.cancel();
    _iosHeartbeat = null;
    _running = false;
    _iosGosterge = null;
    await sub?.cancel();
  }

  static Future<void> stop() async {
    if (!supported) return;
    if (isAndroid) {
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.stopService();
      }
    } else {
      await _sirayla(_iosDurdur);
    }
  }

  /// Anlık konumu hemen gönder (uygulama açılınca, "konumunu güncelle" isteğinde, SOS'ta)
  static Future<Position?> sendNow() async {
    if (!supported) return null;
    try {
      final a = await access();
      if (a != LocationAccess.always && a != LocationAccess.whileInUse) return null;
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 25)),
      );
      await LocationUploader.add(p, force: true);
      return p;
    } catch (e) {
      debugPrint('Anlık konum alınamadı: $e');
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) await LocationUploader.add(last, force: true);
      return last;
    }
  }

  static void _initAndroid() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'konum_paylasimi',
        channelName: tx('Konum paylaşımı', 'Location sharing'),
        channelDescription: tx('Konumun çemberinle paylaşılırken görünür.', 'Shown while your location is being shared with your circle.'),
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(showNotification: false),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(AppConfig.heartbeatMinutes * 60 * 1000),
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: true,
        allowWifiLock: false,
        stopWithTask: false,
      ),
    );
  }
}

// ---------------- Android ön plan servisi (ayrı isolate) ----------------

@pragma('vm:entry-point')
void locationTaskCallback() {
  FlutterForegroundTask.setTaskHandler(LocationTaskHandler());
}

class LocationTaskHandler extends TaskHandler {
  StreamSubscription<Position>? _sub;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    // Ayrı isolate: dil seçimi ana isolate ile paylaşılmaz, ilk iş olarak yüklenir
    // (sunucuya giden Accept-Language ve üretilen metinler buna bağlı)
    await Dil.yukle();
    LocationUploader.onSessionLost = () => FlutterForegroundTask.stopService();
    _sub = Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: AppConfig.distanceFilterMeters,
        intervalDuration: const Duration(seconds: 30),
      ),
    ).listen(
      (p) => LocationUploader.add(p),
      onError: (Object e) => debugPrint('Konum akışı hatası: $e'),
    );
    await _heartbeat();
  }

  /// Hareketsizken de belirli aralıkla konum + pil gönder ("x dk önce" taze kalsın)
  @override
  void onRepeatEvent(DateTime timestamp) {
    _heartbeat();
  }

  Future<void> _heartbeat() async {
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: AndroidSettings(accuracy: LocationAccuracy.high, timeLimit: const Duration(seconds: 25)),
      );
      await LocationUploader.add(p, force: true);
    } catch (_) {
      await LocationUploader.flush();
    }
  }

  @override
  void onReceiveData(Object data) {
    if (data == 'now') _heartbeat();
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    await _sub?.cancel();
    await LocationUploader.flush();
  }
}
