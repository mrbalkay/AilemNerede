// Push ve yerel bildirimler: push yalnızca BU süreçte jeton kaydı başarılı olunca çalışıyor
// sayılır, her hatada kapanır ve artan aralıkla yeniden denenir. Kaçırılan (açılış/uzun ara)
// olaylar push rızası açıksa yerelde gösterilmez; canlı olaylar push doğrulanmadıysa gösterilir.
// Arka plan yoklaması push durumu değişince yeniden değerlendirilir.
import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/services/location_service.dart';
import 'package:ailemnerede/services/notifications.dart';
import 'package:ailemnerede/services/push.dart';
import 'package:ailemnerede/services/sos_yedek.dart';
import 'package:ailemnerede/services/uploader.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:ailemnerede/state/session_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'a_sahteler.dart';

class _SahtePush extends PushArka {
  String? token = 'J';
  var izinIstendi = 0;
  var silindi = 0;

  @override
  Future<void> izinIste() async => izinIstendi++;

  @override
  Future<String?> jeton() async => token;

  @override
  Future<void> jetonuSil() async => silindi++;
}

/// Yerel bildirimler iOS eklentisiyle (sahte kanal) gösterilir
final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);

void main() {
  late _SahtePush push;
  late SharedPreferencesAsync prefs;

  /// /devices yanıtı: true başarılı, false 500
  late bool kayitBasarili;
  late Duration kayitGecikmesi;
  late int kayitSayisi;
  late Map<String, dynamic>? sonKayit;
  late Map<String, dynamic> kayitYaniti;
  late List<MethodCall> kanalSilmeleri;
  late bool rizaAcik;
  late Duration olayGecikmesi;
  late List<MethodCall> bildirimler;
  late List<Map<String, dynamic>> olaylar;
  late List<String> olaySorgulari;

  /// /me ve /circles'taki çemberler (boşsa hesap çembersiz)
  late List<Map<String, dynamic>> cemberler;

  /// POST /me/push-test yanıtı
  late Map<String, dynamic> denemeYaniti;

  MockClient sunucu() => MockClient((r) async {
        final yol = r.url.path.replaceFirst('/api/v1', '');
        Object govde = {};
        if (yol == '/devices') {
          kayitSayisi++;
          sonKayit = jsonDecode(r.body) as Map<String, dynamic>;
          if (kayitGecikmesi > Duration.zero) await Future<void>.delayed(kayitGecikmesi);
          if (!kayitBasarili) return http.Response('{}', 500);
          govde = kayitYaniti;
        } else if (yol == '/me') {
          govde = {
            'user': {'id': 1, 'name': 'Ben', 'email': 'a@b.c'},
            'consents': {'push_abroad': rizaAcik, 'trip_summary': true},
            'circles': cemberler,
          };
        } else if (yol == '/circles' && r.method == 'GET') {
          govde = {'circles': cemberler};
        } else if (yol == '/circles' && r.method == 'POST') {
          cemberler = [
            {'id': 1, 'name': 'Aile', 'role': 'admin', 'sharing_enabled': true},
          ];
          govde = {
            'circle': {'id': 1, 'name': 'Aile', 'my_role': 'admin'},
            'members': [
              {'id': 1, 'name': 'Ben', 'is_me': true},
            ],
          };
        } else if (yol == '/me/push-test') {
          govde = denemeYaniti;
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
          final after = int.tryParse(r.url.queryParameters['after_id'] ?? '');
          if (after != null) {
            olaySorgulari.add('after_id=$after');
            if (olayGecikmesi > Duration.zero) await Future<void>.delayed(olayGecikmesi);
          }
          govde = {'events': after == null ? olaylar.reversed.take(1).toList() : olaylar.where((e) => (e['id'] as int) > after).toList()};
        }
        return http.Response(jsonEncode(govde), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      });

  setUp(() async {
    // PushService'in statik tercih örneği ilk platform örneğine bağlı kalır: ortak örnek boşaltılır
    await ortakKurulum();
    prefs = SharedPreferencesAsync();
    FlutterSecureStorage.setMockInitialValues({'an_token': 'T', 'an_user_id': '1', 'an_install_id': '0b8f7d6e-1111-4222-8333-944455556666'});
    SessionStore.testIcinSifirla();
    PushService.testIcinSifirla();
    push = _SahtePush();
    PushService.arka = push;
    kayitBasarili = true;
    kayitGecikmesi = Duration.zero;
    kayitSayisi = 0;
    sonKayit = null;
    kayitYaniti = {'ok': true, 'device_id': 1, 'channel_schema': LocalNotifications.kanalSemasi};
    kanalSilmeleri = [];
    rizaAcik = true;
    olayGecikmesi = Duration.zero;
    bildirimler = [];
    olaylar = [];
    olaySorgulari = [];
    cemberler = [
      {'id': 1, 'name': 'Aile', 'role': 'admin', 'sharing_enabled': true},
    ];
    denemeYaniti = {};
    FlutterLocalNotificationsPlatform.instance = IOSFlutterLocalNotificationsPlugin();
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (c) async {
        if (c.method == 'show') bildirimler.add(c);
        if (c.method == 'deleteNotificationChannel') kanalSilmeleri.add(c);
        if (c.method == 'getNotificationChannels' || c.method == 'getActiveNotifications') return null;
        return true;
      },
    );
    m.setMockMethodCallHandler(const MethodChannel('ailemnerede/konum'), (c) async => null);
  });
  tearDown(() {
    PushService.testIcinSifirla();
    LocationService.testIcinSifirla();
    LocationUploader.testIcinSifirla();
  });

  Future<void> bosalt(WidgetTester t) async {
    for (var i = 0; i < 20; i++) {
      await t.pump();
    }
  }

  group('PushService', () {
    testWidgets('ilk kayıt başarılıysa çalışıyor sayılır ve duyurulur', (t) async {
      final degisimler = <bool>[];
      void dinle() => degisimler.add(PushService.active);
      PushService.degisti.addListener(dinle);
      addTearDown(() => PushService.degisti.removeListener(dinle));
      await PushService.enable(Api(client: sunucu()));
      expect(PushService.active, isTrue);
      expect(push.izinIstendi, 1);
      expect(degisimler, [true]);
      await t.pump(const Duration(hours: 1));
      expect(kayitSayisi, 1, reason: 'başarıdan sonra yeniden deneme yok');
    });

    testWidgets('kayıt bildirim kanal şemasını bildirir (sunucu yeni kanal adlarını buna göre gönderir)', (t) async {
      await PushService.enable(Api(client: sunucu()));
      expect(sonKayit?['channel_schema'], LocalNotifications.kanalSemasi);
      expect(sonKayit?['push_token'], 'J');
    });

    testWidgets('Android: sunucu şemayı onaylayınca eski kanallar silinir', (t) async {
      FlutterLocalNotificationsPlatform.instance = AndroidFlutterLocalNotificationsPlugin();
      await PushService.enable(Api(client: sunucu()));
      expect(PushService.active, isTrue);
      expect(kanalSilmeleri.map((c) => c.arguments).toSet(), {'alerts', 'sos'});
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('Android: sunucu şemayı onaylamazsa (eski sunucu) eski kanallar kalır', (t) async {
      FlutterLocalNotificationsPlatform.instance = AndroidFlutterLocalNotificationsPlugin();
      kayitYaniti = {'ok': true, 'device_id': 1};
      await PushService.enable(Api(client: sunucu()));
      expect(PushService.active, isTrue, reason: 'push yine çalışır');
      expect(kanalSilmeleri, isEmpty, reason: 'sunucu eski kanal adlarına göndermeyi sürdürür');
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('kayıt bitene dek çalışmıyor sayılır (kalıcı "önceki jeton" kısayolu yok)', (t) async {
      kayitGecikmesi = const Duration(seconds: 3);
      final f = PushService.enable(Api(client: sunucu()), izinIste: false);
      await bosalt(t);
      expect(PushService.active, isFalse);
      expect(push.izinIstendi, 0);
      await t.pump(const Duration(seconds: 4));
      await f;
      expect(PushService.active, isTrue);
    });

    testWidgets('kayıt başarısızsa çalışmıyor sayılır; artan aralıkla yeniden denenir, başarılı olunca push', (t) async {
      kayitBasarili = false;
      await PushService.enable(Api(client: sunucu()));
      expect(PushService.active, isFalse);
      expect(kayitSayisi, 1);
      await t.pump(PushService.ilkYenidenDeneme);
      await bosalt(t);
      expect(kayitSayisi, 2, reason: '30 sn sonra yeniden denenir');
      expect(PushService.active, isFalse);
      // Artan aralık: bir sonraki 60 sn sonra
      await t.pump(PushService.ilkYenidenDeneme);
      await bosalt(t);
      expect(kayitSayisi, 2);
      kayitBasarili = true;
      await t.pump(PushService.ilkYenidenDeneme);
      await bosalt(t);
      expect(kayitSayisi, 3);
      expect(PushService.active, isTrue);
      await t.pump(const Duration(hours: 1));
      expect(kayitSayisi, 3);
    });

    testWidgets('çalışırken yeniden kayıt başarısız olursa kapanır (yeniden denemede iyimser açılış yok)', (t) async {
      final api = Api(client: sunucu());
      await PushService.enable(api);
      expect(PushService.active, isTrue);
      kayitBasarili = false;
      await PushService.enable(api, izinIste: false);
      expect(PushService.active, isFalse);
      // Yeniden deneme sürerken de kapalı kalır
      kayitGecikmesi = const Duration(seconds: 5);
      await t.pump(PushService.ilkYenidenDeneme);
      await bosalt(t);
      expect(PushService.active, isFalse);
      await t.pump(const Duration(seconds: 6));
      await bosalt(t);
      expect(PushService.active, isFalse);
      await PushService.disable();
    });

    testWidgets('jeton alınamazsa çalışmıyor sayılır ve yeniden denenir', (t) async {
      push.token = null;
      await PushService.enable(Api(client: sunucu()));
      expect(PushService.active, isFalse);
      expect(kayitSayisi, 0);
      push.token = 'J';
      await t.pump(PushService.ilkYenidenDeneme);
      await bosalt(t);
      expect(PushService.active, isTrue);
    });

    testWidgets('yenidenDene: bekleyen deneme hemen yapılır', (t) async {
      kayitBasarili = false;
      await PushService.enable(Api(client: sunucu()));
      kayitBasarili = true;
      PushService.yenidenDene();
      await bosalt(t);
      expect(kayitSayisi, 2);
      expect(PushService.active, isTrue);
      PushService.yenidenDene(); // bekleyen yok: bir şey yapmaz
      await bosalt(t);
      expect(kayitSayisi, 2);
    });

    testWidgets('sunucu jetonu saklamadıysa (push_token_saved: false) çalışmıyor sayılır, yeniden denenmez', (t) async {
      kayitYaniti = {...kayitYaniti, 'push_token_saved': false};
      final degisimler = <bool>[];
      void dinle() => degisimler.add(PushService.active);
      PushService.degisti.addListener(dinle);
      addTearDown(() => PushService.degisti.removeListener(dinle));
      await PushService.enable(Api(client: sunucu()));
      expect(PushService.active, isFalse, reason: 'SOS yedek denetimi açık kalmalı');
      expect(PushService.kayitReddedildi, isTrue);
      expect(degisimler, isNot(contains(true)));
      expect(kayitSayisi, 1);
      await t.pump(const Duration(hours: 2));
      await bosalt(t);
      expect(kayitSayisi, 1, reason: 'aynı yanıt gelirdi: sonsuz yeniden deneme yok');

      // Rıza yeniden verildi (setPushConsent enable'ı yeniden çağırır): bu kez saklandı
      kayitYaniti = {...kayitYaniti, 'push_token_saved': true};
      await PushService.enable(Api(client: sunucu()), izinIste: false);
      expect(PushService.active, isTrue);
      expect(PushService.kayitReddedildi, isFalse);
    });

    testWidgets('push_token_saved alanı yoksa (eski sunucu) kayıt başarılıysa çalışıyor sayılır', (t) async {
      kayitYaniti = {'ok': true, 'device_id': 1, 'channel_schema': LocalNotifications.kanalSemasi};
      await PushService.enable(Api(client: sunucu()));
      expect(PushService.active, isTrue);
      expect(PushService.kayitReddedildi, isFalse);
    });

    testWidgets('disable reddedildi bayrağını temizler', (t) async {
      kayitYaniti = {...kayitYaniti, 'push_token_saved': false};
      await PushService.enable(Api(client: sunucu()));
      expect(PushService.kayitReddedildi, isTrue);
      await PushService.disable();
      expect(PushService.kayitReddedildi, isFalse);
    });

    testWidgets('bildirim denemesi bu cihazın jetonunu kayıtsız bulursa: çalışmıyor sayılır, jeton yenilenip yeniden kaydedilir', (t) async {
      final api = Api(client: sunucu());
      await PushService.enable(api, izinIste: false);
      expect(PushService.active, isTrue);
      expect(kayitSayisi, 1);
      final degisimler = <bool>[];
      void dinle() => degisimler.add(PushService.active);
      PushService.degisti.addListener(dinle);
      addTearDown(() => PushService.degisti.removeListener(dinle));
      push.token = 'J2';
      await PushService.jetonGecersiz();
      expect(degisimler.first, isFalse, reason: 'önce SOS yedeği açılır');
      expect(push.silindi, 1, reason: 'eski jeton silinir');
      expect(kayitSayisi, 2);
      expect(sonKayit?['push_token'], 'J2');
      expect(PushService.active, isTrue);
      expect(PushService.sunucuJetonuGecersiz, isFalse, reason: 'yeni jeton kaydedildi');

      // Rıza bu süreçte kapalıysa bir şey yapılmaz
      await PushService.disable();
      await PushService.jetonGecersiz();
      expect(kayitSayisi, 2);
    });

    testWidgets('deneme yanıtında bu cihaz UNREGISTERED ise AppState yeniden kaydı başlatır; başka cihazınki başlatmaz', (t) async {
      late AppState app;
      http.runWithClient(() => app = AppState(), sunucu);
      await PushService.enable(app.api, izinIste: false);
      expect(kayitSayisi, 1);
      denemeYaniti = {
        'fcm_enabled': true,
        'consent': true,
        'devices': 2,
        'with_token': 2,
        'current_has_token': true,
        'results': [
          {'platform': 'ios', 'current': true, 'ok': true, 'status': 200},
          {'platform': 'android', 'current': false, 'ok': false, 'status': 404, 'error': 'UNREGISTERED'},
        ],
      };
      await app.pushTesti();
      await bosalt(t);
      expect(kayitSayisi, 1);
      expect(push.silindi, 0);
      denemeYaniti = {
        ...denemeYaniti,
        'results': [
          {'platform': 'ios', 'current': true, 'ok': false, 'status': 404, 'error': 'UNREGISTERED'},
        ],
      };
      final sonuc = await app.pushTesti();
      await bosalt(t);
      expect(sonuc.buCihazJetonuSilindi, isTrue);
      expect(push.silindi, 1);
      expect(kayitSayisi, 2);
      await PushService.disable();
      app.dispose();
    });

    testWidgets('disable: kapanır, jeton silinir, yeniden deneme durur', (t) async {
      kayitBasarili = false;
      await PushService.enable(Api(client: sunucu()));
      await PushService.disable();
      expect(PushService.active, isFalse);
      expect(PushService.acik, isFalse);
      expect(push.silindi, 1);
      await t.pump(const Duration(hours: 1));
      expect(kayitSayisi, 1);
    });
  });

  group('Çembersiz hesap', () {
    testWidgets('rıza varsa çember yokken de jeton kaydedilir; çember kurulunca kayıt sürer', (t) async {
      cemberler = [];
      late AppState app;
      http.runWithClient(() => app = AppState(), sunucu);
      await app.bootstrap();
      await bosalt(t);
      expect(app.status, AppStatus.needsCircle);
      expect(kayitSayisi, 1, reason: 'çember beklenmeden kaydedilir');
      expect(sonKayit?['push_token'], 'J');
      expect(PushService.active, isTrue);
      expect(push.izinIstendi, 0, reason: 'çember kurma ekranına sistem izin penceresi binmez (izin ana ekranda istenir)');

      await app.createCircle('Aile');
      await bosalt(t);
      expect(app.status, AppStatus.ready);
      expect(PushService.active, isTrue, reason: 'ilk SOS push ile gelebilir (uygulama yeniden açılmadan)');
      expect(kayitSayisi, 1);
      await PushService.disable();
      app.dispose();
    });

    testWidgets('rıza başka cihazdan geri alındıysa çembersiz hesapta da bu süreçteki kayıt kapatılır', (t) async {
      await PushService.enable(Api(client: sunucu()), izinIste: false);
      expect(PushService.acik, isTrue);
      cemberler = [];
      rizaAcik = false;
      late AppState app;
      http.runWithClient(() => app = AppState(), sunucu);
      await app.bootstrap();
      await bosalt(t);
      expect(app.status, AppStatus.needsCircle);
      expect(PushService.acik, isFalse);
      expect(PushService.active, isFalse);
      expect(push.silindi, 1, reason: 'jeton silinir');
      app.dispose();
    });

    testWidgets('rıza yoksa çembersiz hesapta da jeton kaydedilmez', (t) async {
      cemberler = [];
      rizaAcik = false;
      late AppState app;
      http.runWithClient(() => app = AppState(), sunucu);
      await app.bootstrap();
      await bosalt(t);
      expect(app.status, AppStatus.needsCircle);
      expect(kayitSayisi, 0);
      expect(PushService.acik, isFalse);
      app.dispose();
    });
  });

  group('Yerel bildirim ile push', () {
    Future<AppState> ac(WidgetTester t) async {
      late AppState app;
      http.runWithClient(() => app = AppState(), sunucu);
      await app.bootstrap();
      await t.pump();
      expect(app.status, AppStatus.ready);
      return app;
    }

    Map<String, dynamic> olay(int id) => {
          'id': id,
          'circle_id': 1,
          'type': 'arrive',
          'actor_id': 2,
          'place_id': null,
          'ref_id': null,
          'data': {'name': 'Eş', 'place_name': 'Okul'},
          'title': 'Eş Okul\'a vardı',
          'body': 'Metin',
          'created_at': DateTime.now().toUtc().subtract(const Duration(minutes: 2)).toIso8601String(),
        };

    List<Object?> gosterilen() => [for (final c in bildirimler) (c.arguments as Map)['id']];

    setUp(() async {
      // Önceki oturumdan kalan imleç: aradaki taze olay (101) soğuk açılışta "kaçırılan" sayılır
      await prefs.setInt('an_last_event_1', 100);
      olaylar = [olay(100), olay(101)];
    });

    testWidgets('rıza açık, push kurulamadı: kaçırılan olay gösterilmez, sonra gelen canlı olay gösterilir', (t) async {
      kayitBasarili = false;
      final app = await ac(t);
      app.setForeground(true);
      await bosalt(t);
      expect(PushService.active, isFalse);
      expect(bildirimler, isEmpty, reason: 'kaçırılan olay push ile gelmiştir; Akış\'ta görünür');
      expect(await prefs.getInt('an_last_event_1'), 101);
      olaylar.add(olay(102));
      await t.pump(AppState.onPlanAraligi);
      await bosalt(t);
      expect(gosterilen(), [102], reason: 'push bu süreçte doğrulanmadı: canlı olay yerelde gösterilir');
      await PushService.disable();
      app.dispose();
    }, variant: _ios);

    testWidgets('rıza açık, push çalışıyor: ne kaçırılan ne canlı olay yerelde gösterilir', (t) async {
      final app = await ac(t);
      app.setForeground(true);
      await bosalt(t);
      expect(PushService.active, isTrue);
      olaylar.add(olay(102));
      await t.pump(AppState.onPlanAraligi);
      await bosalt(t);
      expect(bildirimler, isEmpty);
      expect(await prefs.getInt('an_last_event_1'), 102);
      app.dispose();
    }, variant: _ios);

    testWidgets('push çalışıyor sayılırken atlanan SOS gösterildi diye işaretlenmez (push gerçekten gelmeyebilir; yedek gösterebilmeli)', (t) async {
      final app = await ac(t);
      app.setForeground(true);
      await bosalt(t);
      expect(PushService.active, isTrue);
      olaylar.add({...olay(102), 'type': 'sos', 'ref_id': 77, 'title': '🚨 Eş yardım istiyor!'});
      await t.pump(AppState.onPlanAraligi);
      await bosalt(t);
      expect(bildirimler, isEmpty, reason: 'push gösterir');
      expect(await SosYedekBildirimi.isaretle(77), isTrue, reason: 'push\'un geldiği bilinmiyor: Firebase\'siz yedek 2 dk sonra gösterebilir');
      app.dispose();
    }, variant: _ios);

    testWidgets('canlı olay: karar anındaki push durumu geçerli (kayıt sonradan bozulursa gösterilir)', (t) async {
      final app = await ac(t);
      app.setForeground(true);
      await bosalt(t);
      expect(PushService.active, isTrue);
      kayitBasarili = false;
      await PushService.enable(app.api, izinIste: false);
      expect(PushService.active, isFalse);
      olaylar.add(olay(102));
      await t.pump(AppState.onPlanAraligi);
      await bosalt(t);
      expect(gosterilen(), [102]);
      await PushService.disable();
      app.dispose();
    }, variant: _ios);

    testWidgets('rıza kapalı: kaçırılan taze olay yerelde gösterilir', (t) async {
      rizaAcik = false;
      final app = await ac(t);
      app.setForeground(true);
      await bosalt(t);
      expect(kayitSayisi, 0, reason: 'rıza yokken jeton kaydedilmez');
      expect(gosterilen(), [101]);
      app.dispose();
    }, variant: _ios);

    testWidgets('rıza açık ama push bu cihazda kurulamıyor (Firebase yok): kaçırılan olay gösterilir', (t) async {
      PushService.arka = null;
      expect(PushService.available, isFalse);
      final app = await ac(t);
      app.setForeground(true);
      await bosalt(t);
      expect(kayitSayisi, 0);
      expect(gosterilen(), [101]);
      app.dispose();
    }, variant: _ios);

    testWidgets('rıza açık ama sunucudaki jeton geçersiz (yenileme kaydedilemedi): kaçırılan olay gösterilir', (t) async {
      kayitBasarili = false;
      PushService.sunucuJetonuGecersiz = true;
      final app = await ac(t);
      app.setForeground(true);
      await bosalt(t);
      expect(PushService.active, isFalse);
      expect(gosterilen(), [101]);
      await PushService.disable();
      app.dispose();
    }, variant: _ios);

    testWidgets('rıza açık ama sunucu jetonu saklamadı (push_token_saved: false): kaçırılan olay gösterilir', (t) async {
      kayitYaniti = {...kayitYaniti, 'push_token_saved': false};
      final app = await ac(t);
      app.setForeground(true);
      await bosalt(t);
      expect(PushService.active, isFalse);
      expect(PushService.kayitReddedildi, isTrue);
      expect(gosterilen(), [101], reason: 'push ile gelmemiştir');
      await PushService.disable();
      app.dispose();
    }, variant: _ios);

    testWidgets('arka plan yoklaması push durumu değişince yeniden kurulur', (t) async {
      final app = await ac(t);
      app.permissionIntroDone = true;
      await bosalt(t);
      expect(PushService.active, isTrue);
      app.setForeground(false);
      await bosalt(t);
      olaySorgulari.clear();
      await t.pump(const Duration(minutes: 3));
      await bosalt(t);
      expect(olaySorgulari, isEmpty, reason: 'push çalışırken arka planda yoklanmaz');

      // Push bozuldu (ör. jeton yenilemesi kaydedilemedi): arka plan yoklaması hemen kurulur
      kayitBasarili = false;
      await PushService.enable(app.api, izinIste: false);
      expect(app.arkaPlanYoklamasi, isTrue);
      olaylar.add(olay(102));
      await t.pump(AppState.arkaPlanAraligi);
      await bosalt(t);
      expect(olaySorgulari, hasLength(1));
      expect(gosterilen(), isEmpty, reason: 'push yokken birikenler (3 dk) kaçırılan sayılır; rıza açık');
      olaylar.add(olay(103));
      await t.pump(AppState.arkaPlanAraligi);
      await bosalt(t);
      expect(gosterilen(), [103], reason: 'yoklama sürüyorken gelen olay canlıdır');

      // Push yeniden çalışınca (artan aralıklı yeniden deneme) yoklama durur
      kayitBasarili = true;
      await t.pump(const Duration(minutes: 2));
      await bosalt(t);
      expect(PushService.active, isTrue);
      olaySorgulari.clear();
      await t.pump(const Duration(minutes: 5));
      await bosalt(t);
      expect(olaySorgulari, isEmpty);
      app.dispose();
    }, variant: _ios);

    testWidgets('motor kapanırken alınan olaylar gösterilmez ve imleç ilerlemez (arayüz motoru alır)', (t) async {
      rizaAcik = false;
      final app = await ac(t);
      app.setForeground(true);
      await bosalt(t);
      expect(gosterilen(), [101]);
      olaylar.add(olay(102));
      olayGecikmesi = const Duration(seconds: 3);
      await t.pump(AppState.onPlanAraligi);
      await app.arkaPlanKapat();
      await t.pump(const Duration(seconds: 4));
      await bosalt(t);
      expect(gosterilen(), [101]);
      expect(await prefs.getInt('an_last_event_1'), 101, reason: '102 kaybolmaz: sonraki motor onu yoklar');
      app.dispose();
    }, variant: _ios);
  });
}
