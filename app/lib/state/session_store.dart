import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MissingPluginException, PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// Anahtarlık (iOS Keychain / Android şifreli depo) şu an okunamıyor; öğe yok demek DEĞİLDİR.
/// Örn. iOS'ta telefon kilitliyken errSecInteractionNotAllowed (-25308).
/// Geçici bir durumdur: oturum kapatılmaz, işlem sonra yeniden denenir.
class SessionStoreUnavailable implements Exception {
  const SessionStoreUnavailable([this.neden]);

  final Object? neden;

  @override
  String toString() => 'SessionStoreUnavailable: $neden';
}

/// Oturum jetonu ve kurulum kimliği. Hem ana isolate hem arka plan servisi okur.
class SessionStore {
  /// Tüm okuma/yazmalar bu tek örnekle yapılır.
  /// iOS: "ilk kilit açılışından sonra" erişilebilir. Konum arka planda, telefon cepte kilitliyken
  /// yüklenir; varsayılan (WhenUnlocked) öğe kilitliyken okunamaz ve yükleme durur.
  /// "ThisDeviceOnly": yedekten başka cihaza taşınmaz (yeni cihazda yeniden giriş yapılır).
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );
  static const _kToken = 'an_token';
  static const _kInstall = 'an_install_id';
  static const _kUserId = 'an_user_id';

  /// Eski (WhenUnlocked) öğeler yeni erişilebilirlikle yeniden yazıldı mı
  static const _kErisimTasindi = 'an_kc_erisim_v1';
  static final _prefs = SharedPreferencesAsync();

  static String? _cachedToken;

  /// [save] ve [clear] her çağrıldığında artar: sürerken oturumu değişen bir okuma
  /// (ör. çıkıştan önce başlayıp sonra biten) eski jetonu önbelleğe geri koymaz.
  static int _nesil = 0;

  /// Önbellekteki jeton; yoksa anahtarlıktan okur.
  /// null yalnızca jeton gerçekten yoksa (çıkış yapılmış) döner; okunamazsa
  /// [SessionStoreUnavailable] fırlatır.
  static Future<String?> token() async {
    final c = _cachedToken;
    if (c != null) return c;
    final nesil = _nesil;
    final t = await _read(_kToken);
    // Okuma sürerken giriş (save) ya da çıkış (clear) yapıldıysa okunan değer eskidir
    if (nesil != _nesil) return _cachedToken;
    return _cachedToken ??= t;
  }

  static Future<void> save(String token, int userId) async {
    _nesil++;
    _cachedToken = token;
    await _storage.write(key: _kToken, value: token);
    await _storage.write(key: _kUserId, value: '$userId');
  }

  /// Okunamazsa [SessionStoreUnavailable] fırlatır.
  static Future<int?> userId() async => int.tryParse(await _read(_kUserId) ?? '');

  static Future<void> clear() async {
    _nesil++;
    _cachedToken = null;
    await _storage.delete(key: _kToken);
    await _storage.delete(key: _kUserId);
  }

  /// Uygulama kurulumuna özel sabit kimlik (cihaz kaydı için).
  /// Okunamazsa [SessionStoreUnavailable] fırlatır; okuma hatasında yeni kimlik ÜRETİLMEZ.
  static Future<String> installId() async {
    var id = await _read(_kInstall);
    if (id == null || id.length != 36) {
      id = const Uuid().v4();
      await _storage.write(key: _kInstall, value: id);
    }
    return id;
  }

  /// Arka plan isolate'i (Android servisi) ön belleğe güvenmez: ana isolate çıkış yapmış olabilir.
  /// Okunamazsa [SessionStoreUnavailable] fırlatır ve önbelleği olduğu gibi bırakır.
  static Future<String?> freshToken() async {
    final nesil = _nesil;
    final t = await _read(_kToken);
    if (nesil != _nesil) return _cachedToken;
    _cachedToken = t;
    return t;
  }

  /// iOS: eski sürümlerin WhenUnlocked olarak yazdığı jeton/kimlikleri yeni erişilebilirlikle
  /// (first_unlock_this_device) yeniden yazar. Ön planda (telefon açıkken) her açılışta çağrılabilir:
  /// bir kez başarıyla bitince işaretlenir, sonrakiler hemen döner. Hata fırlatmaz.
  ///
  /// flutter_secure_storage_darwin okumada diğer erişilebilirlik sınıflarına da bakar, bu yüzden eski
  /// öğe bulunur. Yazmada eski öğe yeni sınıfla eşleşmediği için güncelleme başarısız olur; eklenti
  /// eski öğeyi (tüm sınıflarda) siler ve yeni sınıfla ekler, yani kopya oluşmaz.
  static Future<void> migrateAccessibility() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      if (await _prefs.getBool(_kErisimTasindi) == true) return;
      // Kilitliyken (korumalı veri yok) eski WhenUnlocked öğeler okunamaz, yeni sınıfla eklemek de
      // riskli: eklenti önce silip sonra ekler. Telefon açıkken (ön planda) yapılır.
      // null: eklenti yöntemi desteklemiyor (test/diğer platform); engel sayılmaz.
      if (await _storage.isCupertinoProtectedDataAvailable() == false) return;
      final nesil = _nesil;
      var tamam = true;
      for (final key in const [_kToken, _kUserId, _kInstall]) {
        final String? deger;
        try {
          deger = await _storage.read(key: key);
        } catch (e) {
          // Telefon kilitli vb.: sonraki açılışta yeniden denenir
          debugPrint('SessionStore taşıma okunamadı ($key): $e');
          return;
        }
        if (deger == null) continue;
        if (key == _kToken && nesil == _nesil) _cachedToken ??= deger;
        if (!await _yeniden(key, deger)) tamam = false;
      }
      if (tamam) await _prefs.setBool(_kErisimTasindi, true);
    } catch (e) {
      debugPrint('SessionStore taşıma hatası: $e');
    }
  }

  /// Değeri yazar ve geri okuyarak doğrular; olmazsa bir kez daha yazar.
  /// Eklentinin yazması silip ekler: ekleme başarısız olursa öğe kaybolur. Son okumada öğe yoksa
  /// bellekteki değer bir kez daha yazılır (oturum bir sonraki açılışta da sürsün).
  static Future<bool> _yeniden(String key, String deger) async {
    for (var deneme = 0; deneme < 2; deneme++) {
      try {
        await _storage.write(key: key, value: deger);
        if (await _storage.read(key: key) == deger) return true;
      } catch (e) {
        debugPrint('SessionStore taşıma yazılamadı ($key): $e');
      }
    }
    try {
      if (await _storage.read(key: key) == null) await _storage.write(key: key, value: deger);
    } catch (e) {
      debugPrint('SessionStore taşıma son yazımı başarısız ($key): $e');
    }
    return false;
  }

  /// Öğe yoksa null; okuma başarısızsa [SessionStoreUnavailable].
  /// Yerel taraf hatayı PlatformException olarak iletir (iOS: SecItemCopyMatching durumu, ör. -25308).
  /// Eklenti hiç yoksa (MissingPluginException: testler, desteklenmeyen ortam) saklanmış öğe de yoktur.
  /// Başka her hata (ör. arka plan isolate'inde başlatma sırası) "öğe yok" DEĞİLDİR: çıkış sayılmasın.
  static Future<String?> _read(String key) async {
    try {
      return await _storage.read(key: key);
    } on MissingPluginException catch (e) {
      debugPrint('SessionStore okunamadı (depo yok): $e');
      return null;
    } on PlatformException catch (e) {
      debugPrint('SessionStore okuma hatası: $e');
      throw SessionStoreUnavailable(e);
    } catch (e) {
      debugPrint('SessionStore okunamadı: $e');
      throw SessionStoreUnavailable(e);
    }
  }

  @visibleForTesting
  static void testIcinSifirla() {
    _cachedToken = null;
    _nesil = 0;
  }

  static String get platform {
    if (kIsWeb) return 'web';
    return defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
  }
}
