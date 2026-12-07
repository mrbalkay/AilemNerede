import 'dart:async';
import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/services/location_service.dart';
import 'package:ailemnerede/services/uploader.dart';
import 'package:ailemnerede/state/session_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'a_sahteler.dart';

class SahteKonum extends GeolocatorPlatform {
  LocationPermission izin = LocationPermission.always;
  Position? anlik;
  Position? sonBilinen;
  final akis = StreamController<Position>.broadcast();

  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async => izin;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) => akis.stream;
  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async {
    final p = anlik;
    if (p == null) throw TimeoutException('konum yok');
    return p;
  }

  @override
  Future<Position?> getLastKnownPosition({bool forceLocationManager = false}) async => sonBilinen;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const kanal = MethodChannel('ailemnerede/konum');
  late List<String> yerelCagrilar;
  late List<List<dynamic>> istekler;
  late SahteKonum gps;
  final t0 = DateTime.utc(2026, 12, 7, 10);

  setUp(() async {
    await ortakKurulum();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    SessionStore.testIcinSifirla();
    SahteAnahtarlik({'an_token': 'T'}).kur();
    yerelCagrilar = [];
    istekler = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(kanal, (c) async {
      yerelCagrilar.add(c.method);
      return true;
    });
    gps = SahteKonum();
    GeolocatorPlatform.instance = gps;
    LocationUploader.testIcinSifirla(
      api: Api(client: MockClient((r) async {
        istekler.add((jsonDecode(r.body) as Map)['points'] as List);
        return http.Response('{}', 200);
      })),
    );
  });
  tearDown(() async {
    await LocationService.stop();
    LocationUploader.testIcinSifirla();
    debugDefaultTargetPlatformOverride = null;
  });

  test('iOS: paylaşım başlayınca/durunca yerel önemli konum değişikliği izlemesi açılır/kapanır', () async {
    gps.anlik = konum(t0);
    await LocationService.start();
    expect(yerelCagrilar, ['arkaPlanIzlemeyiBaslat']);
    expect(await LocationService.isRunning, isTrue);
    await LocationService.stop();
    expect(yerelCagrilar, ['arkaPlanIzlemeyiBaslat', 'arkaPlanIzlemeyiDurdur']);
    expect(await LocationService.isRunning, isFalse);
  });

  test('iOS: izin yoksa akış kurulmaz ve yerel tarafa "Dart akışı açık" denmez', () async {
    gps.izin = LocationPermission.denied;
    await LocationService.start();
    expect(await LocationService.isRunning, isFalse);
    expect(yerelCagrilar, isNot(contains('arkaPlanIzlemeyiBaslat')));
  });

  test('Android: yerel iOS kanalı çağrılmaz', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flutter_foreground_task/methods'),
      (c) async => c.method == 'isRunningService' ? false : null,
    );
    await LocationService.stop();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(yerelCagrilar, isEmpty);
  });

  test('nabız: taze konum alınamazsa zaten gönderilmiş eski konum yeniden yüklenmez', () async {
    gps.anlik = konum(t0);
    await LocationService.sendNow();
    expect(istekler, hasLength(1));

    gps
      ..anlik = null // iç mekân, taze konum yok
      ..sonBilinen = konum(t0);
    final p = await LocationService.sendNow();
    expect(p, isNotNull, reason: 'SOS vb. için son konum yine döner');
    expect(istekler, hasLength(1), reason: 'aynı eski nokta yeni gibi gönderilmedi');
    expect(await LocationUploader.pendingCount(), 0);
  });

  test('nabız: taze konum yoksa ama önbellekteki konum daha yeniyse gönderilir', () async {
    gps.anlik = konum(t0);
    await LocationService.sendNow();
    gps
      ..anlik = null
      ..sonBilinen = konum(t0.add(const Duration(minutes: 3)));
    await LocationService.sendNow();
    expect(istekler, hasLength(2));
  });
}
