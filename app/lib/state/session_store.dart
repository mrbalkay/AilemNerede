import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

/// Oturum jetonu ve kurulum kimliği. Hem ana isolate hem arka plan servisi okur.
class SessionStore {
  static const _storage = FlutterSecureStorage();
  static const _kToken = 'an_token';
  static const _kInstall = 'an_install_id';
  static const _kUserId = 'an_user_id';

  static String? _cachedToken;

  static Future<String?> token() async {
    return _cachedToken ??= await _read(_kToken);
  }

  static Future<void> save(String token, int userId) async {
    _cachedToken = token;
    await _storage.write(key: _kToken, value: token);
    await _storage.write(key: _kUserId, value: '$userId');
  }

  static Future<int?> userId() async => int.tryParse(await _read(_kUserId) ?? '');

  static Future<void> clear() async {
    _cachedToken = null;
    await _storage.delete(key: _kToken);
    await _storage.delete(key: _kUserId);
  }

  /// Uygulama kurulumuna özel sabit kimlik (cihaz kaydı için)
  static Future<String> installId() async {
    var id = await _read(_kInstall);
    if (id == null || id.length != 36) {
      id = const Uuid().v4();
      await _storage.write(key: _kInstall, value: id);
    }
    return id;
  }

  /// Arka plan isolate'i ön bellek kullanmadan okumalı (çıkış yapılmış olabilir)
  static Future<String?> freshToken() async {
    _cachedToken = null;
    return token();
  }

  static Future<String?> _read(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (e) {
      debugPrint('SessionStore okuma hatası: $e');
      return null;
    }
  }

  static String get platform {
    if (kIsWeb) return 'web';
    return defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
  }
}
