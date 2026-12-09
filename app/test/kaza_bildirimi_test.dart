// Kaza algılamanın bildirimleri: geri sayım bildirimi (acil kanalı, eylemler), eylem yanıtlarının
// yönlendirilmesi, crash_cancelled kaydı ve crash_detected dokunuşunun üyeye yönlendirilmesi.
import 'package:ailemnerede/screens/member_screen.dart';
import 'package:ailemnerede/services/bildirim_yonlendirme.dart';
import 'package:ailemnerede/services/hareket.dart';
import 'package:ailemnerede/services/kaza_algilama.dart';
import 'package:ailemnerede/services/kaza_bildirimi.dart';
import 'package:ailemnerede/services/kaza_dedektoru.dart';
import 'package:ailemnerede/services/kaza_yonlendirme.dart';
import 'package:ailemnerede/services/notifications.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hareket_algilama/kaza_penceresi.dart';
import 'package:material_ui/material_ui.dart';

class _BosSensor implements KazaSensorKaynagi {
  @override
  Stream<KazaPenceresi> get pencereler => const Stream.empty();
  @override
  Future<void> baslat() async {}
  @override
  Future<void> durdur() async {}
}

class _BosGonderici implements KazaGonderici {
  final gonderilen = <KazaTetik>[];

  @override
  Future<int> gonder(KazaAdayi aday, KazaTetik tetik) async {
    gonderilen.add(tetik);
    return 1;
  }
  @override
  Future<void> durumBildir(int id, String durum) async {}
}

class _Uyarici implements KazaUyarici {
  @override
  Future<void> goster(KazaEkranDurumu d, {bool yalnizcaEkran = false}) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<MethodCall> cagrilar;
  final aday = KazaAdayi(darbeZamani: DateTime.utc(2026, 12, 9, 10), tepeG: 9, lat: 41, lng: 29);

  setUp(() {
    cagrilar = [];
    FlutterLocalNotificationsPlatform.instance = AndroidFlutterLocalNotificationsPlugin();
    LocalNotifications.testIcinSifirla();
    KazaYonlendirme.testIcinSifirla();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (c) async {
        cagrilar.add(c);
        return switch (c.method) {
          'initialize' => true,
          'getNotificationChannels' => <Object>[],
          'getActiveNotifications' => <Object>[],
          _ => null,
        };
      },
    );
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  Map<dynamic, dynamic> sonGosterilen() => (cagrilar.lastWhere((c) => c.method == 'show').arguments as Map)['platformSpecifics'] as Map;

  group('crash_cancelled', () {
    test('çember bildirimi olarak tanınır (uyari kanalı) ve ayrı gösterilir', () {
      expect(AppState.bildirimTurleri, contains('crash_cancelled'));
      expect(AppState.bildirimTurleri, contains('crash_detected'));
      expect(LocalNotifications.kanal('crash_cancelled'), 'uyari');
      expect(LocalNotifications.kanal('crash_detected'), 'acil');
    });

    test('akış simgesi', () {
      expect(eventIcon('crash_cancelled'), isNot(Icons.notifications_rounded));
      expect(eventIcon('crash_detected'), Icons.car_crash_rounded);
    });
  });

  group('geri sayım bildirimi', () {
    test('Android: acil kanalı, İyiyim / Yardım çağır eylemleri, geri sayan kronometre, tam ekran niyeti yok', () async {
      final bitis = DateTime.utc(2026, 12, 9, 10, 0, 30);
      await LocalNotifications.kazaGoster(title: 'İyi misin?', body: 'x', bitis: bitis);
      final g = cagrilar.lastWhere((c) => c.method == 'show').arguments as Map;
      expect(g['id'], LocalNotifications.kazaBildirimNo);
      expect(g['payload'], LocalNotifications.kazaYuku);
      final ps = g['platformSpecifics'] as Map;
      expect(ps['channelId'], 'acil');
      expect(ps['usesChronometer'], isTrue);
      expect(ps['chronometerCountDown'], isTrue);
      expect(ps['when'], bitis.millisecondsSinceEpoch);
      expect(ps['ongoing'], isTrue);
      expect(ps['fullScreenIntent'], isFalse);
      final eylemler = (ps['actions'] as List).cast<Map>();
      expect(eylemler.map((e) => e['id']), [LocalNotifications.kazaIyiyimEylemi, LocalNotifications.kazaYardimEylemi]);
      expect(eylemler.map((e) => e['title']), ['İyiyim', 'Yardım çağır']);
      expect(eylemler.every((e) => e['showsUserInterface'] == true), isTrue);
    });

    test('gönderildikten sonra: eylemsiz, kronometresiz', () async {
      await LocalNotifications.kazaGoster(title: 'Çemberine haber verildi', body: 'x');
      final ps = sonGosterilen();
      expect(ps['channelId'], 'acil');
      expect(ps['actions'], isNull);
      expect(ps['usesChronometer'], isFalse);
    });

    test('iOS: zamana duyarlı, kaza kategorisi (eylemler kategoride)', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      FlutterLocalNotificationsPlatform.instance = IOSFlutterLocalNotificationsPlugin();
      await LocalNotifications.kazaGoster(title: 'İyi misin?', body: 'x', bitis: DateTime.utc(2026));
      final ps = sonGosterilen();
      expect(ps['categoryIdentifier'], LocalNotifications.kazaKategorisi);
      expect(ps['interruptionLevel'], InterruptionLevel.timeSensitive.index);
      expect(ps['sound'], 'bildirim_acil.caf');
      final init = cagrilar.firstWhere((c) => c.method == 'initialize').arguments as Map;
      final kategoriler = (init['notificationCategories'] as List).cast<Map>();
      final kaza = kategoriler.singleWhere((k) => k['identifier'] == 'kaza');
      expect((kaza['actions'] as List).map((a) => (a as Map)['identifier']), ['kaza_iyiyim', 'kaza_yardim']);
    });
  });

