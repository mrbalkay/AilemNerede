import 'dart:async';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../l10n/dil.dart';
import 'bildirim_yonlendirme.dart';
import 'deprem_dudugu.dart';
import 'kaza_algilama.dart' show KazaYaniti;
import 'kaza_yonlendirme.dart';
import 'yasam_dongusu.dart';

/// Uygulama içi (yerel) bildirimler. Push gelmediğinde veya uygulama açıkken kullanılır.
class LocalNotifications {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  /// Kanalların oluşturulduğu dil; dil değişince adlar yenilenir
  static String? _kanalDili;

  // Bildirim kanalları ve özgün sesler (araclar/bildirim-sesleri.py üretir; Android res/raw/*.ogg,
  // iOS Runner/Sesler/*.caf). Sunucu aynı kanal adlarını gönderir: server/src/Services/Push.php SESLER;
  // uygulama kaydolurken [kanalSemasi]'nı bildirmediyse (eski sürüm) 'alerts'/'sos' gönderir.
  // Android kanal sesini kanal oluşturulduktan sonra değiştirmez: bir ses değişirse kanal kimliği de
  // değişmeli (ör. varis → varis_2) ve eskisi [_eskiKanallar]'a eklenmeli.

  static AndroidNotificationChannel get varis => AndroidNotificationChannel(
    'varis',
    tx('Varış bildirimleri', 'Arrival alerts'),
    description: tx('Çemberinden biri bir yere vardığında (okula vardı, eve geldi).', 'When someone in your circle arrives at a place (school, home).'),
    importance: Importance.high,
    sound: const RawResourceAndroidNotificationSound('bildirim_varis'),
  );

  static AndroidNotificationChannel get ayrilis => AndroidNotificationChannel(
    'ayrilis',
    tx('Ayrılış bildirimleri', 'Departure alerts'),
    description: tx('Çemberinden biri bir yerden ayrıldığında (evden çıktı, okuldan ayrıldı).', 'When someone in your circle leaves a place (left home, left school).'),
    importance: Importance.high,
    sound: const RawResourceAndroidNotificationSound('bildirim_ayrilis'),
  );

  static AndroidNotificationChannel get surus => AndroidNotificationChannel(
    'surus',
    tx('Yolculuk tamamlandı', 'Trip completed'),
    description: tx('Çemberinden birinin araç yolculuğu bittiğinde.', 'When someone in your circle finishes a drive.'),
    importance: Importance.high,
    sound: const RawResourceAndroidNotificationSound('bildirim_surus'),
  );

  static AndroidNotificationChannel get uyari => AndroidNotificationChannel(
    'uyari',
    tx('Çember bildirimleri', 'Circle alerts'),
    description: tx('Düşük pil, çembere katılma, paylaşımı durdurma gibi bildirimler.', 'Alerts such as low battery, someone joining the circle or pausing sharing.'),
    importance: Importance.high,
    sound: const RawResourceAndroidNotificationSound('bildirim_genel'),
  );

  static AndroidNotificationChannel get acil => AndroidNotificationChannel(
    'acil',
    tx('SOS ve kaza uyarıları', 'SOS and crash alerts'),
    description: tx('Çemberinden biri yardım istediğinde ya da kaza geçirmiş olabileceğinde.', 'When someone in your circle asks for help or may have been in a crash.'),
    importance: Importance.max,
    sound: const RawResourceAndroidNotificationSound('bildirim_acil'),
    // Bildirim sesi kısık olsa da duyulsun: alarm ses düzeyinde çalar
    audioAttributesUsage: AudioAttributesUsage.alarm,
  );

  static AndroidNotificationChannel get chat => AndroidNotificationChannel(
    'chat',
    tx('Sohbet', 'Chat'),
    description: tx('Çember sohbet mesajları.', 'Circle chat messages.'),
    importance: Importance.defaultImportance,
  );

  /// Bu kanalların şeması: POST /devices'ta channel_schema olarak gönderilir (Push::KANAL_SEMASI).
  /// Sunucu bunu görene kadar eski adları ('alerts', 'sos') gönderir.
  static const kanalSemasi = 2;

  /// Önceki sürümlerin kanalları (sesleri değişmez). Sunucu şemayı öğrenene kadar onlara gönderir:
  /// cihaz kaydı başarılı olunca silinir ([eskiKanallariSil]).
  static const _eskiKanallar = ['alerts', 'sos'];

  static List<AndroidNotificationChannel> get _kanallar => [varis, ayrilis, surus, uyari, acil, chat];

