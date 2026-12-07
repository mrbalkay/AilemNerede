import 'dart:async';

import 'package:ailemnerede/state/session_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'a_sahteler.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SahteAnahtarlik kc;

  setUp(() async {
    await ortakKurulum();
    SessionStore.testIcinSifirla();
    kc = SahteAnahtarlik({'an_token': 'T', 'an_user_id': '7', 'an_install_id': '0b8f7d6e-1111-4222-8333-944455556666'})..kur();
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('öğe yoksa null, okunamazsa SessionStoreUnavailable (çıkış sayılmaz)', () async {
    kc.depo.remove('an_token');
    expect(await SessionStore.token(), isNull);
    kc.kilitli = true;
    await expectLater(SessionStore.token(), throwsA(isA<SessionStoreUnavailable>()));
    await expectLater(SessionStore.userId(), throwsA(isA<SessionStoreUnavailable>()));
  });

  test('önbellekteki jeton kilitliyken de döner; freshToken hatası önbelleği silmez', () async {
    expect(await SessionStore.token(), 'T');
    kc.kilitli = true;
    final once = kc.okumalar;
    expect(await SessionStore.token(), 'T');
    expect(kc.okumalar, once, reason: 'ana isolate anahtarlığa gitmez');
    await expectLater(SessionStore.freshToken(), throwsA(isA<SessionStoreUnavailable>()));
    expect(await SessionStore.token(), 'T', reason: 'okuma hatası önbelleği silmemeli');
    kc.kilitli = false;
    kc.depo.remove('an_token');
    expect(await SessionStore.freshToken(), isNull, reason: 'gerçekten silinmişse (çıkış) null');
    expect(await SessionStore.token(), isNull);
  });

  test('installId okunamazsa yeni kimlik üretilmez', () async {
    kc.kilitli = true;
    await expectLater(SessionStore.installId(), throwsA(isA<SessionStoreUnavailable>()));
    expect(kc.yontem('write'), isEmpty);
    kc.kilitli = false;
    expect(await SessionStore.installId(), '0b8f7d6e-1111-4222-8333-944455556666');
  });

  test('iOS: tüm okuma/yazmalar first_unlock_this_device erişilebilirliğiyle', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await SessionStore.token();
    await SessionStore.save('YENI', 9);
    final cagrilar = [...kc.yontem('read'), ...kc.yontem('write')];
    expect(cagrilar, isNotEmpty);
    for (final c in cagrilar) {
      final options = (c.arguments as Map)['options'] as Map;
      expect(options['accessibility'], 'first_unlock_this_device', reason: '${c.method} ${c.arguments}');
    }
  });

  test('eklenti yoksa (MissingPluginException) null', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SahteAnahtarlik.kanal, null);
    expect(await SessionStore.token(), isNull, reason: 'eklenti yok: saklanmış öğe de yok');
  });

  test('çıkıştan önce başlayan okuma eski jetonu önbelleğe geri koymaz', () async {
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final bekle = Completer<void>();
    m.setMockMethodCallHandler(SahteAnahtarlik.kanal, (c) async {
      if (c.method == 'read') {
        await bekle.future;
        return 'ESKI';
      }
      return null;
    });
    final okuma = SessionStore.token();
    await SessionStore.clear();
    bekle.complete();
    expect(await okuma, isNull, reason: 'çıkış okuma sürerken yapıldı');
    m.setMockMethodCallHandler(SahteAnahtarlik.kanal, (c) async => null);
    expect(await SessionStore.token(), isNull);
  });

  group('migrateAccessibility', () {
    test('iOS: korumalı veri yokken (kilitli) hiçbir şeyi okumaz/yazmaz, işaretlemez', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      kc.korumaliVeri = false;
      await SessionStore.migrateAccessibility();
      expect(kc.yontem('read'), isEmpty);
      expect(kc.yontem('write'), isEmpty);
      kc.korumaliVeri = true;
      await SessionStore.migrateAccessibility();
      expect(kc.yontem('write'), hasLength(3));
    });

    test('iOS: yazma öğeyi silip ekleyemezse bellekteki değer bir kez daha yazılır', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      kc.eklemeHatasi['an_token'] = 2;
      await SessionStore.migrateAccessibility();
      expect(kc.depo['an_token'], 'T', reason: 'oturum sonraki açılışta da sürmeli');
      expect(kc.yontem('write').where((c) => (c.arguments as Map)['key'] == 'an_token'), hasLength(3));
      // Doğrulanamadı: işaretlenmez, sonraki açılışta yeniden denenir
      final once = kc.yontem('write').length;
      await SessionStore.migrateAccessibility();
      expect(kc.yontem('write').length, greaterThan(once));
    });

    test('iOS: mevcut öğeleri yeni erişilebilirlikle yeniden yazar, bir kez', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await SessionStore.migrateAccessibility();
      final yazilan = kc.yontem('write').map((c) => (c.arguments as Map)['key']).toList();
      expect(yazilan, unorderedEquals(['an_token', 'an_user_id', 'an_install_id']));
      for (final c in kc.yontem('write')) {
        expect(((c.arguments as Map)['options'] as Map)['accessibility'], 'first_unlock_this_device');
      }
      expect(kc.depo['an_token'], 'T');
      expect(kc.depo['an_user_id'], '7');
      // İkinci çağrı: işaretli, dokunmaz
      final once = kc.cagrilar.length;
      await SessionStore.migrateAccessibility();
      expect(kc.cagrilar.length, once);
    });

    test('iOS: olmayan öğe yazılmaz', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      kc.depo.remove('an_install_id');
      await SessionStore.migrateAccessibility();
      expect(kc.yontem('write').map((c) => (c.arguments as Map)['key']), isNot(contains('an_install_id')));
      expect(kc.depo.containsKey('an_install_id'), isFalse);
    });

    test('iOS: telefon kilitliyse hata fırlatmaz, sonraki çağrıda yeniden dener', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      kc.kilitli = true;
      await SessionStore.migrateAccessibility();
      expect(kc.yontem('write'), isEmpty);
      kc.kilitli = false;
      await SessionStore.migrateAccessibility();
      expect(kc.yontem('write'), hasLength(3));
    });

    test('Android: hiçbir şey yapmaz', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await SessionStore.migrateAccessibility();
      expect(kc.cagrilar, isEmpty);
    });
  });
}
