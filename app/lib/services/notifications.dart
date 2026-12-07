import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/dil.dart';
import 'yasam_dongusu.dart';

/// Uygulama içi (yerel) bildirimler. Push gelmediğinde veya uygulama açıkken kullanılır.
class LocalNotifications {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  /// Kanalların oluşturulduğu dil; dil değişince adlar yenilenir
  static String? _kanalDili;

  static AndroidNotificationChannel get alerts => AndroidNotificationChannel(
    'alerts',
    tx('Yer ve pil bildirimleri', 'Place and battery alerts'),
    description: tx(
      'Okula vardı, evden çıktı, düşük pil gibi çember bildirimleri.',
      'Circle alerts such as arrived at school, left home or low battery.',
    ),
    importance: Importance.high,
  );

  static AndroidNotificationChannel get sos => AndroidNotificationChannel(
    'sos',
    tx('SOS uyarıları', 'SOS alerts'),
    description: tx('Çemberinden biri yardım istediğinde.', 'When someone in your circle asks for help.'),
    importance: Importance.max,
  );

  static AndroidNotificationChannel get chat => AndroidNotificationChannel(
    'chat',
    tx('Sohbet', 'Chat'),
    description: tx('Çember sohbet mesajları.', 'Circle chat messages.'),
    importance: Importance.defaultImportance,
  );

  static Future<void> init() async {
    if (kIsWeb) return;
    if (_ready) {
      await _kanallariKur();
      return;
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_notification'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    await _kanallariKur();
    _ready = true;
  }

  /// Kanalları geçerli dilde oluşturur; var olan kanalın adı ve açıklaması güncellenir.
  static Future<void> _kanallariKur() async {
    if (_kanalDili == Dil.kod) return;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    for (final c in [alerts, sos, chat]) {
      await android?.createNotificationChannel(c);
    }
    _kanalDili = Dil.kod;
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

  static Future<void> show({required int id, required String title, required String body, String channel = 'alerts'}) async {
    if (kIsWeb) return;
    await init();
    final ch = channel == 'sos' ? sos : (channel == 'chat' ? chat : alerts);
    await _plugin.show(
      id: id & 0x7fffffff,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          ch.id,
          ch.name,
          channelDescription: ch.description,
          importance: ch.importance,
          priority: channel == 'sos' ? Priority.max : Priority.high,
          category: channel == 'sos' ? AndroidNotificationCategory.alarm : null,
          color: const Color(0xFF17A398),
        ),
        iOS: DarwinNotificationDetails(
          interruptionLevel: channel == 'sos' ? InterruptionLevel.timeSensitive : InterruptionLevel.active,
        ),
      ),
    );
  }
}