  /// Kanalın iOS ses dosyası (uygulama paketinde); sohbet için null (varsayılan ses)
  static String? iosSesi(String kanal) => switch (kanal) {
    'varis' => 'bildirim_varis.caf',
    'ayrilis' => 'bildirim_ayrilis.caf',
    'surus' => 'bildirim_surus.caf',
    'uyari' => 'bildirim_genel.caf',
    'acil' => 'bildirim_acil.caf',
    _ => null,
  };

  /// Olay türünün bildirim kanalı (sunucudaki Events::text ile aynı)
  static String kanal(String olayTuru) => switch (olayTuru) {
    'arrive' => 'varis',
    'leave' => 'ayrilis',
    'trip_completed' => 'surus',
    'sos' || 'crash_detected' => 'acil',
    // Kaza bildirimi geri alındı ("iyi olduğunu bildirdi"): sıradan çember bildirimi
    'crash_cancelled' => 'uyari',
    // Afet modu: soru, elle başlatma ve yardım isteği acil; diğerleri çember bildirimi
    'afet_soru' || 'afet_basladi' || 'afet_yardim' => 'acil',
    'afet_durum' || 'afet_iyi' || 'afet_duzeltme' => 'uyari',
    // "Ben iyiyim" (sade görünüm): sıradan çember bildirimi, acil değil
    'checkin' => 'uyari',
    _ => 'uyari',
  };

  /// Gelen kanal adını bilinen bir kanala çevirir (eski sunucunun 'alerts'/'sos' adları dahil)
  static String gecerliKanal(String? ad) => switch (ad) {
    'varis' || 'ayrilis' || 'surus' || 'uyari' || 'acil' || 'chat' => ad!,
    'sos' => 'acil',
    _ => 'uyari',
  };

