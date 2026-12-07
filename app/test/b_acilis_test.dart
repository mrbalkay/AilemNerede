// Açılış: anahtarlık okunamazsa oturum kapanmaz; çevrimdışı açılışta paylaşım en son açıksa konum
// yine toplanır; Bağlantı yok ekranından yeniden deneme açılış ekranına dönmez ve birleşir.
import 'dart:async';
import 'dart:convert';

import 'package:ailemnerede/services/location_service.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:ailemnerede/state/session_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// iOS anahtarlığı (eklentinin yerel kanalı): kilitliyken okuma errSecInteractionNotAllowed (-25308) verir
class _Anahtarlik {
  _Anahtarlik(this.depo);

  final Map<String, String> depo;
  bool kilitli = false;

  void kur() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (c) async {
        final a = (c.arguments as Map?) ?? const {};
        final key = a['key'] as String?;
        switch (c.method) {
          case 'read':
            if (kilitli) throw PlatformException(code: 'Unexpected security result code', details: -25308);
            return depo[key];
          case 'write':
            depo[key!] = a['value'] as String;
            return null;
          case 'delete':
            depo.remove(key);
            return null;
          case 'containsKey':
            return depo.containsKey(key);
        }
        return null;
      },
    );
  }
}

/// "Her zaman" izinli iOS konumu: açık akış sayılır
class _SahteKonum extends GeolocatorPlatform {
  var acikAkis = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async => LocationPermission.always;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    late final StreamController<Position> c;
    c = StreamController<Position>(onListen: () => acikAkis++, onCancel: () => acikAkis--);
    return c.stream;
  }

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async => throw TimeoutException('deneme');

  @override
  Future<Position?> getLastKnownPosition({bool forceLocationManager = false}) async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Anahtarlik anahtarlik;
  late _SahteKonum konum;
  late bool agVar;
  late int meIstegi;

  MockClient istemci() => MockClient((r) async {
        final yol = r.url.path.replaceFirst('/api/v1', '');
        if (yol == '/me') meIstegi++;
        if (!agVar) throw http.ClientException('ağ yok');
        Object govde = {};
        if (yol == '/me') {
          govde = {
            'user': {'id': 1, 'name': 'Ben', 'email': 'a@b.c'},
            'consents': {'push_abroad': false, 'trip_summary': true},
            'circles': [
              {'id': 1, 'name': 'Aile', 'role': 'admin', 'sharing_enabled': true},
            ],
          };
        } else if (yol == '/circles/1') {
          govde = {
            'circle': {'id': 1, 'name': 'Aile'},
            'members': [
              {'id': 1, 'name': 'Ben', 'is_me': true},
            ],
          };
        } else if (yol == '/circles/1/places') {
          govde = {'places': []};
        } else if (yol.startsWith('/circles/1/events')) {
          govde = {'events': []};
        }
        return http.Response(jsonEncode(govde), 200, headers: {'content-type': 'application/json'});
      });

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    anahtarlik = _Anahtarlik({'an_token': 'T', 'an_user_id': '1'});
    anahtarlik.kur();
    SessionStore.testIcinSifirla();
    konum = _SahteKonum();
    GeolocatorPlatform.instance = konum;
    agVar = true;
    meIstegi = 0;
  });

  tearDown(() async {
    await LocationService.stop();
    debugDefaultTargetPlatformOverride = null;
  });

  AppState yeni() {
    late AppState app;
    http.runWithClient(() => app = AppState(), istemci);
    return app;
  }

  test('Anahtarlık okunamazsa (kilitli iPhone) oturum kapalı sayılmaz: offline, sonra kendiliğinden açılır', () async {
    anahtarlik.kilitli = true;
    final app = yeni();
    await app.bootstrap();
    expect(app.status, AppStatus.offline, reason: 'karşılama (çıkış) ekranı DEĞİL');
    expect(anahtarlik.depo['an_token'], 'T', reason: 'jeton silinmez');

    anahtarlik.kilitli = false;
    await app.retryBootstrap();
    expect(app.status, AppStatus.ready);
    app.dispose();
  });

  test('Çevrimdışı açılışta paylaşım en son açıksa konum yine toplanır', () async {
    await SharedPreferencesAsync().setBool('an_perm_intro_done', true);
    // Önceki başarılı açılış paylaşımı hatırladı
    final ilk = yeni();
    await ilk.bootstrap();
    expect(ilk.status, AppStatus.ready);
    expect(await SharedPreferencesAsync().getBool('an_sharing_last'), isTrue);
    ilk.dispose();
    await LocationService.stop();
    expect(konum.acikAkis, 0);

    agVar = false;
    SessionStore.testIcinSifirla();
    final app = yeni();
    await app.bootstrap();
    expect(app.status, AppStatus.offline);
    expect(konum.acikAkis, 1, reason: 'noktalar kuyrukta birikip bağlantı gelince gönderilir');
    app.dispose();
  });

  test('Paylaşım en son kapalıysa çevrimdışı açılış konum toplamaz', () async {
    await SharedPreferencesAsync().setBool('an_perm_intro_done', true);
    await SharedPreferencesAsync().setBool('an_sharing_last', false);
    agVar = false;
    final app = yeni();
    await app.bootstrap();
    expect(app.status, AppStatus.offline);
    expect(konum.acikAkis, 0);
    app.dispose();
  });

  test('Yeniden deneme açılış ekranına dönmez; aynı anda gelen denemeler tek istekte birleşir', () async {
    agVar = false;
    final app = yeni();
    await app.bootstrap();
    expect(app.status, AppStatus.offline);
    meIstegi = 0;
    final durumlar = <AppStatus>[];
    app.addListener(() => durumlar.add(app.status));
    await Future.wait([app.retryBootstrap(), app.retryBootstrap()]);
    expect(meIstegi, 1);
    expect(durumlar, isNot(contains(AppStatus.loading)), reason: 'ekran her 20 sn\'de açılış ekranına dönüp yanıp sönmesin');
    expect(app.status, AppStatus.offline);
    app.dispose();
  });
}
