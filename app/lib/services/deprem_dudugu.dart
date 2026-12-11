import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show HapticFeedback, MethodChannel, MissingPluginException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/timezone.dart' as tz;

import '../l10n/dil.dart';
import 'notifications.dart';
import 'yasam_dongusu.dart';

/// Deprem düdüğü: enkaz altında ya da mahsur kalınca yerini duyurmak için yüksek sesli düdük.
/// İnternet gerekmez. 1.2.6 ve sonrası sesi yerel olarak çalar ([_yerel]: iOS'ta sessiz modu aşan
/// "playback" oturumu, Android'de alarm akışı en yüksek seste); yerel kanal yoksa (eski sürüme
/// uygulama içi güncelleme) ya da çalamazsa sesi bildirim sistemiyle çalar:
/// - Android: alarm ses düzeyinde çalan, durdurulana kadar yinelenen ("ısrarcı") bildirim.
/// - iOS: uygulamanın ürettiği 3 kHz düdük sesi bildirim sesi olarak art arda zamanlanır
///   ([iosHedef]): telefon kilitlense de birkaç dakika çalar. Sessiz modda ve zil sesi kısıkken duyulmaz.
/// Ekran açıkken [tazele] sesi sürdürür; bildirime dokunmak ya da Durdur susturur.
/// Ekran ışığı ve titreşim [DepremDuduguEkrani]'nda.
abstract final class DepremDudugu {
  static const kanalId = 'deprem_dudugu';

  /// Bildirim kimliklerinin ilki ([_halka] tane)
  static const _ilkNo = 0x7FFFFD00;

  /// iOS ses dosyasının adı (Library/Sounds). Ses değişirse ad da değişmeli (iOS önbelleğe alır).
  static const iosSesAdi = 'deprem_dudugu_1.wav';

  /// Örnekleme hızı: 3 kHz tonun üst harmonikleri katlanmadan sığsın
  static const ornekleme = 44100;

  /// Android: ısrarcı bildirim bu süreden sonra kendiliğinden kalkar (pil biterek susmasın)
  static const androidSuresi = Duration(minutes: 10);

  /// Çalıyor mu (ekran ve düğmeler dinler)
  static final caliyor = ValueNotifier<bool>(false);

  static final _plugin = FlutterLocalNotificationsPlugin();

  /// Düdük deseni: üç kısa, üç uzun, üç kısa (SOS), ardından kısa sessizlik. Saniye cinsinden
  /// (başlangıç, bitiş) aralıkları. Toplam süresi [desenSuresi].
  static const desen = <(double, double)>[
    (0.0, 0.3), (0.5, 0.8), (1.0, 1.3), //
    (1.6, 2.5), (2.7, 3.6), (3.8, 4.7), //
    (5.0, 5.3), (5.5, 5.8), (6.0, 6.3),
  ];
  static const desenSuresi = 7.3;

  /// Bir iOS ses dosyasındaki desen sayısı (iOS bildirim sesi 30 saniyeyi geçemez)
  static const _desenTekrari = 3;
  static Duration get sesSuresi => Duration(milliseconds: (desenSuresi * _desenTekrari * 1000).round());

  /// Android kanalı: alarm ses düzeyi, en yüksek önem, düdük deseninde titreşim
  static AndroidNotificationChannel get kanal => AndroidNotificationChannel(
    kanalId,
    tx('Deprem düdüğü', 'Earthquake whistle'),
    description: tx('Uygulamadaki Deprem düdüğü düğmesiyle çalan yüksek ses.', 'Loud sound played by the Earthquake whistle button in the app.'),
    importance: Importance.max,
    sound: const RawResourceAndroidNotificationSound('bildirim_acil'),
    audioAttributesUsage: AudioAttributesUsage.alarm,
    enableVibration: true,
    vibrationPattern: titresimDeseni,
  );

  /// Titreşim deseni (ms): bekle, titreş, bekle, ... düdük desenine uygun
  static Int64List get titresimDeseni {
    final d = <int>[0];
    var son = 0.0;
    for (final (bas, bit) in desen) {
      if (bas > son) d.add(((bas - son) * 1000).round());
      d.add(((bit - bas) * 1000).round());
      son = bit;
    }
    d.add(((desenSuresi - son) * 1000).round());
    return Int64List.fromList(d);
  }

