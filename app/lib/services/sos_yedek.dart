import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api.dart';
import '../config.dart';
import '../l10n/dil.dart';
import '../state/session_store.dart';
import 'bildirim_yonlendirme.dart';
import 'notifications.dart';

/// Firebase'siz SOS yedeği: çemberdeki başkalarının etkin SOS'ları kendi sunucumuzdan öğrenilir ve yerel
/// bildirimle (acil kanalı, alarm sesi) gösterilir. Push (FCM) kurulu değilken ya da yurt dışı aktarım
/// rızası verilmemişken de SOS, uygulaması kapalı (kaydırılarak kapatılmış) telefona ulaşır.
///
/// Kaynaklar: her başarılı konum yüklemesinin yanıtı (`active_sos`, [LocationUploader]) ve konum yüklemesi
/// olmadığında [denetimAraligi]'nda bir `GET /sos/incoming` ([denetle]). Android'de konum paylaşımı ön
/// plan servisinin isolate'inde çalışır; iOS'ta arka plan konumu süreci canlı tuttukça (en iyi çaba).
/// Push çalışırken iOS'ta hiç, Android'de yalnızca [pushluDenetimAraligi]'nda bir sorulur.
///
/// Her basış bir kez çalar: gösterilen SOS'lar son basış zamanıyla cihazda tutulur ([isaretle]); push ve
/// uygulama içi yoklama da aynı kaydı kullanır, böylece aynı basış iki yoldan (ya da kişinin iki ortak
/// çemberinden) iki kez çalmaz. Aynı etkin SOS'a yeniden basılırsa (sunucu aynı kimliği kullanır) yeniden
/// çalar. Kayıt isolate'ler arasında ortaktır. Yalnızca gerçekten gösteren yol işaretler.
class SosYedekBildirimi {
  /// Dönemsel denetim aralığı: acil durum için dakikada bir (uygulama içi arka plan yoklamasıyla aynı). Konum
  /// yanıtı listeyi getirdiyse bu süre içinde ayrıca sorulmaz.
  static const denetimAraligi = Duration(seconds: 60);

  /// Android'de push çalışırken yedek denetim aralığı (nabızla aynı): kayıt başarılı olsa da sunucuda FCM
  /// kapalı olabilir. iOS'ta push çalışırken hiç sorulmaz (yedek orada nasılsa susar).
  static const pushluDenetimAraligi = Duration(minutes: AppConfig.heartbeatMinutes);

  /// Aynı SOS'un bundan yakın iki basış zamanı aynı basış sayılır: sunucu basışı kişinin her çemberine ayrı
  /// olay olarak yazar (saniyeler içinde). Bundan sonraki basış yeniden çalar.
  static const yenidenBasisEsigi = Duration(seconds: 15);

  /// Zamanlayıcı birkaç saniye erken ateşlerse tur kaçmasın
  static const _pay = Duration(seconds: 5);

  /// Push çalışırken yeni SOS önce push'a bırakılır (push saniyeler içinde gelir ve işaretler); bu süreden
  /// eski olup hâlâ gösterilmemişse push ulaşmamıştır, yedek gösterir.
  static const pushPayi = Duration(minutes: 2);

  /// Gösterildi kaydı bu süre tutulur (sunucu yalnızca son 2 saatte açılmış SOS'ları listeler)
  static const saklamaSuresi = Duration(days: 3);
  static const _enFazlaKayit = 100;

  static const _kGosterilen = 'an_sos_gosterilen';
  static const _kPush = 'an_push_calisiyor';

  /// Her erişimde yeni örnek: önbelleksizdir, isolate'ler arasında güncel okunur
  static SharedPreferencesAsync get _prefs => SharedPreferencesAsync();

  static Api _api = Api();

  /// Zaman kaynağı (testler değiştirir)
  @visibleForTesting
  static DateTime Function() saat = DateTime.now;

