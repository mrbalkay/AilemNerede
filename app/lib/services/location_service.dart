import 'dart:async';
import 'dart:ui' show AppLifecycleState, Color;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter/services.dart' show MethodChannel, MissingPluginException, PlatformException;
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:hareket_algilama/hareket_algilama.dart';

import '../config.dart';
import 'hareket.dart';
import 'hareket_takibi.dart';
import 'kaza_algilama.dart';
import 'kaza_bildirimi.dart';
import 'kaza_yonlendirme.dart';
import 'sos_yedek.dart';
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
  static HareketTakibi? _iosTakip;

  /// iOS: kaza algılama bu motorda, konum akışıyla birlikte yaşar (sensör yalnızca sürüşte açılır)
  static KazaAlgilama? _iosKaza;
  static LocationAccess? _iosIzin;
  static Timer? _iosHeartbeat;
  static Timer? _iosZamanAsimi;

  /// Arka planda ertelenen akış ayarı (uygulama öne gelince uygulanır)
  static bool _iosBekleyenAyar = false;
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

  /// iOS akış ayarı: mesafe süzgeci ve etkinlik türü hareket durumuna göre (araçta sık, dururken seyrek)
  static AppleSettings iosAkisAyari(LocationAccess a, {Hareket hareket = Hareket.unknown}) => AppleSettings(
    // bestForNavigation şarjdaki navigasyon içindir; araçta da yüksek doğruluk yeterli (pil)
    accuracy: LocationAccuracy.high,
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
    // Hareket geçişleri işlem genelinde kaydedilir; ön plan servisi son durumu okur
    unawaited(_hareketBaslat());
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
    if (_running && _iosGosterge == gosterge) {
      // Arka planda ertelenen akış ayarı öne gelince uygulanır
      final takip = _iosTakip;
      if (_iosBekleyenAyar && takip != null) {
        _iosBekleyenAyar = false;
        _iosAkisKur(a, takip);
      }
      return;
    }
    // İzin değişti: gösterge ayarı ancak akış yeniden kurulunca uygulanır
    final yenileme = _running;
    await _iosDurdur();
    _running = true;
    _iosGosterge = gosterge;
    _iosIzin = a;
    final takip = _iosTakip = HareketTakibi();
    if (_iosKaza == null) {
      final kaza = _iosKaza = kazaAlgilamaKur(ekran: KazaYonlendirme.durumGeldi);
      // Başsız motordan kalan geri sayım ya da sonuç sürdürülür; bekletilen yanıt iletilir
      unawaited(kaza.surdur());
      KazaYonlendirme.yerel = kaza;
    }
    unawaited(_hareketBaslat());
    _iosAkisKur(a, takip);
    _iosHeartbeat = Timer.periodic(const Duration(minutes: AppConfig.heartbeatMinutes), (_) => sendNow());
    // Park edince akış nokta göndermez: araç durumu zaman aşımıyla biter, yeni durum hemen gider
    _iosZamanAsimi = Timer.periodic(const Duration(minutes: 1), (_) {
      // Firebase'siz SOS yedeği: süreç arka plan konumuyla canlıyken (en iyi çaba). Öndeyken uygulama içi
      // yoklama (15 sn) SOS'u zaten gösterir
      if (!_onPlanda()) unawaited(SosYedekBildirimi.denetle());
      if (!takip.zamanAsimi(DateTime.now())) return;
      // Konum alınamasa da (kapalı otopark) kaza sensörü kapanır
      unawaited(_iosKaza?.hareketDegisti(takip.durum));
      unawaited(sendNow());
    });
    if (!yenileme) unawaited(sendNow());
  }

  static void _iosAkisKur(LocationAccess a, HareketTakibi takip) {
    unawaited(_iosSub?.cancel());
    _iosSub = Geolocator.getPositionStream(locationSettings: iosAkisAyari(a, hareket: takip.durum))
        .listen((p) => _iosNokta(p, takip), onError: (Object e) => debugPrint('Konum akışı hatası: $e'));
  }

  static Future<void> _iosNokta(Position p, HareketTakibi takip, {bool force = false}) async {
    final h = await takip.nokta(p);
    unawaited(_iosKaza?.nokta(kazaKonumu(p), h));
    await LocationUploader.add(p, force: force, activity: h.api);
    if (takip.ayarDegisti(DateTime.now())) {
      LocationUploader.yuklemeAraligi = takip.ayar.yukleme;
      // "Uygulamayı Kullanırken" izninde iOS, arka planda yeniden başlatılan akışı sürdürmeyebilir:
      // akış yalnızca öndeyken ya da "Her zaman" izninde yeniden kurulur, yoksa öne gelince
      if (_iosIzin != LocationAccess.always && !_onPlanda()) {
        _iosBekleyenAyar = true;
        return;
      }
      // Akış yeni ayarla, sıradaki başlatma/durdurmalarla çakışmadan yeniden kurulur
      await _sirayla(() async {
        final a = _iosIzin;
        if (_running && identical(_iosTakip, takip) && a != null) {
          _iosBekleyenAyar = false;
          _iosAkisKur(a, takip);
        }
      });
    }
  }

  static bool _onPlanda() {
    try {
      final d = WidgetsBinding.instance.lifecycleState;
      return d == null || d == AppLifecycleState.resumed;
    } catch (_) {
      return true;
    }
  }

  static Future<void> _iosDurdur() async {
    final sub = _iosSub;
    _iosSub = null;
    _iosTakip = null;
    _iosIzin = null;
    _iosHeartbeat?.cancel();
    _iosHeartbeat = null;
    _iosZamanAsimi?.cancel();
    _iosZamanAsimi = null;
    _iosBekleyenAyar = false;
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
      await _iosKazaKapat();
      await _yerelIzleme(false);
    }
  }

  static Future<void> _iosKazaKapat() async {
    final kaza = _iosKaza;
    _iosKaza = null;
    if (identical(KazaYonlendirme.yerel, kaza)) KazaYonlendirme.yerel = null;
    await kaza?.kapat();
  }

  /// iOS başsız (arka plan) motoru kapatılmadan önce: bu motorun konum akışı ve zamanlayıcıları
  /// durdurulur, bekleyen gönderim zamanlanmaz. Süren kaza geri sayımı cihazda kayıtlıdır
  /// (KazaDevri); arayüz motorundaki algılama onu sürdürür. Yerel tarafa "paylaşım durdu" DENMEZ: paylaşım
  /// açık kalır, arayüz motoru akışı kendisi yeniden kurar. Kuyruk kalıcıdır, orada gönderilir.
  static Future<void> motorKapaniyor() async {
    if (!supported || isAndroid) return;
    _motorKapandi = true;
    LocationUploader.durdur();
    await _sirayla(_iosDurdur);
    await _iosKazaKapat();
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
      final takip = _iosTakip;
      if (takip != null) {
        await _iosNokta(p, takip, force: true);
      } else {
        await LocationUploader.add(p, force: true);
      }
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
  Timer? _zamanAsimi;

  /// Firebase'siz SOS yedeği: uygulama kapalıyken de çemberdeki SOS dakikada bir sorulur (bkz. [SosYedekBildirimi])
  Timer? _sosDenetimi;
  final _takip = HareketTakibi();

  /// Kaza algılama bu isolate'te yaşar; durumu arayüze veri kanalıyla gider (bkz. KazaYonlendirme)
  KazaAlgilama? _kaza;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    // Ayrı isolate: dil seçimi ana isolate ile paylaşılmaz, ilk iş olarak yüklenir
    // (sunucuya giden Accept-Language ve üretilen metinler buna bağlı)
    await Dil.yukle();
    LocationUploader.onSessionLost = () => FlutterForegroundTask.stopService();
    // Ayrı isolate: ana isolate çıkış yapmış olabilir, jeton her gönderimde yeniden okunur
    LocationUploader.jetonuHerSeferOku = true;
    SosYedekBildirimi.jetonuHerSeferOku = true;
    // Telefon yeniden başlayınca servis kendiliğinden açılır; hareket geçiş kaydı da yenilenir
    unawaited(LocationService._hareketBaslat());
    final kaza = _kaza = kazaAlgilamaKur(ekran: (d) => FlutterForegroundTask.sendDataToMain(KazaYonlendirme.hizmetVerisi(d)));
    // Hizmet yeniden başladıysa süren geri sayım ya da sonuç sürdürülür
    unawaited(kaza.surdur());
    _akisKur(_takip.ayar);
    // Park edince akış nokta göndermez: araç durumu zaman aşımıyla biter, yeni durum hemen gider
    _zamanAsimi = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!_takip.zamanAsimi(DateTime.now())) return;
      // Konum alınamasa da (kapalı otopark) kaza sensörü kapanır
      unawaited(_kaza?.hareketDegisti(_takip.durum));
      _heartbeat();
    });
    // Konum yanıtı listeyi az önce getirdiyse istek atılmaz (servis kilidi açık tutar, zamanlayıcı çalışır)
    _sosDenetimi = Timer.periodic(SosYedekBildirimi.denetimAraligi, (_) => unawaited(SosYedekBildirimi.denetle()));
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

  Future<void> _nokta(Position p, {bool force = false}) async {
    final h = await _takip.nokta(p);
    unawaited(_kaza?.nokta(kazaKonumu(p), h));
    await LocationUploader.add(p, force: force, activity: h.api);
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
      await _nokta(p, force: true);
    } catch (_) {
      await LocationUploader.flush();
    }
  }

  @override
  void onReceiveData(Object data) {
    if (data == 'now') _heartbeat();
    final istek = KazaYonlendirme.hizmetIstegi(data);
    final kaza = _kaza;
    if (istek == null || kaza == null) return;
    final yanit = istek.yanit;
    if (yanit != null) {
      unawaited(kaza.yanit(yanit));
    } else if (istek.kapat) {
      unawaited(kaza.ekraniKapat());
    } else if (istek.etkinlik) {
      // Rıza ya da bayrak değişti: ayar önbellek beklenmeden okunur
      unawaited(kaza.etkinlikDegisti());
    } else if (istek.durumIste) {
      // Uygulama sonradan açıldı ya da bildirime dokunuldu: geçerli durum yeniden gönderilir
      unawaited(kaza.surdur().then((_) {
        final d = kaza.ekranDurumu;
        if (d != null) FlutterForegroundTask.sendDataToMain(KazaYonlendirme.hizmetVerisi(d));
      }));
    }
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    // Zamanlayıcılar önce: kapanış adımlarından biri takılsa da servis kapandıktan sonra ağa çıkılmaz
    _zamanAsimi?.cancel();
    _sosDenetimi?.cancel();
    await _kaza?.kapat();
    _kaza = null;
    await _sub?.cancel();
    await LocationUploader.flush();
  }
}