  /// Bildirimin dokunma yükü: dokununca düdük susar ([LocalNotifications.yanitGeldi])
  static const yuk = 'deprem_dudugu';

  /// Her başlatma ve durdurma yeni bir oturum açar: durdurulmuş bir başlatmanın geç kalan
  /// adımları (izin, ses üretimi) bildirim kurmaz.
  static int _oturum = 0;
  static DateTime? _baslangic;

  /// iOS: bu oturumda kurulan (gösterilen ya da zamanlanan) bildirim sayısı
  static int _kurulan = 0;

  /// Android: ısrarcı bildirimin son gönderildiği an
  static DateTime? _sonGonderim;
  static bool _tazeleniyor = false;

  /// iOS: art arda gelen iki bildirim arası (ses bitince sıradaki çalar)
  static Duration get iosAraligi => sesSuresi + const Duration(milliseconds: 400);

  /// iOS: o an kurulu olması gereken bildirim sayısı: çalmış olanlar ve [iosIleri] tane ileri
  /// (yaklaşık 4 dakika). Ekran açıkken [tazele] pencereyi kaydırır; telefon kilitlenince
  /// uygulama durur ama kurulmuş olanlar çalmaya devam eder. Kimlikler [_halka] içinde döner.
  /// Az tutulur: iOS en yakın 64 bekleyen bildirimi tutar, afet çantası hatırlatmaları kaybolmasın.
  static int iosHedef(Duration gecen) => gecen.inMilliseconds ~/ iosAraligi.inMilliseconds + 1 + iosIleri;
  static const iosIleri = 10;

  /// iOS: [kurulan] bildirim kurulmuşken [gecen] anında sıradaki bildirimin anı geçti mi (ya da
  /// 1 saniyeden yakın mı): öyleyse pencere tükenmiş, ses susmuştur.
  static bool iosBosluk(int kurulan, Duration gecen) => iosAraligi * kurulan < gecen + const Duration(seconds: 1);

  /// Kimlik halkası: [_ilkNo] .. [_ilkNo] + [_halka] - 1 (durdurulunca hepsi kaldırılır)
  static const _halka = 32;

  /// Android: ısrarcı bildirim ekran açıkken bu arayla yeniden gönderilir: bildirim panelini
  /// açmak ya da [androidSuresi] dolması sesi kalıcı olarak susturmasın.
  static const androidYenileme = Duration(seconds: 30);

  /// Yerel düdük ve ekran kanalı (MainActivity / DudukCalar.kt, AppDelegate.swift DudukCalar)
  static const _yerel = MethodChannel('ailemnerede/duduk');

  /// Ses yerel olarak çalıyor (bildirim yolu kullanılmıyor)
  static bool _yerelCaliyor = false;
  static DateTime? _sonUzatma;

  /// Testte: sıradaki [tazele] beklemeden yerel düdüğü yoklasın
  @visibleForTesting
  static void uzatmaZamaniGeldi() => _sonUzatma = null;

  /// iOS: ses dâhili hoparlörden değil kulaklık, Bluetooth hoparlör ya da araçtan çıkıyor
  /// (düdük ekranı uyarı gösterir). Android'de alarm sesi hoparlörden de çıktığı için hep false.
  static final ValueNotifier<bool> kulaklikta = ValueNotifier(false);

  /// Yerel kanalın beklediği ses: Android'e başlıksız PCM, iOS'a WAV (bir desen; döngüyle çalar)
  static Uint8List? _tekDesen;

  /// Yerel düdüğü dener. Kanal yoksa ya da çalamazsa false (bildirim yoluna geçilir).
  static Future<bool> _yerelBaslat(bool Function() gecerli) async {
    final android = defaultTargetPlatform == TargetPlatform.android;
    if (!android && defaultTargetPlatform != TargetPlatform.iOS) return false;
    try {
      final Uint8List wav = _tekDesen ?? await compute(_tekDesenUret, null);
      _tekDesen = wav;
      if (!gecerli()) return false;
      final caldi = await _yerel.invokeMethod<bool>('cal', android ? {'pcm': Uint8List.sublistView(wav, 44), 'hiz': ornekleme} : {'wav': wav}) ?? false;
      if (caldi && !gecerli()) {
        await _yerel.invokeMethod<void>('durdur');
        return false;
      }
      _yerelCaliyor = caldi;
      _sonUzatma = DateTime.now();
      if (caldi) await _cikisiDenetle();
      return caldi;
    } on MissingPluginException {
      return false;
    } catch (e) {
      debugPrint('Yerel deprem düdüğü çalınamadı: $e');
      return false;
    }
  }

