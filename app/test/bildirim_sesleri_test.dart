// Özgün bildirim sesleri: olay türü → kanal → ses eşlemesi, Android kanalları (eskiler kayıttan sonra silinir)
// ve iOS'ta gösterilen bildirimin ses dosyası.
import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/services/notifications.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<MethodCall> cagrilar;
  // Cihazda var olan kanallar ve ekrandaki bildirimler (yerel eklentinin döndürdüğü biçimde)
  late List<Map<String, Object?>> varOlanKanallar;
  late List<Map<String, Object?>> etkinBildirimler;

  Map<String, Object?> kanalHaritasi(String id, Importance onem) => {
    'id': id, 'name': id, 'description': null, 'groupId': null, 'showBadge': true,
    'importance': onem.value, 'bypassDnd': false, 'playSound': true, 'soundSource': null, 'sound': null,
    'enableLights': false, 'enableVibration': true, 'vibrationPattern': null, 'ledColor': 0,
    'audioAttributesUsage': AudioAttributesUsage.notification.value,
  };

  setUp(() {
    cagrilar = [];
    varOlanKanallar = [];
    etkinBildirimler = [];
    LocalNotifications.testIcinSifirla();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (c) async {
        cagrilar.add(c);
        return switch (c.method) {
          'initialize' => true,
          'getNotificationChannels' => varOlanKanallar,
          'getActiveNotifications' => etkinBildirimler,
          _ => null,
        };
      },
    );
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('eşleme', () {
    test('olay türü → kanal (sunucudaki Events::text ile aynı)', () {
      expect(LocalNotifications.kanal('arrive'), 'varis');
      expect(LocalNotifications.kanal('leave'), 'ayrilis');
      expect(LocalNotifications.kanal('trip_completed'), 'surus');
      expect(LocalNotifications.kanal('sos'), 'acil');
      expect(LocalNotifications.kanal('crash_detected'), 'acil');
      for (final t in ['sos_resolved', 'sos_cancelled', 'battery_low', 'member_joined', 'member_left', 'sharing_paused', 'bilinmeyen']) {
        expect(LocalNotifications.kanal(t), 'uyari', reason: t);
      }
    });

    test('gelen kanal adı: eski sunucunun adları ve bilinmeyenler', () {
      expect(LocalNotifications.gecerliKanal('varis'), 'varis');
      expect(LocalNotifications.gecerliKanal('chat'), 'chat');
      expect(LocalNotifications.gecerliKanal('sos'), 'acil');
      expect(LocalNotifications.gecerliKanal('alerts'), 'uyari');
      expect(LocalNotifications.gecerliKanal(null), 'uyari');
      expect(LocalNotifications.gecerliKanal('xyz'), 'uyari');
    });

    test('iOS ses dosyaları (sohbette varsayılan ses)', () {
      expect(LocalNotifications.iosSesi('varis'), 'bildirim_varis.caf');
      expect(LocalNotifications.iosSesi('ayrilis'), 'bildirim_ayrilis.caf');
      expect(LocalNotifications.iosSesi('surus'), 'bildirim_surus.caf');
      expect(LocalNotifications.iosSesi('uyari'), 'bildirim_genel.caf');
      expect(LocalNotifications.iosSesi('acil'), 'bildirim_acil.caf');
      expect(LocalNotifications.iosSesi('chat'), isNull);
    });
  });

  group('Android', () {
    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      FlutterLocalNotificationsPlatform.instance = AndroidFlutterLocalNotificationsPlugin();
    });

    Map<String, Map> kurulanlar() => {
      for (final c in cagrilar.where((c) => c.method == 'createNotificationChannel'))
        (c.arguments as Map)['id']: c.arguments as Map,
    };
    Set<Object?> silinenler() => cagrilar.where((c) => c.method == 'deleteNotificationChannel').map((c) => c.arguments).toSet();

    test('kanallar kendi sesleriyle kurulur; eski kanallar kurulumda silinmez', () async {
      varOlanKanallar = [kanalHaritasi('alerts', Importance.high), kanalHaritasi('sos', Importance.max)];
      await LocalNotifications.init();
      final kurulan = kurulanlar();
      expect(kurulan.keys.toSet(), {'varis', 'ayrilis', 'surus', 'uyari', 'acil', 'chat'});
      expect(kurulan['varis']!['sound'], 'bildirim_varis');
      expect(kurulan['ayrilis']!['sound'], 'bildirim_ayrilis');
      expect(kurulan['surus']!['sound'], 'bildirim_surus');
      expect(kurulan['uyari']!['sound'], 'bildirim_genel');
      expect(kurulan['acil']!['sound'], 'bildirim_acil');
      expect(kurulan['acil']!['audioAttributesUsage'], AudioAttributesUsage.alarm.value);
      expect(kurulan['chat']!['sound'], isNull, reason: 'sohbet cihazın varsayılan sesini kullanır');
      expect(silinenler(), isEmpty, reason: 'sunucu kanal şemasını öğrenene kadar eski adlara gönderir');
    });

    test('cihaz kaydından sonra eski kanallar silinir', () async {
      varOlanKanallar = [kanalHaritasi('alerts', Importance.high), kanalHaritasi('sos', Importance.max)];
      await LocalNotifications.eskiKanallariSil();
      expect(silinenler(), {'alerts', 'sos'});
    });

    test('kullanıcı eski "alerts" kanalını kapattıysa yer bildirimleri kapalı kurulur, SOS açık kalır', () async {
      varOlanKanallar = [kanalHaritasi('alerts', Importance.none), kanalHaritasi('sos', Importance.max)];
      await LocalNotifications.init();
      final k = kurulanlar();
      for (final id in ['varis', 'ayrilis', 'surus', 'uyari']) {
        expect(k[id]!['importance'], Importance.none.value, reason: id);
      }
      expect(k['acil']!['importance'], Importance.max.value);
      expect(k['chat']!['importance'], Importance.defaultImportance.value);
    });

    test('eski "sos" kanalı kapalı olsa da acil kanal açık kurulur (hayati uyarı)', () async {
      varOlanKanallar = [kanalHaritasi('alerts', Importance.high), kanalHaritasi('sos', Importance.none)];
      await LocalNotifications.init();
      final k = kurulanlar();
      expect(k['acil']!['importance'], Importance.max.value);
      expect(k['varis']!['importance'], Importance.high.value);
    });

    test('ekranda bildirimi duran eski kanal silinmez (bildirim kaybolmasın), sonraya kalır', () async {
      varOlanKanallar = [kanalHaritasi('alerts', Importance.high), kanalHaritasi('sos', Importance.max)];
      etkinBildirimler = [{'id': 7, 'channelId': 'sos', 'title': 'SOS', 'body': 'Yardım'}];
      await LocalNotifications.eskiKanallariSil();
      expect(silinenler(), {'alerts'});
    });

    test('dil değişince kanal adları yeni dilde yeniden kurulur (uygulama yeniden başlamadan)', () async {
      Dil.testIcin('tr');
      addTearDown(() => Dil.testIcin('tr'));
      await LocalNotifications.init();
      expect(kurulanlar()['varis']!['name'], 'Varış bildirimleri');
      cagrilar.clear();
      Dil.testIcin('en');
      await pumpEventQueue();
      expect(kurulanlar()['varis']!['name'], 'Arrival alerts');
      expect(kurulanlar()['acil']!['name'], 'SOS and crash alerts');
    });

    test('eski kanal yoksa (yeni kurulum) silme denenmez', () async {
      varOlanKanallar = [kanalHaritasi('varis', Importance.high)];
      await LocalNotifications.init();
      await LocalNotifications.eskiKanallariSil();
      expect(silinenler(), isEmpty);
      expect(kurulanlar()['varis']!['importance'], Importance.high.value);
    });

    test('gösterilen bildirim kanalın sesini taşır', () async {
      await LocalNotifications.show(id: 1, title: 'Okul', body: 'Can vardı.', channel: 'varis');
      final g = cagrilar.lastWhere((c) => c.method == 'show').arguments as Map;
      final ps = g['platformSpecifics'] as Map;
      expect(ps['channelId'], 'varis');
      expect(ps['sound'], 'bildirim_varis');
    });

    test('eski "sos" adı acil kanala gider', () async {
      await LocalNotifications.show(id: 2, title: 'SOS', body: 'Yardım', channel: 'sos');
      final ps = (cagrilar.lastWhere((c) => c.method == 'show').arguments as Map)['platformSpecifics'] as Map;
      expect(ps['channelId'], 'acil');
      expect(ps['sound'], 'bildirim_acil');
    });
  });

  group('iOS', () {
    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      FlutterLocalNotificationsPlatform.instance = IOSFlutterLocalNotificationsPlugin();
    });

    test('yolculuk bildirimi kendi sesiyle', () async {
      await LocalNotifications.show(id: 3, title: '🚗 Ayşe', body: 'Yolculuk bitti', channel: LocalNotifications.kanal('trip_completed'));
      final ps = (cagrilar.lastWhere((c) => c.method == 'show').arguments as Map)['platformSpecifics'] as Map;
      expect(ps['sound'], 'bildirim_surus.caf');
    });

    test('sohbette varsayılan ses', () async {
      await LocalNotifications.show(id: 4, title: '💬 Ayşe', body: 'Merhaba', channel: 'chat');
      final ps = (cagrilar.lastWhere((c) => c.method == 'show').arguments as Map)['platformSpecifics'] as Map;
      expect(ps['sound'], isNull);
    });
  });
}
