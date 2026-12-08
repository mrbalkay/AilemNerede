import 'dart:async';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:hareket_algilama/hareket_algilama.dart';

import '../config.dart';
import 'hareket.dart';
import 'hareket_takibi.dart';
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
  static HareketTakibi? _iosTakip;
  static LocationAccess? _iosIzin;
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

  /// iOS akış ayarı: mesafe süzgeci ve etkinlik türü hareket durumuna göre (araçta sık, dururken seyrek)
  static AppleSettings iosAkisAyari(LocationAccess a, {Hareket hareket = Hareket.unknown}) => AppleSettings(
    accuracy: hareket == Hareket.driving ? LocationAccuracy.bestForNavigation : LocationAccuracy.high,
    distanceFilter: gonderimAyari(hareket).mesafeM,
    activityType: switch (hareket) {
      Hareket.driving => ActivityType.automotiveNavigation,
      Hareket.walking || Hareket.running || Hareket.cycling => ActivityType.fitness,
      _ => ActivityType.other,
    },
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

  // ---------------- Hareket algılama ----------------

  static const _kHareketKapali = 'an_hareket_kapali';

  /// Kullanıcı Ben sekmesinden hareket algılamayı kapattı mı
  /// Tercih okunamazsa (ör. eklenti yok) açık sayılır; hareket algılama konum paylaşımını asla durdurmaz.
  static Future<bool> hareketKapali() async {
    try {
      return await SharedPreferencesAsync().getBool(_kHareketKapali) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Hareket algılama açık mı: izin var ve kullanıcı kapatmamış
  static Future<bool> hareketAcik() async => supported && await HareketAlgilama.izinVar() && !await hareketKapali();

  /// Açıklama ekranından sonra sistemin hareket iznini ister; verilirse algılamayı başlatır.
  /// Android 10+ çalışma zamanı izni (ACTIVITY_RECOGNITION), iOS'ta Core Motion penceresi.
  static Future<bool> hareketIzniIste() async {
    if (!supported) return false;
    if (isAndroid) {
      await Permission.activityRecognition.request();
    } else {
      await HareketAlgilama.izinIste();
    }
    final izin = await HareketAlgilama.izinVar();
    if (izin) await hareketAyarla(true);
    return izin;
  }

  /// Kapatınca telefonun hareket algılaması durur; durum hızdan tahmin edilmeye devam eder
  static Future<void> hareketAyarla(bool acik) async {
    await SharedPreferencesAsync().setBool(_kHareketKapali, !acik);
    if (acik) {
      await HareketAlgilama.baslat();
    } else {
      await HareketAlgilama.durdur();
    }
  }

  static Future<void> _hareketBaslat() async {
    if (!await hareketKapali()) await HareketAlgilama.baslat();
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
    // Hareket geçişleri işlem genelinde kaydedilir; ön plan servisi son durumu okur
    unawaited(_hareketBaslat());
    if (await FlutterForegroundTask.isRunningService) return;
    await FlutterForegroundTask.startService(
      serviceId: 4242,
      serviceTypes: [ForegroundServiceTypes.location],
      notificationTitle: 'Konumun çemberinle paylaşılıyor',
      notificationText: 'Ailem Nerede? açık. Paylaşımı uygulamadaki Ben sekmesinden durdurabilirsin.',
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
    _iosIzin = a;
    final takip = _iosTakip = HareketTakibi();
    unawaited(_hareketBaslat());
    _iosAkisKur(a, takip);
    _iosHeartbeat = Timer.periodic(const Duration(minutes: AppConfig.heartbeatMinutes), (_) => sendNow());
    if (!yenileme) unawaited(sendNow());
  }

  static void _iosAkisKur(LocationAccess a, HareketTakibi takip) {
    unawaited(_iosSub?.cancel());
    _iosSub = Geolocator.getPositionStream(locationSettings: iosAkisAyari(a, hareket: takip.durum))
        .listen((p) => _iosNokta(p, takip), onError: (Object e) => debugPrint('Konum akışı hatası: $e'));
  }

  static Future<void> _iosNokta(Position p, HareketTakibi takip) async {
    final h = await takip.nokta(p);
    await LocationUploader.add(p, activity: h.api);
    if (takip.ayarDegisti(DateTime.now())) {
      LocationUploader.yuklemeAraligi = takip.ayar.yukleme;
      // Akış yeni ayarla, sıradaki başlatma/durdurmalarla çakışmadan yeniden kurulur
      await _sirayla(() async {
        final a = _iosIzin;
        if (_running && identical(_iosTakip, takip) && a != null) _iosAkisKur(a, takip);
      });
    }
  }

  static Future<void> _iosDurdur() async {
    final sub = _iosSub;
    _iosSub = null;
    _iosTakip = null;
    _iosIzin = null;
    _iosHeartbeat?.cancel();
    _iosHeartbeat = null;
    _running = false;
    _iosGosterge = null;
    await sub?.cancel();
  }

  static Future<void> stop() async {
    if (!supported) return;
    unawaited(HareketAlgilama.durdur());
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
      final takip = _iosTakip;
      await LocationUploader.add(p, force: true, activity: takip == null ? null : (await takip.nokta(p)).api);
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
        channelName: 'Konum paylaşımı',
        channelDescription: 'Konumun çemberinle paylaşılırken görünür.',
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
  final _takip = HareketTakibi();

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    LocationUploader.onSessionLost = () => FlutterForegroundTask.stopService();
    _akisKur(_takip.ayar);
    await _heartbeat();
  }

  /// Konum akışı: mesafe süzgeci ve aralık hareket durumuna göre (araçta 20 m / 5 sn)
  void _akisKur(GonderimAyari ayar) {
    unawaited(_sub?.cancel());
    _sub = Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: ayar.mesafeM,
        intervalDuration: ayar.aralik,
      ),
    ).listen(
      _nokta,
      onError: (Object e) => debugPrint('Konum akışı hatası: $e'),
    );
  }

  Future<void> _nokta(Position p) async {
    final h = await _takip.nokta(p);
    await LocationUploader.add(p, activity: h.api);
    if (_takip.ayarDegisti(DateTime.now())) {
      LocationUploader.yuklemeAraligi = _takip.ayar.yukleme;
      _akisKur(_takip.ayar);
    }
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
      await LocationUploader.add(p, force: true, activity: (await _takip.nokta(p)).api);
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
