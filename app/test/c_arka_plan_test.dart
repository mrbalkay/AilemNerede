// iOS başsız (arka plan) motoru: arayüz yokken izin sorulmaz, güncelleme denetlenmez, ön plan
// yoklaması yapılmaz; konum paylaşımı başlar. Arayüz motoru gelince ("arkaPlanKapat") bu motorun
// konum akışı ve zamanlayıcıları durur ama yerel önemli-konum izlemesi kapatılmaz.
import 'dart:async';
import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/services/location_service.dart';
import 'package:ailemnerede/services/push.dart';
import 'package:ailemnerede/services/uploader.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:ailemnerede/state/session_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'a_sahteler.dart';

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

class _SahtePush extends PushArka {
  var izinIstendi = 0;

  @override
  Future<void> izinIste() async => izinIstendi++;

  @override
  Future<String?> jeton() async => 'J';

  @override
  Future<void> jetonuSil() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _SahteKonum gps;
  late _SahtePush push;
  late List<String> yerel;
  late List<String> istekler;

  MockClient sunucu() => MockClient((r) async {
        final yol = r.url.path.replaceFirst('/api/v1', '');
        istekler.add(yol);
        Object govde = {};
        if (yol == '/me') {
          govde = {
            'user': {'id': 1, 'name': 'Ben', 'email': 'a@b.c'},
            'consents': {'push_abroad': true, 'trip_summary': true},
            'circles': [
              {'id': 1, 'name': 'Aile', 'role': 'admin', 'sharing_enabled': true},
            ],
          };
        } else if (yol == '/features') {
          govde = {'flags': {}, 'premium': {'active': false}};
        } else if (yol == '/circles/1') {
          govde = {
            'circle': {'id': 1, 'name': 'Aile', 'my_role': 'admin'},
            'members': [
              {'id': 1, 'name': 'Ben', 'is_me': true},
            ],
          };
        } else if (yol == '/circles/1/places') {
          govde = {'places': []};
        } else if (yol == '/circles/1/events') {
          govde = {'events': []};
        }
        return http.Response(jsonEncode(govde), 200, headers: {'content-type': 'application/json'});
      });

  setUp(() async {
    await ortakKurulum();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    SessionStore.testIcinSifirla();
    LocationService.testIcinSifirla();
    PushService.testIcinSifirla();
    SahteAnahtarlik({'an_token': 'T', 'an_user_id': '1', 'an_install_id': '0b8f7d6e-1111-4222-8333-944455556666'}).kur();
    await SharedPreferencesAsync().setBool('an_perm_intro_done', true);
    gps = _SahteKonum();
    GeolocatorPlatform.instance = gps;
    push = _SahtePush();
    PushService.arka = push;
    yerel = [];
    istekler = [];
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('ailemnerede/konum'), (c) async {
      yerel.add(c.method);
      return true;
    });
    m.setMockMethodCallHandler(const MethodChannel('dexterous.com/flutter/local_notifications'), (c) async => true);
    LocationUploader.testIcinSifirla(api: Api(client: sunucu()));
  });

  tearDown(() async {
    await LocationService.stop();
    LocationService.testIcinSifirla();
    PushService.testIcinSifirla();
    LocationUploader.testIcinSifirla();
    debugDefaultTargetPlatformOverride = null;
  });

  Future<AppState> ac({required bool arkaPlan}) async {
    late AppState app;
    http.runWithClient(() => app = AppState(arkaPlan: arkaPlan), sunucu);
    await app.bootstrap();
    await pumpEventQueue();
    return app;
  }

  test('Başsız motor: izin sorulmaz, güncelleme denetlenmez, arka planda sayılır, konum paylaşımı başlar', () async {
    final app = await ac(arkaPlan: true);
    expect(app.status, AppStatus.ready);
    expect(push.izinIstendi, 0, reason: 'ekran yokken bildirim izni penceresi açılmaz');
    expect(istekler, contains('/devices'), reason: 'push jetonu yine kaydedilir');
    expect(istekler, isNot(contains('/app/version')), reason: 'güncelleme barı yok: sorulmaz');
    expect(app.onPlanda, isFalse);
    app.setForeground(true);
    expect(app.onPlanda, isFalse, reason: 'başsız motor hiçbir zaman ön planda değildir');
    expect(gps.acikAkis, 1, reason: 'konum akışı başsız motorda da kurulur');
    expect(yerel, contains('arkaPlanIzlemeyiBaslat'));
    await app.arkaPlanKapat();
  });

  test('Arayüz uygulaması: push açılışında bildirim izni istenir', () async {
    final app = await ac(arkaPlan: false);
    expect(app.status, AppStatus.ready);
    expect(push.izinIstendi, 1);
    expect(istekler, contains('/app/version'));
    app.dispose();
  });

  test('arkaPlanKapat: konum akışı durur, yerel izleme kapatılmaz, akış yeniden açılmaz', () async {
    final app = await ac(arkaPlan: true);
    expect(gps.acikAkis, 1);
    yerel.clear();

    await app.arkaPlanKapat();
    expect(gps.acikAkis, 0, reason: 'iki Dart örneği aynı anda konum göndermesin');
    expect(yerel, isNot(contains('arkaPlanIzlemeyiDurdur')), reason: 'paylaşım açık: iOS uygulamayı yine yeniden başlatabilmeli');

    // Kapanırken süren açılış/eşitleme akışı yeniden açmaz
    await app.syncTracking();
    await LocationService.start();
    expect(gps.acikAkis, 0);
    expect(await LocationUploader.flush(), isFalse, reason: 'kapanan motor gönderim başlatmaz');
  });
}
