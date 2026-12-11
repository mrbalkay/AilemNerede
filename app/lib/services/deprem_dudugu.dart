import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/timezone.dart' as tz;

import '../l10n/dil.dart';
import 'notifications.dart';

/// Deprem düdüğü: enkaz altında ya da mahsur kalınca yerini duyurmak için yüksek sesli düdük.
/// İnternet gerekmez. Bu sürüm sesi bildirim sistemiyle çalar (yeni yerel kod gerektirmez):
/// - Android: alarm ses düzeyinde çalan, durdurulana kadar yinelenen ("ısrarcı") bildirim.
/// - iOS: uygulamanın ürettiği 3 kHz düdük sesi bildirim sesi olarak, [_ardArda] kez art arda
///   zamanlanır: telefon kilitlense de birkaç dakika çalar. Sessiz modda ve zil sesi kısıkken duyulmaz.
/// Ekran ışığı ve titreşim [DepremDuduguEkrani]'nda.
abstract final class DepremDudugu {
  static const kanalId = 'deprem_dudugu';

  /// Bildirim kimlikleri: [_ilkNo] .. [_ilkNo] + [_ardArda] - 1
  static const _ilkNo = 0x7FFFFD00;

  /// iOS: bir düdük dosyası [sesSuresi] sürer; [_ardArda] tanesi yaklaşık 8 dakika eder.
  static const _ardArda = 22;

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

  /// Düdüğü başlatır. Ses çalınamıyorsa nedenini döndürür (ekran yine ışık ve titreşimle çalışır).
  static Future<DudukSonuc> baslat() async {
    caliyor.value = true;
    if (kIsWeb) return DudukSonuc.desteklenmiyor;
    try {
      var izin = await Permission.notification.status;
      if (izin.isDenied) izin = await Permission.notification.request();
      if (!(izin.isGranted || izin.isProvisional || izin.isLimited)) return DudukSonuc.izinYok;
      await LocalNotifications.init();
      // Bekleyen eskiler temizlenir (iki kez başlatılınca üst üste binmesin)
      await _iptalEt();
      if (!caliyor.value) return DudukSonuc.calindi;
      if (defaultTargetPlatform == TargetPlatform.android) return await _androidBaslat();
      if (defaultTargetPlatform == TargetPlatform.iOS) return await _iosBaslat();
      return DudukSonuc.desteklenmiyor;
    } catch (e) {
      debugPrint('Deprem düdüğü çalınamadı: $e');
      return DudukSonuc.hata;
    }
  }

  /// Düdüğü susturur (bekleyen ve ekrandaki düdük bildirimleri kalkar)
  static Future<void> durdur() async {
    caliyor.value = false;
    if (kIsWeb) return;
    try {
      await _iptalEt();
    } catch (e) {
      debugPrint('Deprem düdüğü durdurulamadı: $e');
    }
  }

  static Future<void> _iptalEt() async {
    for (var i = 0; i < _ardArda; i++) {
      await _plugin.cancel(id: _ilkNo + i);
    }
  }

  static String get _baslik => tx('📣 Deprem düdüğü çalıyor', '📣 Earthquake whistle is sounding');
  static String get _metin => tx('Susturmak için dokun.', 'Tap to stop.');

  static Future<DudukSonuc> _androidBaslat() async {
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return DudukSonuc.desteklenmiyor;
    final ch = kanal;
    await android.createNotificationChannel(ch);
    final kanallar = await android.getNotificationChannels();
    if (kanallar?.any((c) => c.id == kanalId && c.importance == Importance.none) ?? false) return DudukSonuc.kanalKapali;
    await _plugin.show(
      id: _ilkNo,
      title: _baslik,
      body: _metin,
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
          // FLAG_INSISTENT: ses (ve titreşim) bildirim kalkana kadar yinelenir
          additionalFlags: Int32List.fromList(const [4]),
        ),
      ),
    );
    return DudukSonuc.calindi;
  }

  static Future<DudukSonuc> _iosBaslat() async {
    await _iosSesiniHazirla();
    final ayrinti = NotificationDetails(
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
    await _plugin.show(id: _ilkNo, title: _baslik, body: _metin, notificationDetails: ayrinti);
    final simdi = DateTime.now().toUtc();
    final aralik = sesSuresi + const Duration(milliseconds: 400);
    for (var i = 1; i < _ardArda; i++) {
      if (!caliyor.value) break;
      await _plugin.zonedSchedule(
        id: _ilkNo + i,
        scheduledDate: tz.TZDateTime.from(simdi.add(aralik * i), tz.UTC),
        notificationDetails: ayrinti,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: _baslik,
        body: _metin,
      );
    }
    // Zamanlama sürerken durdurulduysa kurulanlar da kalksın
    if (!caliyor.value) await _iptalEt();
    return DudukSonuc.calindi;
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
  calindi,

  /// Bildirim izni yok: ses çalınamaz
  izinYok,

  /// Android: Deprem düdüğü bildirim türü telefonun ayarlarında kapalı
  kanalKapali,

  /// Bu platformda ses yok (web)
  desteklenmiyor,

  hata,
}
