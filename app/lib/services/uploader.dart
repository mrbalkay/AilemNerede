import 'dart:async';
import 'dart:convert';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api.dart';
import '../state/session_store.dart';
import 'sos_yedek.dart';

/// Konum noktalarını sıraya alır ve sunucuya toplu gönderir.
/// İnternet yokken noktalar cihazda bekler (en fazla [_maxQueue]), bağlantı gelince gönderilir.
/// Hem ana isolate (iOS) hem Android ön plan servisi isolate'i kullanır.
///
/// * En sık [yuklemeAraligi]'nda bir istek (hareket durumuna göre; araçta 5 sn). Aralık dolmadan gelen noktalar aralığın sonunda tek seferde
///   gönderilir (kişi durduğunda son noktalar, ör. varış, 10 dk'lık nabzı beklemez).
/// * Başarısız gönderimden sonra bekleme her hatada iki katına çıkar (15 sn → 5 dk; 429'da 1 dk → 10 dk
///   ya da sunucunun Retry-After'ı); her GPS noktasında yeni istek atılmaz.
/// * Sıra yalnızca jeton GERÇEKTEN yoksa ya da sunucu 401 dönerse silinir. Anahtarlık okunamazsa
///   (iPhone kilitli) noktalar bekler ve sonra gönderilir.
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
  static const _ilkBekleme = Duration(seconds: 15);
  static const _enUzunBekleme = Duration(minutes: 5);
  static const _ilkSinirBekleme = Duration(minutes: 1);
  static const _enUzunSinirBekleme = Duration(minutes: 10);

  /// Gönderim sürerken eklenen nokta için kısa süre sonra yeniden bakılır
  static const _mesgulTekrar = Duration(seconds: 3);

  /// Bundan uzun süren gönderim takılmış sayılır (Api'nin 20 sn'lik toplam süre sınırının üstünde)
  static const _takiliSure = Duration(seconds: 90);

  static final _prefs = SharedPreferencesAsync();
  static Api _api = Api();
  static final _battery = Battery();

  /// Zaman kaynağı (testler değiştirir)
  @visibleForTesting
  static DateTime Function() saat = DateTime.now;

  static DateTime _lastUpload = DateTime.fromMillisecondsSinceEpoch(0);
  static bool _busy = false;
  static DateTime? _busySince;
  static Object? _gonderimKimligi;

  /// Hata sonrası bekleme: bu zamandan önce istek atılmaz
  static DateTime? _beklemeBitis;

  /// Bekleme 429'dan mı (zorunlu gönderim de beklemeyi aşmaz)
  static bool _beklemeSinir = false;
  static int _hataSayisi = 0;

  /// Aralık sonu / yeniden deneme zamanlayıcısı (tek)
  static Timer? _zamanlayici;
  static DateTime? _zamanlayiciHedef;

  /// Sıraya eklenen en yeni noktanın zamanı (bu isolate'te)
  static DateTime? _sonNoktaZamani;

  /// Sıra okuma-yazmaları sırayla (eşzamanlı ekleme ile gönderim noktaları ezmesin)
  static Future<void>? _kuyrukSira;

  /// Oturum geçersizse çağrılır (arka plan servisi kendini durdurur)
  static void Function()? onSessionLost;

  /// Android ön plan servisi isolate'i: jetonu her gönderimde anahtarlıktan oku (ana isolate çıkış
  /// yapmış olabilir). Ana isolate (iOS dahil) önbellekteki jetonu kullanır.
  static bool jetonuHerSeferOku = false;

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

  /// Bu nokta sıraya eklenenlerden daha mı yeni? (eski önbellek konumu yeniymiş gibi gönderilmesin)
  static bool yeniNoktaMi(Position p) {
    final son = _sonNoktaZamani;
    return son == null || p.timestamp.isAfter(son);
  }

  /// [force]: nabız ya da anlık istek; doğruluk süzgecinden muaftır ve hemen gönderilir
  static Future<void> add(Position p, {bool force = false, String? activity}) async {
    if (!force && !gonderilsinMi(p, _sonIyi)) return;
    if (p.accuracy <= kotuDogruluk) _sonIyi = p.timestamp;
    await _kuyrukIslem(() async {
      final queue = await _readQueue();
      queue.add(toPoint(p, activity: activity));
      if (queue.length > _maxQueue) queue.removeRange(0, queue.length - _maxQueue);
      await _writeQueue(queue);
    });
    if (yeniNoktaMi(p)) _sonNoktaZamani = p.timestamp;
    await _planla(force: force);
  }

  /// Şimdi gönderilebiliyorsa gönderir; değilse aralığın/beklemenin sonuna zamanlar.
  static Future<void> _planla({bool force = false}) async {
    final simdi = saat();
    final bekleme = _beklemeBitis;
    if (bekleme != null && simdi.isBefore(bekleme) && (_beklemeSinir || !force)) {
      _zamanla(bekleme);
      return;
    }
    final sira = _lastUpload.add(yuklemeAraligi);
    if (force || !simdi.isBefore(sira)) {
      await flush();
    } else {
      _zamanla(sira);
    }
  }

  /// Zamanlayıcıyı [hedef]e kurar. Daha erken bir zamanlayıcı varsa onu korur (her yeni noktada
  /// ileri itilip hiç gönderilmeme olmasın); [degistir] ise her durumda yenisini kurar.
  static void _zamanla(DateTime hedef, {bool degistir = false}) {
    if (_durduruldu) return;
    final mevcut = _zamanlayiciHedef;
    if (!degistir && _zamanlayici != null && mevcut != null && !mevcut.isAfter(hedef)) return;
    _zamanlayici?.cancel();
    var gecikme = hedef.difference(saat());
    if (gecikme.isNegative) gecikme = Duration.zero;
    _zamanlayiciHedef = hedef;
    _zamanlayici = Timer(gecikme, () {
      _zamanlayici = null;
      _zamanlayiciHedef = null;
      unawaited(_zamanlayiciCalisti());
    });
  }

  static Future<void> _zamanlayiciCalisti() async {
    try {
      if ((await _readQueue()).isEmpty) return;
      await _planla();
    } catch (e) {
      debugPrint('Konum gönderimi zamanlanamadı: $e');
    }
  }

  /// Bu Dart örneği kapanıyor (iOS başsız motor): yeni gönderim başlamaz, zamanlayıcı kurulmaz.
  /// Noktalar kuyrukta (kalıcı) kalır; diğer motor gönderir.
  static bool _durduruldu = false;

  static void durdur() {
    _durduruldu = true;
    _zamanlayiciyiKapat();
  }

  static void _zamanlayiciyiKapat() {
    _zamanlayici?.cancel();
    _zamanlayici = null;
    _zamanlayiciHedef = null;
  }

  /// Bekleyen noktaları gönderir. Başarılıysa true.
  static Future<bool> flush() async {
    if (_durduruldu) return false;
    final simdi = saat();
    // Çok fazla istek (429): bekleme bitmeden zorunlu gönderim de yapılmaz
    final bekleme = _beklemeBitis;
    if (_beklemeSinir && bekleme != null && simdi.isBefore(bekleme)) {
      _zamanla(bekleme);
      return false;
    }
    final baslangic = _busySince;
    if (_busy && baslangic != null && simdi.difference(baslangic) < _takiliSure) {
      // Gönderim sürüyor: bu arada eklenen nokta sırada kalmasın
      _zamanla(simdi.add(_mesgulTekrar));
      return false;
    }
    final kimlik = Object();
    _gonderimKimligi = kimlik;
    _busy = true;
    _busySince = simdi;
    _zamanlayiciyiKapat();
    try {
      final String? token;
      try {
        token = jetonuHerSeferOku ? await SessionStore.freshToken() : await SessionStore.token();
      } on SessionStoreUnavailable catch (e) {
        // iPhone kilitli vb.: oturum kapanmadı, noktalar bekler; sonra yeniden denenir
        debugPrint('Konum gönderilemedi (anahtarlık okunamadı): $e');
        _basarisiz();
        return false;
      }
      if (token == null) {
        await _kuyrukIslem(() => _writeQueue([]));
        onSessionLost?.call();
        return false;
      }
      var queue = await _readQueue();
      while (queue.isNotEmpty) {
        final chunk = queue.take(_batch).toList();
        final battery = await _batteryInfo();
        final yanit = await _api.post('/locations', {
          'points': chunk,
          'battery': ?battery,
        });
        _lastUpload = saat();
        _basarili();
        // Yanıt çemberdeki etkin SOS'ları taşır (Firebase'siz yedek); gönderimi bekletmez
        unawaited(SosYedekBildirimi.yanitGeldi(yanit));
        // Gönderim sırasında yeni nokta eklenmiş olabilir: yalnızca gönderilenleri çıkar
        final sent = chunk.map((p) => p['recorded_at']).toSet();
        queue = await _kuyrukIslem(() async {
          final q = await _readQueue();
          q.removeWhere((p) => sent.contains(p['recorded_at']));
          await _writeQueue(q);
          return q;
        });
      }
      return true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        await _kuyrukIslem(() => _writeQueue([]));
        onSessionLost?.call();
      } else if (e.status == 400) {
        // Bozuk veri sırayı tıkamasın
        await _kuyrukIslem(() => _writeQueue([]));
      } else {
        _basarisiz(sinir: e.status == 429, retryAfter: e.retryAfter);
      }
      debugPrint('Konum gönderilemedi: ${e.code}');
      return false;
    } catch (e) {
      debugPrint('Konum gönderilemedi: $e');
      _basarisiz();
      return false;
    } finally {
      // Takılı sayılıp yerine yenisi başladıysa onun kilidine dokunma
      if (identical(_gonderimKimligi, kimlik)) {
        _busy = false;
        _busySince = null;
      }
    }
  }

  static void _basarili() {
    _hataSayisi = 0;
    _beklemeBitis = null;
    _beklemeSinir = false;
  }

  /// Ağ/sunucu/anahtarlık hatası: üstel bekleme, sonunda kendiliğinden yeniden dene
  static void _basarisiz({bool sinir = false, Duration? retryAfter}) {
    final kat = 1 << (_hataSayisi > 10 ? 10 : _hataSayisi);
    _hataSayisi++;
    Duration bekle;
    if (sinir && retryAfter != null) {
      bekle = retryAfter;
    } else {
      final ilk = sinir ? _ilkSinirBekleme : _ilkBekleme;
      final enUzun = sinir ? _enUzunSinirBekleme : _enUzunBekleme;
      bekle = ilk * kat;
      if (bekle > enUzun) bekle = enUzun;
    }
    final bitis = saat().add(bekle);
    _beklemeBitis = bitis;
    _beklemeSinir = sinir;
    _zamanla(bitis, degistir: true);
  }

  static Future<Map<String, dynamic>?> _batteryInfo() async {
    if (kIsWeb) return null;
    try {
      const sinir = Duration(seconds: 5);
      final level = await _battery.batteryLevel.timeout(sinir);
      final state = await _battery.batteryState.timeout(sinir);
      return {
        'level': level.clamp(0, 100),
        'charging': state == BatteryState.charging || state == BatteryState.full,
      };
    } catch (_) {
      return null;
    }
  }

  static Future<T> _kuyrukIslem<T>(Future<T> Function() islem) {
    final onceki = _kuyrukSira;
    final f = onceki == null ? islem() : onceki.then((_) => islem());
    _kuyrukSira = f.then<void>((_) {}, onError: (Object _) {});
    return f;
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

  /// Testler arasında durumu sıfırlar
  @visibleForTesting
  static void testIcinSifirla({Api? api, DateTime Function()? saat}) {
    _zamanlayiciyiKapat();
    _api = api ?? Api();
    LocationUploader.saat = saat ?? DateTime.now;
    _lastUpload = DateTime.fromMillisecondsSinceEpoch(0);
    _busy = false;
    _busySince = null;
    _gonderimKimligi = null;
    _beklemeBitis = null;
    _beklemeSinir = false;
    _hataSayisi = 0;
    _sonNoktaZamani = null;
    _sonIyi = null;
    yuklemeAraligi = _varsayilanAralik;
    _kuyrukSira = null;
    _durduruldu = false;
    onSessionLost = null;
    jetonuHerSeferOku = false;
  }
}
