import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Uygulama dili. İki dil vardır: Türkçe ve İngilizce.
///
/// Seçim yapılmamışsa telefonun dili izlenir: Türkçe telefonda Türkçe, diğer bütün
/// dillerde İngilizce. Kullanıcı Ben > Dil'den birini sabitleyebilir.
///
/// Metinler çağrıldıkları yerde iki dilde yazılır: `tx('Kaydet', 'Save')`. Ayrı bir
/// çeviri dosyası yoktur; yeni bir metin eklerken iki dili birlikte yazmak yeterlidir.
/// Arka plan konum servisi (ayrı isolate) da aynı sınıfı kullanır; kendi başlangıcında
/// [yukle] çağırır.
class Dil {
  static const _anahtar = 'dil';
  static const desteklenen = ['tr', 'en'];

  /// Geçerli dil kodu: 'tr' ya da 'en'.
  static String kod = 'tr';

  /// Kullanıcının sabitlediği dil; null ise telefonun dili izlenir.
  static String? secim;

  /// Dil değişince tetiklenir; uygulama kökü bunu dinleyip ekranları yeniden kurar.
  static final degisim = ValueNotifier<String>(kod);

  static bool get ingilizce => kod == 'en';
  static Locale get yerel => ingilizce ? const Locale('en') : const Locale('tr', 'TR');

  /// Telefonun diline karşılık gelen uygulama dili.
  static String sistemDili([Locale? yerel]) =>
      (yerel ?? PlatformDispatcher.instance.locale).languageCode.toLowerCase() == 'tr' ? 'tr' : 'en';

  /// Kayıtlı seçimi okur, yoksa telefonun diline göre ayarlar.
  static Future<void> yukle() async {
    String? kayitli;
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      kayitli = p.getString(_anahtar);
    } catch (_) {
      // Tercihler okunamazsa telefonun dili kullanılır
    }
    secim = desteklenen.contains(kayitli) ? kayitli : null;
    _uygula(secim ?? sistemDili());
  }

  /// Dili sabitler; null verilirse yeniden telefonun dili izlenir.
  static Future<void> sec(String? yeni) async {
    secim = desteklenen.contains(yeni) ? yeni : null;
    _uygula(secim ?? sistemDili());
    try {
      final p = await SharedPreferences.getInstance();
      if (secim == null) {
        await p.remove(_anahtar);
      } else {
        await p.setString(_anahtar, secim!);
      }
    } catch (_) {
      // Seçim bu oturumda geçerli kalır
    }
  }

  /// Telefonun dili uygulama açıkken değişirse (seçim sabitlenmemişse) izlenir.
  static void sistemDegisti() {
    if (secim == null) _uygula(sistemDili());
  }

  static void _uygula(String yeni) {
    kod = yeni;
    degisim.value = yeni;
  }

  /// Yalnızca testler için.
  @visibleForTesting
  static void testIcin(String yeni) {
    secim = yeni;
    _uygula(yeni);
  }
}

/// Geçerli dile göre metin: `tx('Türkçesi', 'English')`.
String tx(String tr, String en) => Dil.kod == 'en' ? en : tr;