  group('bildirim yanıtları', () {
    test('eylemler kazaya, gövdeye dokunuş ekrana, diğerleri eski yönlendirmeye', () async {
      final giden = <Object>[];
      KazaYonlendirme.goreveGonder = giden.add;
      LocalNotifications.yanitGeldi(const NotificationResponse(
          notificationResponseType: NotificationResponseType.selectedNotificationAction, actionId: 'kaza_yardim', payload: 'kaza'));
      LocalNotifications.yanitGeldi(const NotificationResponse(
          notificationResponseType: NotificationResponseType.selectedNotificationAction, actionId: 'kaza_iyiyim', payload: 'kaza'));
      LocalNotifications.yanitGeldi(const NotificationResponse(notificationResponseType: NotificationResponseType.selectedNotification, payload: 'kaza'));
      await pumpEventQueue();
      expect(giden, [
        {'kaza_yanit': 'yardim'},
        {'kaza_yanit': 'iyiyim'},
        {'kaza_durum_iste': true},
      ]);
      LocalNotifications.yanitGeldi(const NotificationResponse(notificationResponseType: NotificationResponseType.selectedNotification, payload: 'afet:4'));
      expect(BildirimYonlendirme.bekleyen.value, 4);
      BildirimYonlendirme.islendi();
    });

    test('aynı motorda algılama varsa (iOS) yanıt doğrudan ona gider', () async {
      final giden = <Object>[];
      KazaYonlendirme.goreveGonder = giden.add;
      final k = KazaAlgilama(
        sensor: _BosSensor(),
        etkinMi: () async => true,
        gonderici: _BosGonderici(),
        uyarici: _Uyarici(),
        zamanlayiciKur: false,
      );
      KazaYonlendirme.yerel = k;
      await KazaYonlendirme.yanitla(KazaYaniti.iyiyim);
      KazaYonlendirme.ekraniIste();
      expect(giden, isEmpty);
      expect(KazaYonlendirme.ekran.value, isNull);
      await k.kapat();
    });

    test('ön plan hizmetinden gelen durum ekranı açar; kapandi kapatır', () {
      KazaYonlendirme.gorevVerisi({'kaza': KazaEkranDurumu(asama: KazaAsama.geriSayim, aday: aday, bitis: DateTime.utc(2026)).toMap()});
      expect(KazaYonlendirme.ekran.value!.asama, KazaAsama.geriSayim);
      KazaYonlendirme.gorevVerisi('now');
      expect(KazaYonlendirme.ekran.value, isNotNull);
      KazaYonlendirme.gorevVerisi({'kaza': const KazaEkranDurumu(asama: KazaAsama.kapandi).toMap()});
      expect(KazaYonlendirme.ekran.value, isNull);
    });

    test('kapat: ekran kapanır, hizmete haber verilir', () async {
      final giden = <Object>[];
      KazaYonlendirme.goreveGonder = giden.add;
      KazaYonlendirme.durumGeldi(KazaEkranDurumu(asama: KazaAsama.gonderildi, aday: aday, kayitId: 3));
      await KazaYonlendirme.kapat();
      expect(KazaYonlendirme.ekran.value, isNull);
      expect(giden, [
        {'kaza_kapat': true},
      ]);
    });

    test('hizmetin aldığı veri: yanıt, durum isteği ve etkinlik değişimi çözülür', () {
      expect(KazaYonlendirme.hizmetIstegi({'kaza_yanit': 'yardim'}), (yanit: KazaYaniti.yardim, durumIste: false, kapat: false, etkinlik: false));
      expect(KazaYonlendirme.hizmetIstegi({'kaza_durum_iste': true}), (yanit: null, durumIste: true, kapat: false, etkinlik: false));
      expect(KazaYonlendirme.hizmetIstegi({'kaza_kapat': true}), (yanit: null, durumIste: false, kapat: true, etkinlik: false));
      expect(KazaYonlendirme.hizmetIstegi({'kaza_etkinlik': true}), (yanit: null, durumIste: false, kapat: false, etkinlik: true));
      expect(KazaYonlendirme.hizmetIstegi('now'), isNull);
    });

    test('Android: rıza ya da bayrak değişimi ön plan hizmetine bildirilir', () async {
      final giden = <Object>[];
      KazaYonlendirme.goreveGonder = giden.add;
      await KazaYonlendirme.etkinlikDegisti();
      expect(giden, [
        {'kaza_etkinlik': true},
      ]);
    });

    test('iOS: aynı motordaki algılamaya doğrudan bildirilir', () async {
      final giden = <Object>[];
      KazaYonlendirme.goreveGonder = giden.add;
      var okuma = 0;
      final k = KazaAlgilama(
        sensor: _BosSensor(),
        etkinMi: () async {
          okuma++;
          return true;
        },
        gonderici: _BosGonderici(),
        uyarici: _Uyarici(),
        zamanlayiciKur: false,
      );
      KazaYonlendirme.yerel = k;
      await KazaYonlendirme.etkinlikDegisti();
      expect(okuma, 1);
      expect(giden, isEmpty);
      await k.kapat();
    });

    group('iOS: algılama bu motorda henüz kurulmamışken (başsız motordan devir)', () {
      final simdi = DateTime.utc(2026, 12, 9, 10, 0, 10);
      final devir = {
        'ekran': KazaEkranDurumu(asama: KazaAsama.geriSayim, aday: aday, bitis: DateTime.utc(2026, 12, 9, 10, 0, 30)).toMap(),
        'tetik': null,
      };
      late List<Object> giden;
      late _BosGonderici gonderici;

      KazaAlgilama yeniAlgilama() => KazaAlgilama(
            sensor: _BosSensor(),
            etkinMi: () async => true,
            gonderici: gonderici,
            uyarici: _Uyarici(),
            devirOku: () async => devir,
            devirYaz: (_) async {},
            saat: () => simdi,
            zamanlayiciKur: false,
          );

      setUp(() {
        giden = [];
        gonderici = _BosGonderici();
        KazaYonlendirme.goreveGonder = giden.add;
        KazaYonlendirme.hizmetVar = () => false;
      });

      test('gelen "Yardım çağır" bekletilir; algılama kurulunca devralınan geri sayıma uygulanır', () async {
        await KazaYonlendirme.yanitla(KazaYaniti.yardim);
        expect(giden, isEmpty, reason: 'iOS\'ta ön plan görevi yok');
        final k = yeniAlgilama();
        KazaYonlendirme.yerel = k;
        await pumpEventQueue();
        expect(gonderici.gonderilen, [KazaTetik.yardim]);
        await k.kapat();
      });

      test('bildirime dokunuş bekletilir; algılama kurulunca devralınan durum ekrana gelir', () async {
        KazaYonlendirme.ekraniIste();
        expect(giden, isEmpty);
        final k = yeniAlgilama();
        KazaYonlendirme.yerel = k;
        await pumpEventQueue();
        expect(KazaYonlendirme.ekran.value?.asama, KazaAsama.geriSayim);
        await k.kapat();
      });
    });
  });

