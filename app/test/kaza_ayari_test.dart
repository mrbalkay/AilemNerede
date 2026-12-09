// Kaza algılamanın uygulama tarafı: kullanılabilirlik (bayrak + Gold/beta), ayrı sürümlü rıza,
// cihazdaki ayar, "Aslında iyiyim", ayar ekranı, Ben satırı ve Gold kartı.
import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/screens/kaza_algilama_ekrani.dart';
import 'package:ailemnerede/services/kaza_algilama.dart';
import 'package:ailemnerede/services/kaza_dedektoru.dart';
import 'package:ailemnerede/services/kaza_geri_sayim.dart';
import 'package:ailemnerede/services/kaza_yonlendirme.dart';
import 'package:flutter/foundation.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  late List<http.Request> istekler;
  late Map<String, dynamic> ozellikler;

  AppState kur() => AppState(
        istemci: Api(client: MockClient((r) async {
          istekler.add(r);
          if (r.url.path.endsWith('/features')) return http.Response(jsonEncode(ozellikler), 200);
          if (r.url.path.endsWith('/me/consents')) {
            final b = jsonDecode(r.body) as Map<String, dynamic>;
            return http.Response(jsonEncode({'consents': {'crash_detection': b['crash_detection']}}), 200);
          }
          return http.Response('{"ok": true}', 200);
        })),
      );

  setUp(() {
    istekler = [];
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    ozellikler = {
      'flags': {'crash_detection': true},
      'crash_detection': {'eligible': true, 'active': false, 'beta': true, 'consent': null, 'consent_version': '2026-12-v1'},
    };
  });

  group('kullanılabilirlik', () {
    test('bayrak ve erişim (Gold ya da beta) birlikte gerekir', () async {
      final app = kur();
      await app.bayraklariYenile();
      expect(app.kazaAlgilamaKullanilabilir, isTrue);

      ozellikler = {'flags': {'crash_detection': false}, 'crash_detection': {'eligible': true}};
      await app.bayraklariYenile();
      expect(app.kazaAlgilamaKullanilabilir, isFalse, reason: 'bayrak kapalıyken dedektör hiç kaydolmaz');

      ozellikler = {'flags': {'crash_detection': true}, 'crash_detection': {'eligible': false}};
      await app.bayraklariYenile();
      expect(app.kazaAlgilamaKullanilabilir, isFalse, reason: 'Pro ya da paketsiz');

      ozellikler = {'flags': {'crash_detection': true}};
      await app.bayraklariYenile();
      expect(app.kazaAlgilamaKullanilabilir, isFalse, reason: 'eski sunucu');
    });

    test('cihazdaki ayar yalnızca kullanılabilir ve rıza verilmişse açık', () async {
      final app = kur();
      await app.bayraklariYenile();
      expect(await KazaAyari.oku(), isFalse, reason: 'rıza yok');
      await app.setKazaRizasi(true);
      expect(app.kazaAlgilamaEtkin, isTrue);
      expect(await KazaAyari.oku(), isTrue);
      ozellikler = {'flags': {'crash_detection': false}, 'crash_detection': {'eligible': false, 'consent': true}};
      await app.bayraklariYenile();
      expect(app.kazaAlgilamaEtkin, isFalse);
      expect(await KazaAyari.oku(), isFalse, reason: 'bayrak kapanınca algılama durur');
    });

    test('/features rıza durumu da okunur (başka cihazda geri alındıysa)', () async {
      final app = kur();
      ozellikler = {'flags': {'crash_detection': true}, 'crash_detection': {'eligible': true, 'active': true, 'consent': true}};
      await app.bayraklariYenile();
      expect(app.kazaRizasi, isTrue);
      expect(await KazaAyari.oku(), isTrue);
      ozellikler = {'flags': {'crash_detection': true}, 'crash_detection': {'eligible': true, 'active': false, 'consent': null}};
      await app.bayraklariYenile();
      expect(app.kazaRizasi, isNull);
      expect(await KazaAyari.oku(), isFalse);
    });

    test('/me rızası okunur (sürümü eskiyse sunucu null döner)', () {
      expect(AppState.kazaRizasiOku({'crash_detection': true}), isTrue);
      expect(AppState.kazaRizasiOku({'crash_detection': false}), isFalse);
      expect(AppState.kazaRizasiOku({'crash_detection': null}), isNull);
      expect(AppState.kazaRizasiOku(null), isNull);
    });
  });

  group('rıza', () {
    test('ayrı ve sürümlü: PUT /me/consents', () async {
      final app = kur();
      await app.bayraklariYenile();
      await app.setKazaRizasi(true);
      final r = istekler.lastWhere((r) => r.url.path.endsWith('/me/consents'));
      expect(r.method, 'PUT');
      expect(jsonDecode(r.body), {'crash_detection': true, 'crash_detection_version': kazaRizaSurumu});
      // Sunucudaki AuthController::CRASH_CONSENT_VERSION ile aynı; yolculuk rızasından bağımsız
      expect(kazaRizaSurumu, '2026-12-v1');
      expect(app.kazaRizasi, isTrue);
    });

    test('geri alınınca algılama durur ve telefondaki kayıtlar silinir', () async {
      final app = kur();
      await app.bayraklariYenile();
      await app.setKazaRizasi(true);
      await KazaKayitlari.ekle(KazaAdayi(darbeZamani: DateTime.utc(2026), tepeG: 6), KazaDurumu.iptal);
      await app.setKazaRizasi(false);
      expect(app.kazaRizasi, isFalse);
      expect(await KazaAyari.oku(), isFalse);
      expect(await KazaKayitlari.oku(), isEmpty);
    });
  });

  group('erişim kalkınca ve çıkışta', () {
    setUp(KazaYonlendirme.testIcinSifirla);
    tearDown(() {
      KazaYonlendirme.testIcinSifirla();
      debugDefaultTargetPlatformOverride = null;
    });

    test('erişim kalksa da rıza verilmişse ayar görünür (rıza geri alınabilsin)', () async {
      final app = kur();
      ozellikler = {'flags': {'crash_detection': false}, 'crash_detection': {'eligible': false, 'consent': true}};
      await app.bayraklariYenile();
      expect(app.kazaAlgilamaKullanilabilir, isFalse);
      expect(app.kazaAyariGorunur, isTrue);
      ozellikler = {'flags': {'crash_detection': false}, 'crash_detection': {'eligible': false, 'consent': null}};
      await app.bayraklariYenile();
      expect(app.kazaAyariGorunur, isFalse);
    });

    test('rıza başka cihazdan geri alındıysa telefondaki kayıtlar da silinir', () async {
      final app = kur();
      await KazaKayitlari.ekle(KazaAdayi(darbeZamani: DateTime.utc(2026), tepeG: 6, lat: 41, lng: 29), KazaDurumu.iptal);
      ozellikler = {'flags': {'crash_detection': true}, 'crash_detection': {'eligible': true, 'consent': false}};
      await app.bayraklariYenile();
      expect(await KazaKayitlari.oku(), isEmpty);
    });

    test('rıza değişimi algılamaya hemen bildirilir (Android: ön plan hizmeti)', () async {
      final giden = <Object>[];
      KazaYonlendirme.goreveGonder = giden.add;
      final app = kur();
      await app.bayraklariYenile();
      giden.clear();
      await app.setKazaRizasi(false);
      expect(giden, [
        {'kaza_etkinlik': true},
      ]);
    });

    test('çıkışta telefondaki kaza kayıtları ve devir kaydı silinir', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final app = kur();
      await KazaKayitlari.ekle(KazaAdayi(darbeZamani: DateTime.utc(2026), tepeG: 6, lat: 41, lng: 29), KazaDurumu.iptal);
      await KazaDevri.yaz({'ekran': {'asama': 'gonderildi'}});
      KazaYonlendirme.ekran.value = KazaEkranDurumu(asama: KazaAsama.gonderildi, aday: KazaAdayi(darbeZamani: DateTime.utc(2026), tepeG: 6));
      await app.logout();
      expect(await KazaKayitlari.oku(), isEmpty);
      expect(await KazaDevri.oku(), isNull);
      expect(KazaYonlendirme.ekran.value, isNull);
    });
  });

  test('Aslında iyiyim: POST /crash-events/{id}/status false_alarm', () async {
    final app = kur();
    await app.kazaYanlisAlarm(12);
    final r = istekler.single;
    expect(r.url.path, endsWith('/crash-events/12/status'));
    expect(jsonDecode(r.body), {'status': 'false_alarm'});
  });

  group('ayar ekranı', () {
    Future<AppState> ac(WidgetTester t) async {
      final app = kur();
      await t.runAsync(app.bayraklariYenile);
      await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: app, child: const MaterialApp(home: KazaAlgilamaEkrani())));
      return app;
    }

    testWidgets('uyarı metni: her kazayı algılamaz, 112\'nin yerini tutmaz', (t) async {
      await ac(t);
      expect(find.textContaining('Her kazayı algılamaz'), findsWidgets);
      expect(find.textContaining("112'nin yerini tutmaz"), findsWidgets);
      expect(find.textContaining('Hayat kurtarır'), findsNothing);
      expect(find.textContaining('sigorta'), findsWidgets, reason: 'kaza verisi sigortacıya verilmez');
    });

    testWidgets('açmak rıza penceresini gösterir; onaylayınca rıza gider', (t) async {
      final app = await ac(t);
      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      expect(find.text('Kabul ediyorum, aç'), findsOneWidget);
      await t.runAsync(() async {
        await t.tap(find.text('Kabul ediyorum, aç'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await t.pumpAndSettle();
      expect(app.kazaRizasi, isTrue);
      final r = istekler.lastWhere((r) => r.url.path.endsWith('/me/consents'));
      expect(jsonDecode(r.body)['crash_detection'], isTrue);
    });

    testWidgets('vazgeçilirse rıza gitmez', (t) async {
      final app = await ac(t);
      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      await t.tap(find.text('Vazgeç'));
      await t.pumpAndSettle();
      expect(app.kazaRizasi, isNull);
      expect(istekler.where((r) => r.url.path.endsWith('/me/consents')), isEmpty);
    });

    testWidgets('erişim kalktıysa açılamaz ama verilmiş rıza geri alınabilir', (t) async {
      final app = kur();
      ozellikler = {'flags': {'crash_detection': false}, 'crash_detection': {'eligible': false, 'consent': true}};
      await t.runAsync(app.bayraklariYenile);
      await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: app, child: const MaterialApp(home: KazaAlgilamaEkrani())));
      expect(find.textContaining('şu an kullanılamıyor'), findsOneWidget);
      await t.runAsync(() async {
        await t.tap(find.byType(Switch));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await t.pumpAndSettle();
      expect(app.kazaRizasi, isFalse);
      expect(jsonDecode(istekler.lastWhere((r) => r.url.path.endsWith('/me/consents')).body)['crash_detection'], isFalse);
      expect(t.widget<Switch>(find.byType(Switch)).onChanged, isNull, reason: 'erişim yokken yeniden açılamaz');
    });

    testWidgets('kapatmak rızayı geri alır', (t) async {
      final app = await ac(t);
      await t.runAsync(() => app.setKazaRizasi(true));
      await t.pump();
      await t.runAsync(() async {
        await t.tap(find.byType(Switch));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await t.pumpAndSettle();
      expect(app.kazaRizasi, isFalse);
    });
  });

  group('Ben sekmesi ve Gold kartı', () {
    testWidgets('kaza algılama satırı yalnızca kullanılabilirken', (t) async {
      final app = kur()..user = User(id: 1, name: 'Ayşe', email: 'a@b.c', avatarColor: '#0E7C7B', ageGroup: 'adult');
      await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: app, child: const MaterialApp(home: Scaffold(body: KazaAlgilamaSatiri()))));
      expect(find.text('Kaza algılama'), findsNothing);
      await t.runAsync(app.bayraklariYenile);
      await t.pump();
      expect(find.text('Kaza algılama'), findsOneWidget);
      expect(find.text('Kapalı'), findsOneWidget);
      await t.runAsync(() => app.setKazaRizasi(true));
      await t.pump();
      expect(find.text('Açık: araç kullanırken'), findsOneWidget);
    });

    testWidgets('erişim kalktıysa satır rıza verilmişken görünür kalır', (t) async {
      final app = kur();
      ozellikler = {'flags': {'crash_detection': false}, 'crash_detection': {'eligible': false, 'consent': true}};
      await t.runAsync(app.bayraklariYenile);
      await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: app, child: const MaterialApp(home: Scaffold(body: KazaAlgilamaSatiri()))));
      expect(find.text('Kaza algılama'), findsOneWidget);
      expect(find.text('Kullanılamıyor: rızanı geri alabilirsin'), findsOneWidget);
    });
  });
}
