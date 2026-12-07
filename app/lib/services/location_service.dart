import 'dart:async';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel, MissingPluginException, PlatformException;
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../config.dart';
import '../l10n/dil.dart';
import 'uploader.dart';

/// Konum paylaşımının izin durumu
enum LocationAccess { denied, whileInUse, always, serviceOff, unsupported }

/// İzin düzeltme akışının sıradaki adımı
enum IzinDuzeltme {
  /// İzin hâlâ sorulabilir: önce açıklama ekranı, sonra sistem penceresi
  sor,

  /// Telefonun konum servisi kapalı: konum ayarları (iOS'ta uygulama ayarları)
  konumAyarlari,

  /// İzin sorulamıyor (kalıcı ret, kısıtlı, iOS'ta reddedildi) ya da zaten verildi
  uygulamaAyarlari,

  /// Web: yapılacak bir şey yok
  yok,
}

/// Arka planda konum paylaşımı.
///
/// * Android: ayrı bir isolate'te çalışan ön plan servisi. Bildirim alanında sürekli
///   "Konumun çemberinle paylaşılıyor" bildirimi görünür (gizli takip yok).
///   Uygulama kapatılsa veya telefon yeniden başlasa da çalışmaya devam eder.
/// * iOS: konum akışı arka planda sürer. "Uygulamayı Kullanırken" izninde iOS ekranın üstünde
///   konum göstergesini her zaman gösterir (uygulama kapatamaz). "Her zaman" izninde gösterge
///   istenmez; paylaşım durumu uygulamanın içinde görünür. İzin değişirse akış yeniden kurulur.
///   Süreç sonlanırsa (bellek, yeniden başlatma, güncelleme) standart akış uygulamayı geri getirmez;
///   bu yüzden yerel taraf (AppDelegate) "önemli konum değişikliği" izler: iOS uygulamayı arka planda
///   yeniden başlatır; sahne bağlanmazsa başsız motorda arkaPlanMain → bootstrap akışı yeniden kurar. Yerel tarafa paylaşımın açık olduğu
///   [_kanal] ile bildirilir ve orada saklanır.
/// * Web: yalnızca görüntüleme; konum gönderilmez.
class LocationService {
  /// iOS yerel tarafı (AppDelegate): önemli konum değişikliği izlemesi
  static const _kanal = MethodChannel('ailemnerede/konum');

  static StreamSubscription<Position>? _iosSub;
  static Timer? _iosHeartbeat;
  static bool _running = false;

  /// Bu Dart örneği (iOS başsız motor) kapanıyor: akış yeniden açılmaz ([motorKapaniyor])
  static bool _motorKapandi = false;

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

  /// İzinleri sırayla ister: önce "uygulamayı kullanırken", sonra bildirim, en son "her zaman".
  /// Bu çağrıdan ÖNCE kullanıcıya açıklama ekranı gösterilmiş olmalıdır (mağaza kuralı).
  static Future<LocationAccess> requestPermissions() async {
    if (!supported) return LocationAccess.unsupported;
    try {
      return await _izinleriIste();
    } on PlatformException catch (e) {
      // iOS'ta zaman aşımıyla bırakılan "her zaman" isteği yerel tarafta hâlâ açık olabilir;
      // yeni istek ERROR_ALREADY_REQUESTING_PERMISSIONS verir. Ham hata yerine mevcut durumu dön.
      if (e.code != 'ERROR_ALREADY_REQUESTING_PERMISSIONS') rethrow;
      return access();
    }
  }

  static Future<LocationAccess> _izinleriIste() async {
    final status = await Permission.locationWhenInUse.request();
    if (!status.isGranted) return LocationAccess.denied;
    // Bildirim izni "her zaman" adımından ÖNCE: iOS'ta "Bir Kez İzin Ver" seçilince
    // "her zaman" penceresi hiç çıkmaz ve istek bazen hiç dönmez; bildirim izni ona bağlı kalmasın.
    await Permission.notification.request();
    await _herZamanIste();
    if (isAndroid && !await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    }
    return access();
  }

  /// "Her zaman" izni.
  /// * Android: süresiz beklenir. Android 11+ kullanıcıyı ayarlara götürür, dönüş uzun sürebilir;
  ///   zaman aşımıyla bırakılırsa eklentinin isteği açık kalır ve sonraki istek
  ///   "A request for permissions is already running" hatası verir.
  /// * iOS: "Bir Kez İzin Ver" seçildiyse pencere hiç çıkmaz ve istek bazen hiç dönmez. Pencere
  ///   gerçekten açılırsa uygulama kısa sürede "inactive" olur; o zaman kullanıcının seçimi süresiz
  ///   beklenir. Olmazsa (pencere yok) birkaç saniye sonra vazgeçilir.
  static Future<void> _herZamanIste() async {
    if (isAndroid) {
      await Permission.locationAlways.request();
      return;
    }
    final pencere = Completer<bool>();
    final dinleyici = AppLifecycleListener(onInactive: () {
      if (!pencere.isCompleted) pencere.complete(true);
    });
    final bekleme = Timer(const Duration(milliseconds: 1500), () {
      if (!pencere.isCompleted) pencere.complete(false);
    });
    try {
      final istek = Permission.locationAlways.request();
      final ilk = await Future.any<Object>([istek, pencere.future]);
      if (ilk is PermissionStatus) return;
      if (ilk == true) {
        await istek;
      } else {
        await istek.timeout(const Duration(milliseconds: 2500), onTimeout: () => PermissionStatus.denied);
      }
    } finally {
      bekleme.cancel();
      dinleyici.dispose();
    }
  }