  /// Android ön plan servisi isolate'i: jeton her denetimde anahtarlıktan okunur (ana isolate çıkış yapmış olabilir)
  static bool jetonuHerSeferOku = false;

  static DateTime? _sonDenetim;
  static bool _denetimSuruyor = false;

  /// Kayıt okuma-yazmaları bu isolate'te sırayla
  static Future<void>? _kayitSira;

  /// SOS'un yerel bildirim kimliği (olay kimliklerinden ayrı aralık)
  static int bildirimNo(int sosId) => 0x60000000 | (sosId & 0x0FFFFFFF);

  /// Konum yükleme yanıtı: `active_sos` listesi varsa işlenir (eski sunucu göndermez, bir şey yapılmaz)
  static Future<void> yanitGeldi(Map<String, dynamic> yanit) async {
    final liste = yanit['active_sos'];
    if (liste is! List) return;
    _sonDenetim = saat();
    await _isle(liste, yanit['server_time']);
  }

  /// Dönemsel denetim: son denetim (ya da listeyi getiren konum yanıtı) [denetimAraligi]'ndan yeniyse istek atılmaz.
  /// Hata fırlatmaz.
  static Future<void> denetle() async {
    if (_denetimSuruyor) return;
    _denetimSuruyor = true;
    try {
      // Push çalışırken: iOS'ta yanıt nasılsa gösterilmez (bkz. [_isle]), Android'de seyrek yedek
      final push = await pushCalisiyor();
      if (push && defaultTargetPlatform == TargetPlatform.iOS) return;
      final aralik = push ? pushluDenetimAraligi : denetimAraligi;
      final son = _sonDenetim;
      final simdi = saat();
      if (son != null && simdi.difference(son) < aralik - _pay) return;
      _sonDenetim = simdi;
      final jeton = jetonuHerSeferOku ? await SessionStore.freshToken() : await SessionStore.token();
      if (jeton == null) return;
      final r = await _api.get('/sos/incoming');
      final liste = r['active_sos'];
      if (liste is List) await _isle(liste, r['server_time']);
    } catch (e) {
      debugPrint('Etkin SOS denetlenemedi: $e');
    } finally {
      _denetimSuruyor = false;
    }
  }

  static Future<void> _isle(List<dynamic> liste, Object? sunucuSaati) async {
    if (liste.isEmpty) return;
    try {
      final push = await pushCalisiyor();
      // iOS'ta arka planda gelen push uygulamayı uyandırmaz, işaretleyemez: push çalışıyorsa yedek susar
      if (push && defaultTargetPlatform == TargetPlatform.iOS) return;
      final sunucu = DateTime.tryParse(sunucuSaati?.toString() ?? '');
      for (final o in liste) {
        if (o is! Map) continue;
        final id = o['id'], uye = o['user_id'], cember = o['circle_id'];
        if (id is! int || uye is! int || cember is! int) continue;
        // Son basış (art arda basmada ilerler); eski sunucu göndermezse açılış zamanı
        final basis = DateTime.tryParse(o['pressed_at']?.toString() ?? '') ?? DateTime.tryParse(o['created_at']?.toString() ?? '');
        if (push && sunucu != null && basis != null && sunucu.difference(basis) < pushPayi) continue;
        final onceki = await _kayitIslem((k) => k['$id']);
        if (!await isaretle(id, basis)) continue;
        final ad = o['name']?.toString() ?? '';
        try {
          await LocalNotifications.show(
            id: bildirimNo(id),
            title: tx('🚨 $ad yardım istiyor!', '🚨 $ad needs help!'),
            body: tx('SOS gönderdi. Konumunu görmek için dokunun.', 'Sent an SOS. Tap to see their location.'),
            channel: LocalNotifications.kanal('sos'),
            payload: BildirimYonlendirme.yuk('sos', cember, uyeId: uye),
          );
        } catch (e) {
          // Gösterilemedi: kayıt geri alınır, sonraki denetimde yeniden denenir
          await _kayitIslem((k) => onceki == null ? k.remove('$id') : k['$id'] = onceki);
          debugPrint('SOS bildirimi gösterilemedi: $e');
        }
      }
    } catch (e) {
      debugPrint('Etkin SOS işlenemedi: $e');
    }
  }

