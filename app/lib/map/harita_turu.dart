import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';

/// Haritanın görünüm türü. Uydu ve hibrit Esri World Imagery karelerini kullanır.
enum HaritaTuru { harita, uydu, hibrit }

const uyduKatmani = 'esri-uydu';

/// Esri World Imagery kare adresi (ArcGIS Location Platform, anahtarlı)
String uyduKareAdresi(String anahtar, {String z = '{z}', String y = '{y}', String x = '{x}'}) =>
    'https://ibasemaps-api.arcgis.com/arcgis/rest/services/World_Imagery/MapServer/tile/$z/$y/$x?token=$anahtar';

Map<String, dynamic>? _stilJson(String stil) {
  if (!stil.trimLeft().startsWith('{')) return null;
  try {
    final j = jsonDecode(stil);
    return j is Map<String, dynamic> ? j : null;
  } catch (_) {
    return null;
  }
}

/// Stil uydu katmanını içeriyor mu (stil indirilemeyip adres olarak kullanıldıysa hayır)
bool uyduVar(String stil) {
  final s = _stilJson(stil)?['sources'];
  return s is Map && s.containsKey(uyduKatmani);
}

/// Stildeki her katmanın seçilen türde görünür olup olmadığı. Uygulamanın kendi katmanları
/// (yerler, üyeler, rota) stilde olmadığı için etkilenmez. Hibritte uydunun üstünde yalnızca
/// yazılar, yollar ve sınırlar kalır; uydu ve hibritte 3B binalar gizlidir.
Map<String, bool> turGorunurlukleri(String stil, HaritaTuru tur) {
  final katmanlar = _stilJson(stil)?['layers'];
  if (katmanlar is! List) return const {};
  final sonuc = <String, bool>{};
  for (final k in katmanlar.whereType<Map<String, dynamic>>()) {
    final id = k['id'];
    if (id is! String) continue;
    sonuc[id] = switch (tur) {
      HaritaTuru.harita => id != uyduKatmani,
      HaritaTuru.uydu => id == uyduKatmani,
      HaritaTuru.hibrit => id == uyduKatmani ||
          k['type'] == 'symbol' ||
          (k['type'] == 'line' && const {'transportation', 'boundary'}.contains(k['source-layer'])),
    };
  }
  return sonuc;
}

/// Uydu karelerinin alınabildiğini (anahtar geçerli, kota dolmamış) oturumda bir kez denetler.
abstract final class UyduDenetimi {
  @visibleForTesting
  static http.Client Function() istemci = http.Client.new;

  static Future<bool>? _sonuc;

  @visibleForTesting
  static void sifirla() {
    _sonuc = null;
    istemci = http.Client.new;
  }

  static Future<bool> kullanilabilir(String anahtar) => _sonuc ??= _denetle(anahtar);

  static Future<bool> _denetle(String anahtar) async {
    if (anahtar.isEmpty) return false;
    final c = istemci();
    try {
      final r = await c.get(Uri.parse(uyduKareAdresi(anahtar, z: '0', y: '0', x: '0'))).timeout(const Duration(seconds: 10));
      return r.statusCode == 200 && (r.headers['content-type'] ?? '').startsWith('image/');
    } catch (e) {
      debugPrint('Uydu denetimi başarısız: $e');
      _sonuc = null; // ağ hatası kalıcı sayılmaz, sonra yeniden denenir
      return false;
    } finally {
      c.close();
    }
  }
}

/// Uydu ve hibritte 3B binalar yok: ana harita bu türlerde düz (eğimsiz) açılır
bool ucbAcilir(HaritaTuru tur) => tur == HaritaTuru.harita;

/// Kullanıcının seçtiği tür; tüm haritalar bunu izler. Cihazda hatırlanır.
abstract final class HaritaTuruSecimi {
  static const _kTur = 'an_harita_turu';

  static final ValueNotifier<HaritaTuru> secili = ValueNotifier(HaritaTuru.harita);

  /// Esri anahtarı (testler değiştirir)
  @visibleForTesting
  static String anahtar = AppConfig.esriApiKey;

  static bool get uyduAyarli => anahtar.isNotEmpty;

  @visibleForTesting
  static void sifirla() {
    secili.value = HaritaTuru.harita;
    anahtar = AppConfig.esriApiKey;
  }

  static Future<void> yukle() async {
    if (!uyduAyarli) {
      secili.value = HaritaTuru.harita;
      return;
    }
    try {
      final ad = await SharedPreferencesAsync().getString(_kTur);
      secili.value = HaritaTuru.values.where((t) => t.name == ad).firstOrNull ?? HaritaTuru.harita;
    } catch (_) {
      secili.value = HaritaTuru.harita;
    }
  }

  /// Kayıtlı uydu/hibrit türünün kareleri alınamıyorsa (kota doldu, anahtar geçersiz) normal
  /// haritaya döner ve true döndürür; çağıran "kullanılamıyor" der. Tercih silinmez: sonraki
  /// açılışta yeniden denetlenir.
  static Future<bool> dogrula() async {
    if (secili.value == HaritaTuru.harita) return false;
    if (await UyduDenetimi.kullanilabilir(anahtar)) return false;
    secili.value = HaritaTuru.harita;
    return true;
  }

  /// Uydu kareleri alınamıyorsa seçmez ve false döner (çağıran "kullanılamıyor" der).
  static Future<bool> sec(HaritaTuru tur) async {
    if (tur != HaritaTuru.harita && !await UyduDenetimi.kullanilabilir(anahtar)) return false;
    secili.value = tur;
    try {
      await SharedPreferencesAsync().setString(_kTur, tur.name);
    } catch (_) {}
    return true;
  }
}
