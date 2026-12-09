// Firebase'siz SOS yedeği: konum yükleme yanıtındaki ve GET /sos/incoming'deki etkin SOS'lar yerel
// bildirimle (acil kanalı) bir kez gösterilir; push ya da uygulama içi yoklama gösterdiyse yinelenmez.
import 'dart:async';
import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/config.dart';
import 'package:ailemnerede/services/bildirim_yonlendirme.dart';
import 'package:ailemnerede/services/location_service.dart';
import 'package:ailemnerede/services/notifications.dart';
import 'package:ailemnerede/services/push.dart';
import 'package:ailemnerede/services/sos_yedek.dart';
import 'package:ailemnerede/services/uploader.dart';
import 'package:ailemnerede/state/session_store.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'a_sahteler.dart';

/// Push'un platform tarafı: jeton hemen gelir
class _SahteArka extends PushArka {
  @override
  Future<void> izinIste() async {}
  @override
  Future<String?> jeton() async => 'J';
  @override
  Future<void> jetonuSil() async {}
}

/// Hareketsiz telefon: akış nokta vermez, anlık konum alınamaz (yükleme yanıtı da gelmez)
class _HareketsizKonum extends GeolocatorPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async => LocationPermission.always;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) => const Stream.empty();
  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async => throw TimeoutException('konum yok');
  @override
  Future<Position?> getLastKnownPosition({bool forceLocationManager = false}) async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<MethodCall> bildirimler;
  late List<String> istekler;
  late SahteAnahtarlik kc;
  var gosterimHatasi = 0;
  var sunucuSaati = DateTime.utc(2026, 12, 9, 10);
  List<Map<String, dynamic>> gelenler = [];
  var saat = DateTime(2026, 12, 9, 13);

  /// [basis]: son basıştan bu yana geçen süre (art arda basma; verilmezse SOS'un açılışı)
  Map<String, dynamic> sos(int id, {int uye = 2, int cember = 7, String ad = 'Can', Duration once = const Duration(minutes: 5), Duration? basis}) => {
        'id': id,
        'user_id': uye,
        'name': ad,
        'circle_id': cember,
        'created_at': sunucuSaati.subtract(once).toIso8601String(),
        if (basis != null) 'pressed_at': sunucuSaati.subtract(basis).toIso8601String(),
      };

  Map<String, dynamic> yanit(List<Map<String, dynamic>> liste) =>
      {'accepted': 1, 'server_time': sunucuSaati.toIso8601String(), 'active_sos': liste};

  List<int> gosterilen() => [for (final c in bildirimler) (c.arguments as Map)['id'] as int];

  MockClient istemci() => MockClient((r) async {
        istekler.add(r.url.path.replaceFirst('/api/v1', ''));
        if (r.url.path.endsWith('/devices')) return http.Response('{"channel_schema":2}', 200);
        return http.Response(
          jsonEncode({'server_time': sunucuSaati.toIso8601String(), 'active_sos': gelenler}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

  setUp(() async {
    await ortakKurulum();
    SessionStore.testIcinSifirla();
    kc = SahteAnahtarlik({'an_token': 'T', 'an_user_id': '1'})..kur();
    bildirimler = [];
    istekler = [];
    gelenler = [];
    gosterimHatasi = 0;
    sunucuSaati = DateTime.utc(2026, 12, 9, 10);
    saat = DateTime(2026, 12, 9, 13);
    FlutterLocalNotificationsPlatform.instance = AndroidFlutterLocalNotificationsPlugin();
    LocalNotifications.testIcinSifirla();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (c) async {
        if (c.method == 'show') {
          if (gosterimHatasi > 0) {
            gosterimHatasi--;
            throw PlatformException(code: 'hata');
          }
          bildirimler.add(c);
        }
        return switch (c.method) {
          'initialize' => true,
          'getNotificationChannels' => <Object>[],
          'getActiveNotifications' => <Object>[],
          _ => null,
        };
      },
    );
    SosYedekBildirimi.testIcinSifirla(api: Api(client: istemci()), saat: () => saat);
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    SosYedekBildirimi.testIcinSifirla();
    LocationUploader.testIcinSifirla();
    PushService.testIcinSifirla();
  });

  group('konum yükleme yanıtı', () {
    test('çemberdeki etkin SOS acil kanalından gösterilir; dokununca kişi açılır', () async {
      await SosYedekBildirimi.yanitGeldi(yanit([sos(41)]));
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(41)]);
      final args = bildirimler.single.arguments as Map;
      expect(args['title'], '🚨 Can yardım istiyor!');
      expect(args['payload'], 'uye:7:2');
      expect(BildirimYonlendirme.yuktenUye(args['payload'] as String), (cember: 7, uye: 2));
      final android = args['platformSpecifics'] as Map;
      expect(android['channelId'], 'acil');
    });

    test('aynı SOS bir kez çalar: sonraki yanıtlarda ve başka isolate\'te (bellek sıfır) yinelenmez', () async {
      await SosYedekBildirimi.yanitGeldi(yanit([sos(41)]));
      await SosYedekBildirimi.yanitGeldi(yanit([sos(41)]));
      SosYedekBildirimi.testIcinSifirla(api: Api(client: istemci()), saat: () => saat); // kayıt cihazda kalır
      await SosYedekBildirimi.yanitGeldi(yanit([sos(41), sos(42, uye: 3, ad: 'Ayşe')]));
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(41), SosYedekBildirimi.bildirimNo(42)]);
    });

    test('active_sos alanı olmayan (eski sunucu) ya da boş yanıt bir şey yapmaz', () async {
      await SosYedekBildirimi.yanitGeldi({'accepted': 1});
      await SosYedekBildirimi.yanitGeldi(yanit([]));
      await SosYedekBildirimi.yanitGeldi({'active_sos': 'bozuk'});
      await SosYedekBildirimi.yanitGeldi({'active_sos': [{'id': 'x'}]});
      expect(gosterilen(), isEmpty);
    });

    test('bildirim gösterilemezse SOS gösterildi sayılmaz: sonraki yanıtta yeniden denenir', () async {
      gosterimHatasi = 1;
      await SosYedekBildirimi.yanitGeldi(yanit([sos(41)]));
      expect(gosterilen(), isEmpty);
      await SosYedekBildirimi.yanitGeldi(yanit([sos(41)]));
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(41)]);
    });

    test('LocationUploader başarılı gönderimin yanıtını yedeğe iletir', () async {
      LocationUploader.testIcinSifirla(
        api: Api(client: MockClient((r) async => http.Response(jsonEncode(yanit([sos(43)])), 200))),
      );
      await LocationUploader.add(konum(DateTime.utc(2026, 12, 9, 10)), force: true);
      await pumpEventQueue();
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(43)]);
    });
  });

  group('dönemsel denetim', () {
    test('aralık dolmadan yeniden sorulmaz; konum yanıtı da denetim sayılır', () async {
      gelenler = [sos(50)];
      await SosYedekBildirimi.denetle();
      expect(istekler, ['/sos/incoming']);
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(50)]);

      saat = saat.add(const Duration(seconds: 30));
      await SosYedekBildirimi.denetle();
      expect(istekler, hasLength(1), reason: '30 sn önce sorulmuştu');

      saat = saat.add(SosYedekBildirimi.denetimAraligi);
      await SosYedekBildirimi.yanitGeldi(yanit([]));
      saat = saat.add(const Duration(seconds: 20));
      await SosYedekBildirimi.denetle();
      expect(istekler, hasLength(1), reason: 'az önceki konum yanıtı listeyi getirdi');

      saat = saat.add(SosYedekBildirimi.denetimAraligi);
      await SosYedekBildirimi.denetle();
      expect(istekler, hasLength(2));
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(50)], reason: 'aynı SOS yeniden çalmaz');
    });

    test('oturum yoksa istek atılmaz; anahtarlık okunamazsa ya da ağ hatasında sessizce geçer', () async {
      kc.depo.remove('an_token');
      await SosYedekBildirimi.denetle();
      expect(istekler, isEmpty);

      kc.depo['an_token'] = 'T';
      kc.kilitli = true;
      saat = saat.add(SosYedekBildirimi.denetimAraligi);
      await SosYedekBildirimi.denetle();
      expect(istekler, isEmpty);

      kc.kilitli = false;
      SosYedekBildirimi.testIcinSifirla(api: Api(client: MockClient((_) async => throw http.ClientException('ağ yok'))), saat: () => saat);
      await SosYedekBildirimi.denetle();
      expect(gosterilen(), isEmpty);
    });
  });

  group('yineleme önleme', () {
    test('başka yolun (push, uygulama içi yoklama) işaretlediği SOS gösterilmez', () async {
      expect(await SosYedekBildirimi.isaretle(60), isTrue);
      expect(await SosYedekBildirimi.isaretle(60), isFalse);
      await SosYedekBildirimi.yanitGeldi(yanit([sos(60), sos(61)]));
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(61)]);
      expect(await SosYedekBildirimi.isaretle(61), isFalse, reason: 'yedeğin gösterdiği SOS diğer yollar için de gösterildi');
    });

    test('kayıtlar 3 gün sonra ve en çok 100 tane tutulur', () async {
      for (var i = 1; i <= 120; i++) {
        await SosYedekBildirimi.isaretle(i);
      }
      final kayit = jsonDecode((await SharedPreferencesAsync().getString('an_sos_gosterilen'))!) as Map;
      expect(kayit.length, 100);
      expect(kayit.containsKey('120'), isTrue);
      expect(kayit.containsKey('1'), isFalse, reason: 'en eskiler düşer');

      saat = saat.add(const Duration(days: 3, minutes: 1));
      await SosYedekBildirimi.isaretle(500);
      final yeni = jsonDecode((await SharedPreferencesAsync().getString('an_sos_gosterilen'))!) as Map;
      expect(yeni.keys, ['500']);
    });

    test('push çalışırken (Android) yeni SOS önce push\'a bırakılır; 2 dk içinde gelmediyse yedek gösterir', () async {
      await SosYedekBildirimi.pushDurumu(true);
      await SosYedekBildirimi.yanitGeldi(yanit([sos(70, once: const Duration(seconds: 20))]));
      expect(gosterilen(), isEmpty, reason: 'push birkaç saniyede gelir ve işaretler');
      await SosYedekBildirimi.yanitGeldi(yanit([sos(70, once: const Duration(minutes: 3))]));
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(70)]);

      await SosYedekBildirimi.pushDurumu(false);
      await SosYedekBildirimi.yanitGeldi(yanit([sos(71, once: const Duration(seconds: 5))]));
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(70), SosYedekBildirimi.bildirimNo(71)]);
    });

    test('iOS\'ta push çalışırken yedek hiç göstermez (arka plan push\'u işaretleyemez)', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      FlutterLocalNotificationsPlatform.instance = IOSFlutterLocalNotificationsPlugin();
      await SosYedekBildirimi.pushDurumu(true);
      await SosYedekBildirimi.yanitGeldi(yanit([sos(72, once: const Duration(minutes: 10))]));
      expect(gosterilen(), isEmpty);
      await SosYedekBildirimi.pushDurumu(false);
      await SosYedekBildirimi.yanitGeldi(yanit([sos(72, once: const Duration(minutes: 10))]));
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(72)]);
    });

    test('push kaydı başarılı olunca durum cihaza yazılır, kapatılınca silinir', () async {
      PushService.arka = _SahteArka();
      await PushService.enable(Api(client: istemci()), izinIste: false);
      await pumpEventQueue();
      expect(await SosYedekBildirimi.pushCalisiyor(), isTrue);
      await PushService.disable();
      await pumpEventQueue();
      expect(await SosYedekBildirimi.pushCalisiyor(), isFalse);
    });

    test('push verisinden SOS kimliği (ref_id) okunur', () {
      expect(PushService.sosKimligi({'type': 'sos', 'ref_id': '41'}), 41);
      expect(PushService.sosKimligi({'type': 'sos', 'ref_id': 41}), 41);
      expect(PushService.sosKimligi({'type': 'arrive', 'ref_id': '41'}), isNull);
      expect(PushService.sosKimligi({'type': 'sos'}), isNull);
    });
  });

  group('push çalışırken dönemsel denetim', () {
    test('iOS: push çalışıyorsa istek hiç atılmaz (yanıt nasılsa gösterilmezdi)', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await SosYedekBildirimi.pushDurumu(true);
      gelenler = [sos(80)];
      await SosYedekBildirimi.denetle();
      saat = saat.add(SosYedekBildirimi.denetimAraligi);
      await SosYedekBildirimi.denetle();
      expect(istekler, isEmpty);

      await SosYedekBildirimi.pushDurumu(false);
      saat = saat.add(SosYedekBildirimi.denetimAraligi);
      await SosYedekBildirimi.denetle();
      expect(istekler, ['/sos/incoming'], reason: 'push yoksa dakikada bir sorulur');
    });

    test('Android: push çalışıyorsa nabız aralığında bir yedek denetim (sunucuda FCM kapalı olabilir)', () async {
      await SosYedekBildirimi.pushDurumu(true);
      await SosYedekBildirimi.denetle();
      expect(istekler, hasLength(1));
      for (var i = 0; i < 5; i++) {
        saat = saat.add(SosYedekBildirimi.denetimAraligi);
        await SosYedekBildirimi.denetle();
      }
      expect(istekler, hasLength(1), reason: 'push çalışırken dakikada bir sorulmaz');
      saat = saat.add(const Duration(minutes: AppConfig.heartbeatMinutes - 5));
      await SosYedekBildirimi.denetle();
      expect(istekler, hasLength(2));

      await SosYedekBildirimi.pushDurumu(false);
      saat = saat.add(SosYedekBildirimi.denetimAraligi);
      await SosYedekBildirimi.denetle();
      expect(istekler, hasLength(3), reason: 'push kapanınca yeniden dakikada bir');
    });
  });

  group('art arda basma (aynı etkin SOS)', () {
    test('yeni basış yeniden çalar; aynı basışın öbür çemberdeki kopyası çalmaz', () async {
      final t = DateTime.utc(2026, 12, 9, 9, 50);
      expect(await SosYedekBildirimi.isaretle(90, t), isTrue);
      expect(await SosYedekBildirimi.isaretle(90, t.add(const Duration(seconds: 1))), isFalse, reason: 'aynı basış, ikinci çember');
      expect(await SosYedekBildirimi.isaretle(90, t), isFalse);
      expect(await SosYedekBildirimi.isaretle(90, t.add(const Duration(minutes: 2))), isTrue, reason: 'yeniden basıldı');
      expect(await SosYedekBildirimi.isaretle(90, t.add(const Duration(minutes: 1))), isFalse, reason: 'eski basış geç geldi');
      expect(await SosYedekBildirimi.isaretle(90), isFalse, reason: 'zamansız işaret yalnızca ilk gösterimde');
    });

    test('yedek: son basış zamanı (pressed_at) ilerleyince aynı SOS yeniden çalar', () async {
      await SosYedekBildirimi.yanitGeldi(yanit([sos(91, once: const Duration(minutes: 5))]));
      await SosYedekBildirimi.yanitGeldi(yanit([sos(91, once: const Duration(minutes: 5), basis: const Duration(minutes: 5))]));
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(91)], reason: 'aynı basış');
      await SosYedekBildirimi.yanitGeldi(yanit([sos(91, once: const Duration(minutes: 5), basis: const Duration(seconds: 30))]));
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(91), SosYedekBildirimi.bildirimNo(91)], reason: 'yeniden basıldı');
    });

    test('push çalışırken (Android) yeni basış da önce push\'a bırakılır', () async {
      await SosYedekBildirimi.pushDurumu(true);
      await SosYedekBildirimi.yanitGeldi(yanit([sos(92, once: const Duration(minutes: 10))]));
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(92)]);
      await SosYedekBildirimi.yanitGeldi(yanit([sos(92, once: const Duration(minutes: 10), basis: const Duration(seconds: 20))]));
      expect(gosterilen(), hasLength(1), reason: 'push birkaç saniyede gelir');
      await SosYedekBildirimi.yanitGeldi(yanit([sos(92, once: const Duration(minutes: 10), basis: const Duration(minutes: 3))]));
      expect(gosterilen(), hasLength(2));
    });
  });

  group('push yolları', () {
    RemoteMessage mesaj(int sosId, {int eventId = 500, Duration once = Duration.zero}) => RemoteMessage(
          data: {
            'type': 'sos',
            'ref_id': '$sosId',
            'event_id': '$eventId',
            'circle_id': '7',
            'actor_id': '2',
            'created_at': sunucuSaati.subtract(once).toIso8601String(),
          },
          notification: const RemoteNotification(title: '🚨 Can yardım istiyor!', body: 'SOS'),
        );

    test('ön planda gelen SOS push\'u gösterilir ve işaretlenir; yedek yeniden çalmaz', () async {
      await PushService.onPlanMesaji(mesaj(95));
      expect(gosterilen(), [500]);
      await SosYedekBildirimi.yanitGeldi(yanit([sos(95, once: const Duration(minutes: 3), basis: Duration.zero)]));
      expect(gosterilen(), [500], reason: 'push gösterdi');
    });

    test('yedeğin gösterdiği SOS\'un push\'u ön planda yeniden çalmaz; yeni basışın push\'u çalar', () async {
      await SosYedekBildirimi.yanitGeldi(yanit([sos(96, once: const Duration(minutes: 3), basis: const Duration(minutes: 3))]));
      await PushService.onPlanMesaji(mesaj(96, eventId: 501, once: const Duration(minutes: 3)));
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(96)]);
      await PushService.onPlanMesaji(mesaj(96, eventId: 502));
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(96), 502]);
    });

    test('arka planda gelen SOS push\'u (sistem gösterdi) işaretlenir; yedek yeniden çalmaz', () async {
      await PushService.arkaPlanMesaji(mesaj(97).data);
      await SosYedekBildirimi.yanitGeldi(yanit([sos(97, once: const Duration(minutes: 3), basis: Duration.zero)]));
      expect(gosterilen(), isEmpty);
      expect(await SosYedekBildirimi.isaretle(97, sunucuSaati.subtract(const Duration(seconds: 2))), isFalse);
    });
  });

  group('arka plan zamanlayıcıları (uygulama kapalı, telefon hareketsiz)', () {
    late List<MethodCall> servisCagrilari;

    void ortak() {
      GeolocatorPlatform.instance = _HareketsizKonum();
      LocationUploader.testIcinSifirla(api: Api(client: istemci()));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter_foreground_task/methods'),
        (c) async {
          servisCagrilari.add(c);
          return null;
        },
      );
    }

    setUp(() => servisCagrilari = []);

    /// Bekleyen istekler/mikro görevler biter (sahte saat ilerlemez)
    Future<void> bosalt(WidgetTester t) async {
      for (var i = 0; i < 20; i++) {
        await t.pump();
      }
    }

    testWidgets('Android ön plan servisi SOS\'u dakikada bir sorar; servis kapanınca durur', (t) async {
      ortak();
      gelenler = [sos(98)];
      final servis = LocationTaskHandler();
      // Dil seçimi eski tercih deposundan okunur
      SharedPreferences.setMockInitialValues({});
      unawaited(servis.onStart(DateTime.now(), TaskStarter.developer));
      await bosalt(t);
      final ilk = istekler.where((y) => y == '/sos/incoming').length;
      for (var i = 0; i < 5; i++) {
        saat = saat.add(SosYedekBildirimi.denetimAraligi);
        await t.pump(SosYedekBildirimi.denetimAraligi);
        await bosalt(t);
      }
      final sorgular = istekler.where((y) => y == '/sos/incoming').length - ilk;
      expect(sorgular, 5, reason: 'nabız 10 dk; SOS dakikada bir sorulur');
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(98)]);

      unawaited(servis.onDestroy(DateTime.now(), false));
      await bosalt(t);
      final kapaninca = istekler.length;
      saat = saat.add(const Duration(minutes: 5));
      await t.pump(const Duration(minutes: 5));
      await bosalt(t);
      expect(istekler.length, kapaninca, reason: 'servis kapandı: zamanlayıcı da durdu');
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('iOS: arka planda (süreç konumla canlı) SOS dakikada bir sorulur; öndeyken sorulmaz', (t) async {
      ortak();
      FlutterLocalNotificationsPlatform.instance = IOSFlutterLocalNotificationsPlugin();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('ailemnerede/konum'),
        (c) async => true,
      );
      gelenler = [sos(99)];
      SharedPreferences.setMockInitialValues({});
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      unawaited(LocationService.start());
      await bosalt(t);
      saat = saat.add(SosYedekBildirimi.denetimAraligi);
      await t.pump(const Duration(minutes: 1));
      await bosalt(t);
      expect(istekler.where((y) => y == '/sos/incoming'), isEmpty, reason: 'öndeyken uygulama içi yoklama gösterir');

      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      for (var i = 0; i < 3; i++) {
        saat = saat.add(SosYedekBildirimi.denetimAraligi);
        await t.pump(const Duration(minutes: 1));
        await bosalt(t);
      }
      expect(istekler.where((y) => y == '/sos/incoming'), hasLength(3));
      expect(gosterilen(), [SosYedekBildirimi.bildirimNo(99)]);
      unawaited(LocationService.stop());
      await bosalt(t);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });

  test('SOS bildirimine dokununca kişi haritada açılır (push ve uygulama içi aynı)', () {
    expect(BildirimYonlendirme.yuk('sos', 5, uyeId: 9), 'uye:5:9');
    expect(BildirimYonlendirme.veridenUye({'type': 'sos', 'circle_id': '5', 'actor_id': '9'}), (cember: 5, uye: 9));
  });
}
