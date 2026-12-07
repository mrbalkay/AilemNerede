// Ön/arka plan durumu: AppState yaşam döngüsünü kendisi izler; arka planda bağlanan sahne
// ("resumed" gelmeden "inactive") ön plan sayılmaz; bildirim izni yalnızca uygulama etkinken
// sorulur; başsız motorda çevrimdışı açılış kendiliğinden yeniden denenir.
import 'dart:convert';

import 'package:ailemnerede/services/notifications.dart';
import 'package:ailemnerede/services/yasam_dongusu.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:ailemnerede/state/session_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    YasamDongusu.arkaPlanMotoru = false;
  });
  tearDown(() => YasamDongusu.arkaPlanMotoru = false);

  group('AppState yaşam döngüsü', () {
    testWidgets('normal açılış (durum henüz yok) ön plan; sonra paused arka plan, resumed ön plan', (t) async {
      final app = AppState()..yasamDongusunuIzle();
      expect(app.onPlanda, isTrue);
      app.yasamDurumuDegisti(AppLifecycleState.resumed);
      app.yasamDurumuDegisti(AppLifecycleState.inactive);
      expect(app.onPlanda, isTrue, reason: 'etkin olduktan sonra kısa inactive (Denetim Merkezi) ön planı bozmaz');
      app.yasamDurumuDegisti(AppLifecycleState.hidden);
      app.yasamDurumuDegisti(AppLifecycleState.paused);
      expect(app.onPlanda, isFalse);
      app.yasamDurumuDegisti(AppLifecycleState.resumed);
      expect(app.onPlanda, isTrue);
      app.dispose();
    });

    testWidgets('sahne arka planda bağlandı: hiç resumed olmadan inactive arka plan sayılır', (t) async {
      final app = AppState()..yasamDongusunuIzle();
      app.yasamDurumuDegisti(AppLifecycleState.inactive);
      expect(app.onPlanda, isFalse, reason: 'konum olayıyla açılış: 15 sn ön plan yoklaması yapılmaz');
      app.yasamDurumuDegisti(AppLifecycleState.resumed);
      expect(app.onPlanda, isTrue, reason: 'kullanıcı açınca ön plan');
      app.dispose();
    });

    testWidgets('başlangıç durumu bağlamadan okunur: inactive ise arka plan', (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      final app = AppState()..yasamDongusunuIzle();
      expect(app.onPlanda, isFalse);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(app.onPlanda, isTrue, reason: 'AppState kendi dinleyicisiyle izler (ekrandan bağımsız)');
      app.dispose();
    });
  });

  group('YasamDongusu', () {
    testWidgets('başsız motorda durum bilinmiyorsa (null) ön planda sayılmaz', (t) async {
      YasamDongusu.arkaPlanMotoru = true;
      expect(YasamDongusu.onPlanda, isFalse);
      expect(YasamDongusu.kesinOnPlanda, isFalse);
    });
  });

  group('Bildirim izni', () {
    late List<String> cagrilar;

    setUp(() {
      cagrilar = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/permissions/methods'),
        (c) async {
          cagrilar.add(c.method);
          if (c.method == 'checkPermissionStatus') return 0; // denied: iOS'ta henüz sorulmamış
          if (c.method == 'requestPermissions') return {for (final p in (c.arguments as List)) p as int: 1};
          return null;
        },
      );
    });

    testWidgets('uygulama etkin değilken sorulmaz ve "soruldu" işaretlenmez; etkinken bir kez sorulur', (t) async {
      final prefs = SharedPreferencesAsync();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(await LocalNotifications.izniBirKezIste(), isFalse);
      expect(cagrilar, isNot(contains('requestPermissions')));
      expect(await prefs.getBool('an_notif_perm_asked'), isNull, reason: 'sonra yeniden sorulabilmeli');

      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(await LocalNotifications.izniBirKezIste(), isTrue);
      expect(cagrilar.where((c) => c == 'requestPermissions'), hasLength(1));
      expect(await prefs.getBool('an_notif_perm_asked'), isTrue);

      expect(await LocalNotifications.izniBirKezIste(), isTrue);
      expect(cagrilar.where((c) => c == 'requestPermissions'), hasLength(1), reason: 'bir kez');
    });

    testWidgets('başsız motorda hiç sorulmaz', (t) async {
      YasamDongusu.arkaPlanMotoru = true;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(await LocalNotifications.izniBirKezIste(), isFalse);
      expect(cagrilar, isEmpty);
    });
  });

  group('Başsız motorda çevrimdışı açılış', () {
    late bool agVar;
    late int meIstegi;

    MockClient sunucu() => MockClient((r) async {
          final yol = r.url.path.replaceFirst('/api/v1', '');
          if (yol == '/me') {
            meIstegi++;
            if (!agVar) throw http.ClientException('ağ yok');
            return http.Response(
              jsonEncode({
                'user': {'id': 1, 'name': 'Ben', 'email': 'a@b.c'},
                'consents': {'push_abroad': false, 'trip_summary': true},
                'circles': [],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(jsonEncode({'flags': {}, 'premium': {'active': false}, 'places': [], 'events': []}), 200,
              headers: {'content-type': 'application/json'});
        });

    setUp(() {
      agVar = false;
      meIstegi = 0;
      FlutterSecureStorage.setMockInitialValues({'an_token': 'T', 'an_user_id': '1'});
      SessionStore.testIcinSifirla();
    });

    Future<AppState> ac({required bool arkaPlan}) async {
      late AppState app;
      http.runWithClient(() => app = AppState(arkaPlan: arkaPlan), sunucu);
      await app.bootstrap();
      return app;
    }

    testWidgets('Bağlantı yok ekranı olmadığından kendisi yeniden dener', (t) async {
      final app = await ac(arkaPlan: true);
      expect(app.status, AppStatus.offline);
      expect(meIstegi, 1);
      agVar = true;
      await t.pump(AppState.arkaPlanYenidenDenemeAraligi + const Duration(seconds: 1));
      for (var i = 0; i < 10; i++) {
        await t.pump();
      }
      expect(meIstegi, 2);
      expect(app.status, AppStatus.needsCircle);
      app.dispose();
    });

    testWidgets('arayüz uygulamasında yeniden denemeyi Bağlantı yok ekranı yapar (AppState zamanlamaz)', (t) async {
      final app = await ac(arkaPlan: false);
      expect(app.status, AppStatus.offline);
      await t.pump(AppState.arkaPlanYenidenDenemeAraligi * 3);
      expect(meIstegi, 1);
      app.dispose();
    });

    testWidgets('başsız motor kapanınca yeniden deneme iptal edilir', (t) async {
      final app = await ac(arkaPlan: true);
      await app.arkaPlanKapat();
      agVar = true;
      await t.pump(AppState.arkaPlanYenidenDenemeAraligi * 2);
      expect(meIstegi, 1);
    });
  });
}