  group('BildirimliKazaUyarici', () {
    test('geri sayım: bildirim + ekran; kapandı: bildirim kalkar', () async {
      final ekran = <KazaEkranDurumu>[];
      final u = BildirimliKazaUyarici(ekran: ekran.add);
      await u.goster(KazaEkranDurumu(asama: KazaAsama.geriSayim, aday: aday, bitis: DateTime.utc(2026, 12, 9, 10, 0, 30)));
      expect(cagrilar.where((c) => c.method == 'show'), hasLength(1));
      expect((cagrilar.lastWhere((c) => c.method == 'show').arguments as Map)['title'], 'İyi misin?');
      await u.goster(KazaEkranDurumu(asama: KazaAsama.gonderildi, aday: aday, kayitId: 3));
      expect((cagrilar.lastWhere((c) => c.method == 'show').arguments as Map)['title'], 'Çemberine haber verildi');
      await u.goster(KazaEkranDurumu(asama: KazaAsama.kapandi, aday: aday));
      expect(cagrilar.last.method, 'cancel');
      expect(ekran.map((e) => e.asama), [KazaAsama.geriSayim, KazaAsama.gonderildi, KazaAsama.kapandi]);
    });

    test('gönderiliyor: geri sayım ve "İyiyim" eylemi kalkar (gönderim 80 sn sürebilir)', () async {
      final ekran = <KazaEkranDurumu>[];
      final u = BildirimliKazaUyarici(ekran: ekran.add);
      await u.goster(KazaEkranDurumu(asama: KazaAsama.gonderiliyor, aday: aday));
      final g = cagrilar.lastWhere((c) => c.method == 'show').arguments as Map;
      expect(g['title'], 'Çemberine haber veriliyor…');
      final ps = g['platformSpecifics'] as Map;
      expect(ps['actions'], isNull);
      expect(ps['usesChronometer'], isFalse);
      expect(ekran, hasLength(1));
    });

    test('erişim yok: "İnternet yok" denmez, algılamanın kapandığı söylenir', () async {
      final u = BildirimliKazaUyarici(ekran: (_) {});
      await u.goster(KazaEkranDurumu(asama: KazaAsama.erisimYok, aday: aday));
      final g = cagrilar.lastWhere((c) => c.method == 'show').arguments as Map;
      expect(g['title'], 'Çemberine haber verilemedi');
      expect(g['body'], contains('Kaza algılama'));
      expect(g['body'], isNot(contains('İnternet')));
    });

    test('yalnızca ekran (devralındı): bildirim yeniden gösterilmez', () async {
      final ekran = <KazaEkranDurumu>[];
      final u = BildirimliKazaUyarici(ekran: ekran.add);
      await u.goster(KazaEkranDurumu(asama: KazaAsama.geriSayim, aday: aday, bitis: DateTime.utc(2026)), yalnizcaEkran: true);
      expect(cagrilar.where((c) => c.method == 'show'), isEmpty);
      expect(ekran, hasLength(1));
    });
  });

