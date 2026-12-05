import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Uygulama içi (yerel) bildirimler. Push gelmediğinde veya uygulama açıkken kullanılır.
class LocalNotifications {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static const alerts = AndroidNotificationChannel(
    'alerts',
    'Yer ve pil bildirimleri',
    description: 'Okula vardı, evden çıktı, düşük pil gibi çember bildirimleri.',
    importance: Importance.high,
  );

  static const sos = AndroidNotificationChannel(
    'sos',
    'SOS uyarıları',
    description: 'Çemberinden biri yardım istediğinde.',
    importance: Importance.max,
  );

  static const chat = AndroidNotificationChannel(
    'chat',
    'Sohbet',
    description: 'Çember sohbet mesajları.',
    importance: Importance.defaultImportance,
  );

  static Future<void> init() async {
    if (_ready || kIsWeb) return;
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
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    for (final c in [alerts, sos, chat]) {
      await android?.createNotificationChannel(c);
    }
    _ready = true;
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
