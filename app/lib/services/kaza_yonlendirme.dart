import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'kaza_algilama.dart';

/// Uygulama motorundaki (arayüz) kaza algılama ucu.
///
/// Algılama konum paylaşımının çalıştığı yerde yaşar:
/// * iOS: aynı motorda ([yerel]); yanıtlar doğrudan ona gider.
/// * Android: ön plan hizmetinin isolate'inde. Arayüz ile hizmet flutter_foreground_task'ın veri
///   kanalıyla konuşur: hizmet `{'kaza': KazaEkranDurumu.toMap()}` gönderir ([gorevVerisi]),
///   arayüz `{'kaza_yanit': 'iyiyim'|'yardim'}`, `{'kaza_durum_iste': true}`, `{'kaza_kapat': true}`
///   ya da (rıza/bayrak değişti) `{'kaza_etkinlik': true}` gönderir.
///
/// iOS'ta uygulama arka planda (başsız motorda) yeniden açılmışsa algılama orada başlar; bildirim
/// eylemi uygulamayı öne getirince başsız motor kapanır ve algılama bu motorda yeniden kurulur
/// (durum [KazaDevri] ile taşınır). Bu arada gelen yanıt ve durum isteği bekletilir, [yerel]
/// kurulunca iletilir.
///
/// Tam ekran "İyi misin?" sayfası [ekran]'ı dinler (bkz. KazaEkrani).
abstract final class KazaYonlendirme {
  /// Gösterilecek durum; null: ekran kapalı
  static final ekran = ValueNotifier<KazaEkranDurumu?>(null);

  /// Bu motorda çalışan algılama (iOS); yoksa yanıtlar ön plan hizmetine (Android) gider ya da
  /// algılama kurulana dek bekletilir (iOS)
  static KazaAlgilama? get yerel => _yerel;
  static set yerel(KazaAlgilama? k) {
    _yerel = k;
    if (k == null) return;
    final y = _bekleyenYanit;
    final durum = _durumBekleniyor;
    _bekleyenYanit = null;
    _durumBekleniyor = false;
    if (y != null) unawaited(k.yanit(y).catchError((Object e) => debugPrint('Kaza yanıtı iletilemedi: $e')));
    if (durum) unawaited(k.surdur().then((_) => durumGeldi(k.ekranDurumu)));
  }

  static KazaAlgilama? _yerel;
  static KazaYaniti? _bekleyenYanit;
  static bool _durumBekleniyor = false;

  /// Algılama ön plan hizmetinde mi çalışıyor (Android); değilse bu motordadır (iOS)
  static bool Function() hizmetVar = _android;

  static bool _android() => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Ön plan hizmetine veri gönderen işlev (testler değiştirir)
  static void Function(Object veri) goreveGonder = _hizmeteGonder;

  /// Hizmet yoksa yerel çağrı eşzamansız hata verir: yutulur
  static void _hizmeteGonder(Object veri) => runZonedGuarded(
        () => FlutterForegroundTask.sendDataToTask(veri),
        (e, _) => debugPrint('Kaza verisi hizmete iletilemedi: $e'),
      );

  /// Kişinin yanıtı (bildirim eylemi ya da tam ekran düğmesi)
  static Future<void> yanitla(KazaYaniti y) async {
    final k = yerel;
    if (k != null) {
      await k.yanit(y);
      return;
    }
    if (hizmetVar()) {
      _gonder({'kaza_yanit': y.name});
    } else {
      _bekleyenYanit = y;
    }
  }

  /// Bildirime dokunuldu ya da uygulama açıldı: geçerli durum istenir (önceki motordan kalan
  /// durum varsa önce devralınır)
  static void ekraniIste() {
    final k = yerel;
    if (k != null) {
      unawaited(k.surdur().then((_) => durumGeldi(k.ekranDurumu)));
    } else if (hizmetVar()) {
      _gonder({'kaza_durum_iste': true});
    } else {
      _durumBekleniyor = true;
    }
  }

  /// Rıza ya da bayrak değişti (cihazdaki ayar yazıldı): algılama ayarı hemen yeniden okur
  static Future<void> etkinlikDegisti() async {
    final k = yerel;
    if (k != null) {
      await k.etkinlikDegisti();
    } else if (hizmetVar()) {
      _gonder({'kaza_etkinlik': true});
    }
  }

  /// Sonuç ekranı kapatıldı ("Kapat" ya da "Aslında iyiyim" gönderildi): bildirim de kalkar
  static Future<void> kapat() async {
    ekran.value = null;
    final k = yerel;
    if (k != null) {
      await k.ekraniKapat();
    } else {
      _gonder({'kaza_kapat': true});
    }
  }

  static void durumGeldi(KazaEkranDurumu? d) => ekran.value = d == null || d.asama == KazaAsama.kapandi ? null : d;

  /// Ön plan hizmetinden gelen veri (FlutterForegroundTask.addTaskDataCallback); kaza verisi değilse yok sayılır
  static void gorevVerisi(Object? veri) {
    if (veri is Map && veri.containsKey('kaza')) durumGeldi(KazaEkranDurumu.fromMap(veri['kaza']));
  }

  /// Hizmete giden durum verisi
  static Map<String, Object?> hizmetVerisi(KazaEkranDurumu d) => {'kaza': d.toMap()};

  /// Hizmetin arayüzden aldığı veri; kaza isteği değilse null
  static ({KazaYaniti? yanit, bool durumIste, bool kapat, bool etkinlik})? hizmetIstegi(Object? veri) {
    if (veri is! Map) return null;
    if (veri['kaza_durum_iste'] == true) return (yanit: null, durumIste: true, kapat: false, etkinlik: false);
    if (veri['kaza_kapat'] == true) return (yanit: null, durumIste: false, kapat: true, etkinlik: false);
    if (veri['kaza_etkinlik'] == true) return (yanit: null, durumIste: false, kapat: false, etkinlik: true);
    final y = KazaYaniti.adla(veri['kaza_yanit']?.toString());
    return y == null ? null : (yanit: y, durumIste: false, kapat: false, etkinlik: false);
  }

  static void _gonder(Object veri) {
    try {
      goreveGonder(veri);
    } catch (e) {
      debugPrint('Kaza yanıtı hizmete iletilemedi: $e');
    }
  }

  @visibleForTesting
  static void testIcinSifirla() {
    ekran.value = null;
    _yerel = null;
    _bekleyenYanit = null;
    _durumBekleniyor = false;
    goreveGonder = _hizmeteGonder;
    hizmetVar = _android;
  }
}
