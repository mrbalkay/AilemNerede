// Konum yükleme zinciri testleri için ortak sahteler (test dosyası değil: adı _test ile bitmez).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// flutter_secure_storage'ın yerel kanalı. iOS'ta WhenUnlocked öğesi telefon kilitliyken
/// errSecInteractionNotAllowed (-25308) ile okunamaz; eklenti bunu PlatformException olarak iletir.
class SahteAnahtarlik {
  static const kanal = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  final Map<String, String> depo;
  bool kilitli = false;

  /// UIApplication.isProtectedDataAvailable (kilitliyken false)
  bool korumaliVeri = true;

  /// Anahtar başına kaç yazmanın (eklentide: silme + ekleme) eklemede başarısız olacağı:
  /// öğe silinir ama yenisi eklenmez (SecItemAdd hatası).
  final Map<String, int> eklemeHatasi = {};
  int okumalar = 0;
  final List<MethodCall> cagrilar = [];

  SahteAnahtarlik([Map<String, String>? ilk]) : depo = {...?ilk};

  void kur() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(kanal, (call) async {
      cagrilar.add(call);
      final args = (call.arguments as Map?) ?? const {};
      final key = args['key'] as String?;
      switch (call.method) {
        case 'read':
          okumalar++;
          if (kilitli) {
            throw PlatformException(
              code: 'Unexpected security result code',
              message: 'User interaction is not allowed.',
              details: -25308,
            );
          }
          return depo[key];
        case 'write':
          if (kilitli) throw PlatformException(code: 'Unexpected security result code', details: -25308);
          final kalan = eklemeHatasi[key] ?? 0;
          if (kalan > 0) {
            eklemeHatasi[key!] = kalan - 1;
            depo.remove(key);
            throw PlatformException(code: 'Unexpected security result code', details: -25299);
          }
          depo[key!] = args['value'] as String;
          return null;
        case 'delete':
          depo.remove(key);
          return null;
        case 'containsKey':
          return depo.containsKey(key);
        case 'isProtectedDataAvailable':
          return !kilitli && korumaliVeri;
      }
      return null;
    });
  }

  Iterable<MethodCall> yontem(String ad) => cagrilar.where((c) => c.method == ad);
}

/// Statik SharedPreferencesAsync örnekleri ilk platform örneğine bağlanır: tek örnek kurulur,
/// her testte içi boşaltılır.
final _bellek = InMemorySharedPreferencesAsync.empty();

Future<void> ortakKurulum() async {
  SharedPreferencesAsyncPlatform.instance = _bellek;
  await SharedPreferencesAsync().clear();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('dev.fluttercommunity.plus/battery'),
    (c) async => c.method == 'getBatteryLevel' ? 80 : 'full',
  );
}

Position konum(DateTime zaman, {double lat = 41.0}) => Position(
      latitude: lat,
      longitude: 29.0,
      timestamp: zaman,
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 3,
      speedAccuracy: 0,
    );
