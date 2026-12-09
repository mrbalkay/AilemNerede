// Uygulama içi yenileme ve yerel bildirimler: öne gelince hemen yenileme, arka plan yoklaması,
// bayat olay politikası, başlangıç hatasında geçmişi yeniden göstermeme, yer bildirim ayarları,
// üst üste binmeyen turlar, bütün çemberlerin yoklanması.
import 'dart:convert';

import 'package:ailemnerede/services/notifications.dart';
import 'package:ailemnerede/services/sos_yedek.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:ailemnerede/state/session_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Konum izni yok: LocationService çağrıları zararsız kalır
class _SahteKonum extends GeolocatorPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async => LocationPermission.denied;
}

/// Basit sahte sunucu: çemberler, ayrıntı, yerler ve olaylar
class _Sunucu {
  final istekler = <String>[];
  final olaylar = <int, List<Map<String, dynamic>>>{1: [], 2: []};
  final yerler = <int, List<Map<String, dynamic>>>{1: [], 2: []};
  List<int> cemberler = [1];
  bool paylasim = true;

  /// GET /circles/{id}/disaster yanıtı (etkin kontrol; yoksa null)
  final afet = <int, Map<String, dynamic>?>{};

  /// Bu yola 500 döner
  bool Function(String yol)? hata;

  /// Bu yola JSON yerine HTML (200) döner: otel/kafe ağının giriş sayfası
  bool Function(String yol)? html;

  /// Olay yoklaması bu kadar gecikir
  Duration gecikme = Duration.zero;
  int _sonId = 100;

  Map<String, dynamic> olay(
    int cemberId,
    String tur, {
    Duration once = const Duration(minutes: 1),
    int? aktor = 2,
    int? yer,
    int? ref,
    Map<String, dynamic>? veri,
  }) {
    final e = {
      'id': ++_sonId,
      'circle_id': cemberId,
      'type': tur,
      'actor_id': aktor,
      'place_id': yer,
      'ref_id': ref,
      'data': veri ?? {'name': 'Eş', 'place_name': 'Okul'},
      'title': tur == 'place_created' ? null : 'Başlık $_sonId',
      'body': 'Metin $_sonId',
      'created_at': DateTime.now().toUtc().subtract(once).toIso8601String(),
    };
    olaylar[cemberId]!.add(e);
    return e;
  }

  int yoklamaSayisi([int cemberId = 1]) => istekler.where((r) => r.startsWith('/circles/$cemberId/events?after_id=')).length;