  static Uint8List _tekDesenUret(void _) => wavUret(tekrar: 1);

  /// iOS: ses çıkışı hoparlör mü ([kulaklikta]); Android'de kanal bu yöntemi bilmez.
  static Future<void> _cikisiDenetle() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      kulaklikta.value = !(await _yerel.invokeMethod<bool>('hoparlor') ?? true);
    } catch (_) {
      kulaklikta.value = false;
    }
  }

  /// Düdük ekranı açıkken ekran kararmaz ve parlaklık en yüksek olur ([acik] false: eski hâli).
  /// Yerel kanal yoksa bir şey yapmaz.
  static Future<void> ekran(bool acik) async {
    if (kIsWeb) return;
    try {
      await _yerel.invokeMethod<void>('ekran', {'acik': acik});
    } on MissingPluginException {
      // Eski sürüm: ekran ayarı yok
    } catch (e) {
      debugPrint('Düdük ekran ayarı yapılamadı: $e');
    }
  }

  /// Düdüğü başlatır. Ses çalınamıyorsa nedenini döndürür (ekran yine ışık ve titreşimle çalışır).
  static Future<DudukSonuc> baslat() async {
    final oturum = ++_oturum;
    caliyor.value = true;
    _baslangic = DateTime.now();
    _kurulan = 0;
    _sonGonderim = null;
    _yerelCaliyor = false;
    kulaklikta.value = false;
    if (kIsWeb) return DudukSonuc.desteklenmiyor;
    bool gecerli() => oturum == _oturum && caliyor.value;
    if (await _yerelBaslat(gecerli)) return DudukSonuc.yuksekSes;
    if (!gecerli()) return DudukSonuc.calindi;
    return _bildirimleBaslat(gecerli);
  }

  /// Bildirim sesiyle düdük (yerel kanal yoksa ya da çalamıyorsa)
  static Future<DudukSonuc> _bildirimleBaslat(bool Function() gecerli) async {
    try {
      var izin = await Permission.notification.status;
      if (izin.isDenied) izin = await Permission.notification.request();
      if (!(izin.isGranted || izin.isProvisional || izin.isLimited)) return DudukSonuc.izinYok;
      await LocalNotifications.init();
      // Önceki oturumdan kalanlar temizlenir (iki kez başlatılınca üst üste binmesin)
      await _iptalEt();
      if (!gecerli()) return DudukSonuc.calindi;
      if (defaultTargetPlatform == TargetPlatform.android) return await _androidBaslat(gecerli);
      if (defaultTargetPlatform == TargetPlatform.iOS) return await _iosBaslat(gecerli);
      return DudukSonuc.desteklenmiyor;
    } catch (e) {
      debugPrint('Deprem düdüğü çalınamadı: $e');
      return DudukSonuc.hata;
    }
  }

  /// Ekran açıkken sık çağrılır: iOS'ta zamanlanmış bildirim penceresini ileri kaydırır, Android'de
  /// ısrarcı bildirimi aralıkla yeniden gönderir. Gerekmiyorsa hiçbir şey yapmaz.
  ///
  /// Yerel düdük kendiliğinden sustuysa (10 dakika doldu, ses sistemi kapattı) yeniden başlatılır;
  /// olmazsa bildirim yoluna geçilir. Sesin durumu değiştiyse yeni sonucu döndürür, yoksa null.
  static Future<DudukSonuc?> tazele() async {
    if (kIsWeb || !caliyor.value || _tazeleniyor || _baslangic == null) return null;
    final oturum = _oturum;
    bool gecerli() => oturum == _oturum && caliyor.value;
    _tazeleniyor = true;
    try {
      if (_yerelCaliyor) {
        // Yerel düdük 10 dakika sonra kendiliğinden susar: uygulama öndeyken süre yenilenir
        final son = _sonUzatma;
        if (YasamDongusu.onPlanda && (son == null || DateTime.now().difference(son) >= androidYenileme)) {
          _sonUzatma = DateTime.now();
          if (!gecerli()) return null;
          bool suruyor;
          try {
            suruyor = await _yerel.invokeMethod<bool>('uzat') ?? false;
          } catch (e) {
            debugPrint('Yerel deprem düdüğü uzatılamadı: $e');
            suruyor = false;
          }
          if (!gecerli()) return null;
          if (suruyor) {
            await _cikisiDenetle();
            return null;
          }
          _yerelCaliyor = false;
          if (await _yerelBaslat(gecerli)) return null;
          if (!gecerli()) return null;
          // Bildirim yolunda çıkış denetlenmez: kulaklık uyarısı kalmasın
          kulaklikta.value = false;
          return await _bildirimleBaslat(gecerli);
        }
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        final son = _sonGonderim;
        // Yalnızca uygulama öndeyken: arka planda ya da ekran kapalıyken [androidSuresi] sonra susar
        if (son != null && YasamDongusu.onPlanda && DateTime.now().difference(son) >= androidYenileme) await _androidGonder(gecerli);
      } else if (defaultTargetPlatform == TargetPlatform.iOS && _kurulan > 0) {
        await _iosKur(gecerli);
      }
    } catch (e) {
      debugPrint('Deprem düdüğü tazelenemedi: $e');
    } finally {
      _tazeleniyor = false;
    }
    return null;
  }

  /// Düdüğü susturur (bekleyen ve ekrandaki düdük bildirimleri kalkar)
  static Future<void> durdur() async {
    _oturum++;
    caliyor.value = false;
    _baslangic = null;
    kulaklikta.value = false;
    if (kIsWeb) return;
    if (_yerelCaliyor) {
      _yerelCaliyor = false;
      try {
        await _yerel.invokeMethod<void>('durdur');
      } catch (e) {
        debugPrint('Yerel deprem düdüğü durdurulamadı: $e');
      }
    }
    try {
      await _iptalEt();
    } catch (e) {
      debugPrint('Deprem düdüğü durdurulamadı: $e');
    }
  }

  static Future<void> _iptalEt() async {
    for (var i = 0; i < _halka; i++) {
      await _plugin.cancel(id: _ilkNo + i);
    }
  }

  static String get _baslik => tx('📣 Deprem düdüğü çalıyor', '📣 Earthquake whistle is sounding');
  static String get _metin => tx('Susturmak için dokun.', 'Tap to stop.');

  static Future<DudukSonuc> _androidBaslat(bool Function() gecerli) async {
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return DudukSonuc.desteklenmiyor;
    await android.createNotificationChannel(kanal);
    final kanallar = await android.getNotificationChannels();
    // Kapalı ya da sessize alınmış (düşük önem: ses çıkmaz) tür
    if (kanallar?.any((c) => c.id == kanalId && c.importance.value < Importance.defaultImportance.value) ?? false) return DudukSonuc.kanalKapali;
    await _androidGonder(gecerli);
    return DudukSonuc.calindi;
  }

  static Future<void> _androidGonder(bool Function() gecerli) async {
    if (!gecerli()) return;
    final ch = kanal;
    await _plugin.show(
      id: _ilkNo,
      title: _baslik,
      body: _metin,
      payload: yuk,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          ch.id,
          ch.name,
          channelDescription: ch.description,
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          sound: ch.sound,
          audioAttributesUsage: AudioAttributesUsage.alarm,
          enableVibration: true,
          vibrationPattern: ch.vibrationPattern,
          color: const Color(0xFFD9692B),
          autoCancel: true,
          onlyAlertOnce: false,
          timeoutAfter: androidSuresi.inMilliseconds,
          // FLAG_INSISTENT: ses (ve titreşim) bildirim kalkana ya da panel açılana kadar yinelenir
          additionalFlags: Int32List.fromList(const [4]),
        ),
      ),
    );
    _sonGonderim = DateTime.now();
    // Gönderilirken durdurulduysa kaldırılır
    if (!gecerli()) await _iptalEt();
  }

  static NotificationDetails get _iosAyrinti => NotificationDetails(
    iOS: DarwinNotificationDetails(
      sound: iosSesAdi,
      presentSound: true,
      // Uygulama açıkken ses çalar ve bildirim listede kalır; her yinelemede afiş çıkmaz
      presentAlert: false,
      presentBanner: false,
      presentList: true,
      interruptionLevel: InterruptionLevel.timeSensitive,
      threadIdentifier: kanalId,
    ),
  );

  static Future<DudukSonuc> _iosBaslat(bool Function() gecerli) async {
    await _iosSesiniHazirla();
    if (!gecerli()) return DudukSonuc.calindi;
    // Ses üretilirken geçen süre sayılmasın: ilk düdük şimdi çalar
    _baslangic = DateTime.now();
    await _iosKur(gecerli);
    if (!gecerli()) {
      await _iptalEt();
      return DudukSonuc.calindi;
    }
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    final izinler = await ios?.checkPermissions();
    if (izinler != null && !izinler.isSoundEnabled) return DudukSonuc.sesKapali;
    return DudukSonuc.calindi;
  }

  /// iOS: [iosHedef]'e kadar bildirim kurar (ilki hemen gösterilir, gerisi zamanlanır)
  static Future<void> _iosKur(bool Function() gecerli) async {
    var bas = _baslangic;
    if (bas == null) return;
    // Uygulama pencereden uzun süre askıda kaldıysa (telefon kilitliydi) kurulu düdükler bitmiş ve
    // sıradaki anlar geçmiştir: düdük baştan, hemen yeniden başlar (geçmiş an zamanlanamaz).
    if (_kurulan > 0 && iosBosluk(_kurulan, DateTime.now().difference(bas))) {
      bas = _baslangic = DateTime.now();
      _kurulan = 0;
    }
    final hedef = iosHedef(DateTime.now().difference(bas));
    while (_kurulan < hedef && gecerli()) {
      final n = _kurulan;
      final id = _ilkNo + n % _halka;
      if (n == 0) {
        await _plugin.show(id: id, title: _baslik, body: _metin, payload: yuk, notificationDetails: _iosAyrinti);
      } else {
        await _plugin.zonedSchedule(
          id: id,
          scheduledDate: tz.TZDateTime.from(bas.toUtc().add(iosAraligi * n), tz.UTC),
          notificationDetails: _iosAyrinti,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          title: _baslik,
          body: _metin,
          payload: yuk,
        );
      }
      _kurulan = n + 1;
    }
  }

  /// iOS: sesi önceden üretir (açılıştan sonra boşta çağrılır). Hata sessizce geçilir.
  static Future<void> onceHazirla() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      await _iosSesiniHazirla();
    } catch (e) {
      debugPrint('Deprem düdüğü sesi hazırlanamadı: $e');
    }
  }

  static Future<void>? _hazirlaniyor;

  /// iOS bildirim sesi uygulama paketinde ya da kapsayıcının Library/Sounds klasöründe aranır.
  /// Yeni bir dosya paketlenemediği için (uygulama içi güncelleme) ses burada, arayüzü
  /// bekletmemek için ayrı bir iş parçacığında üretilir. Aynı anda iki kez üretilmez.
  static Future<void> _iosSesiniHazirla() => _hazirlaniyor ??= _sesiYaz().whenComplete(() => _hazirlaniyor = null);

  static Future<void> _sesiYaz() async {
    final dosya = File('${iosSesKlasoru(Directory.systemTemp.path)}/$iosSesAdi');
    if (await dosya.exists() && await dosya.length() == wavBoyutu()) return;
    await dosya.parent.create(recursive: true);
    final gecici = File('${dosya.path}.yaziliyor');
    await gecici.writeAsBytes(await compute(_wavUretArka, null), flush: true);
    // Yarım yazılmış dosya ses olarak kullanılmasın: bitince adı verilir
    await gecici.rename(dosya.path);
  }

  static Uint8List _wavUretArka(void _) => wavUret();

  /// [wavUret]'in ürettiği dosyanın bayt sayısı
  static int wavBoyutu({int tekrar = _desenTekrari, int hiz = ornekleme}) => 44 + (desenSuresi * tekrar * hiz).round() * 2;

  /// Geçici klasörün yolundan (kapsayıcı/tmp) kapsayıcının Library/Sounds klasörü
  @visibleForTesting
  static String iosSesKlasoru(String geciciKlasor) {
    var yol = geciciKlasor;
    while (yol.length > 1 && yol.endsWith('/')) {
      yol = yol.substring(0, yol.length - 1);
    }
    final kapsayici = yol.substring(0, math.max(0, yol.lastIndexOf('/')));
    return '$kapsayici/Library/Sounds';
  }

  /// Desendeki bir anda düdük çalıyor mu ([t] saniye, desen başından)
  static bool caliyorMu(double t) {
    final d = t % desenSuresi;
    return desen.any((a) => d >= a.$1 && d < a.$2);
  }

  /// Düdük sesi: 16 bit, tek kanal PCM WAV. 3 kHz civarında, bezelye düdüğü gibi titreyen,
  /// yumuşak kırpılmış (daha gür) ton; her ötüşün başı ve sonu tık sesi olmasın diye yumuşatılır.
  static Uint8List wavUret({int tekrar = _desenTekrari, int hiz = ornekleme}) {
    final ornekSayisi = (desenSuresi * tekrar * hiz).round();
    final veri = ByteData(44 + ornekSayisi * 2);
    void yaz(int konum, String s) {
      for (var i = 0; i < s.length; i++) {
        veri.setUint8(konum + i, s.codeUnitAt(i));
      }
    }

    yaz(0, 'RIFF');
    veri.setUint32(4, 36 + ornekSayisi * 2, Endian.little);
    yaz(8, 'WAVE');
    yaz(12, 'fmt ');
    veri.setUint32(16, 16, Endian.little);
    veri.setUint16(20, 1, Endian.little); // PCM
    veri.setUint16(22, 1, Endian.little); // tek kanal
    veri.setUint32(24, hiz, Endian.little);
    veri.setUint32(28, hiz * 2, Endian.little);
    veri.setUint16(32, 2, Endian.little);
    veri.setUint16(34, 16, Endian.little);
    yaz(36, 'data');
    veri.setUint32(40, ornekSayisi * 2, Endian.little);

    const kazanc = 2.4;
    final olcek = 1 / _tanh(kazanc);
    const yumusatma = 0.008;
    var faz = 0.0;
    for (var n = 0; n < ornekSayisi; n++) {
      final t = n / hiz;
      final d = t % desenSuresi;
      var zarf = 0.0;
      for (final (bas, bit) in desen) {
        if (d >= bas && d < bit) {
          zarf = math.min(1.0, math.min((d - bas) / yumusatma, (bit - d) / yumusatma));
          break;
        }
      }
      // Bezelye titreşimi: frekans 3,1 kHz çevresinde saniyede 28 kez oynar
      final frekans = 3100 + 180 * math.sin(2 * math.pi * 28 * t);
      faz += 2 * math.pi * frekans / hiz;
      if (faz > 2 * math.pi) faz -= 2 * math.pi;
      final ornek = zarf == 0 ? 0.0 : _tanh(kazanc * math.sin(faz)) * olcek * zarf * 0.97;
      veri.setInt16(44 + n * 2, (ornek * 32767).round().clamp(-32768, 32767), Endian.little);
    }
    return veri.buffer.asUint8List();
  }

  static double _tanh(double x) {
    final e = math.exp(2 * x);
    return (e - 1) / (e + 1);
  }

  /// Ekran açıkken düdük desenine uygun titreşim (ses çalmasa da)
  static Future<void> titret() => HapticFeedback.heavyImpact();
}

/// [DepremDudugu.baslat] sonucu
enum DudukSonuc {
  /// Yerel olarak en yüksek seste çalıyor (sessiz modda da duyulur)
  yuksekSes,

  /// Bildirim sesiyle çalıyor (sessiz modda duyulmayabilir)
  calindi,

  /// Bildirim izni yok: ses çalınamaz
  izinYok,

  /// Android: Deprem düdüğü bildirim türü telefonun ayarlarında kapalı
  kanalKapali,

  /// iOS: uygulamanın bildirim sesleri ayarlarda kapalı
  sesKapali,

  /// Bu platformda ses yok (web)
  desteklenmiyor,

  hata,
}
