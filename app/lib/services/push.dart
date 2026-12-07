import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../config.dart';
import '../l10n/dil.dart';
import '../state/session_store.dart';
import 'location_service.dart';
import 'notifications.dart';

FirebaseOptions? _options() {
  if (!AppConfig.firebaseConfigured || kIsWeb) return null;
  final ios = defaultTargetPlatform == TargetPlatform.iOS;
  final appId = ios ? AppConfig.firebaseIosAppId : AppConfig.firebaseAndroidAppId;
  if (appId.isEmpty) return null;
  return FirebaseOptions(
    apiKey: AppConfig.firebaseApiKey,
    appId: appId,
    messagingSenderId: AppConfig.firebaseSenderId,
    projectId: AppConfig.firebaseProjectId,
    iosBundleId: ios ? 'net.balkay.ailemnerede' : null,
  );
}

/// Uygulama kapalıyken gelen veri mesajları (ör. "konumunu güncelle" isteği)
@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  final opts = _options();
  if (opts == null) return;
  // Ayrı isolate: dil seçimi burada yeniden yüklenir (sunucuya giden Accept-Language için)
  await Dil.yukle();
  await Firebase.initializeApp(options: opts);
  if (message.data['type'] == 'location_request') {
    await LocationService.sendNow();
  }
}

/// Firebase Cloud Messaging. Yapılandırılmamışsa veya kullanıcı yurt dışı aktarım
/// rızası vermemişse devre dışı kalır; uygulama açıkken akış yoklamasıyla bildirim gösterilir.
class PushService {
  static bool _initialized = false;
  static bool active = false;

  static bool get available => _options() != null;

  static Future<void> initFirebase() async {
    final opts = _options();
    if (opts == null || _initialized) return;
    try {
      await Firebase.initializeApp(options: opts);
      FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);
      _initialized = true;
    } catch (e) {
      debugPrint('Firebase başlatılamadı: $e');
    }
  }

  /// Rıza verildiyse jetonu sunucuya kaydeder ve dinleyicileri kurar.
  static Future<void> enable(Api api) async {
    if (!_initialized) await initFirebase();
    if (!_initialized) return;
    try {
      final fm = FirebaseMessaging.instance;
      await fm.requestPermission(alert: true, badge: true, sound: true);
      // Klasik FCM kayıt jetonu (sunucu HTTP v1 'token' alanıyla gönderir)
      // ignore: deprecated_member_use
      final token = await fm.getToken();
      if (token != null) await _register(api, token);
      // ignore: deprecated_member_use
      fm.onTokenRefresh.listen((t) => _register(api, t));
      FirebaseMessaging.onMessage.listen(_onForeground);
      active = true;
    } catch (e) {
      debugPrint('Bildirim jetonu alınamadı: $e');
    }
  }

  static Future<void> disable() async {
    active = false;
    if (!_initialized) return;
    try {
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }

  static Future<void> _register(Api api, String token) async {
    await api.post('/devices', {
      'install_id': await SessionStore.installId(),
      'platform': SessionStore.platform,
      'push_token': token,
      'app_version': AppConfig.appVersion,
    });
  }

  /// Uygulama ön plandayken Android bildirimi kendiliğinden göstermez
  static void _onForeground(RemoteMessage m) {
    if (m.data['type'] == 'location_request') {
      LocationService.sendNow();
      return;
    }
    final n = m.notification;
    if (n == null) return;
    LocalNotifications.show(
      id: int.tryParse(m.data['event_id']?.toString() ?? '') ?? m.hashCode,
      title: n.title ?? 'Ailem Nerede?',
      body: n.body ?? '',
      channel: m.data['channel']?.toString() ?? 'alerts',
    );
  }
}