  MockClient istemci() => MockClient((r) async {
        final yol = r.url.path.replaceFirst('/api/v1', '') + (r.url.hasQuery ? '?${r.url.query}' : '');
        istekler.add(yol);
        if (hata?.call(yol) ?? false) return http.Response('{}', 500);
        if (html?.call(yol) ?? false) return http.Response('<html>giriş</html>', 200, headers: {'content-type': 'text/html'});
        Object govde = {};
        final olayMi = RegExp(r'^/circles/(\d+)/events').firstMatch(yol);
        final yerMi = RegExp(r'^/circles/(\d+)/places$').firstMatch(yol);
        final afetMi = RegExp(r'^/circles/(\d+)/disaster$').firstMatch(yol);
        if (yol == '/me') {
          govde = {
            'user': {'id': 1, 'name': 'Ben', 'email': 'a@b.c'},
            'consents': {'push_abroad': false, 'trip_summary': true},
            'circles': [
              for (final c in cemberler) {'id': c, 'name': 'Çember $c', 'role': 'admin', 'sharing_enabled': paylasim},
            ],
          };
        } else if (yol == '/features') {
          govde = {'flags': {}, 'premium': {'active': false}};
        } else if (RegExp(r'^/circles/\d+$').hasMatch(yol)) {
          final id = int.parse(yol.split('/').last);
          govde = {
            'circle': {'id': id, 'name': 'Çember $id', 'my_role': 'admin'},
            'members': [
              {'id': 1, 'name': 'Ben', 'is_me': true},
              {'id': 2, 'name': 'Eş', 'location': {'lat': 41.0, 'lng': 29.0, 'recorded_at': DateTime.now().toUtc().toIso8601String()}},
            ],
          };
        } else if (afetMi != null) {
          govde = {'disaster': afet[int.parse(afetMi.group(1)!)]};
        } else if (yerMi != null) {
          govde = {'places': yerler[int.parse(yerMi.group(1)!)] ?? []};
        } else if (olayMi != null) {
          final cid = int.parse(olayMi.group(1)!);
          final q = r.url.queryParameters;
          final limit = int.tryParse(q['limit'] ?? '') ?? 50;
          final hepsi = olaylar[cid] ?? [];
          List<Map<String, dynamic>> liste;
          if (q.containsKey('after_id')) {
            if (gecikme > Duration.zero) await Future<void>.delayed(gecikme);
            final after = int.parse(q['after_id']!);
            liste = hepsi.where((e) => (e['id'] as int) > after).take(limit).toList();
          } else {
            liste = hepsi.reversed.take(limit).toList();
          }
          govde = {'events': liste};
        }
        return http.Response(jsonEncode(govde), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      });
}

Map<String, dynamic> _yer(int id, int cemberId, {bool varis = true, bool ayrilis = true}) => {
      'id': id,
      'circle_id': cemberId,
      'name': 'Okul',
      'icon': 'school',
      'lat': 41.0,
      'lng': 29.0,
      'radius_m': 150,
      'notify_arrive': varis,
      'notify_leave': ayrilis,
    };

/// Deprem kaynaklı afet kontrolü: [ben] kendi satırım (1 numaralı kullanıcı)
Map<String, dynamic> _afetKontrolu(int cemberId, int id, {bool sorulan = true, String durum = 'pending', int deprem = 3}) => {
      'id': id,
      'circle_id': cemberId,
      'trigger': 'earthquake',
      'is_test': false,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'ended_at': null,
      'started_by': null,
      'earthquake': {'id': deprem, 'source': 'afad', 'magnitude': 5.2, 'location': 'Sındırgı (Balıkesir)', 'lat': 39.2, 'lng': 28.1, 'radius_km': 80},
      'members': [
        {'user_id': 1, 'asked': sorulan, 'status': durum, 'note': null, 'responded_at': null},
        {'user_id': 2, 'asked': true, 'status': 'pending', 'note': null, 'responded_at': null},
      ],
      'counts': {'asked': sorulan ? 2 : 1, 'safe': 0, 'help': 0, 'pending': sorulan ? 2 : 1},
    };

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);