  /// SOS'un [basis] zamanındaki (sunucu saati) basışını gösterildi olarak işaretler. Bu basış (ya da
  /// [yenidenBasisEsigi] içindeki bir kopyası, daha eskisi) herhangi bir yoldan gösterildiyse false: çağıran
  /// göstermez. [basis] bilinmiyorsa yalnızca hiç gösterilmemiş SOS için true.
  static Future<bool> isaretle(int sosId, [DateTime? basis]) => _kayitIslem((k) {
        final anahtar = '$sosId';
        final onceki = k[anahtar];
        final zaman = (basis ?? saat()).millisecondsSinceEpoch;
        if (onceki != null && (basis == null || zaman - onceki < yenidenBasisEsigi.inMilliseconds)) return false;
        // Sona taşınır: en eskiler baştadır
        k.remove(anahtar);
        k[anahtar] = zaman;
        return true;
      });

  /// Push kaydı bu cihazda çalışıyor mu (ana isolate yazar; servis isolate'i okur)
  static Future<bool> pushCalisiyor() async {
    try {
      return await _prefs.getBool(_kPush) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// [PushService] kaydı başarılı olunca true, bozulunca ya da kapatılınca false yazar
  static Future<void> pushDurumu(bool calisiyor) async {
    try {
      if (calisiyor) {
        await _prefs.setBool(_kPush, true);
      } else {
        await _prefs.remove(_kPush);
      }
    } catch (e) {
      debugPrint('Push durumu yazılamadı: $e');
    }
  }

  /// Kaydı okur, [islem] uygular, süresi dolanları ve fazlasını atıp yazar
  static Future<T> _kayitIslem<T>(T Function(Map<String, int> kayit) islem) {
    Future<T> calis() async {
      final k = await _kayitOku();
      final sonuc = islem(k);
      final sinir = saat().subtract(saklamaSuresi).millisecondsSinceEpoch;
      k.removeWhere((_, zaman) => zaman < sinir);
      // Ekleme sırası korunur: en eskiler baştadır
      final fazla = k.length - _enFazlaKayit;
      if (fazla > 0) {
        for (final anahtar in k.keys.take(fazla).toList()) {
          k.remove(anahtar);
        }
      }
      await _prefs.setString(_kGosterilen, jsonEncode(k));
      return sonuc;
    }

    final onceki = _kayitSira;
    final f = onceki == null ? calis() : onceki.then((_) => calis());
    final sira = f.then<void>((_) {}, onError: (Object _) {});
    _kayitSira = sira;
    // Sıra boşalınca bırakılır: biten zincir (ör. başka bir testin saat bölgesinde) sonrakini bekletmesin
    unawaited(sira.whenComplete(() {
      if (identical(_kayitSira, sira)) _kayitSira = null;
    }));
    return f;
  }

  static Future<Map<String, int>> _kayitOku() async {
    try {
      final ham = await _prefs.getString(_kGosterilen);
      if (ham == null || ham.isEmpty) return {};
      final m = jsonDecode(ham);
      if (m is! Map) return {};
      return {
        for (final e in m.entries)
          if (e.value is int) e.key.toString(): e.value as int,
      };
    } catch (_) {
      return {};
    }
  }

  /// Testler arasında durumu sıfırlar (cihazdaki kayıt kalır)
  @visibleForTesting
  static void testIcinSifirla({Api? api, DateTime Function()? saat}) {
    _api = api ?? Api();
    SosYedekBildirimi.saat = saat ?? DateTime.now;
    _sonDenetim = null;
    _denetimSuruyor = false;
    _kayitSira = null;
    jetonuHerSeferOku = false;
  }
}
