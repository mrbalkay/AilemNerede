import 'dart:convert';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api.dart';
import '../state/session_store.dart';

/// Konum noktalarını sıraya alır ve sunucuya toplu gönderir.
/// İnternet yokken noktalar cihazda bekler (en fazla [_maxQueue]), bağlantı gelince gönderilir.
/// Hem ana isolate (iOS) hem Android ön plan servisi isolate'i kullanır.
class LocationUploader {
  static const _kQueue = 'an_pending_points';
  static const _maxQueue = 1000;
  static const _batch = 200;
  static const _varsayilanAralik = Duration(seconds: 15);

  /// Bundan kötü doğruluktaki nokta, son iyi noktadan kısa süre sonra geldiyse gönderilmez (m)
  static const kotuDogruluk = 150.0;
  static const _kotuNoktaSuresi = Duration(seconds: 120);

  /// En sık yükleme aralığı: hareket durumuna göre değişir (araçta 5 sn)
  static Duration yuklemeAraligi = _varsayilanAralik;
  static DateTime? _sonIyi;

  static final _prefs = SharedPreferencesAsync();
  static final _api = Api();
  static final _battery = Battery();
  static DateTime _lastUpload = DateTime.fromMillisecondsSinceEpoch(0);
  static bool _busy = false;

  /// Oturum geçersizse çağrılır (arka plan servisi kendini durdurur)
  static void Function()? onSessionLost;

  /// Baz istasyonu/Wi-Fi kaynaklı kötü nokta, az önceki iyi GPS noktasının yerine gönderilmez
  static bool gonderilsinMi(Position p, DateTime? sonIyiZaman) =>
      p.accuracy <= kotuDogruluk || sonIyiZaman == null || p.timestamp.difference(sonIyiZaman) >= _kotuNoktaSuresi;

  static Map<String, dynamic> toPoint(Position p, {String? activity}) => {
        'lat': double.parse(p.latitude.toStringAsFixed(6)),
        'lng': double.parse(p.longitude.toStringAsFixed(6)),
        'accuracy': double.parse(p.accuracy.toStringAsFixed(1)),
        if (p.speed >= 0) 'speed': double.parse(p.speed.toStringAsFixed(2)),
        if (p.heading >= 0) 'heading': double.parse(p.heading.toStringAsFixed(1)),
        'altitude': double.parse(p.altitude.toStringAsFixed(1)),
        'activity': ?activity,
        'recorded_at': p.timestamp.toUtc().toIso8601String(),
      };

  /// [force]: nabız ya da anlık istek; doğruluk süzgecinden muaftır ve hemen gönderilir
  static Future<void> add(Position p, {bool force = false, String? activity}) async {
    if (!force && !gonderilsinMi(p, _sonIyi)) return;
    if (p.accuracy <= kotuDogruluk) _sonIyi = p.timestamp;
    final queue = await _readQueue();
    queue.add(toPoint(p, activity: activity));
    if (queue.length > _maxQueue) queue.removeRange(0, queue.length - _maxQueue);
    await _writeQueue(queue);
    if (force || DateTime.now().difference(_lastUpload) >= yuklemeAraligi) {
      await flush();
    }
  }

  /// Bekleyen noktaları gönderir. Başarılıysa true.
  static Future<bool> flush() async {
    if (_busy) return false;
    _busy = true;
    try {
      final token = await SessionStore.freshToken();
      if (token == null) {
        await _writeQueue([]);
        onSessionLost?.call();
        return false;
      }
      var queue = await _readQueue();
      while (queue.isNotEmpty) {
        final chunk = queue.take(_batch).toList();
        final battery = await _batteryInfo();
        await _api.post('/locations', {
          'points': chunk,
          'battery': ?battery,
        });
        _lastUpload = DateTime.now();
        // Gönderim sırasında yeni nokta eklenmiş olabilir: yalnızca gönderilenleri çıkar
        queue = await _readQueue();
        final sent = chunk.map((p) => p['recorded_at']).toSet();
        queue.removeWhere((p) => sent.contains(p['recorded_at']));
        await _writeQueue(queue);
      }
      return true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        await _writeQueue([]);
        onSessionLost?.call();
      } else if (e.status == 400) {
        // Bozuk veri sırayı tıkamasın
        await _writeQueue([]);
      }
      debugPrint('Konum gönderilemedi: ${e.code}');
      return false;
    } catch (e) {
      debugPrint('Konum gönderilemedi: $e');
      return false;
    } finally {
      _busy = false;
    }
  }

  static Future<Map<String, dynamic>?> _batteryInfo() async {
    if (kIsWeb) return null;
    try {
      final level = await _battery.batteryLevel;
      final state = await _battery.batteryState;
      return {
        'level': level.clamp(0, 100),
        'charging': state == BatteryState.charging || state == BatteryState.full,
      };
    } catch (_) {
      return null;
    }
  }

  static Future<List<Map<String, dynamic>>> _readQueue() async {
    try {
      final raw = await _prefs.getString(_kQueue);
      if (raw == null || raw.isEmpty) return [];
      return (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _writeQueue(List<Map<String, dynamic>> q) => _prefs.setString(_kQueue, jsonEncode(q));

  static Future<int> pendingCount() async => (await _readQueue()).length;
}