void main() {
  late _Sunucu sunucu;
  late List<MethodCall> bildirimler;

  List<int> gosterilen() => [for (final c in bildirimler) (c.arguments as Map)['id'] as int];

  setUp(() {
    sunucu = _Sunucu();
    bildirimler = [];
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    FlutterSecureStorage.setMockInitialValues({'an_token': 'T', 'an_user_id': '1'});
    SessionStore.testIcinSifirla();
    GeolocatorPlatform.instance = _SahteKonum();
    FlutterLocalNotificationsPlatform.instance = IOSFlutterLocalNotificationsPlugin();
    // iOS yerel konum izleme kanalı (AppDelegate): testte yanıtsız kalmasın
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('ailemnerede/konum'), (c) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (c) async {
        if (c.method == 'show') bildirimler.add(c);
        return true;
      },
    );
  });

  /// AppState'i sahte sunucuyla kurar ve açar
  /// [izinEkraniGecildi]: konum izni ekranı geçilmiş (açılıştan sonra verilir: LocationService'in
  /// statik iş sırası testlerin sahte saat bölgeleri arasında taşınmasın)
  Future<AppState> ac(WidgetTester t, {bool izinEkraniGecildi = false}) async {
    late AppState app;
    http.runWithClient(() => app = AppState(), sunucu.istemci);
    await app.bootstrap();
    await t.pump();
    expect(app.status, AppStatus.ready);
    app.permissionIntroDone = izinEkraniGecildi;
    return app;
  }

  /// Bekleyen istekler/mikro görevler biter (sahte saat ilerlemez)
  Future<void> bosalt(WidgetTester t) async {
    for (var i = 0; i < 20; i++) {
      await t.pump();
    }
  }

  testWidgets('Öne gelince 15 sn beklenmez: ayrıntı, olaylar, yerler hemen yenilenir, Akış yeniden yüklenir', (t) async {
    final app = await ac(t);
    app.setForeground(false);
    await t.pump(const Duration(minutes: 10));
    sunucu.istekler.clear();
    sunucu.olay(1, 'arrive', once: const Duration(minutes: 2));
    final surum = app.feedVersion;

    app.setForeground(true);
    await bosalt(t);

    expect(sunucu.istekler, contains('/circles/1'));
    expect(sunucu.yoklamaSayisi(), 1, reason: 'olaylar beklemeden sorulur');
    expect(sunucu.istekler, contains('/circles/1/places'), reason: 'yerler de öne gelince yenilenir');
    expect(app.feedVersion, greaterThan(surum), reason: 'Akış sekmesi hemen yeniden yüklenir');
    expect(gosterilen(), [101], reason: 'kaçırılan taze olay hemen bildirilir');
    app.dispose();
  }, variant: _ios);

  testWidgets('Arka planda yoklama durmaz: paylaşım açıkken 60 sn arayla olaylar sorulur ve bildirilir', (t) async {
    final app = await ac(t, izinEkraniGecildi: true);
    expect(app.arkaPlanYoklamasi, isTrue);
    app.setForeground(false);
    sunucu.istekler.clear();
    await t.pump(const Duration(seconds: 30));
    expect(sunucu.yoklamaSayisi(), 0, reason: 'arka planda ön plan aralığı (15 sn) kullanılmaz');
    sunucu.olay(1, 'leave');
    await t.pump(const Duration(seconds: 30));
    await bosalt(t);
    expect(sunucu.yoklamaSayisi(), 1);
    expect(sunucu.istekler, isNot(contains('/circles/1')), reason: 'arka planda yalnızca olaylar sorulur');
    expect(gosterilen(), [101]);
    await t.pump(const Duration(minutes: 5));
    await bosalt(t);
    expect(sunucu.yoklamaSayisi(), 6);
    app.dispose();
  }, variant: _ios);

  testWidgets('Paylaşım kapalıysa (süreç askıya alınır) arka plan zamanlayıcısı kurulmaz', (t) async {
    sunucu.paylasim = false;
    final app = await ac(t, izinEkraniGecildi: true);
    expect(app.arkaPlanYoklamasi, isFalse);
    app.setForeground(false);
    sunucu.istekler.clear();
    await t.pump(const Duration(minutes: 5));
    expect(sunucu.yoklamaSayisi(), 0);
    app.dispose();
  }, variant: _ios);

  testWidgets('Bayat olaylar bildirilmez; taze olanlardan en çok 5 ayrı bildirim, fazlası için özet', (t) async {
    final app = await ac(t);
    app.setForeground(false);
    sunucu.olay(1, 'arrive', once: const Duration(hours: 3)); // 101
    sunucu.olay(1, 'leave', once: const Duration(hours: 2)); // 102
    for (var i = 0; i < 7; i++) {
      sunucu.olay(1, i.isEven ? 'arrive' : 'leave', once: Duration(minutes: 20 - i)); // 103..109
    }
    final surum = app.feedVersion;
    app.setForeground(true);
    await bosalt(t);

    expect(gosterilen(), [105, 106, 107, 108, 109, AppState.ozetBildirimNo]);
    final ozet = bildirimler.last.arguments as Map;
    expect(ozet['title'], '7 yeni bildirim');
    expect(app.feedVersion, greaterThan(surum), reason: 'hepsi Akış\'ta görünür');
    app.dispose();
  }, variant: _ios);

  testWidgets('SOS sınıra takılmaz ve SOS kanalından gösterilir', (t) async {
    final app = await ac(t);
    for (var i = 0; i < 6; i++) {
      sunucu.olay(1, 'arrive');
    }
    sunucu.olay(1, 'sos'); // 107
    await t.pump(AppState.onPlanAraligi);
    await bosalt(t);
    expect(gosterilen(), containsAll([107, AppState.ozetBildirimNo]));
    expect(gosterilen().where((id) => id != AppState.ozetBildirimNo), hasLength(6), reason: '5 olay + SOS');
    app.dispose();
  }, variant: _ios);

  testWidgets('Arka plan servisinin (Firebase\'siz yedek) gösterdiği SOS uygulama içinde yeniden çalmaz', (t) async {
    final app = await ac(t);
    await SosYedekBildirimi.isaretle(55); // servis isolate'i bu SOS'u gösterdi
    sunucu.olay(1, 'sos', ref: 55); // 101
    sunucu.olay(1, 'sos', ref: 56); // 102: henüz kimse göstermedi
    await t.pump(AppState.onPlanAraligi);
    await bosalt(t);
    expect(gosterilen(), [102]);
    expect(await SosYedekBildirimi.isaretle(56), isFalse, reason: 'servis de 56\'yı yeniden göstermez');
    app.dispose();
  }, variant: _ios);

  testWidgets('Aynı etkin SOS\'a yeniden basılınca uygulama içinde yeniden çalar; aynı basışın öbür çemberdeki kopyası çalmaz', (t) async {
    sunucu.cemberler = [1, 2];
    final app = await ac(t);
    sunucu.olay(1, 'sos', ref: 57, once: const Duration(minutes: 3)); // 101
    sunucu.olay(2, 'sos', ref: 57, once: const Duration(minutes: 3)); // 102: aynı basış, ikinci çember
    await t.pump(AppState.onPlanAraligi);
    await bosalt(t);
    expect(gosterilen(), [101]);
    // Sunucu 30 dk içindeki ikinci basışta aynı SOS kimliğiyle yeni olay yazar
    sunucu.olay(1, 'sos', ref: 57, once: Duration.zero); // 103
    sunucu.olay(2, 'sos', ref: 57, once: Duration.zero); // 104
    await t.pump(AppState.onPlanAraligi);
    await bosalt(t);
    expect(gosterilen(), [101, 103], reason: 'yeniden basış yeniden çalar');
    app.dispose();
  }, variant: _ios);

  testWidgets('Açılışta olay başlangıcı alınamazsa geçmiş yeniden bildirilmez; ilk başarılı yoklama yalnızca en yeniyi alır', (t) async {
    for (var i = 0; i < 10; i++) {
      sunucu.olay(1, 'arrive'); // 101..110: hepsi taze ama önceden olmuş
    }
    sunucu.hata = (yol) => yol.contains('/events');
    final app = await ac(t);
    await t.pump(AppState.onPlanAraligi);
    await bosalt(t);
    expect(sunucu.istekler.where((r) => r.contains('after_id=0')), isEmpty, reason: 'after_id=0 bütün geçmişi döndürürdü');

    sunucu.hata = null;
    await t.pump(AppState.onPlanAraligi);
    await bosalt(t);
    expect(sunucu.istekler.last, '/circles/1/events?limit=1');
    expect(sunucu.istekler.where((r) => r.contains('after_id=0')), isEmpty);
    expect(gosterilen(), isEmpty, reason: 'geçmiş olaylar bildirim olarak patlamaz');

    sunucu.olay(1, 'leave'); // 111
    await t.pump(AppState.onPlanAraligi);
    await bosalt(t);
    expect(sunucu.istekler, contains('/circles/1/events?after_id=110&limit=100'));
    expect(gosterilen(), [111]);
    app.dispose();
  }, variant: _ios);

  testWidgets('Soğuk açılışta kayıtlı kimlikten devam edilir: aradaki taze olay bildirilir, bayat olan yalnızca Akış\'ta', (t) async {
    sunucu.olay(1, 'arrive', once: const Duration(days: 1)); // 101 (görüldü)
    sunucu.olay(1, 'leave', once: const Duration(hours: 5)); // 102 bayat
    sunucu.olay(1, 'arrive', once: const Duration(minutes: 5)); // 103 taze
    await SharedPreferencesAsync().setInt('an_last_event_1', 101);
    final app = await ac(t);
    expect(sunucu.istekler.where((r) => r.contains('limit=1')), isEmpty, reason: 'kayıtlı kimlik varken en yeniye atlanmaz');
    await t.pump(AppState.onPlanAraligi);
    await bosalt(t);
    expect(gosterilen(), [103]);
    expect(await SharedPreferencesAsync().getInt('an_last_event_1'), 103);
    app.dispose();
  }, variant: _ios);

  testWidgets('Yer başına bildirim ayarına uyulur; push\'lanmayan olaylar (eski yolculuk, yer eklendi) bildirilmez', (t) async {
    sunucu.yerler[1] = [_yer(7, 1, varis: false)];
    final app = await ac(t);
    sunucu.olay(1, 'arrive', yer: 7); // 101: varış kapalı
    sunucu.olay(1, 'leave', yer: 7); // 102: ayrılış açık
    sunucu.olay(1, 'trip_completed', veri: {'name': 'Eş', 'ended_at': DateTime.now().toUtc().subtract(const Duration(hours: 2)).toIso8601String()}); // 103
    sunucu.olay(1, 'place_created'); // 104
    sunucu.olay(1, 'arrive', aktor: 1, yer: 7); // 105: kendi olayım
    sunucu.istekler.clear();
    await t.pump(AppState.onPlanAraligi);
    await bosalt(t);
    expect(gosterilen(), [102]);
    expect(sunucu.istekler, contains('/circles/1/places'), reason: 'yer olayı gelince yerler yenilenir');
    app.dispose();
  }, variant: _ios);

  testWidgets('Bütün çemberler yoklanır: seçili olmayan çemberin olayı da bildirilir, onun yer ayarı da uygulanır', (t) async {
    sunucu.cemberler = [1, 2];
    sunucu.yerler[2] = [_yer(9, 2, ayrilis: false)];
    final app = await ac(t);
    expect(app.selectedCircleId, 1);
    final surum = app.feedVersion;
    sunucu.olay(2, 'sos'); // 101
    sunucu.olay(2, 'leave', yer: 9); // 102: ayrılış kapalı
    await t.pump(AppState.onPlanAraligi);
    await bosalt(t);
    expect(sunucu.yoklamaSayisi(2), 1);
    expect(gosterilen(), [101]);
    expect(app.feedVersion, surum, reason: 'Akış seçili çemberi gösterir; başka çemberin olayı onu yeniden yüklemez');
    app.dispose();
  }, variant: _ios);

  testWidgets('Turlar üst üste binmez: yavaş yanıtta aynı olay iki kez sorulmaz ve iki kez bildirilmez', (t) async {
    final app = await ac(t);
    sunucu.gecikme = const Duration(seconds: 18);
    sunucu.olay(1, 'arrive'); // 101
    sunucu.istekler.clear();
    await t.pump(AppState.onPlanAraligi); // tur 1 başlar (18 sn sürer)
    await t.pump(AppState.onPlanAraligi); // tur 2 zamanı: tur 1 hâlâ sürüyor
    await t.pump(const Duration(seconds: 5));
    await bosalt(t);
    final sorgular = sunucu.istekler.where((r) => r.contains('after_id=')).toList();
    expect(sorgular, ['/circles/1/events?after_id=0&limit=100']);
    expect(gosterilen(), [101]);
    sunucu.gecikme = Duration.zero;
    await t.pump(AppState.onPlanAraligi);
    await bosalt(t);
    expect(sunucu.istekler.where((r) => r.contains('after_id=')).last, '/circles/1/events?after_id=101&limit=100');
    expect(gosterilen(), [101]);
    app.dispose();
  }, variant: _ios);

  testWidgets('Ayrıntı yenilenemese de (ör. HTML giriş sayfası) olaylar yine sorulur', (t) async {
    final app = await ac(t);
    sunucu.olay(1, 'arrive');
    sunucu.html = (yol) => yol == '/circles/1';
    await t.pump(AppState.onPlanAraligi);
    await bosalt(t);
    expect(sunucu.yoklamaSayisi(), 1);
    expect(gosterilen(), [101]);
    app.dispose();
  }, variant: _ios);

  group('afet modu (push yokken)', () {
    Map<String, dynamic> argumanlar(int i) => (bildirimler[i].arguments as Map).cast<String, dynamic>();

    testWidgets('afet_durum görülünce kontrol sorulur: kişi sorulmuşsa ve yanıt bekliyorsa yerel "İyi misin?" (acil)', (t) async {
      final app = await ac(t);
      sunucu.afet[1] = _afetKontrolu(1, 12);
      sunucu.olay(1, 'afet_durum', aktor: null, ref: 12, veri: {'magnitude': 5.2, 'location': 'Sındırgı (Balıkesir)', 'n': 2}); // 101
      await t.pump(AppState.onPlanAraligi);
      await bosalt(t);

      expect(sunucu.istekler, contains('/circles/1/disaster'));
      expect(gosterilen(), [101]);
      final a = argumanlar(0);
      expect(a['title'], 'İyi misin?');
      expect(a['body'], 'Yakınında 5,2 büyüklüğünde deprem oldu (AFAD). Ailene durumunu bildir.');
      expect(a['payload'], 'afet:1');
      expect(((a['platformSpecifics'] as Map)['sound']), LocalNotifications.iosSesi('acil'), reason: 'acil kanalı');

      // Aynı kontrol için ikinci bildirim yok (yeni bir afet_durum olayı gelse de)
      sunucu.olay(1, 'afet_durum', aktor: null, ref: 12, veri: {'magnitude': 5.2, 'n': 2}); // 102
      await t.pump(AppState.onPlanAraligi);
      await bosalt(t);
      expect(gosterilen(), [101]);
      app.dispose();
    }, variant: _ios);

    testWidgets('kişi sorulmamışsa afet_durum metni (uyarı kanalı); yanıtlamışsa hiç bildirim yok', (t) async {
      sunucu.cemberler = [1, 2];
      final app = await ac(t);
      sunucu.afet[1] = _afetKontrolu(1, 12, sorulan: false);
      sunucu.afet[2] = _afetKontrolu(2, 13, deprem: 4, durum: 'safe');
      sunucu.olay(1, 'afet_durum', aktor: null, ref: 12, veri: {'magnitude': 5.2, 'n': 1}); // 101
      sunucu.olay(2, 'afet_durum', aktor: null, ref: 13, veri: {'magnitude': 4.7, 'n': 2}); // 102
      await t.pump(AppState.onPlanAraligi);
      await bosalt(t);

      expect(gosterilen(), [101]);
      final a = argumanlar(0);
      expect(a['title'], 'Başlık 101');
      expect(a['body'], 'Metin 101');
      expect(a['payload'], 'afet:1');
      expect(((a['platformSpecifics'] as Map)['sound']), LocalNotifications.iosSesi('uyari'));
      app.dispose();
    }, variant: _ios);

    testWidgets('aynı deprem birden çok çemberde: kişi birinde sorulmuşsa tek "İyi misin?", durum özeti gösterilmez', (t) async {
      sunucu.cemberler = [1, 2];
      final app = await ac(t);
      sunucu.afet[1] = _afetKontrolu(1, 12, sorulan: false);
      sunucu.afet[2] = _afetKontrolu(2, 13);
      sunucu.olay(1, 'afet_durum', aktor: null, ref: 12, veri: {'magnitude': 5.2, 'n': 1}); // 101
      sunucu.olay(2, 'afet_durum', aktor: null, ref: 13, veri: {'magnitude': 5.2, 'n': 2}); // 102
      await t.pump(AppState.onPlanAraligi);
      await bosalt(t);

      expect(gosterilen(), [102]);
      expect(argumanlar(0)['title'], 'İyi misin?');
      expect(argumanlar(0)['payload'], 'afet:2');
      app.dispose();
    }, variant: _ios);

    testWidgets('kontrol bitmişse ya da sorulamıyorsa: bitmişse bildirim yok, sunucuya ulaşılamazsa durum metni', (t) async {
      sunucu.cemberler = [1, 2];
      final app = await ac(t);
      sunucu.afet[1] = null; // bitirildi
      sunucu.hata = (yol) => yol == '/circles/2/disaster';
      sunucu.olay(1, 'afet_durum', aktor: null, ref: 12, veri: {'magnitude': 5.2, 'n': 1}); // 101
      sunucu.olay(2, 'afet_durum', aktor: null, ref: 13, veri: {'magnitude': 5.2, 'n': 1}); // 102
      await t.pump(AppState.onPlanAraligi);
      await bosalt(t);

      expect(gosterilen(), [102]);
      expect(argumanlar(0)['title'], 'Başlık 102');
      expect(argumanlar(0)['payload'], 'afet:2');
      app.dispose();
    }, variant: _ios);

    testWidgets('bayat afet_durum bildirilmez ve kontrol sorulmaz', (t) async {
      final app = await ac(t);
      sunucu.afet[1] = _afetKontrolu(1, 12);
      sunucu.olay(1, 'afet_durum', aktor: null, ref: 12, once: const Duration(hours: 2));
      await t.pump(AppState.onPlanAraligi);
      await bosalt(t);
      expect(gosterilen(), isEmpty);
      expect(sunucu.istekler, isNot(contains('/circles/1/disaster')));
      app.dispose();
    }, variant: _ios);
  });
}
