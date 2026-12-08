// "Bildirim sesleri" ekranı: her tür için "Dinle" o türün kanalıyla örnek bildirim gösterir
// (gerçek kanal sesi çalar); bildirim izni yoksa uyarı ve ayarlar kısayolu çıkar.
import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/screens/bildirim_sesleri_ekrani.dart';
import 'package:ailemnerede/services/notifications.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late List<MethodCall> bildirimler;
  late List<String> izinCagrilari;

  /// checkPermissionStatus yanıtı (PermissionStatus sırası: 0 denied, 1 granted, 4 permanentlyDenied)
  late int izinDurumu;
  late List<Map<String, Object?>> kanallar;

  Map<String, Object?> kanalHaritasi(String id, Importance onem) => {
    'id': id, 'name': id, 'description': null, 'groupId': null, 'showBadge': true,
    'importance': onem.value, 'bypassDnd': false, 'playSound': true, 'soundSource': null, 'sound': null,
    'enableLights': false, 'enableVibration': true, 'vibrationPattern': null, 'ledColor': 0,
    'audioAttributesUsage': AudioAttributesUsage.notification.value,
  };

  setUp(() {
    Dil.testIcin('tr');
    bildirimler = [];
    izinCagrilari = [];
    izinDurumu = 1;
    kanallar = [];
    LocalNotifications.testIcinSifirla();
    FlutterLocalNotificationsPlatform.instance = AndroidFlutterLocalNotificationsPlugin();
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('dexterous.com/flutter/local_notifications'), (c) async {
      bildirimler.add(c);
      if (c.method == 'getNotificationChannels') return kanallar;
      return c.method == 'initialize' ? true : null;
    });
    m.setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/permissions/methods'), (c) async {
      izinCagrilari.add(c.method);
      if (c.method == 'checkPermissionStatus') return izinDurumu;
      if (c.method == 'requestPermissions') return {for (final p in (c.arguments as List)) p as int: izinDurumu};
      if (c.method == 'openAppSettings') return true;
      return null;
    });
  });

  Map gosterilen() => bildirimler.lastWhere((c) => c.method == 'show').arguments as Map;

  group('LocalNotifications.ornekCal', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('beş tür: varış, ayrılış, yolculuk, genel, SOS', () {
      expect(LocalNotifications.ornekKanallar, ['varis', 'ayrilis', 'surus', 'uyari', 'acil']);
    });

    test('izin varsa türün kanalıyla ve sesiyle örnek bildirim gösterir', () async {
      expect(await LocalNotifications.ornekCal('varis'), OrnekSonuc.calindi);
      final g = gosterilen();
      final ps = g['platformSpecifics'] as Map;
      expect(ps['channelId'], 'varis');
      expect(ps['sound'], 'bildirim_varis');
      expect('${g['title']} ${g['body']}', contains('örnek'));
    });

    test('SOS örneği acil kanaldan', () async {
      expect(await LocalNotifications.ornekCal('acil'), OrnekSonuc.calindi);
      expect((gosterilen()['platformSpecifics'] as Map)['channelId'], 'acil');
    });

    test('her türün ayrı kimliği var (biri ötekini silmez)', () async {
      final kimlikler = <Object?>{};
      for (final k in LocalNotifications.ornekKanallar) {
        await LocalNotifications.ornekCal(k);
        kimlikler.add(gosterilen()['id']);
      }
      expect(kimlikler, hasLength(5));
    });

    test('Android: tür telefonun ayarlarında kapalıysa çalmaz, bunu bildirir', () async {
      kanallar = [kanalHaritasi('varis', Importance.none), kanalHaritasi('ayrilis', Importance.high)];
      expect(await LocalNotifications.ornekCal('varis'), OrnekSonuc.kanalKapali);
      expect(bildirimler.where((c) => c.method == 'show'), isEmpty);
      expect(await LocalNotifications.ornekCal('ayrilis'), OrnekSonuc.calindi);
    });

    test('izin hiç sorulmadıysa sorar', () async {
      izinDurumu = 0;
      expect(await LocalNotifications.ornekCal('surus'), OrnekSonuc.izinYok);
      expect(izinCagrilari, contains('requestPermissions'));
      expect(bildirimler.where((c) => c.method == 'show'), isEmpty);
    });

    test('izin kalıcı reddedildiyse bildirim göstermez', () async {
      izinDurumu = 4;
      expect(await LocalNotifications.ornekCal('varis'), OrnekSonuc.izinYok);
      expect(izinCagrilari, isNot(contains('requestPermissions')));
      expect(bildirimler.where((c) => c.method == 'show'), isEmpty);
    });
  });

  // Platform variant ile: grup düzeyindeki platform ayarı widget testinin sonunda sorun çıkarır
  group('zamanlayıcı', () {
    testWidgets('aynı tür yeniden çalınınca önceki zamanlayıcı yeni örneği erken kaldırmaz', (t) async {
      await LocalNotifications.ornekCal('acil');
      await t.pump(const Duration(seconds: 7));
      await LocalNotifications.ornekCal('acil');
      await t.pump(const Duration(seconds: 2)); // ilk dokunuşun 8 sn'si doldu
      expect(bildirimler.where((c) => c.method == 'cancel'), isEmpty);
      await t.pump(const Duration(seconds: 7)); // ikinci dokunuşun 8 sn'si doldu
      expect(bildirimler.where((c) => c.method == 'cancel'), hasLength(1));
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  group('ekran', () {
    // Platform, widget testlerinde variant ile verilir (test sonunda kendiliğinden sıfırlanır)
    final android = TargetPlatformVariant.only(TargetPlatform.android);
    Future<void> ac(WidgetTester t) => t.pumpWidget(const MaterialApp(home: BildirimSesleriEkrani()));

    testWidgets('her tür listelenir; Dinle o türün sesini çalar', (t) async {
      await ac(t);
      for (final ad in ['Varış', 'Ayrılış', 'Yolculuk tamamlandı', 'Diğer çember bildirimleri', 'SOS']) {
        expect(find.text(ad), findsOneWidget, reason: ad);
      }
      await t.tap(find.byTooltip('Dinle: Ayrılış'));
      await t.pump();
      expect((gosterilen()['platformSpecifics'] as Map)['channelId'], 'ayrilis');
      // Örnek bildirim birkaç saniye sonra kendiliğinden kaldırılır
      await t.pump(const Duration(seconds: 10));
      expect(bildirimler.where((c) => c.method == 'cancel'), isNotEmpty);
    }, variant: android);

    testWidgets('izin yoksa uyarı ve ayarlar kısayolu gösterir', (t) async {
      izinDurumu = 4;
      await ac(t);
      await t.tap(find.byTooltip('Dinle: Varış'));
      await t.pumpAndSettle();
      expect(find.textContaining('Bildirim izni kapalı'), findsOneWidget);
      await t.tap(find.text('Ayarlar'));
      await t.pump();
      expect(izinCagrilari, contains('openAppSettings'));
      await t.pump(const Duration(seconds: 10));
    }, variant: android);

    testWidgets('kapalı tür için ayarlar uyarısı', (t) async {
      kanallar = [kanalHaritasi('surus', Importance.none)];
      await ac(t);
      await t.tap(find.byTooltip('Dinle: Yolculuk tamamlandı'));
      await t.pumpAndSettle();
      expect(find.textContaining('telefonun ayarlarında kapalı'), findsOneWidget);
    }, variant: android);

    testWidgets('SOS açıklaması: Android alarm düzeyi; iOS sessiz anahtarına uyar', (t) async {
      await ac(t);
      expect(find.textContaining('alarm ses düzeyinde'), findsOneWidget);
    }, variant: android);

    testWidgets('iOS: SOS sessiz anahtarına uyar, Odak modunu deler', (t) async {
      FlutterLocalNotificationsPlatform.instance = IOSFlutterLocalNotificationsPlugin();
      await ac(t);
      expect(find.textContaining('alarm ses düzeyinde'), findsNothing);
      expect(find.textContaining('Odak'), findsWidgets);
      expect(find.textContaining('sessiz'), findsWidgets);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('telefonun bildirim ayarlarına kısayol', (t) async {
      await ac(t);
      await t.ensureVisible(find.text('Telefonun bildirim ayarları'));
      await t.tap(find.text('Telefonun bildirim ayarları'));
      await t.pump();
      expect(izinCagrilari, contains('openAppSettings'));
    }, variant: android);
  });
}
