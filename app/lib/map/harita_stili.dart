import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config.dart';
import '../l10n/dil.dart';

/// Harita stilini indirip uygulamaya uyarlar: etiketler uygulama dilindeki ad (yoksa yerel ad), binalar uygulamanın tonu.
/// İndirilemezse stil adresi olduğu gibi kullanılır (harita yine açılır, etiketler sağlayıcının dilinde kalır).
abstract final class HaritaStili {
  static Future<String>? _bekleyen;

  /// [_bekleyen] stilin etiket dili; dil değişirse stil yeniden uyarlanır
  static String? _bekleyenDil;

  /// Testler sahte istemci verir
  @visibleForTesting
  static http.Client Function() istemci = http.Client.new;

  @visibleForTesting
  static void sifirla() {
    _bekleyen = null;
    _bekleyenDil = null;
    istemci = http.Client.new;
  }

  /// Açık bir harita bu değeri bir kez alır (TemelHarita); indirilemediyse sonraki harita yeniden dener.
  static Future<String> yukle() {
    if (_bekleyenDil != Dil.kod) {
      _bekleyen = null;
      _bekleyenDil = Dil.kod;
    }
    return _bekleyen ??= _indir();
  }

  static Future<String> _indir() async {
    final c = istemci();
    try {
      final r = await c.get(Uri.parse(AppConfig.mapStyleUrl)).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      return jsonEncode(stiliUyarla(jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>));
    } catch (e) {
      debugPrint('Harita stili uyarlanamadı, olduğu gibi kullanılıyor: $e');
      _bekleyen = null; // sonraki harita yeniden dener
      return AppConfig.mapStyleUrl;
    } finally {
      c.close();
    }
  }
}

/// Etiket metni: uygulama dilindeki ad, yoksa yerel ad (İngilizcede önce Latin harfli ad)
List<Object> _adIfadesi() => Dil.ingilizce
    ? const ['coalesce', ['get', 'name:en'], ['get', 'name:latin'], ['get', 'name']]
    : const ['coalesce', ['get', 'name:tr'], ['get', 'name']];

bool _adGosterir(Object? ifade) => ifade != null && jsonEncode(ifade).contains('"name');

/// Stil JSON'unu uyarlar (yerinde değiştirir ve döndürür)
@visibleForTesting
Map<String, dynamic> stiliUyarla(Map<String, dynamic> stil) {
  for (final katman in (stil['layers'] as List? ?? const []).whereType<Map<String, dynamic>>()) {
    final layout = katman['layout'];
    if (katman['type'] == 'symbol' && layout is Map<String, dynamic> && _adGosterir(layout['text-field'])) {
      layout['text-field'] = _adIfadesi();
    }
    if (katman['id'] == 'building-3d') {
      final paint = katman['paint'] is Map<String, dynamic> ? katman['paint'] as Map<String, dynamic> : (katman['paint'] = <String, dynamic>{});
      paint['fill-extrusion-color'] = '#E4EAE8';
      paint['fill-extrusion-opacity'] = 0.92;
    }
  }
  return stil;
}
