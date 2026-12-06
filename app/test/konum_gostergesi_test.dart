import 'dart:async';

import 'package:ailemnerede/services/location_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

/// iOS konum akışını kaydeden sahte platform
class _SahteKonum extends GeolocatorPlatform {
  LocationPermission izin = LocationPermission.always;
  final ayarlar = <AppleSettings>[];
  var acikAkis = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async => izin;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    ayarlar.add(locationSettings! as AppleSettings);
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
  late _SahteKonum sahte;

  setUp(() {
    sahte = _SahteKonum();
    GeolocatorPlatform.instance = sahte;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  });

  tearDown(() async {
    await LocationService.stop();
    debugDefaultTargetPlatformOverride = null;
  });

  test('"Her zaman" izninde arka plan göstergesi istenmez', () async {
    sahte.izin = LocationPermission.always;
    await LocationService.start();
    expect(sahte.ayarlar, hasLength(1));
    final a = sahte.ayarlar.single;
    expect(a.showBackgroundLocationIndicator, isFalse);
    expect(a.allowBackgroundLocationUpdates, isTrue);
    expect(a.pauseLocationUpdatesAutomatically, isFalse);
    expect(a.accuracy, LocationAccuracy.high);
  });

  test('"Uygulamayı Kullanırken" izninde gösterge açık kalır (iOS zaten gösterir)', () async {
    sahte.izin = LocationPermission.whileInUse;
    await LocationService.start();
    expect(sahte.ayarlar.single.showBackgroundLocationIndicator, isTrue);
  });

  test('İzin değişmediyse ikinci başlatma akışı yenilemez', () async {
    await LocationService.start();
    await LocationService.start();
    expect(sahte.ayarlar, hasLength(1));
    expect(sahte.acikAkis, 1);
  });

  test('İzin "Her zaman"a yükselince akış göstergesiz yeniden kurulur', () async {
    sahte.izin = LocationPermission.whileInUse;
    await LocationService.start();
    sahte.izin = LocationPermission.always;
    await LocationService.start();
    expect(sahte.ayarlar.map((a) => a.showBackgroundLocationIndicator), [true, false]);
    expect(sahte.acikAkis, 1, reason: 'eski akış kapanmalı, yalnızca yenisi açık kalmalı');
  });

  test('Aynı anda gelen başlatmalar tek akış açar', () async {
    sahte.izin = LocationPermission.whileInUse;
    await LocationService.start();
    sahte.izin = LocationPermission.always;
    await Future.wait([LocationService.start(), LocationService.start(), LocationService.start()]);
    expect(sahte.acikAkis, 1);
    expect(sahte.ayarlar.last.showBackgroundLocationIndicator, isFalse);
  });

  test('Durdurunca akış kapanır', () async {
    await LocationService.start();
    await LocationService.stop();
    expect(sahte.acikAkis, 0);
    expect(await LocationService.isRunning, isFalse);
  });
}