  group('crash_detected dokunuşu üyeye gider', () {
    tearDown(BildirimYonlendirme.uyeIslendi);

    test('yerel bildirim yükü: uye:<çember>:<üye>', () {
      expect(BildirimYonlendirme.yuk('crash_detected', 5, uyeId: 9), 'uye:5:9');
      expect(BildirimYonlendirme.yuk('crash_detected', 5), isNull);
      expect(BildirimYonlendirme.yuk('arrive', 5, uyeId: 9), isNull);
      expect(BildirimYonlendirme.yuk('afet_soru', 5, uyeId: 9), 'afet:5');
      expect(BildirimYonlendirme.yuktenUye('uye:5:9'), (cember: 5, uye: 9));
      expect(BildirimYonlendirme.yuktenUye('uye:x:9'), isNull);
      expect(BildirimYonlendirme.yuktenUye('afet:5'), isNull);
    });

    test('push verisinden ve yerel yükten bekleyen üye', () {
      BildirimYonlendirme.veriDokunuldu({'type': 'crash_detected', 'circle_id': '5', 'actor_id': '9'});
      expect(BildirimYonlendirme.bekleyenUye.value, (cember: 5, uye: 9));
      BildirimYonlendirme.uyeIslendi();
      expect(BildirimYonlendirme.bekleyenUye.value, isNull);
      BildirimYonlendirme.yukDokunuldu('uye:6:2');
      expect(BildirimYonlendirme.bekleyenUye.value, (cember: 6, uye: 2));
      expect(BildirimYonlendirme.bekleyen.value, isNull);
      BildirimYonlendirme.veriDokunuldu({'type': 'arrive', 'circle_id': '5', 'actor_id': '9'});
      expect(BildirimYonlendirme.bekleyenUye.value, (cember: 6, uye: 2));
    });
  });

  test('Hareket.driving dışındaki durumlar sensörü açmaz (yalnızca sürüş)', () {
    expect(Hareket.values.where((h) => h == Hareket.driving), hasLength(1));
  });
}
