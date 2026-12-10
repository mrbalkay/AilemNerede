// Küçük güncelleme rızası (ota_abroad): uygulama yalnızca giriş yapılmışken ve kişi ayrıca açık rıza
// verdiyse Shorebird'e (ABD) sorar. Rıza varsayılan kapalıdır, kayıt için gerekmez; kayıtta ve
// Ben > Hesap ayarları'nda sorulur, geri alınabilir.
import 'dart:convert';
import 'dart:io';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/screens/auth_screens.dart';
import 'package:ailemnerede/screens/hesap_ekrani.dart';
import 'package:ailemnerede/screens/ota_rizasi_sorusu.dart';
import 'package:ailemnerede/services/location_service.dart';
import 'package:ailemnerede/services/ota_guncelleme.dart';
import 'package:ailemnerede/services/push.dart';
import 'package:ailemnerede/services/uploader.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:ailemnerede/state/session_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'a_sahteler.dart';

const _otaTr = 'Küçük güncellemeleri otomatik al';
const _otaEn = 'Get small updates automatically';

void main() {
  late bool otaRizasi;
  late List<Map<String, dynamic>> rizaGuncellemeleri;

  MockClient sunucu() => MockClient((r) async {
        final yol = r.url.path.replaceFirst('/api/v1', '');
        Object govde = {};
        if (yol == '/me' && r.method == 'GET') {
          govde = {
            'user': {'id': 1, 'name': 'Ben', 'email': 'a@b.c'},
            'consents': {'push_abroad': false, 'ota_abroad': otaRizasi, 'trip_summary': true},
            'circles': [
              {'id': 1, 'name': 'Aile', 'role': 'admin', 'sharing_enabled': true},
            ],
          };
        } else if (yol == '/me/consents' && r.method == 'PUT') {
          final b = jsonDecode(r.body) as Map<String, dynamic>;
          rizaGuncellemeleri.add(b);
          if (b['ota_abroad'] is bool) otaRizasi = b['ota_abroad'] as bool;
          govde = {
            'consents': {'push_abroad': false, 'ota_abroad': otaRizasi, 'trip_summary': true},
          };
        } else if (yol == '/auth/register' && r.method == 'POST') {
          govde = {
            'token': 'T2',
            'user': {'id': 1, 'name': 'Ben', 'email': 'a@b.c'},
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
        return http.Response(jsonEncode(govde), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      });

  setUp(() async {
    await ortakKurulum();
    FlutterSecureStorage.setMockInitialValues({'an_token': 'T', 'an_user_id': '1', 'an_install_id': '0b8f7d6e-1111-4222-8333-944455556666'});
    SessionStore.testIcinSifirla();
    PushService.testIcinSifirla();
    otaRizasi = false;
    rizaGuncellemeleri = [];
    FlutterLocalNotificationsPlatform.instance = IOSFlutterLocalNotificationsPlugin();
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('dexterous.com/flutter/local_notifications'), (c) async {
      if (c.method == 'getNotificationChannels' || c.method == 'getActiveNotifications') return null;
      return true;
    });
    m.setMockMethodCallHandler(const MethodChannel('ailemnerede/konum'), (c) async => null);
  });
  tearDown(() {
    Dil.testIcin('tr');
    PushService.testIcinSifirla();
    LocationService.testIcinSifirla();
    LocationUploader.testIcinSifirla();
  });

  group('kayıt gövdesi', () {
    Map<String, dynamic> rizalar({required bool ota}) => AppState.kayitGovdesi(
          name: 'Ada',
          email: 'ada@example.com',
          password: '12345678',
          minor: false,
          guardian: false,
          pushAbroad: false,
          otaAbroad: ota,
          tripSummary: false,
        )['consents'] as Map<String, dynamic>;

    test('güncelleme rızası verilmezse açıkça "hayır" gönderilir', () {
      expect(rizalar(ota: false)['ota_abroad'], isFalse);
    });

    test('güncelleme rızası verilirse gönderilir', () {
      expect(rizalar(ota: true)['ota_abroad'], isTrue);
    });
  });

  group('Shorebird\'e sorulabilir mi', () {
    test('yalnızca giriş yapılmış ve rıza verilmişse', () {
      final app = AppState();
      for (final s in AppStatus.values) {
        app
          ..status = s
          ..otaAbroadConsent = true;
        expect(app.otaSorulabilir, s == AppStatus.ready || s == AppStatus.needsCircle, reason: '$s');
        app.otaAbroadConsent = false;
        expect(app.otaSorulabilir, isFalse, reason: '$s, rıza yok');
      }
    });
  });

  group('oturum', () {
    Future<AppState> ac(WidgetTester t) async {
      late AppState app;
      http.runWithClient(() => app = AppState(), sunucu);
      await app.bootstrap();
      await t.pump();
      expect(app.status, AppStatus.ready);
      return app;
    }

    AppState girisli() => AppState(istemci: Api(client: sunucu()))
      ..user = User(id: 1, name: 'Ben', email: 'a@b.c', avatarColor: '#0E7C7B', ageGroup: 'adult')
      ..status = AppStatus.ready;

    tearDown(() => debugDefaultTargetPlatformOverride = null);

    testWidgets('açılışta rıza sunucuda yoksa sorulmaz', (t) async {
      final app = await ac(t);
      expect(app.otaAbroadConsent, isFalse);
      expect(app.otaSorulabilir, isFalse);
      app.dispose();
    });

    testWidgets('telefonda kayıt olunca ana ekranda yeniden sorulmaz (kayıt ekranında soruldu)', (t) async {
      late AppState app;
      http.runWithClient(() => app = AppState(), sunucu);
      expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse);
      await app.register(
          name: 'Ben',
          email: 'a@b.c',
          password: '12345678',
          minor: false,
          guardian: false,
          pushAbroad: false,
          otaAbroad: false,
          tripSummary: true);
      await t.pump();
      expect(app.status, AppStatus.ready);
      expect(await OtaRizaSorusuKaydi.soruldu(1), isTrue);
      app.dispose();
    });

    testWidgets('kayıt ekranı push rızasını sorduysa (push kurulabilir) ana ekrandaki push sorusu da sorulmaz', (t) async {
      PushService.arka = _BosPush();
      late AppState app;
      http.runWithClient(() => app = AppState(), sunucu);
      expect(await PushRizaSorusuKaydi.soruldu(1), isFalse);
      // Kişi kutuyu boş bıraktı: aynı rıza ana ekranda hemen yeniden istenmez
      await app.register(
          name: 'Ben',
          email: 'a@b.c',
          password: '12345678',
          minor: false,
          guardian: false,
          pushAbroad: false,
          otaAbroad: false,
          tripSummary: true);
      await t.pump();
      expect(app.status, AppStatus.ready);
      expect(await PushRizaSorusuKaydi.soruldu(1), isTrue);
      app.dispose();
    });

    testWidgets('push bu cihazda kurulamıyorsa kayıt ekranı sormadı: push sorusu işaretlenmez', (t) async {
      late AppState app;
      http.runWithClient(() => app = AppState(), sunucu);
      await app.register(
          name: 'Ben',
          email: 'a@b.c',
          password: '12345678',
          minor: false,
          guardian: false,
          pushAbroad: false,
          otaAbroad: false,
          tripSummary: true);
      await t.pump();
      expect(await PushRizaSorusuKaydi.soruldu(1), isFalse);
      app.dispose();
    });

    testWidgets('girişte sorulmuş sayılmaz: rızası olmayan eski hesaba ana ekranda bir kez sorulur', (t) async {
      final app = await ac(t);
      expect(app.user?.id, 1);
      expect(app.otaAbroadConsent, isFalse);
      expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse);
      // Girişten sonra ana ekrandaki soru gerçekten açılır
      await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
        value: app,
        child: const MaterialApp(home: OtaRizasiSorusu(etkin: true, child: Scaffold(body: Text('ana ekran')))),
      ));
      await t.pumpAndSettle();
      expect(find.text('$_otaTr?'), findsOneWidget);
      await t.tap(find.text('Hayır'));
      await t.pumpAndSettle();
      expect(await OtaRizaSorusuKaydi.soruldu(1), isTrue);
      expect(rizaGuncellemeleri, isEmpty);
      await t.pumpWidget(const SizedBox());
      app.dispose();
    });

    testWidgets('açılışta rıza sunucuda varsa sorulur', (t) async {
      otaRizasi = true;
      final app = await ac(t);
      expect(app.otaAbroadConsent, isTrue);
      expect(app.otaSorulabilir, isTrue);
      app.dispose();
    });

    test('çıkış yapınca sorulmaz; rıza aynı telefonda giriş yapan başka birine geçmez', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final app = girisli()..otaAbroadConsent = true;
      expect(app.otaSorulabilir, isTrue);
      await app.logout();
      await pumpEventQueue();
      expect(app.status, AppStatus.signedOut);
      expect(app.otaSorulabilir, isFalse);
      expect(app.otaAbroadConsent, isFalse);
    });

    test('rıza verilir ve geri alınır (sunucuya yazılır, dinleyenlere duyurulur)', () async {
      final app = girisli();
      var duyuru = 0;
      app.addListener(() => duyuru++);
      await app.setOtaConsent(true);
      expect(rizaGuncellemeleri.last, {'ota_abroad': true});
      expect(app.otaSorulabilir, isTrue);
      expect(duyuru, 1);

      await app.setOtaConsent(false);
      expect(rizaGuncellemeleri.last, {'ota_abroad': false});
      expect(app.otaAbroadConsent, isFalse);
      expect(app.otaSorulabilir, isFalse);
      expect(duyuru, 2);
    });

    test('sunucu rızayı kaydedemezse rıza değişmez', () async {
      final app = AppState(istemci: Api(client: MockClient((r) async => http.Response('{"error":{"code":"x","message":"y"}}', 500))))
        ..status = AppStatus.ready;
      await expectLater(app.setOtaConsent(true), throwsA(isA<ApiException>()));
      expect(app.otaSorulabilir, isFalse);
    });
  });

  group('kayıt ekranı', () {
    Future<void> kur(WidgetTester t) async {
      t.view.physicalSize = const Size(1200, 4000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(const MaterialApp(home: RegisterScreen()));
    }

    Finder kutu(String metin) => find.descendant(
          of: find.ancestor(of: find.textContaining(metin, findRichText: true), matching: find.byType(Row)).first,
          matching: find.byType(Checkbox),
        );

    testWidgets('isteğe bağlı güncelleme rızası açık metinle sorulur, varsayılan kapalı, kayıt için gerekmez', (t) async {
      await kur(t);
      expect(find.textContaining(_otaTr), findsOneWidget);
      expect(find.textContaining('Shorebird (ABD)'), findsOneWidget);
      expect(find.textContaining('ad, hesap, konum gitmez'), findsOneWidget);
      expect(find.textContaining('İstediğin an kapatabilirsin'), findsOneWidget);
      expect(t.widget<Checkbox>(kutu(_otaTr)).value, isFalse);

      await t.tap(kutu('KVKK aydınlatma metnini'));
      await t.tap(kutu('açık rıza veriyorum. Paylaşımı'));
      await t.tap(find.text('18 ve üstü'));
      await t.pump();
      final dugme = t.widget<FilledButton>(find.ancestor(of: find.text('Hesabı oluştur'), matching: find.byType(FilledButton)));
      expect(dugme.onPressed, isNotNull, reason: 'güncelleme rızası olmadan da kayıt olunur');

      await t.tap(kutu(_otaTr));
      await t.pump();
      expect(t.widget<Checkbox>(kutu(_otaTr)).value, isTrue);
    });

    testWidgets('İngilizcede güncelleme rızası', (t) async {
      Dil.testIcin('en');
      await kur(t);
      expect(find.textContaining(_otaEn), findsOneWidget);
      expect(find.textContaining('Shorebird service (United States)'), findsOneWidget);
    });
  });

  group('Hesap ayarları', () {
    Future<AppState> kur(WidgetTester t) async {
      t.view.physicalSize = const Size(1200, 6000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final app = AppState(istemci: Api(client: sunucu()))
        ..user = User(id: 1, name: 'Ayşe', email: 'a@b.c', avatarColor: '#0E7C7B', ageGroup: 'adult')
        ..status = AppStatus.ready;
      await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: app, child: const MaterialApp(home: HesapEkrani())));
      await t.pumpAndSettle();
      return app;
    }

    Finder anahtar() => find.ancestor(of: find.text(_otaTr), matching: find.byType(SwitchListTile));

    testWidgets('güncelleme rızası anahtarı açık metinle görünür ve açılıp kapatılır', (t) async {
      final app = await kur(t);
      expect(anahtar(), findsOneWidget);
      expect(find.textContaining('Shorebird (ABD)'), findsOneWidget);
      expect(t.widget<SwitchListTile>(anahtar()).value, isFalse);

      await t.tap(anahtar());
      await t.pumpAndSettle();
      expect(rizaGuncellemeleri.last, {'ota_abroad': true});
      expect(app.otaAbroadConsent, isTrue);
      expect(t.widget<SwitchListTile>(anahtar()).value, isTrue);

      await t.tap(anahtar());
      await t.pumpAndSettle();
      expect(rizaGuncellemeleri.last, {'ota_abroad': false});
      expect(app.otaSorulabilir, isFalse);
    });
  });

  test("shorebird.yaml varsa auto_update: false (motor rızasız Shorebird'e kendiliğinden sormaz)", () {
    final f = File('shorebird.yaml');
    if (!f.existsSync()) {
      markTestSkipped('shorebird.yaml henüz yok (Shorebird kurulumu iş akışı oluşturur)');
      return;
    }
    expect(RegExp(r'^auto_update:\s*false\s*$', multiLine: true).hasMatch(f.readAsStringSync()), isTrue);
  });
}

/// Push kurulabilir sayılsın diye (PushService.available) Firebase yerine geçen boş platform tarafı
class _BosPush extends PushArka {
  @override
  Future<void> izinIste() async {}

  @override
  Future<String?> jeton() async => null;

  @override
  Future<void> jetonuSil() async {}
}