  static Future<void> init() async {
    if (kIsWeb) return;
    if (_ready) {
      await _kanallariKur();
      return;
    }
    await _plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('@drawable/ic_notification'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
          notificationCategories: [_kazaKategorisi],
        ),
      ),
      // Afet bildirimine dokununca ilgili çemberin afet ekranı açılır; kaza eylemleri algılamaya gider
      onDidReceiveNotificationResponse: yanitGeldi,
    );
    await _kanallariKur();
    _ready = true;
    // Uygulama bir yerel bildirime dokunularak açıldıysa
    try {
      final acilis = await _plugin.getNotificationAppLaunchDetails();
      final yanit = acilis?.notificationResponse;
      if ((acilis?.didNotificationLaunchApp ?? false) && yanit != null) yanitGeldi(yanit);
    } catch (e) {
      debugPrint('Bildirimle açılış okunamadı: $e');
    }
    // Dil uygulamadan ya da telefondan değişince kanal adları yeniden başlatmadan güncellensin
    Dil.degisim.addListener(_dilDegisti);
  }

  static void _dilDegisti() {
    _kanallariKur().catchError((Object e) => debugPrint('Bildirim kanalları yenilenemedi: $e'));
  }

  /// Kanalları geçerli dilde oluşturur; var olan kanalın adı ve açıklaması güncellenir.
  static Future<void> _kanallariKur() async {
    if (_kanalDili == Dil.kod) return;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      final eskiler = await _eskiKanallariOku(android);
      // Kullanıcı eski yer ve pil kanalını kapattıysa yerine gelenler de kapalı kurulur: tercihi
      // kaybolmasın. (Android sonradan önemi yükseltmez: yeniden açılırsa açılır pencere olmadan gelir.)
      // SOS kanalı her zaman açık kurulur: hayati uyarı, kullanıcı isterse yeniden kapatır.
      final yerKapali = eskiler?['alerts']?.importance == Importance.none;
      for (final c in _kanallar) {
        final kapali = yerKapali && c.id != 'acil' && c.id != 'chat';
        await android.createNotificationChannel(kapali ? _kapali(c) : c);
      }
    }
    _kanalDili = Dil.kod;
  }

  /// Eski kanalları siler: sunucu kanal şemasını öğrendikten sonra (cihaz kaydı başarılı) çağrılır.
  /// Yoksa bir şey yapmaz; ekranda bildirimi duran kanal silinmez (bildirim de kalkardı), sonraya kalır.
  static Future<void> eskiKanallariSil() async {
    if (kIsWeb) return;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;
    try {
      final eskiler = await _eskiKanallariOku(android);
      if (eskiler != null && eskiler.isEmpty) return;
      final ekranda = await _ekrandakiKanallar(android);
      for (final id in _eskiKanallar) {
        if ((eskiler != null && !eskiler.containsKey(id)) || ekranda.contains(id)) continue;
        await android.deleteNotificationChannel(channelId: id);
      }
    } catch (e) {
      debugPrint('Eski bildirim kanalları silinemedi: $e');
    }
  }

  /// Cihazdaki eski kanallar (kimlik → kanal); okunamazsa null
  static Future<Map<String, AndroidNotificationChannel>?> _eskiKanallariOku(AndroidFlutterLocalNotificationsPlugin android) async {
    try {
      final hepsi = await android.getNotificationChannels();
      if (hepsi == null) return null;
      return {for (final c in hepsi) if (_eskiKanallar.contains(c.id)) c.id: c};
    } catch (e) {
      debugPrint('Bildirim kanalları okunamadı: $e');
      return null;
    }
  }

  /// Ekranda (bildirim çekmecesinde) bildirimi duran kanallar
  static Future<Set<String>> _ekrandakiKanallar(AndroidFlutterLocalNotificationsPlugin android) async {
    try {
      return (await android.getActiveNotifications()).map((n) => n.channelId).whereType<String>().toSet();
    } catch (e) {
      debugPrint('Etkin bildirimler okunamadı: $e');
      return {};
    }
  }

  static AndroidNotificationChannel _kapali(AndroidNotificationChannel c) => AndroidNotificationChannel(
    c.id,
    c.name,
    description: c.description,
    importance: Importance.none,
    sound: c.sound,
    audioAttributesUsage: c.audioAttributesUsage,
  );

  /// Testler arasında durumu sıfırlar
  @visibleForTesting
  static void testIcinSifirla() {
    Dil.degisim.removeListener(_dilDegisti);
    for (final z in _ornekZamanlayicilari.values) {
      z.cancel();
    }
    _ornekZamanlayicilari.clear();
    _ready = false;
    _kanalDili = null;
  }

  static const _kIzinSoruldu = 'an_notif_perm_asked';

  /// Bildirim izni konum izninden bağımsız olarak bir kez sorulur: yalnızca izleyen (konum
  /// paylaşmayan) aile üyeleri de varış/ayrılış bildirimi alabilsin. Daha önce karar verildiyse
  /// (izin verildi ya da kalıcı reddedildi) ya da bu uygulama zaten sorduysa bir şey yapmaz.
  /// Uygulama etkin değilse (arka planda açılış, başsız motor) iOS pencereyi göstermeyebilir:
  /// o zaman sorulmaz ve "soruldu" diye işaretlenmez. Soruldu ise true döner.
  static Future<bool> izniBirKezIste() async {
    if (kIsWeb || !YasamDongusu.kesinOnPlanda) return false;
    try {
      final prefs = SharedPreferencesAsync();
      if (await prefs.getBool(_kIzinSoruldu) == true) return true;
      final durum = await Permission.notification.status;
      // Durum okunurken arka plana geçildiyse pencere görünmez: sonra yeniden denenir
      if (!YasamDongusu.kesinOnPlanda) return false;
      // iOS'ta "denied" henüz sorulmamış demektir; Android 13+'ta da ilk soruştan önce denied döner
      if (durum.isDenied) await Permission.notification.request();
      await prefs.setBool(_kIzinSoruldu, true);
      return true;
    } catch (e) {
      debugPrint('Bildirim izni sorulamadı: $e');
      return false;
    }
  }

  /// Ses önizlemesi yapılabilen türler ("Bildirim sesleri" ekranı)
  static const ornekKanallar = ['varis', 'ayrilis', 'surus', 'uyari', 'acil'];

  /// Örneği kaldıracak zamanlayıcılar (tür başına bir tane: yeniden çalınca öncekinin yerine geçer)
  static final _ornekZamanlayicilari = <int, Timer>{};

  /// Türün kanalıyla örnek bildirim gösterir: kanalın gerçek sesi çalar (kullanıcının ayarlarıyla).
  /// Bildirim izni yoksa (sorulabiliyorsa sorar) ya da tür telefonun ayarlarında kapalıysa çalmaz.
  /// Örnek 8 saniye sonra kaldırılır.
  static Future<OrnekSonuc> ornekCal(String kanal) async {
    if (kIsWeb) return OrnekSonuc.izinYok;
    var durum = await Permission.notification.status;
    if (durum.isDenied) durum = await Permission.notification.request();
    if (!(durum.isGranted || durum.isProvisional || durum.isLimited)) return OrnekSonuc.izinYok;
    await init();
    if (await _kanalKapali(kanal)) return OrnekSonuc.kanalKapali;
    final id = 0x7ff00000 + ornekKanallar.indexOf(kanal).clamp(0, 99);
    final (baslik, metin) = switch (kanal) {
      'varis' => ('📍 ${tx('Okul', 'School')}', tx('Ayşe okula vardı. (örnek bildirim)', 'Ayşe arrived at school. (sample)')),
      'ayrilis' => ('📍 ${tx('Ev', 'Home')}', tx('Ayşe evden ayrıldı. (örnek bildirim)', 'Ayşe left home. (sample)')),
      'surus' => ('🚗 Ayşe', tx('Yolculuk tamamlandı. (örnek bildirim)', 'Trip completed. (sample)')),
      'acil' => (tx('🚨 SOS sesi (örnek)', '🚨 SOS sound (sample)'), tx('Gerçek bir uyarı değil: SOS böyle duyulur.', 'Not a real alert: this is how an SOS sounds.')),
      _ => ('🔋 Ayşe', tx('Pil seviyesi %15. (örnek bildirim)', 'Battery at 15%. (sample)')),
    };
    await show(id: id, title: baslik, body: metin, channel: kanal);
    _ornekZamanlayicilari.remove(id)?.cancel();
    _ornekZamanlayicilari[id] = Timer(const Duration(seconds: 8), () {
      _ornekZamanlayicilari.remove(id);
      _plugin.cancel(id: id).catchError((Object e) => debugPrint('Örnek bildirim kaldırılamadı: $e'));
    });
    return OrnekSonuc.calindi;
  }

  /// Android: kullanıcı bu türün kanalını telefonun ayarlarından kapattı mı
  static Future<bool> _kanalKapali(String kanal) async {
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return false;
    try {
      final hepsi = await android.getNotificationChannels();
      return hepsi?.any((c) => c.id == kanal && c.importance == Importance.none) ?? false;
    } catch (e) {
      debugPrint('Bildirim kanalları okunamadı: $e');
      return false;
    }
  }

  /// [channel]: varis, ayrilis, surus, uyari, acil ya da chat (bkz. [kanal], [gecerliKanal]).
  /// [payload]: dokununca açılacak ekran (bkz. [BildirimYonlendirme.yuk]).
  static Future<void> show({required int id, required String title, required String body, String channel = 'uyari', String? payload}) async {
    if (kIsWeb) return;
    await init();
    await _plugin.show(
      id: id & 0x7fffffff,
      title: title,
      body: body,
      payload: payload,
      notificationDetails: _ayrintilar(channel),
    );
  }

  /// Kanalın Android ve iOS bildirim ayrıntıları
  static NotificationDetails _ayrintilar(String channel) {
    final ad = gecerliKanal(channel);
    final ch = _kanallar.firstWhere((c) => c.id == ad);
    final acilMi = ad == 'acil';
    return NotificationDetails(
      android: AndroidNotificationDetails(
        ch.id,
        ch.name,
        channelDescription: ch.description,
        importance: ch.importance,
        priority: acilMi ? Priority.max : Priority.high,
        category: acilMi ? AndroidNotificationCategory.alarm : null,
        sound: ch.sound,
        audioAttributesUsage: ch.audioAttributesUsage,
        color: const Color(0xFF17A398),
      ),
      iOS: DarwinNotificationDetails(
        sound: iosSesi(ad),
        interruptionLevel: acilMi ? InterruptionLevel.timeSensitive : InterruptionLevel.active,
      ),
    );
  }

  // ---------------- Kaza algılama ----------------

  /// Kaza geri sayımı bildiriminin sabit kimliği: aşamalar aynı bildirimi günceller
  static const kazaBildirimNo = 0x7FFFFE00;

  /// iOS bildirim kategorisi (eylemler kategoride tanımlanır)
  static const kazaKategorisi = 'kaza';
  static const kazaIyiyimEylemi = 'kaza_iyiyim';
  static const kazaYardimEylemi = 'kaza_yardim';

  /// Kaza bildiriminin dokunma yükü: dokununca tam ekran açılır
  static const kazaYuku = 'kaza';

  /// iOS kategorisi. Başlıklar başlatıldığı dildedir (iOS kategoriyi kayıtta sabitler).
  /// Eylemler uygulamayı açar: yanıt arayüz motoruna gelir.
  static DarwinNotificationCategory get _kazaKategorisi => DarwinNotificationCategory(
    kazaKategorisi,
    actions: [
      DarwinNotificationAction.plain(kazaIyiyimEylemi, tx('İyiyim', "I'm OK"), options: {DarwinNotificationActionOption.foreground}),
      DarwinNotificationAction.plain(
        kazaYardimEylemi,
        tx('Yardım çağır', 'Call for help'),
        options: {DarwinNotificationActionOption.foreground, DarwinNotificationActionOption.destructive},
      ),
    ],
  );

  /// Bildirim yanıtı: kaza eylemleri algılamaya, kaza bildirimine dokunuş tam ekrana, diğerleri
  /// [BildirimYonlendirme]'ye (afet ekranı, üye)
  @visibleForTesting
  static void yanitGeldi(NotificationResponse r) {
    final eylem = switch (r.actionId) {
      kazaIyiyimEylemi => KazaYaniti.iyiyim,
      kazaYardimEylemi => KazaYaniti.yardim,
      _ => null,
    };
    if (eylem != null) {
      unawaited(KazaYonlendirme.yanitla(eylem).catchError((Object e) => debugPrint('Kaza yanıtı iletilemedi: $e')));
      return;
    }
    if (r.payload == kazaYuku) {
      KazaYonlendirme.ekraniIste();
      return;
    }
    // Deprem düdüğü bildirimine dokunmak düdüğü susturur (açık düdük ekranı da kapanır)
    if (r.payload == DepremDudugu.yuk) {
      unawaited(DepremDudugu.durdur());
      return;
    }
    BildirimYonlendirme.yukDokunuldu(r.payload);
  }

  /// Kaza bildirimi (acil kanalı; iOS'ta zamana duyarlı). [bitis] verilirse geri sayım: Android'de
  /// geri sayan kronometre ve "İyiyim" / "Yardım çağır" eylemleri, iOS'ta kaza kategorisi. Tam ekran
  /// niyeti ve kritik uyarı kullanılmaz.
  static Future<void> kazaGoster({required String title, required String body, DateTime? bitis}) async {
    if (kIsWeb) return;
    await init();
    final ch = acil;
    final geriSayim = bitis != null;
    await _plugin.show(
      id: kazaBildirimNo,
      title: title,
      body: body,
      payload: kazaYuku,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          ch.id,
          ch.name,
          channelDescription: ch.description,
          importance: ch.importance,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          sound: ch.sound,
          audioAttributesUsage: ch.audioAttributesUsage,
          color: const Color(0xFFD7263D),
          ongoing: geriSayim,
          autoCancel: !geriSayim,
          onlyAlertOnce: false,
          when: bitis?.millisecondsSinceEpoch,
          showWhen: geriSayim,
          usesChronometer: geriSayim,
          chronometerCountDown: geriSayim,
          actions: geriSayim
              ? [
                  AndroidNotificationAction(kazaIyiyimEylemi, tx('İyiyim', "I'm OK"), showsUserInterface: true),
                  AndroidNotificationAction(kazaYardimEylemi, tx('Yardım çağır', 'Call for help'), showsUserInterface: true),
                ]
              : null,
        ),
        iOS: DarwinNotificationDetails(
          sound: iosSesi('acil'),
          interruptionLevel: InterruptionLevel.timeSensitive,
          categoryIdentifier: geriSayim ? kazaKategorisi : null,
        ),
      ),
    );
  }

  /// İleri tarihli yerel bildirim (afet çantası son kullanma hatırlatması). Zaman geçmişse kurulmaz.
  /// Kesin saat izni istenmez: Android birkaç dakika kaydırabilir.
  static Future<void> zamanla({required int id, required DateTime zaman, required String title, required String body, String channel = 'uyari'}) async {
    if (kIsWeb || !zaman.isAfter(DateTime.now())) return;
    await init();
    await _plugin.zonedSchedule(
      id: id & 0x7fffffff,
      scheduledDate: tz.TZDateTime.from(zaman.toUtc(), tz.UTC),
      notificationDetails: _ayrintilar(channel),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      title: title,
      body: body,
    );
  }

  /// Zamanlanmış ya da ekrandaki bildirimi kaldırır
  static Future<void> iptal(int id) async {
    if (kIsWeb) return;
    await init();
    await _plugin.cancel(id: id & 0x7fffffff);
  }
}

/// [LocalNotifications.ornekCal] sonucu
enum OrnekSonuc {
  calindi,

  /// Bildirim izni yok
  izinYok,

  /// Tür telefonun ayarlarında kapalı (Android kanal)
  kanalKapali,
}