  /// Ben sekmesi / paylaşım çipi: izin düzeltmek için sıradaki adım.
  static Future<IzinDuzeltme> izinDuzeltmeAdimi() async {
    if (!supported) return IzinDuzeltme.yok;
    final a = await access();
    if (a == LocationAccess.serviceOff) return IzinDuzeltme.konumAyarlari;
    if (a == LocationAccess.denied && (await Permission.locationWhenInUse.status).isDenied) {
      return IzinDuzeltme.sor;
    }
    return IzinDuzeltme.uygulamaAyarlari;
  }

  /// Konum servisi kapalıysa Android'de konum ayarları; iOS'ta uygulamalar oraya gidemez,
  /// uygulamanın ayarları açılır. Diğer durumlarda uygulamanın ayarları.
  static Future<void> ayarlariAc(IzinDuzeltme adim) async {
    if (adim == IzinDuzeltme.konumAyarlari && isAndroid) {
      await Geolocator.openLocationSettings();
    } else {
      await openAppSettings();
    }
  }

  static Future<bool> get isRunning async {
    if (!supported) return false;
    if (isAndroid) return FlutterForegroundTask.isRunningService;
    return _running;
  }

  /// Paylaşımı başlatır. Zaten çalışıyorsa bir şey yapmaz; iOS'ta izin değiştiyse akışı
  /// yeni izne uygun ayarla yeniden kurar (uygulama öne geldiğinde de çağrılır).
  static Future<void> start() async {
    if (!supported || _motorKapandi) return;
    if (!isAndroid) {
      await _sirayla(_iosBaslat);
      // Akış kurulduktan sonra: yerel taraf geçici köprü akışını kapatır, izlemeyi açar.
      // Akış kurulamadıysa (izin yok) yerel tarafa "Dart akışı açık" denmez.
      if (_running) await _yerelIzleme(true);
      return;
    }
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
      await _yerelIzleme(false);
    }
  }

  /// iOS başsız (arka plan) motoru kapatılmadan önce: bu motorun konum akışı ve zamanlayıcıları
  /// durdurulur, bekleyen gönderim zamanlanmaz. Yerel tarafa "paylaşım durdu" DENMEZ: paylaşım
  /// açık kalır, arayüz motoru akışı kendisi yeniden kurar. Kuyruk kalıcıdır, orada gönderilir.
  static Future<void> motorKapaniyor() async {
    if (!supported || isAndroid) return;
    _motorKapandi = true;
    LocationUploader.durdur();
    await _sirayla(_iosDurdur);
  }

  @visibleForTesting
  static void testIcinSifirla() => _motorKapandi = false;

  /// iOS: paylaşım açık/kapalı bilgisini yerel tarafa iletir. Açıkken ve "Her zaman" izni varken
  /// yerel taraf önemli konum değişikliklerini izler; uygulama sonlansa da iOS onu yeniden başlatır.
  static Future<void> _yerelIzleme(bool acik) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      await _kanal.invokeMethod<Object?>(acik ? 'arkaPlanIzlemeyiBaslat' : 'arkaPlanIzlemeyiDurdur');
    } on MissingPluginException {
      // Testler / yerel taraf yok
    } catch (e) {
      debugPrint('Arka plan konum izlemesi ayarlanamadı: $e');
    }
  }

  /// Anlık konumu hemen gönder (uygulama açılınca, "konumunu güncelle" isteğinde, SOS'ta)
  static Future<Position?> sendNow() async {
    if (!supported || _motorKapandi) return null;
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
      Position? last;
      try {
        last = await Geolocator.getLastKnownPosition();
      } catch (_) {}
      if (last != null && LocationUploader.yeniNoktaMi(last)) {
        await LocationUploader.add(last, force: true);
      } else {
        // Önbellekteki konum zaten gönderilmiş (ya da yok): aynı eski konumu yeniymiş gibi
        // yeniden yükleme; yalnızca bekleyenleri gönder. (Sunucu noktasız "canlıyım" kabul etmiyor.)
        await LocationUploader.flush();
      }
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
    // Ayrı isolate: ana isolate çıkış yapmış olabilir, jeton her gönderimde yeniden okunur
    LocationUploader.jetonuHerSeferOku = true;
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
