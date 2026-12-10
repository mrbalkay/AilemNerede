import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api.dart';
import '../config.dart';
import '../l10n/dil.dart';
import '../state/session_store.dart';
import 'bildirim_yonlendirme.dart';
import 'location_service.dart';
import 'notifications.dart';
import 'sos_yedek.dart';

FirebaseOptions? _options() {
  if (!AppConfig.firebaseConfigured || kIsWeb) return null;
  final ios = defaultTargetPlatform == TargetPlatform.iOS;
  final appId = ios ? AppConfig.firebaseIosAppId : AppConfig.firebaseAndroidAppId;
  if (appId.isEmpty) return null;
  return FirebaseOptions(
    apiKey: ios && AppConfig.firebaseIosApiKey.isNotEmpty
        ? AppConfig.firebaseIosApiKey
        : AppConfig.firebaseApiKey,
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
  await PushService.arkaPlanMesaji(message.data);
}

/// Firebase Cloud Messaging. Yapılandırılmamışsa veya kullanıcı yurt dışı aktarım
/// rızası vermemişse devre dışı kalır; uygulama açıkken akış yoklamasıyla bildirim gösterilir.
class PushService {
  static bool _initialized = false;

  /// Push çalışıyor: jeton BU süreçte sunucuya başarıyla kaydedildi (POST /devices). Açılışta,
  /// her kayıt/jeton yenileme hatasında ve [disable] ile false olur; kayıt yeniden başarılı
  /// olunca yeniden true. Değişiklikler [degisti] ile duyurulur (arka plan yoklaması buna bağlı).
  static bool get active => degisti.value;

  /// [active] değiştiğinde haber verir
  static final degisti = ValueNotifier<bool>(false);

  static void _aktif(bool v) {
    // Arka plan servisi okur: push çalışırken yeni SOS'u önce push'a bırakır
    unawaited(SosYedekBildirimi.pushDurumu(v));
    degisti.value = v;
  }

  /// Push verisindeki SOS kimliği (ref_id); SOS değilse null
  static int? sosKimligi(Map<String, dynamic> veri) {
    if (veri['type']?.toString() != 'sos') return null;
    return int.tryParse(veri['ref_id']?.toString() ?? '');
  }

  /// Push verisindeki olay zamanı (sunucu saati; SOS'ta basış zamanı). Eski sunucu göndermez: null
  static DateTime? olayZamani(Map<String, dynamic> veri) => DateTime.tryParse(veri['created_at']?.toString() ?? '');

  /// Uygulama arka plandayken/kapalıyken gelen push'un verisi (bildirimi sistem gösterdi): SOS ise
  /// Firebase'siz yedek (arka plan servisi) aynı basışı yeniden çalmasın diye işaretlenir
  static Future<void> arkaPlanMesaji(Map<String, dynamic> veri) async {
    final sos = sosKimligi(veri);
    if (sos != null) await SosYedekBildirimi.isaretle(sos, olayZamani(veri));
  }

  /// [enable] çağrıldı ve [disable] edilmedi (rıza bu süreçte açık)
  static bool get acik => _acik;
  static bool _acik = false;

  static StreamSubscription<String>? _jetonYenileme;
  static StreamSubscription<RemoteMessage>? _onPlanMesaj;

  /// Kayıt başarısızsa yeniden deneme (artan aralıkla)
  static Timer? _yenidenDeneme;
  static int _denemeSayisi = 0;
  static const ilkYenidenDeneme = Duration(seconds: 30);
  static const enUzunYenidenDeneme = Duration(minutes: 30);

  /// Son başarısız kayıttan sonra yeniden denemek için kullanılan istemci
  static Api? _api;

  /// Rıza geri alındı / çıkış yapıldı: süren işlemler sonuçlarını uygulamaz
  static int _nesil = 0;

  /// Testler için Firebase yerine geçen işlemler
  @visibleForTesting
  static PushArka? arka;

  /// Sunucudaki jetonun geçersiz olduğu biliniyor (yenilenen jeton kaydedilemedi):
  /// kaçırılan olaylar push ile gelmemiştir, uygulama içinden gösterilmeli.
  /// Başarılı bir kayıtta ya da disable() ile temizlenir.
  static bool sunucuJetonuGecersiz = false;

  /// Sunucu son kayıtta jetonu saklamadı (POST /devices > push_token_saved: false; sunucuda
  /// push_abroad rızası yok, ör. başka cihazdan geri alındı). Push çalışmıyor sayılır ve yeniden
  /// denenmez (aynı yanıt gelirdi); rıza yeniden verilince [enable] yeniden kaydeder.
  /// Başarılı bir kayıtta ya da [disable] ile temizlenir.
  static bool kayitReddedildi = false;

  static bool get available => arka != null || _options() != null;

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

  static PushArka get _arka => arka ?? const _FirebaseArka();

  static StreamSubscription<RemoteMessage>? _dokunma;

  /// Push bildirimine dokunulunca (uygulama arka planda ya da kapalıyken) yönlendirme. Yalnızca
  /// arayüz uygulamasında, Firebase başlatıldıktan sonra çağrılır; rızadan bağımsızdır (kapalıysa
  /// zaten push gelmez).
  static Future<void> dokunmalariDinle() async {
    if (!_initialized || _dokunma != null) return;
    try {
      _dokunma = FirebaseMessaging.onMessageOpenedApp.listen((m) => BildirimYonlendirme.veriDokunuldu(m.data));
      final ilk = await FirebaseMessaging.instance.getInitialMessage();
      if (ilk != null) BildirimYonlendirme.veriDokunuldu(ilk.data);
    } catch (e) {
      debugPrint('Bildirim dokunuşları dinlenemedi: $e');
    }
  }

  /// Rıza verildiyse jetonu sunucuya kaydeder ve dinleyicileri (bir kez) kurar. Başarısızsa
  /// [active] false olur ve artan aralıkla yeniden denenir.
  /// [izinIste]: bildirim izni penceresi (yalnızca uygulama ekrandayken; başsız motorda false).
  static Future<void> enable(Api api, {bool izinIste = true}) async {
    _acik = true;
    _api = api;
    if (arka == null) {
      if (!_initialized) await initFirebase();
      if (!_initialized) return;
    }
    final nesil = _nesil;
    try {
      if (izinIste) await _arka.izinIste();
      final token = await _arka.jeton();
      if (nesil != _nesil) return;
      _dinleyicileriKur(api);
      // Jeton yok (ör. APNs kaydı henüz yok) ya da kayıt başarısız: yeniden denenir.
      // Sunucu jetonu bilerek saklamadıysa (rıza yok) yeniden denenmez.
      if (token != null && await _kaydet(api, token, nesil) != _Kayit.hata) return;
      _basarisiz(api, nesil);
    } catch (e) {
      debugPrint('Bildirim jetonu alınamadı: $e');
      _basarisiz(api, nesil);
    }
  }

  /// Bekleyen bir yeniden deneme varsa hemen dener (ör. uygulama öne geldi, ağ değişmiş olabilir).
  static void yenidenDene() {
    final api = _api;
    if (_yenidenDeneme == null || api == null || !_acik) return;
    _yenidenDeneme!.cancel();
    _yenidenDeneme = null;
    unawaited(enable(api, izinIste: false));
  }

  /// Sunucu bu cihazın jetonunu kayıtsız bulup sildi (bildirim denemesinde UNREGISTERED): push çalışmıyor
  /// sayılır (SOS yedek denetimi açılır, kaçırılan olaylar uygulama içinden gösterilir); eski jeton
  /// silinir, yenisi alınıp kaydedilir. Rıza bu süreçte kapalıysa bir şey yapılmaz.
  static Future<void> jetonGecersiz() async {
    final api = _api;
    if (!_acik || api == null) return;
    sunucuJetonuGecersiz = true;
    _aktif(false);
    final nesil = _nesil;
    try {
      await _arka.jetonuSil();
    } catch (e) {
      debugPrint('Geçersiz bildirim jetonu silinemedi: $e');
    }
    if (nesil != _nesil) return;
    await enable(api, izinIste: false);
  }

  static void _basarisiz(Api api, int nesil) {
    if (nesil != _nesil) return;
    _aktif(false);
    _yenidenDenePlanla(api);
  }

  static void _dinleyicileriKur(Api api) {
    if (arka != null) return;
    // ignore: deprecated_member_use
    _jetonYenileme ??= FirebaseMessaging.instance.onTokenRefresh.listen((t) async {
      final nesil = _nesil;
      // Yeni jeton kaydedilemedi: sunucudaki eskisi artık geçersiz
      if (await _kaydet(api, t, nesil) == _Kayit.hata) {
        if (nesil == _nesil) sunucuJetonuGecersiz = true;
        _basarisiz(api, nesil);
      }
    });
    _onPlanMesaj ??= FirebaseMessaging.onMessage.listen(onPlanMesaji);
  }

  static void _yenidenDenePlanla(Api api) {
    _yenidenDeneme?.cancel();
    final carpan = 1 << _denemeSayisi.clamp(0, 10);
    var bekle = ilkYenidenDeneme * carpan;
    if (bekle > enUzunYenidenDeneme) bekle = enUzunYenidenDeneme;
    _denemeSayisi++;
    final nesil = _nesil;
    _yenidenDeneme = Timer(bekle, () {
      _yenidenDeneme = null;
      if (nesil == _nesil) unawaited(enable(api, izinIste: false));
    });
  }

  static Future<void> disable() async {
    _nesil++;
    _acik = false;
    _api = null;
    _aktif(false);
    sunucuJetonuGecersiz = false;
    kayitReddedildi = false;
    _yenidenDeneme?.cancel();
    _yenidenDeneme = null;
    _denemeSayisi = 0;
    await _jetonYenileme?.cancel();
    _jetonYenileme = null;
    await _onPlanMesaj?.cancel();
    _onPlanMesaj = null;
    if (arka == null && !_initialized) return;
    try {
      await _arka.jetonuSil();
    } catch (_) {}
  }

  static Future<_Kayit> _kaydet(Api api, String token, int nesil) async {
    try {
      final yanit = await _register(api, token);
      // Sunucu şemayı kaydettiyse artık yeni kanal adlarını gönderir: eskileri kaldır.
      // Onaylamadıysa (eski ya da geri alınmış sunucu) eski adlara göndermeyi sürdürür: kanallar kalır.
      final sema = yanit['channel_schema'];
      if (sema is int && sema >= LocalNotifications.kanalSemasi) await LocalNotifications.eskiKanallariSil();
      if (nesil != _nesil) return _Kayit.tamam;
      _denemeSayisi = 0;
      _yenidenDeneme?.cancel();
      _yenidenDeneme = null;
      // İstek başarılı ama jeton saklanmadı (sunucuda rıza yok): push gelmez, SOS yedek denetimi açık
      // kalmalı. Alanı göndermeyen eski sunucuda eski davranış (kayıt başarılıysa çalışıyor).
      if (yanit['push_token_saved'] == false) {
        kayitReddedildi = true;
        _aktif(false);
        return _Kayit.reddedildi;
      }
      kayitReddedildi = false;
      _aktif(true);
      sunucuJetonuGecersiz = false;
      return _Kayit.tamam;
    } catch (e) {
      debugPrint('Bildirim jetonu sunucuya kaydedilemedi: $e');
      return _Kayit.hata;
    }
  }

  static Future<Map<String, dynamic>> _register(Api api, String token) async {
    return api.post('/devices', {
      'install_id': await SessionStore.installId(),
      'platform': SessionStore.platform,
      'push_token': token,
      'app_version': AppConfig.appVersion,
      'channel_schema': LocalNotifications.kanalSemasi,
    });
  }

  /// Testler arasında durumu sıfırlar
  @visibleForTesting
  static void testIcinSifirla() {
    sunucuJetonuGecersiz = false;
    kayitReddedildi = false;
    _nesil++;
    _acik = false;
    _api = null;
    _aktif(false);
    _yenidenDeneme?.cancel();
    _yenidenDeneme = null;
    _denemeSayisi = 0;
    arka = null;
  }

  /// Uygulama ön plandayken Android bildirimi kendiliğinden göstermez
  @visibleForTesting
  static Future<void> onPlanMesaji(RemoteMessage m) async {
    if (m.data['type'] == 'location_request') {
      unawaited(LocationService.sendNow());
      return;
    }
    final n = m.notification;
    if (n == null) return;
    // Aynı basışı Firebase'siz yedek (arka plan servisi) ya da öbür ortak çemberin push'u zaten gösterdiyse
    // yeniden çalmaz; aynı SOS'a yeniden basıldıysa çalar
    final sos = sosKimligi(m.data);
    if (sos != null && !await SosYedekBildirimi.isaretle(sos, olayZamani(m.data))) return;
    final tur = m.data['type']?.toString() ?? '';
    final cember = int.tryParse(m.data['circle_id']?.toString() ?? '');
    final aktor = int.tryParse(m.data['actor_id']?.toString() ?? '');
    await LocalNotifications.show(
      payload: cember == null ? null : BildirimYonlendirme.yuk(tur, cember, uyeId: aktor),
      id: int.tryParse(m.data['event_id']?.toString() ?? '') ?? m.hashCode,
      title: n.title ?? 'Ailem Nerede?',
      body: n.body ?? '',
      // Sunucu kanalı gönderir; yoksa olay türünden bulunur (sesler kanala bağlı)
      channel: m.data['channel'] != null
          ? LocalNotifications.gecerliKanal(m.data['channel'].toString())
          : LocalNotifications.kanal(m.data['type']?.toString() ?? ''),
    );
  }
}

/// Jeton kaydının sonucu: kaydedildi, istek başarısız (yeniden denenir), sunucu jetonu saklamadı
enum _Kayit { tamam, hata, reddedildi }

/// Push rızası sorusunun (PushRizasiSorusu) bu cihazda bu hesaba sorulup sorulmadığı
/// (SharedPreferences, hesap başına: rıza kişiye ait, aynı telefonda giriş yapan başka birine de
/// ayrıca sorulur). Küçük güncelleme sorusunun kaydından (OtaRizaSorusuKaydi) ayrıdır.
abstract final class PushRizaSorusuKaydi {
  /// Sorunun metin sürümü (PUT /me/consents > push_abroad_version): sunucu rızayı bu metnin sürümüyle
  /// kaydeder. Metin değişirse sunucudaki PUSH_PROMPT_CONSENT_VERSION ile birlikte yükseltilir.
  static const metinSurumu = '2026-12-push-v1';

  static String anahtar(int kullanici) => 'an_push_soruldu_$kullanici';

  static Future<bool> soruldu(int kullanici) async => await SharedPreferencesAsync().getBool(anahtar(kullanici)) == true;

  static Future<void> isaretle(int kullanici) => SharedPreferencesAsync().setBool(anahtar(kullanici), true);
}

/// Push'un platform tarafı (testte sahtesi kullanılır)
abstract class PushArka {
  const PushArka();

  Future<void> izinIste();
  Future<String?> jeton();
  Future<void> jetonuSil();
}

class _FirebaseArka extends PushArka {
  const _FirebaseArka();

  @override
  Future<void> izinIste() => FirebaseMessaging.instance.requestPermission(alert: true, badge: true, sound: true);

  // Klasik FCM kayıt jetonu (sunucu HTTP v1 'token' alanıyla gönderir)
  @override
  Future<String?> jeton() =>
      // ignore: deprecated_member_use
      FirebaseMessaging.instance.getToken();

  @override
  Future<void> jetonuSil() =>
      // ignore: deprecated_member_use
      FirebaseMessaging.instance.deleteToken();
}
