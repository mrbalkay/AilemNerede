import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/screens/hesap_ekrani.dart';
import 'package:ailemnerede/services/push.dart';
import 'package:ailemnerede/services/push_testi.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _ac(WidgetTester t, Widget w) => t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));

void main() {
  test('fotoğraf boyutu denetimi', () {
    expect(fotoBoyutHatasi(120000), isNull);
    expect(fotoBoyutHatasi(700000), isNull);
    expect(fotoBoyutHatasi(700001), contains('çok büyük'));
  });

  testWidgets('hesap ekranı açıkken oturum kapanırsa ekran kapanır', (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final app = AppState()..user = User(id: 1, name: 'Ayşe', email: 'a@b.c', avatarColor: '#0E7C7B', ageGroup: 'adult');
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HesapEkrani())),
            child: const Text('kök'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('kök'));
    await t.pumpAndSettle();
    expect(find.byType(HesapEkrani), findsOneWidget);
    app.user = null; // başka cihazda şifre değişti, hesap askıya alındı vb.
    app.notifyListeners();
    await t.pumpAndSettle();
    expect(find.byType(HesapEkrani), findsNothing);
    expect(find.text('kök'), findsOneWidget);
  });

  testWidgets('İngilizce seçiliyken şifre formu İngilizce', (t) async {
    Dil.testIcin('en');
    addTearDown(() => Dil.testIcin('tr'));
    await _ac(t, SifreFormu(kaydet: (m, y) async {}, bitti: () {}));
    expect(find.widgetWithText(TextField, 'Current password'), findsOneWidget);
    await t.tap(find.text('Change password'));
    await t.pumpAndSettle();
    expect(find.text('Enter your current password.'), findsOneWidget);
    expect(fotoBoyutHatasi(700001), contains('too large'));
  });

  group('şifre', () {
    late List<(String, String)> kayitlar;
    late int bitti;

    Future<void> ac(WidgetTester t) {
      kayitlar = [];
      bitti = 0;
      return _ac(t, SifreFormu(kaydet: (m, y) async => kayitlar.add((m, y)), bitti: () => bitti++));
    }

    Future<void> doldur(WidgetTester t, String mevcut, String yeni, String tekrar) async {
      await t.enterText(find.widgetWithText(TextField, 'Mevcut şifre'), mevcut);
      await t.enterText(find.widgetWithText(TextField, 'Yeni şifre'), yeni);
      await t.enterText(find.widgetWithText(TextField, 'Yeni şifre (tekrar)'), tekrar);
      await t.tap(find.text('Şifreyi değiştir'));
      await t.pumpAndSettle();
    }

    testWidgets('kısa şifre kaydetmez', (t) async {
      await ac(t);
      await doldur(t, 'eski-sifre', 'kisa', 'kisa');
      expect(find.text('Yeni şifre en az 8 karakter olmalı.'), findsOneWidget);
      expect(kayitlar, isEmpty);
    });

    testWidgets('şifreler aynı değilse kaydetmez', (t) async {
      await ac(t);
      await doldur(t, 'eski-sifre', 'yeni-sifre-1', 'yeni-sifre-2');
      expect(find.text('Şifreler aynı değil.'), findsOneWidget);
      expect(kayitlar, isEmpty);
    });

    testWidgets('mevcut şifre boşsa kaydetmez', (t) async {
      await ac(t);
      await doldur(t, '', 'yeni-sifre-1', 'yeni-sifre-1');
      expect(find.text('Mevcut şifreni yaz.'), findsOneWidget);
      expect(kayitlar, isEmpty);
    });

    testWidgets('geçerli şifre kaydeder', (t) async {
      await ac(t);
      await doldur(t, 'eski-sifre', 'yeni-sifre-1', 'yeni-sifre-1');
      expect(kayitlar, [('eski-sifre', 'yeni-sifre-1')]);
      expect(bitti, 1);
    });

    testWidgets('sunucu hatası gösterilir, akış bitmez', (t) async {
      await _ac(t, SifreFormu(kaydet: (m, y) async => throw ApiException(400, 'invalid_credentials', 'Mevcut şifre hatalı.'), bitti: () => fail('bitmemeli')));
      await doldur(t, 'yanlis', 'yeni-sifre-1', 'yeni-sifre-1');
      expect(find.text('Mevcut şifre hatalı.'), findsOneWidget);
    });
  });

  group('e-posta', () {
    late List<(String, String)> istekler;
    late List<String> kodlar;
    late int bitti;

    Future<void> ac(WidgetTester t) {
      istekler = [];
      kodlar = [];
      bitti = 0;
      return _ac(
        t,
        EpostaDegistirAkisi(
          kodIste: (e, s) async => istekler.add((e, s)),
          dogrula: (k) async => kodlar.add(k),
          bitti: () => bitti++,
        ),
      );
    }

    Future<void> kodGonder(WidgetTester t) async {
      await t.enterText(find.widgetWithText(TextField, 'Yeni e-posta adresi'), 'yeni@ornek.com');
      await t.enterText(find.widgetWithText(TextField, 'Mevcut şifre'), 'gizli-sifre');
      await t.tap(find.text('Kod gönder'));
      await t.pumpAndSettle();
    }

    testWidgets('e-posta akışı kod adımına geçer', (t) async {
      await ac(t);
      await kodGonder(t);
      expect(istekler, [('yeni@ornek.com', 'gizli-sifre')]);
      expect(find.textContaining('yeni@ornek.com adresine 6 haneli bir kod gönderdik'), findsOneWidget);
      expect(find.textContaining('15 dakika'), findsOneWidget);
    });

    testWidgets('geçersiz adres kod istemez', (t) async {
      await ac(t);
      await t.enterText(find.widgetWithText(TextField, 'Yeni e-posta adresi'), 'adres-degil');
      await t.enterText(find.widgetWithText(TextField, 'Mevcut şifre'), 'gizli-sifre');
      await t.tap(find.text('Kod gönder'));
      await t.pumpAndSettle();
      expect(find.text('Geçerli bir e-posta adresi yaz.'), findsOneWidget);
      expect(istekler, isEmpty);
    });

    testWidgets('kod altı hane değilse doğrulamaz', (t) async {
      await ac(t);
      await kodGonder(t);
      await t.enterText(find.widgetWithText(TextField, 'Doğrulama kodu'), '123');
      await t.tap(find.text('Doğrula'));
      await t.pumpAndSettle();
      expect(find.text('Kod 6 haneli olmalı.'), findsOneWidget);
      expect(kodlar, isEmpty);
    });

    testWidgets('doğru kod akışı bitirir', (t) async {
      await ac(t);
      await kodGonder(t);
      await t.enterText(find.widgetWithText(TextField, 'Doğrulama kodu'), '123456');
      await t.tap(find.text('Doğrula'));
      await t.pumpAndSettle();
      expect(kodlar, ['123456']);
      expect(bitti, 1);
    });

    testWidgets('kod yeniden gönderilir', (t) async {
      await ac(t);
      await kodGonder(t);
      await t.tap(find.text('Kodu yeniden gönder'));
      await t.pumpAndSettle();
      expect(istekler, hasLength(2));
    });
  });

  group('test bildirimi', () {
    PushTestSonucu sonuc(Map<String, dynamic> j) => PushTestSonucu.fromJson(j);

    test('yanıt çözülür (jeton yok, platform ve sürüm var)', () {
      final s = sonuc({
        'fcm_enabled': true,
        'consent': true,
        'devices': 2,
        'with_token': 1,
        'results': [
          {'platform': 'ios', 'app_version': '1.2.5', 'ok': false, 'status': 401, 'error': 'THIRD_PARTY_AUTH_ERROR'},
        ],
      });
      expect(s.fcmAcik, isTrue);
      expect(s.cihaz, 2);
      expect(s.jetonlu, 1);
      expect(s.basarili, isFalse);
      expect(s.buCihazJetonlu, isNull, reason: 'eski sunucu alanı göndermez');
      expect(s.kayitsiz, 1);
      expect(pushTestCihazAdi(s.sonuclar.single), 'iPhone (iOS) · 1.2.5');
      expect(pushTestCihazAdi(const PushTestCihazi(platform: 'android', ok: true, durum: 200)), 'Android');
      expect(pushTestCihazAdi(const PushTestCihazi(platform: 'ios', surum: '1.2.5', buCihaz: true, ok: true, durum: 200)),
          'iPhone (iOS) · 1.2.5 · bu telefon');
    });

    test('özet: jetonlu cihaz yok, gönderildi, FCM kapalı', () {
      expect(pushTestOzeti(sonuc({'fcm_enabled': true, 'consent': true, 'devices': 1, 'with_token': 0, 'results': []})),
          'Bu telefon bildirim kaydını tamamlamadı; uygulamayı kapatıp aç, bildirim iznini kontrol et.');
      expect(
          pushTestOzeti(sonuc({
            'fcm_enabled': true,
            'consent': true,
            'devices': 1,
            'with_token': 1,
            'results': [
              {'platform': 'ios', 'ok': true, 'status': 200},
            ],
          })),
          allOf(startsWith('Gönderildi, birkaç saniye içinde gelmeli'), isNot(contains('kapatıp yeniden deneyebilirsin'))));
      final kapali = pushTestOzeti(sonuc({'fcm_enabled': false, 'consent': true, 'devices': 1, 'with_token': 1, 'results': []}));
      expect(kapali, contains('sunucu ayarı'));
      expect(kapali, isNot(contains('yönetici')), reason: 'çember yöneticisiyle karışmasın');
      expect(pushTestOzeti(sonuc({'fcm_enabled': true, 'consent': false, 'devices': 1, 'with_token': 0, 'results': []})),
          contains('rızası sunucuda kapalı'));
    });

    test('özet önce bu telefona bakar: başka cihazın başarısı bu telefonun sorununu örtmez', () {
      const ios = {'platform': 'ios', 'app_version': '1.2.5', 'current': true, 'ok': false, 'status': 401, 'error': 'THIRD_PARTY_AUTH_ERROR'};
      const android = {'platform': 'android', 'app_version': '1.2.4', 'ok': true, 'status': 200};
      // Bu telefonun jetonu yok, eski Android'e gitti: "Gönderildi" denmez
      final jetonsuz = sonuc({
        'fcm_enabled': true,
        'consent': true,
        'devices': 2,
        'with_token': 1,
        'current_has_token': false,
        'results': [android],
      });
      expect(jetonsuz.basarili, isFalse);
      expect(pushTestOzeti(jetonsuz), startsWith('Bu telefon bildirim kaydını tamamlamadı'));
      expect(pushTestOzeti(jetonsuz), contains('yalnızca diğer cihazlarına'));
      expect(pushTestKayitsizNotu(jetonsuz), 'Hesabındaki 1 cihazın bildirim kaydı yok; ona gönderilemedi.');
      // Bu telefon reddedildi, Android'e gitti
      final reddedildi = sonuc({
        'fcm_enabled': true,
        'consent': true,
        'devices': 2,
        'with_token': 2,
        'current_has_token': true,
        'results': [ios, android],
      });
      expect(reddedildi.basarili, isFalse);
      expect(reddedildi.buCihaz?.platform, 'ios');
      expect(pushTestOzeti(reddedildi), startsWith('Bu telefona gönderilemedi: Apple bildirim anahtarı'));
      expect(pushTestKayitsizNotu(reddedildi), isNull);
      // Sunucu bu telefonu belirtmedi (eski sunucu): kısmi başarı ayrı metin
      final kismi = sonuc({
        'fcm_enabled': true,
        'consent': true,
        'devices': 3,
        'with_token': 2,
        'results': [
          {...ios, 'current': null},
          android,
        ],
      });
      expect(kismi.basarili, isFalse);
      expect(pushTestOzeti(kismi), startsWith('Bazı cihazlara gönderildi, bazılarına gönderilemedi'));
      expect(pushTestKayitsizNotu(kismi), 'Hesabındaki 1 cihazın bildirim kaydı yok; ona gönderilemedi.');
      // Bu telefon tamam
      final tamam = sonuc({
        'fcm_enabled': true,
        'consent': true,
        'devices': 2,
        'with_token': 2,
        'current_has_token': true,
        'results': [
          {...ios, 'ok': true, 'status': 200, 'error': null},
          {...android, 'ok': false, 'status': 0, 'error': 'NETWORK'},
        ],
      });
      expect(tamam.basarili, isTrue);
      expect(pushTestOzeti(tamam), startsWith('Gönderildi'));
      // Bu telefonun jetonu sunucuda silindi: yeniden kayıt gerekir
      expect(
          sonuc({
            'fcm_enabled': true,
            'consent': true,
            'devices': 1,
            'with_token': 1,
            'current_has_token': true,
            'results': [
              {...ios, 'status': 404, 'error': 'UNREGISTERED'},
            ],
          }).buCihazJetonuSilindi,
          isTrue);
      expect(reddedildi.buCihazJetonuSilindi, isFalse);
    });

    test('cihaz hata kodları anlaşılır metne çevrilir (TR ve EN), hitap "sen"', () {
      String metin(String? hata, {int durum = 400}) => pushTestCihazMetni(PushTestCihazi(platform: 'ios', ok: false, durum: durum, hata: hata));
      expect(metin('THIRD_PARTY_AUTH_ERROR'), startsWith("Apple bildirim anahtarı Firebase'de reddedildi. Uygulamanın sunucu ayarı"));
      expect(metin('UNREGISTERED'), 'Bu cihazın bildirim kaydı geçersizdi ve silindi; uygulamayı kapatıp aç.');
      expect(metin('SENDER_ID_MISMATCH'), contains('başka bir Firebase projesine'));
      expect(metin('INVALID_ARGUMENT'), 'Bildirim kaydı geçersiz; uygulamayı kapatıp aç.');
      expect(metin('NETWORK', durum: 0), contains('ulaşamadı'));
      expect(metin('SERVER_CONFIG'), contains('hizmet hesabı'));
      expect(metin('AUTH_TOKEN', durum: 0), startsWith('Sunucu Firebase erişim izni alamadı'));
      expect(metin('SKIPPED', durum: 0), contains('Süre yetmediği'));
      expect(metin('BILINMEYEN'), 'Gönderilemedi (BILINMEYEN)');
      expect(pushTestCihazMetni(const PushTestCihazi(platform: 'ios', ok: true, durum: 200)), 'Gönderildi');
      for (final h in ['THIRD_PARTY_AUTH_ERROR', 'UNREGISTERED', 'SENDER_ID_MISMATCH', 'INVALID_ARGUMENT', 'SERVER_CONFIG', 'AUTH_TOKEN']) {
        expect(metin(h), isNot(contains('yönetici')), reason: h);
        expect(metin(h), allOf(isNot(contains('açın')), isNot(contains('edin'))), reason: 'hitap "sen": $h');
      }
      Dil.testIcin('en');
      addTearDown(() => Dil.testIcin('tr'));
      expect(metin('THIRD_PARTY_AUTH_ERROR'), startsWith('The Apple notification key was rejected in Firebase. A server setting of the app'));
      expect(pushTestCihazAdi(const PushTestCihazi(platform: 'ios', buCihaz: true, ok: true, durum: 200)), 'iPhone (iOS) · this phone');
      expect(pushTestOzeti(sonuc({'fcm_enabled': true, 'consent': true, 'devices': 1, 'with_token': 0, 'results': []})),
          startsWith("This phone hasn't finished registering"));
    });

    group('Hesap ekranında', () {
      late List<http.Request> istekler;

      AppState uygulama({required bool riza}) {
        FlutterSecureStorage.setMockInitialValues({});
        SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
        return AppState(
          istemci: Api(
            client: MockClient((r) async {
              istekler.add(r);
              return http.Response(
                jsonEncode({
                  'fcm_enabled': true,
                  'consent': true,
                  'devices': 3,
                  'with_token': 2,
                  'current_has_token': true,
                  'results': [
                    {'platform': 'ios', 'app_version': '1.2.5', 'current': true, 'ok': true, 'status': 200, 'error': null},
                    {'platform': 'android', 'app_version': '1.2.4', 'current': false, 'ok': false, 'status': 404, 'error': 'UNREGISTERED'},
                  ],
                }),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }),
          ),
        )
          ..user = User(id: 1, name: 'Ayşe', email: 'a@b.c', avatarColor: '#0E7C7B', ageGroup: 'adult')
          ..pushAbroadConsent = riza;
      }

      Future<void> ac(WidgetTester t, AppState app) async {
        t.view.physicalSize = const Size(900, 4200);
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.reset);
        await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: app, child: const MaterialApp(home: HesapEkrani())));
        await t.pumpAndSettle();
      }

      setUp(() {
        istekler = [];
        PushService.arka = _SahtePush();
      });
      tearDown(PushService.testIcinSifirla);

      testWidgets('rıza kapalıyken düğme yok', (t) async {
        await ac(t, uygulama(riza: false));
        expect(find.text('Uygulama kapalıyken de bildirim al'), findsOneWidget);
        expect(find.text('Test bildirimi gönder'), findsNothing);
      });

      testWidgets('rıza açıkken düğme deneme ister, sonucu cihaz başına gösterir', (t) async {
        await ac(t, uygulama(riza: true));
        await t.tap(find.text('Test bildirimi gönder'));
        await t.pumpAndSettle();
        expect(istekler.single.method, 'POST');
        expect(istekler.single.url.path, endsWith('/me/push-test'));
        expect(find.text('Test bildirimi'), findsOneWidget);
        expect(find.textContaining('Gönderildi, birkaç saniye içinde gelmeli'), findsOneWidget);
        expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
        expect(find.text('Hesabındaki 1 cihazın bildirim kaydı yok; ona gönderilemedi.'), findsOneWidget);
        expect(find.text('iPhone (iOS) · 1.2.5 · bu telefon'), findsOneWidget);
        expect(find.text('Android · 1.2.4'), findsOneWidget);
        expect(find.text('Gönderildi'), findsOneWidget);
        expect(find.textContaining('geçersizdi ve silindi'), findsOneWidget);
        await t.tap(find.text('Tamam'));
        await t.pumpAndSettle();
        expect(find.text('Test bildirimi'), findsNothing);
      });
    });
  });
}

class _SahtePush extends PushArka {
  @override
  Future<void> izinIste() async {}

  @override
  Future<String?> jeton() async => 'J';

  @override
  Future<void> jetonuSil() async {}
}
