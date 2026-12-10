// Sade görünüm: cihazdaki tercih (bilerek çıkışta sıfırlanır, oturum düşünce kalır), bayrak, Ben'deki satır, ana ekran seçimi,
// sade ekranın öğeleri (durum cümleleri, afet kartı, İyiyim, Yardım çağır, arama, normal görünüme dönüş)
// ve yazı ölçeği.
import 'dart:async';
import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/screens/afet_ekrani.dart';
import 'package:ailemnerede/screens/afet_hazirligi_ekrani.dart';
import 'package:ailemnerede/screens/home_screen.dart';
import 'package:ailemnerede/screens/map_tab.dart' show haritaOdakIstegi;
import 'package:ailemnerede/screens/me_tab.dart';
import 'package:ailemnerede/screens/push_rizasi_sorusu.dart';
import 'package:ailemnerede/screens/sade_ekran.dart';
import 'package:ailemnerede/screens/yolculuk_rizasi.dart';
import 'package:ailemnerede/services/bildirim_yonlendirme.dart';
import 'package:ailemnerede/services/notifications.dart';
import 'package:ailemnerede/services/ota_guncelleme.dart';
import 'package:ailemnerede/services/push.dart';
import 'package:ailemnerede/services/sms_yedek.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:ailemnerede/widgets/ota_bildirimi.dart';
import 'package:ailemnerede/widgets/sos.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'afet_ortak.dart';

/// Konum izni ve servisi sahte (Ben sekmesi ve sade ekran izni okur)
class _SahteKonum extends GeolocatorPlatform {
  LocationPermission izin = LocationPermission.always;
  bool servis = true;

  @override
  Future<bool> isLocationServiceEnabled() async => servis;

  @override
  Future<LocationPermission> checkPermission() async => izin;

  @override
  Future<Position?> getLastKnownPosition({bool forceLocationManager = false}) async => null;
}

String _once(Duration d) => DateTime.now().toUtc().subtract(d).toIso8601String();

/// Sade ekranın üyeleri: Ayşe (ben), Can (Ev'de), Elif (paylaşım kapalı), Mert (konum yok),
/// Zeynep (SOS'ta, şarjı az)
List<Map<String, dynamic>> _uyeler() => [
      {'id': 1, 'name': 'Ayşe', 'is_me': true, 'sharing_enabled': true, 'location': {'lat': 38.42, 'lng': 27.14, 'recorded_at': _once(const Duration(minutes: 1))}},
      {
        'id': 2,
        'name': 'Can',
        'is_me': false,
        'sharing_enabled': true,
        'location': {'lat': 38.43, 'lng': 27.15, 'recorded_at': _once(const Duration(minutes: 3))},
        'place': {'id': 7, 'name': 'Ev', 'icon': 'home'},
      },
      {'id': 3, 'name': 'Elif', 'is_me': false, 'sharing_enabled': false},
      {'id': 4, 'name': 'Mert', 'is_me': false, 'sharing_enabled': true},
      {
        'id': 5,
        'name': 'Zeynep',
        'is_me': false,
        'sharing_enabled': true,
        'sos_id': 9,
        'battery': {'level': 10, 'charging': false},
        'location': {'lat': 38.44, 'lng': 27.16, 'recorded_at': _once(const Duration(minutes: 12))},
      },
    ];

AppState _sadeUygulama(SahteSunucu s, {bool afetBayragi = false, Map<String, dynamic>? disaster, bool sade = true}) {
  final app = afetUygulamasi(s, bayrak: afetBayragi, disaster: disaster)
    ..sadeGorunum = sade
    ..tripSummaryConsent = true
    ..status = AppStatus.ready;
  app.detail = CircleDetail.fromJson({
    'circle': {'id': 1, 'name': 'Ailem', 'my_role': 'admin'},
    'members': _uyeler(),
    'disaster': disaster,
  });
  return app;
}

Member _uye(Map<String, dynamic> j) => Member.fromJson({'name': 'Can', 'is_me': false, 'sharing_enabled': true, ...j});

void main() {
  late SahteSunucu sunucu;
  late _SahteKonum konum;
  late List<Uri> acilanlar;

  setUp(() async {
    await afetKurulum();
    sunucu = SahteSunucu();
    konum = _SahteKonum();
    GeolocatorPlatform.instance = konum;
    acilanlar = [];
    sadeAdresAcici = (u) async {
      acilanlar.add(u);
      return true;
    };
    sadeKonumBulucu = () async => SmsKonumu(lat: 38.42, lng: 27.14, dogruluk: 9, zaman: DateTime(2026, 12, 9, 10));
  });
  tearDown(() {
    afetTemizle();
    sadeAdresAcici = adresAc;
    sadeKonumBulucu = sadeAnlikKonum;
    debugDefaultTargetPlatformOverride = null;
  });

  group('tercih', () {
    test('cihazda saklanır, açılışta okunur; bayrak kapalıysa etkin değil', () async {
      final app = _sadeUygulama(sunucu, sade: false);
      expect(app.sadeGorunum, isFalse);
      expect(app.sadeGorunumEtkin, isFalse);
      await app.sadeGorunumAyarla(true);
      expect(app.sadeGorunum, isTrue);
      expect(app.sadeGorunumEtkin, isTrue, reason: 'bayrak varsayılan açık');
      expect(await SharedPreferencesAsync().getBool('an_sade_gorunum'), isTrue);

      // Yeni açılış: tercih cihazdan okunur (oturum yoksa da)
      final yeni = AppState(istemci: sunucu.api());
      await yeni.bootstrap();
      expect(yeni.sadeGorunum, isTrue);

      app.features = {'sade_gorunum': false};
      expect(app.sadeGorunumEtkin, isFalse, reason: 'bayrak kapalı: normal görünüm');
      expect(app.sadeGorunum, isTrue, reason: 'tercih silinmez, bayrak açılınca geri gelir');
    });

    test('bilerek çıkışta sıfırlanır', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final app = _sadeUygulama(sunucu, sade: false);
      await app.sadeGorunumAyarla(true);
      await app.logout();
      await pumpEventQueue();
      expect(app.status, AppStatus.signedOut);
      expect(app.sadeGorunum, isFalse);
      expect(await SharedPreferencesAsync().getBool('an_sade_gorunum'), isNull);
    });

    test('oturum düşünce (401) korunur: aynı kişi yeniden girince sade görünüm açılır', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final app = _sadeUygulama(sunucu, sade: false);
      await app.sadeGorunumAyarla(true);
      app.api.onUnauthorized!(ApiException(401, 'unauthorized', 'Oturum doldu'));
      await pumpEventQueue();
      expect(app.status, AppStatus.signedOut);
      expect(app.sadeGorunum, isTrue);
      expect(await SharedPreferencesAsync().getBool('an_sade_gorunum'), isTrue);
    });
  });

  test('checkin olayı bildirilir, sıradan kanaldan gider (sunucudaki gibi)', () {
    expect(AppState.bildirimTurleri, contains('checkin'));
    expect(LocalNotifications.kanal('checkin'), 'uyari');
  });

  group('durum cümleleri', () {
    final simdi = DateTime.utc(2026, 12, 9, 12);
    String metin(Member m) => sadeDurumCumleleri(m, simdi: simdi).map((c) => c.metin).join(' | ');

    test('yer, son görülme, konum yok, paylaşım kapalı, SOS ve düşük şarj', () {
      expect(metin(_uye({'id': 2, 'location': {'lat': 1, 'lng': 2, 'recorded_at': '2026-12-09T11:55:00Z'}, 'place': {'id': 7, 'name': 'Ev', 'icon': 'home'}})), 'Şu an: Ev');
      expect(metin(_uye({'id': 2, 'location': {'lat': 1, 'lng': 2, 'recorded_at': '2026-12-09T11:48:00Z'}})), 'Son görülme 12 dakika önce');
      expect(metin(_uye({'id': 2, 'location': {'lat': 1, 'lng': 2, 'recorded_at': '2026-12-09T11:59:40Z'}})), 'Son görülme az önce');
      expect(metin(_uye({'id': 2, 'location': {'lat': 1, 'lng': 2, 'recorded_at': '2026-12-09T09:00:00Z'}})), 'Son görülme 3 saat önce');
      expect(metin(_uye({'id': 2})), 'Konumu henüz yok');
      expect(metin(_uye({'id': 2, 'sharing_enabled': false})), 'Konumunu paylaşmıyor');
      expect(metin(_uye({'id': 2, 'sos_id': 4})), 'Yardım istiyor | Konumu henüz yok');
      expect(sadeDurumCumleleri(_uye({'id': 2, 'sos_id': 4}), simdi: simdi).first.uyari, isTrue);
      expect(metin(_uye({'id': 2, 'battery': {'level': 14, 'charging': false}})), 'Konumu henüz yok | Telefonunun şarjı az');
      expect(metin(_uye({'id': 2, 'battery': {'level': 15, 'charging': false}})), 'Konumu henüz yok', reason: '%15 altı');
      expect(metin(_uye({'id': 2, 'battery': {'level': 5, 'charging': true}})), 'Konumu henüz yok', reason: 'şarjda');
      // Yerdeyken konumu eskiyse son görülme de söylenir
      expect(metin(_uye({'id': 2, 'location': {'lat': 1, 'lng': 2, 'recorded_at': '2026-12-09T09:00:00Z'}, 'place': {'id': 7, 'name': 'Ev', 'icon': 'home'}})),
          'Şu an: Ev | Son görülme 3 saat önce');
    });

    test('İngilizce', () {
      Dil.testIcin('en');
      addTearDown(() => Dil.testIcin('tr'));
      expect(metin(_uye({'id': 2, 'location': {'lat': 1, 'lng': 2, 'recorded_at': '2026-12-09T11:48:00Z'}})), 'Last seen 12 minutes ago');
      expect(metin(_uye({'id': 2, 'location': {'lat': 1, 'lng': 2, 'recorded_at': '2026-12-09T11:59:00Z'}})), 'Last seen 1 minute ago');
      expect(metin(_uye({'id': 2, 'sos_id': 4})), 'Needs help | No location yet');
    });
  });

  test('arama adresleri', () {
    expect(aramaAdresi('0555 111 22 33').toString(), 'tel:05551112233');
    expect(aramaAdresi('+90 (555) 111-22-33').toString(), 'tel:+905551112233');
    expect(acilAramaAdresi.toString(), 'tel:112');
  });

  group('Ben > Uygulama', () {
    Future<void> benAc(WidgetTester t, AppState app) async {
      await ekraniAc(t, app, const MeTab());
      await t.pumpAndSettle();
    }

    testWidgets('bayrak açıkken satır görünür ve tercihi değiştirir', (t) async {
      final app = _sadeUygulama(sunucu, sade: false);
      await benAc(t, app);
      expect(find.text('Sade görünüm'), findsOneWidget);
      expect(find.text('Büyük yazı ve düğmelerle tek ekran. Yalnızca bu telefonda.'), findsOneWidget);
      await t.tap(find.text('Sade görünüm'));
      await t.pumpAndSettle();
      expect(app.sadeGorunum, isTrue);
      expect(await SharedPreferencesAsync().getBool('an_sade_gorunum'), isTrue);
    });

    testWidgets('bayrak kapalıysa satır yok', (t) async {
      final app = _sadeUygulama(sunucu, sade: false)..features = {'sade_gorunum': false};
      await benAc(t, app);
      expect(find.text('Sade görünüm'), findsNothing);
    });
  });

  group('ana ekran', () {
    testWidgets('sade görünüm açıksa sekmeler yerine sade ekran', (t) async {
      final app = _sadeUygulama(sunucu);
      await ekraniAc(t, app, const HomeScreen());
      await t.pump();
      expect(find.byType(SadeEkran), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
    });

    testWidgets('bayrak kapalıysa tercih açık olsa da normal sekmeler', (t) async {
      // Ayrıntı yok: harita sekmesinin üye listesi kurulmaz (o listedeki ListTile'lar renkli kutu
      // içinde olduğu için hata ayıklama denetimine takılır; bu testin konusu değil)
      final app = _sadeUygulama(sunucu)
        ..features = {'sade_gorunum': false}
        ..circles = []
        ..detail = null;
      await ekraniAc(t, app, const HomeScreen());
      await t.pump();
      expect(find.byType(SadeEkran), findsNothing);
      expect(find.byType(NavigationBar), findsOneWidget);
    });
  });

  group('küçük güncelleme rızası sorusu (ana ekran)', () {
    const baslik = 'Küçük güncellemeleri otomatik al?';

    Future<void> bekle(WidgetTester t) async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    // Bildirim izni bu cihazda daha önce soruldu, uygulama ön planda: ilk sorular hemen biter
    Future<void> izinSoruldu(WidgetTester t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await SharedPreferencesAsync().setBool('an_notif_perm_asked', true);
    }

    AppState sekmeli() => _sadeUygulama(sunucu)
      ..features = {'sade_gorunum': false}
      ..detail = null;

    tearDown(() {
      BildirimYonlendirme.bekleyen.value = null;
      BildirimYonlendirme.bekleyenUye.value = null;
      haritaOdakIstegi.value = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/permissions/methods'), null);
    });

    testWidgets('sade görünümün kökünde sorulmaz', (t) async {
      final app = _sadeUygulama(sunucu);
      await ekraniAc(t, app, const HomeScreen());
      await bekle(t);
      expect(find.byType(SadeEkran), findsOneWidget);
      expect(find.text(baslik), findsNothing);
    });

    testWidgets('sekmeli görünümde yolculuk rızası sorusundan SONRA sorulur (üst üste binmez)', (t) async {
      sunucu.yanitlar['PUT /me/consents'] = (r) => {'consents': jsonDecode(r.body)};
      final app = _sadeUygulama(sunucu)
        ..features = {'sade_gorunum': false}
        ..detail = null
        ..tripSummaryConsent = null;
      await izinSoruldu(t);
      await ekraniAc(t, app, const HomeScreen());
      await bekle(t);
      expect(find.text('Hız ve yolculuk özetleri'), findsOneWidget);
      expect(find.text(baslik), findsNothing);

      await t.tap(find.text('Paylaşma'));
      await bekle(t);
      expect(find.text(baslik), findsOneWidget);
      await t.tap(find.text('Hayır'));
      await bekle(t);
      expect(find.text(baslik), findsNothing);
      expect(sunucu.yol('PUT', '/me/consents').map((r) => jsonDecode(r.body)), [
        {'trip_summary': false, 'trip_summary_version': yolculukRizaSurumu},
      ]);
    });

    testWidgets('pencere açıkken bildirime dokunulursa yanıt sayılmaz; sonraki açılışta yeniden sorulur', (t) async {
      await izinSoruldu(t);
      final app = sekmeli();
      await ekraniAc(t, app, const HomeScreen());
      await bekle(t);
      expect(find.text(baslik), findsOneWidget);

      // Kaza bildirimine dokunuldu: ana ekran üstündekiler kapanır, kişi haritada gösterilir
      BildirimYonlendirme.bekleyenUye.value = (cember: 1, uye: 2);
      await bekle(t);
      expect(find.text(baslik), findsNothing);
      expect(haritaOdakIstegi.value, 2);
      expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse);
      expect(sunucu.yol('PUT', '/me/consents'), isEmpty);
      await bekle(t);
      expect(find.text(baslik), findsNothing, reason: 'aynı oturumda yeniden açılmaz');

      // Uygulama yeniden açıldı
      await t.pumpWidget(const SizedBox());
      await ekraniAc(t, app, const HomeScreen());
      await bekle(t);
      expect(find.text(baslik), findsOneWidget);
    });

    testWidgets('afet bildirimiyle açılışta sorulmaz; afet ekranı kapansa da sonraki açılışa kalır', (t) async {
      await izinSoruldu(t);
      sunucu.yanitlar['GET /circles/1/disaster'] = (_) => {'disaster': kontrolJson()};
      sunucu.yanitlar['GET /assembly-areas'] = (_) => {'areas': [], 'coverage': false};
      final app = sekmeli()..features = {'sade_gorunum': false, 'afet_modu': true};
      BildirimYonlendirme.bekleyen.value = 1;
      await ekraniAc(t, app, const HomeScreen());
      await bekle(t);
      expect(find.byType(AfetEkrani), findsOneWidget);
      expect(find.text(baslik), findsNothing);
      expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse);

      Navigator.of(t.element(find.byType(AfetEkrani))).pop();
      await bekle(t);
      expect(find.byType(AfetEkrani), findsNothing);
      expect(find.text(baslik), findsNothing);
      expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse);

      await t.pumpWidget(const SizedBox());
      await ekraniAc(t, app, const HomeScreen());
      await bekle(t);
      expect(find.text(baslik), findsOneWidget);
    });

    testWidgets('bildirim izni arka planda ertelendiyse önce izin sorulur, güncelleme sorusu sonra', (t) async {
      final cagrilar = <String>[];
      final izinSorulurkenPencereAcik = <bool>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/permissions/methods'),
        (c) async {
          cagrilar.add(c.method);
          if (c.method == 'checkPermissionStatus') return 0; // denied: henüz sorulmamış
          if (c.method == 'requestPermissions') {
            izinSorulurkenPencereAcik.add(find.text(baslik).evaluate().isNotEmpty);
            return {for (final p in (c.arguments as List)) p as int: 1};
          }
          return null;
        },
      );
      // Uygulama arka planda açıldı (ör. iOS'ta konum olayıyla)
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      final app = sekmeli();
      await ekraniAc(t, app, const HomeScreen());
      await bekle(t);
      expect(cagrilar, isNot(contains('requestPermissions')));
      expect(find.text(baslik), findsNothing, reason: 'izin penceresi henüz sorulmadı');

      // Kişi uygulamayı açtı: önce sistem bildirim izni, o bitince güncelleme sorusu
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await bekle(t);
      expect(cagrilar.where((c) => c == 'requestPermissions'), hasLength(1));
      expect(izinSorulurkenPencereAcik, [isFalse]);
      expect(find.text(baslik), findsOneWidget);
    });
  });

  group('push rızası sorusu (ana ekran)', () {
    const baslik = 'Uygulama kapalıyken de bildirim alınsın mı?';
    const otaBaslik = 'Küçük güncellemeleri otomatik al?';

    Future<void> bekle(WidgetTester t) async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    setUp(() async {
      // Bildirim izni bu cihazda daha önce soruldu, uygulama ön planda: ilk sorular hemen biter
      await SharedPreferencesAsync().setBool('an_notif_perm_asked', true);
      PushRizasiSorusu.kullanilabilir = () => true;
    });
    tearDown(() => PushRizasiSorusu.kullanilabilir = PushRizasiSorusu.varsayilanKullanilabilir);

    /// Çemberde etkin SOS yok (örnek üyelerde Zeynep'in SOS'u var)
    CircleDetail sosuz() => CircleDetail.fromJson({
          'circle': {'id': 1, 'name': 'Ailem', 'my_role': 'admin'},
          'members': _uyeler().where((u) => u['sos_id'] == null).toList(),
        });

    testWidgets('sade görünümde de sorulur (SOS kritik); güncelleme sorusu sade görünümde yine sorulmaz', (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final app = _sadeUygulama(sunucu)..detail = sosuz();
      await ekraniAc(t, app, const HomeScreen());
      await bekle(t);
      expect(find.byType(SadeEkran), findsOneWidget);
      expect(find.text(baslik), findsOneWidget);
      await t.tap(find.text('Hayır'));
      await bekle(t);
      expect(find.text(baslik), findsNothing);
      expect(find.text(otaBaslik), findsNothing);
      expect(await PushRizaSorusuKaydi.soruldu(1), isTrue);
      expect(sunucu.yol('PUT', '/me/consents'), isEmpty);
    });

    testWidgets('sekmeli görünümde önce push sorusu, bitince güncelleme sorusu', (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final app = _sadeUygulama(sunucu)
        ..features = {'sade_gorunum': false}
        ..circles = []
        ..detail = null;
      await ekraniAc(t, app, const HomeScreen());
      await bekle(t);
      expect(find.text(baslik), findsOneWidget);
      expect(find.text(otaBaslik), findsNothing);
      await t.tap(find.text('Hayır'));
      await bekle(t);
      expect(find.text(baslik), findsNothing);
      expect(find.text(otaBaslik), findsOneWidget);
    });

    testWidgets('rıza varsa push sorusu yok, güncelleme sorusu hemen gelir', (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final app = _sadeUygulama(sunucu)
        ..features = {'sade_gorunum': false}
        ..circles = []
        ..detail = null
        ..pushAbroadConsent = true;
      await ekraniAc(t, app, const HomeScreen());
      await bekle(t);
      expect(find.text(baslik), findsNothing);
      expect(find.text(otaBaslik), findsOneWidget);
    });

    testWidgets('çemberde etkin SOS varken sade görünümde de sorulmaz (haritadaki SOS\'un üstüne binmez)', (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final app = _sadeUygulama(sunucu);
      expect(app.detail!.members.any((m) => m.sosId != null), isTrue);
      await ekraniAc(t, app, const HomeScreen());
      await bekle(t);
      expect(find.byType(SadeEkran), findsOneWidget);
      expect(find.text(baslik), findsNothing);
      expect(await PushRizaSorusuKaydi.soruldu(1), isFalse, reason: 'sonraki açılışta sorulur');
    });
  });

  group('sade ekran', () {
    Future<AppState> ac(WidgetTester t, {bool afetBayragi = false, Map<String, dynamic>? disaster, AppState? uygulama}) async {
      final app = uygulama ?? _sadeUygulama(sunucu, afetBayragi: afetBayragi, disaster: disaster);
      await ekraniAc(t, app, const SadeEkran());
      await t.pumpAndSettle();
      return app;
    }

    Finder iyiyim() => find.byKey(const ValueKey('sade-iyiyim'));

    testWidgets('selam, paylaşım durumu, üyelerin durum cümleleri', (t) async {
      await ac(t);
      expect(find.text('Merhaba Ayşe'), findsOneWidget);
      expect(find.text('Konumun ailenle paylaşılıyor'), findsOneWidget);
      expect(find.text('Ailem'), findsOneWidget);
      expect(find.text('Şu an: Ev'), findsOneWidget);
      expect(find.text('Konumunu paylaşmıyor'), findsOneWidget);
      expect(find.text('Konumu henüz yok'), findsOneWidget);
      expect(find.text('Yardım istiyor'), findsOneWidget);
      expect(find.text('Son görülme 12 dakika önce'), findsOneWidget);
      expect(find.text('Telefonunun şarjı az'), findsOneWidget);
      // Ben listede ayrıca yer almam; alt menü yok
      expect(find.text('Ayşe'), findsNothing);
      expect(find.byType(NavigationBar), findsNothing);
      // Kartın ekran okuyucu etiketi adı ve durumu birlikte söyler
      expect(find.bySemanticsLabel(RegExp('^Zeynep. Yardım istiyor')), findsOneWidget);
      // Afet kontrolü yok: kart yok
      expect(find.text('İyi misin?'), findsNothing);
    });

    testWidgets('konum izni yoksa kırmızı cümle', (t) async {
      konum.izin = LocationPermission.denied;
      await ac(t);
      expect(find.text('Konumun gönderilmiyor. Düzeltmek için dokun'), findsOneWidget);
      expect(find.text('Konumun ailenle paylaşılıyor'), findsNothing);
    });

    testWidgets('düğmeler büyük ve etiketli', (t) async {
      await ac(t);
      expect(t.getSize(iyiyim()).height, greaterThanOrEqualTo(64));
      expect(t.getSize(find.byKey(const ValueKey('sade-yardim'))).height, greaterThanOrEqualTo(64));
      expect(t.getSize(find.byKey(const ValueKey('sade-112'))).height, greaterThanOrEqualTo(64));
      expect(find.bySemanticsLabel(RegExp('^İyiyim: ailene')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Yardım çağır: ')), findsOneWidget);
    });

    testWidgets('İyiyim: konumla check-in gönderilir, "Ailene iletildi"', (t) async {
      sunucu.yanitlar['POST /circles/1/checkin'] = (_) => {'ok': true};
      await ac(t);
      await t.tap(iyiyim());
      await t.pumpAndSettle();
      final govde = jsonDecode(sunucu.yol('POST', '/circles/1/checkin').single.body) as Map<String, dynamic>;
      expect(govde, {'lat': 38.42, 'lng': 27.14, 'accuracy': 9});
      expect(find.text('Ailene iletildi'), findsOneWidget);
      expect(sunucu.yol('POST', '/respond'), isEmpty);
    });

    testWidgets('İyiyim: konum yoksa konumsuz gider', (t) async {
      sadeKonumBulucu = () async => null;
      sunucu.yanitlar['POST /circles/1/checkin'] = (_) => {'ok': true};
      await ac(t);
      await t.tap(iyiyim());
      await t.pumpAndSettle();
      expect(jsonDecode(sunucu.yol('POST', '/circles/1/checkin').single.body), isEmpty);
      expect(find.text('Ailene iletildi'), findsOneWidget);
    });

    testWidgets('İyiyim: 60 sn içinde ikinci basış ("duplicate") da iletildi der', (t) async {
      sunucu.yanitlar['POST /circles/1/checkin'] = (_) => {'duplicate': true};
      await ac(t);
      await t.tap(iyiyim());
      await t.pumpAndSettle();
      expect(find.text('Ailene iletildi'), findsOneWidget);
    });

    testWidgets('İyiyim: gönderilemezse iletildi demez', (t) async {
      await ac(t);
      await t.tap(iyiyim());
      await t.pumpAndSettle();
      expect(find.text('Ailene iletildi'), findsNothing);
      expect(find.text('Yok'), findsOneWidget, reason: 'sunucunun hata iletisi');
    });

    testWidgets('afet kontrolü açık: kart görünür, İyiyim kontrolü yanıtlar (check-in yok)', (t) async {
      sunucu.yanitlar['POST /disaster/12/respond'] = (_) => {'disaster': kontrolJson(ben: 'safe')};
      final app = await ac(t, afetBayragi: true, disaster: kontrolJson());
      expect(find.text('İyi misin?'), findsOneWidget);
      expect(find.byKey(const ValueKey('sade-afet-iyi')), findsOneWidget);
      expect(find.byKey(const ValueKey('sade-afet-yardim')), findsOneWidget);

      await t.tap(iyiyim());
      await t.pumpAndSettle();
      final govde = jsonDecode(sunucu.yol('POST', '/disaster/12/respond').single.body) as Map<String, dynamic>;
      expect(govde['status'], 'safe');
      expect(govde['lat'], 38.42);
      expect(sunucu.yol('POST', '/checkin'), isEmpty);
      expect(app.afet!.uye(1)!.iyi, isTrue);
      expect(find.text('Ailene iletildi'), findsOneWidget);
      // Yanıtlandı: soru yerine durum
      expect(find.text('İyi misin?'), findsNothing);
      expect(find.text('Durumun: İyi'), findsOneWidget);
    });

    testWidgets('afet kartında "Yardım lazım"', (t) async {
      sunucu.yanitlar['POST /disaster/12/respond'] = (_) => {'disaster': kontrolJson(ben: 'help')};
      await ac(t, afetBayragi: true, disaster: kontrolJson());
      await t.tap(find.byKey(const ValueKey('sade-afet-yardim')));
      await t.pumpAndSettle();
      final govde = jsonDecode(sunucu.yol('POST', '/disaster/12/respond').single.body) as Map<String, dynamic>;
      expect(govde['status'], 'help');
      expect(find.text('Durumun: Yardım lazım'), findsOneWidget);
    });

    testWidgets('afet yanıtı internetsiz gidemezse SMS yedeği', (t) async {
      await SmsKisileri.kaydet([const SmsKisisi(ad: 'Mehmet', telefon: '05551112233')]);
      final app = _sadeUygulama(sunucu, afetBayragi: true, disaster: kontrolJson());
      await ac(t, uygulama: app);
      sunucu.agYok = true;
      await t.tap(find.byKey(const ValueKey('sade-afet-iyi')));
      await t.pumpAndSettle();
      expect(find.text('İnternet yok gibi görünüyor. Durumunu SMS ile bildir'), findsOneWidget);
      await t.tap(find.text('SMS: Mehmet'));
      await t.pumpAndSettle();
      final sms = acilanlar.single;
      expect(sms.scheme, 'sms');
      expect(Uri.decodeComponent(sms.toString()), contains('Ailem Nerede: İyiyim.'));
    });

    testWidgets('afet bayrağı kapalıysa ya da kontrol bitmişse kart yok', (t) async {
      await ac(t, disaster: kontrolJson());
      expect(find.text('İyi misin?'), findsNothing);
      await ac(t, afetBayragi: true, disaster: {...kontrolJson(), 'ended_at': '2026-12-08T22:00:00Z'});
      expect(find.text('İyi misin?'), findsNothing);
    });

    testWidgets('Yardım çağır: tek dokunuş geri sayımı açar, Vazgeç göndermez', (t) async {
      await ac(t);
      await t.tap(find.byKey(const ValueKey('sade-yardim')));
      await t.pump();
      expect(find.text('5'), findsOneWidget);
      final vazgec = find.widgetWithText(FilledButton, 'Vazgeç');
      expect(vazgec, findsOneWidget);
      expect(t.getSize(vazgec).height, greaterThanOrEqualTo(64));
      await t.tap(vazgec);
      await t.pumpAndSettle();
      expect(find.text('5'), findsNothing);
      expect(sunucu.yol('POST', '/sos'), isEmpty);
    });

    testWidgets('arama: kayıtlı yakınlar ve 112', (t) async {
      await SmsKisileri.kaydet([
        const SmsKisisi(ad: 'Mehmet', telefon: '0555 111 22 33'),
        const SmsKisisi(ad: 'Zehra', telefon: '+905552223344'),
      ]);
      await ac(t);
      expect(find.text('Ara'), findsOneWidget);
      expect(find.text('Yakınlarını ekle'), findsNothing);
      await t.tap(find.text('Ara: Mehmet'));
      await t.tap(find.text('Ara: Zehra'));
      await t.tap(find.text('112 Acil'));
      await t.pumpAndSettle();
      expect(acilanlar.map((u) => '$u'), ['tel:05551112233', 'tel:+905552223344', 'tel:112']);
      expect(find.bySemanticsLabel('Mehmet kişisini ara'), findsOneWidget);
    });

    testWidgets('yakın yoksa "Yakınlarını ekle": kişi eklenir ve arama düğmesi çıkar', (t) async {
      await ac(t);
      expect(find.text('Yakınlarını ekle'), findsOneWidget);
      expect(find.text('112 Acil'), findsOneWidget);
      await t.tap(find.text('Yakınlarını ekle'));
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextField, 'Ad'), 'Mehmet');
      await t.enterText(find.widgetWithText(TextField, 'Telefon'), '0555 111 22 33');
      await t.tap(find.widgetWithText(FilledButton, 'Ekle'));
      await t.pumpAndSettle();
      expect(find.text('Ara: Mehmet'), findsOneWidget);
      expect(await SmsKisileri.oku(), [const SmsKisisi(ad: 'Mehmet', telefon: '05551112233')]);
    });

    testWidgets('üye kartı tam ekran haritayı açar, dev Geri düğmesiyle dönülür', (t) async {
      await ac(t);
      await t.tap(find.text('Can'));
      await t.pumpAndSettle();
      final geri = find.byKey(const ValueKey('sade-harita-geri'));
      expect(geri, findsOneWidget);
      expect(t.getSize(geri).height, greaterThanOrEqualTo(64));
      expect(find.text('Can'), findsOneWidget);
      await t.tap(geri);
      await t.pumpAndSettle();
      expect(find.text('Merhaba Ayşe'), findsOneWidget);
    });

    testWidgets('normal görünüme dönüş onay ister', (t) async {
      final app = await ac(t);
      await t.tap(find.text('Normal görünüme dön'));
      await t.pumpAndSettle();
      expect(find.text('Normal görünüme dönülsün mü?'), findsOneWidget);
      await t.tap(find.text('Vazgeç'));
      await t.pumpAndSettle();
      expect(app.sadeGorunum, isTrue);

      await t.tap(find.text('Normal görünüme dön'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Normal görünüm'));
      await t.pumpAndSettle();
      expect(app.sadeGorunum, isFalse);
    });

    group('yazı ölçeği', () {
      Future<double> olcek(WidgetTester t, double sistem) async {
        final app = _sadeUygulama(sunucu);
        t.view.physicalSize = const Size(900, 4200);
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.reset);
        await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
          value: app,
          child: MaterialApp(
            builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(sistem)), child: child!),
            home: const SadeEkran(),
          ),
        ));
        await t.pumpAndSettle();
        return MediaQuery.textScalerOf(t.element(find.text('Merhaba Ayşe'))).scale(10);
      }

      testWidgets('en az 1,3', (t) async => expect(await olcek(t, 1.0), closeTo(13, 0.001)));
      testWidgets('telefonun büyük ayarı korunur', (t) async => expect(await olcek(t, 1.6), closeTo(16, 0.001)));
      testWidgets('en çok 2,0', (t) async => expect(await olcek(t, 3.0), closeTo(20, 0.001)));
    });
  });

  group('inceleme düzeltmeleri', () {
    Finder iyiyim() => find.byKey(const ValueKey('sade-iyiyim'));
    const mehmet = SmsKisisi(ad: 'Mehmet', telefon: '05551112233');
    const zehra = SmsKisisi(ad: 'Zehra', telefon: '05552223344');

    /// Ekranı telefonun yazı ölçeğiyle açar ([boyut] mantıksal piksel)
    Future<void> olcekliAc(WidgetTester t, AppState app, Widget ekran, {double olcek = 2.0, Size boyut = const Size(360, 640)}) async {
      t.view.physicalSize = boyut;
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
        value: app,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(olcek)), child: child!),
          home: ekran,
        ),
      ));
    }

    testWidgets('yakın listesi başka ekranda değişince güncellenir', (t) async {
      await ekraniAc(t, _sadeUygulama(sunucu), const SadeEkran());
      await t.pumpAndSettle();
      expect(find.text('Yakınlarını ekle'), findsOneWidget);
      // Sade ekranın üstünde açılan afet ekranından afet hazırlığına gidilip iki kişi eklendi
      await SmsKisileri.kaydet([mehmet, zehra]);
      await t.pumpAndSettle();
      expect(find.text('Ara: Mehmet'), findsOneWidget);
      expect(find.text('Ara: Zehra'), findsOneWidget);
    });

    testWidgets('yakın ekleme diskteki güncel listeye yapılır (eski bellek listesi kişileri silmez)', (t) async {
      await ekraniAc(t, _sadeUygulama(sunucu), const SadeEkran());
      await t.pumpAndSettle();
      // Bildirimsiz değişiklik (ör. başka bir motor): ekran hâlâ boş listeyi gösteriyor
      await SharedPreferencesAsync().setString('an_sms_kisileri', jsonEncode([mehmet.toJson(), zehra.toJson()]));
      await t.tap(find.text('Yakınlarını ekle'));
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextField, 'Ad'), 'Ali');
      await t.enterText(find.widgetWithText(TextField, 'Telefon'), '0555 333 44 55');
      await t.tap(find.widgetWithText(FilledButton, 'Ekle'));
      await t.pumpAndSettle();
      expect(await SmsKisileri.oku(), [mehmet, zehra, const SmsKisisi(ad: 'Ali', telefon: '05553334455')]);
      expect(find.text('Ara: Mehmet'), findsOneWidget);
      expect(find.text('Ara: Ali'), findsOneWidget);
    });

    test('sade_gorunum bayrağı öne gelişte yeniden okunur (acil geri alma)', () async {
      final app = _sadeUygulama(sunucu);
      sunucu.yanitlar['GET /features'] = (_) => {
            'flags': {'sade_gorunum': false},
          };
      expect(app.sadeGorunumEtkin, isTrue);
      var bildirildi = false;
      app.addListener(() => bildirildi = true);
      app.setForeground(true);
      await pumpEventQueue();
      expect(app.sadeGorunumEtkin, isFalse);
      expect(bildirildi, isTrue);
      app.dispose();
    });

    test('öne gelişte bayraklar alınamazsa eskileri kalır', () async {
      final app = _sadeUygulama(sunucu, afetBayragi: true);
      sunucu.agYok = true;
      app.setForeground(true);
      await pumpEventQueue();
      expect(app.feature('afet_modu'), isTrue);
      app.dispose();
    });

    testWidgets('İyiyim "özellik kapalı" alırsa bayraklar yenilenir ve normal görünüme dönülür', (t) async {
      sunucu.yanitlar['POST /circles/1/checkin'] = (_) => http.Response(
            jsonEncode({
              'error': {'code': 'feature_disabled', 'message': 'Bu özellik henüz kullanıma açılmadı.'},
            }),
            403,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
      sunucu.yanitlar['GET /features'] = (_) => {
            'flags': {'sade_gorunum': false},
          };
      final app = _sadeUygulama(sunucu);
      await ekraniAc(t, app, const SadeEkran());
      await t.pumpAndSettle();
      await t.tap(iyiyim());
      await t.pumpAndSettle();
      expect(sunucu.yol('GET', '/features'), isNotEmpty);
      expect(app.sadeGorunumEtkin, isFalse);
    });

    testWidgets('İyiyim: çemberde paylaşım kapalıysa konum alınmaz ve gönderilmez', (t) async {
      var soruldu = false;
      sadeKonumBulucu = () async {
        soruldu = true;
        return SmsKonumu(lat: 38.42, lng: 27.14, dogruluk: 9, zaman: DateTime(2026, 12, 9, 10));
      };
      sunucu.yanitlar['POST /circles/1/checkin'] = (_) => {'ok': true};
      final app = _sadeUygulama(sunucu)..circles = [CircleSummary(id: 1, name: 'Ailem', role: 'admin', sharingEnabled: false)];
      await ekraniAc(t, app, const SadeEkran());
      await t.pumpAndSettle();
      await t.tap(iyiyim());
      await t.pumpAndSettle();
      expect(jsonDecode(sunucu.yol('POST', '/circles/1/checkin').single.body), isEmpty);
      expect(soruldu, isFalse);
      expect(find.text('Ailene iletildi'), findsOneWidget);
    });

    testWidgets('İyiyim bütün çemberlere gider (SOS gibi); konum yalnızca paylaşımı açık çembere', (t) async {
      sunucu.yanitlar['POST /circles/1/checkin'] = (_) => {'ok': true};
      sunucu.yanitlar['POST /circles/2/checkin'] = (_) => {'ok': true};
      final app = _sadeUygulama(sunucu)
        ..circles = [
          CircleSummary(id: 1, name: 'Ailem', role: 'admin', sharingEnabled: true),
          CircleSummary(id: 2, name: 'Komşular', role: 'member', sharingEnabled: false),
        ];
      await ekraniAc(t, app, const SadeEkran());
      await t.pumpAndSettle();
      await t.tap(iyiyim());
      await t.pumpAndSettle();
      expect(jsonDecode(sunucu.yol('POST', '/circles/1/checkin').single.body), {'lat': 38.42, 'lng': 27.14, 'accuracy': 9});
      expect(jsonDecode(sunucu.yol('POST', '/circles/2/checkin').single.body), isEmpty);
      expect(find.text('Ailene iletildi'), findsOneWidget);
    });

    testWidgets('İyiyim: bir çember hata verse de diğerine gittiyse iletildi der', (t) async {
      sunucu.yanitlar['POST /circles/1/checkin'] = (_) => {'ok': true};
      sunucu.yanitlar['POST /circles/2/checkin'] = (_) => http.Response(
          jsonEncode({'error': {'code': 'not_found', 'message': 'Bulunamadı'}}), 404,
          headers: {'content-type': 'application/json'});
      final app = _sadeUygulama(sunucu)
        ..circles = [
          CircleSummary(id: 1, name: 'Ailem', role: 'admin', sharingEnabled: true),
          CircleSummary(id: 2, name: 'Eski', role: 'member', sharingEnabled: true),
        ];
      await ekraniAc(t, app, const SadeEkran());
      await t.pumpAndSettle();
      await t.tap(iyiyim());
      await t.pumpAndSettle();
      expect(sunucu.yol('POST', '/circles/1/checkin'), hasLength(1));
      expect(find.text('Ailene iletildi'), findsOneWidget);
    });

    testWidgets('ayrıntı gelmeden İyiyim devre dışı (açık afet kontrolü henüz bilinmiyor)', (t) async {
      sunucu.yanitlar['POST /circles/1/checkin'] = (_) => {'ok': true};
      final app = _sadeUygulama(sunucu)..detail = null;
      await ekraniAc(t, app, const SadeEkran());
      await t.pump();
      expect(t.widget<FilledButton>(find.descendant(of: iyiyim(), matching: find.byType(FilledButton))).onPressed, isNull);
      await t.tap(iyiyim(), warnIfMissed: false);
      await t.pump();
      expect(sunucu.yol('POST', '/checkin'), isEmpty);
    });

    testWidgets('paylaşım cümlesi seçili çembere bakar (başka çemberde açık olsa da)', (t) async {
      final app = _sadeUygulama(sunucu)
        ..circles = [
          CircleSummary(id: 1, name: 'Ailem', role: 'admin', sharingEnabled: false),
          CircleSummary(id: 2, name: 'İş', role: 'member', sharingEnabled: true),
        ];
      await ekraniAc(t, app, const SadeEkran());
      await t.pumpAndSettle();
      expect(find.text('Konumun gönderilmiyor. Düzeltmek için dokun'), findsOneWidget);
      expect(find.text('Konumun ailenle paylaşılıyor'), findsNothing);
    });

    testWidgets('afet SMS yedeği: konum geç gelirse SMS metni konumla güncellenir', (t) async {
      await SmsKisileri.kaydet([mehmet]);
      var n = 0;
      smsKonumuBulucu = () async => ++n == 1 ? null : SmsKonumu(lat: 38.5, lng: 27.2, dogruluk: 8, zaman: DateTime(2026, 12, 9, 10));
      final app = _sadeUygulama(sunucu, afetBayragi: true, disaster: kontrolJson());
      await ekraniAc(t, app, const SadeEkran());
      await t.pumpAndSettle();
      sunucu.agYok = true;
      await t.tap(find.byKey(const ValueKey('sade-afet-iyi')));
      await t.pumpAndSettle();
      await t.tap(find.text('SMS: Mehmet'));
      await t.pumpAndSettle();
      expect(Uri.decodeComponent(acilanlar.single.toString()), contains('38.50000,27.20000'));
    });

    testWidgets('sade SOS: büyük yazıda küçük ekranda dev Vazgeç ekranda; Hemen gönder yok; düz dil', (t) async {
      await olcekliAc(
        t,
        _sadeUygulama(sunucu),
        Builder(builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () => sosGonder(c, sade: true), child: const Text('aç'))))),
      );
      await t.tap(find.text('aç'));
      await t.pump();
      final vazgec = find.widgetWithText(FilledButton, 'Vazgeç');
      final r = t.getRect(vazgec);
      expect(r.top, greaterThanOrEqualTo(0));
      expect(r.bottom, lessThanOrEqualTo(640));
      expect(r.height, greaterThanOrEqualTo(64));
      // 360 genişlikte pencere 280; düğme kenar boşlukları (2 x 24) dışında tüm genişlikte
      expect(r.width, greaterThanOrEqualTo(232));
      expect(vazgec.hitTestable(), findsOneWidget);
      expect(find.text('Hemen gönder'), findsNothing);
      expect(find.text('Ailene yardım çağrısı gidiyor'), findsOneWidget);
      expect(find.textContaining('SOS'), findsNothing);
      expect(find.textContaining('çember'), findsNothing);
      await t.tap(vazgec);
      await t.pumpAndSettle();
      expect(sunucu.yol('POST', '/sos'), isEmpty);
    });

    testWidgets('SOS gönderimi sürerken (geri sayım bittikten sonra da) güncelleme bildirimi bastırılır', (t) async {
      // Önceki testlerde açık kalan pencerelerin sayacı etkilemesin diye göreli bakılır
      final once = KesintisizAlan.sayac.value;
      final yanit = Completer<Object?>();
      sunucu.yanitlar['POST /sos'] = (_) => yanit.future;
      await olcekliAc(
        t,
        _sadeUygulama(sunucu),
        Builder(builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () => sosGonder(c, sade: true), child: const Text('aç'))))),
      );
      await t.tap(find.text('aç'));
      await t.pump();
      await t.pump(const Duration(seconds: 6));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(SosGeriSayim), findsNothing, reason: 'geri sayım bitti, pencere kapandı');
      expect(sunucu.yol('POST', '/sos'), hasLength(1), reason: 'istek gönderildi, yanıt bekleniyor');
      expect(KesintisizAlan.sayac.value, greaterThan(once), reason: '"Şimdi uygula" SOS gönderimini yarıda kesmesin');
      yanit.complete({'ok': true});
      await t.pumpAndSettle();
      expect(KesintisizAlan.sayac.value, once);
    });

    testWidgets('sade harita: büyük yazıda üye kartı taşmaz ve ekranın yarısını aşmaz', (t) async {
      final app = _sadeUygulama(sunucu);
      app.detail = CircleDetail.fromJson({
        'circle': {'id': 1, 'name': 'Ailem', 'my_role': 'admin'},
        'members': [
          _uyeler().first,
          {
            'id': 5,
            'name': 'Ayşe Nur Yılmazoğlu Karaosmanoğlu',
            'is_me': false,
            'sharing_enabled': true,
            'sos_id': 9,
            'battery': {'level': 10, 'charging': false},
            'location': {'lat': 38.44, 'lng': 27.16, 'recorded_at': _once(const Duration(hours: 2))},
            'place': {'id': 7, 'name': 'Annemlerin Karşıyaka sahilindeki yazlık evi', 'icon': 'home'},
          },
        ],
      });
      await olcekliAc(t, app, const SadeHarita(uyeId: 5));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(t.getRect(find.byKey(const ValueKey('sade-harita-kart'))).bottom, lessThanOrEqualTo(640 / 2));
      expect(find.byKey(const ValueKey('sade-harita-geri')).hitTestable(), findsOneWidget);
    });

    test('sade harita odak boşluğu üst katmanın altından başlar', () {
      expect(sadeHaritaBoslugu(300).top, greaterThan(300));
      expect(sadeHaritaBoslugu(120).top, greaterThan(120));
    });

    testWidgets('"Yakınlarını ekle" penceresi: sade başlık ve 64 dp düğmeler; klavye açıkken taşmaz', (t) async {
      await olcekliAc(t, _sadeUygulama(sunucu), const SadeEkran(), boyut: const Size(900, 4200));
      await t.pumpAndSettle();
      await t.tap(find.text('Yakınlarını ekle'));
      await t.pumpAndSettle();
      final pencere = find.byType(AlertDialog);
      expect(find.descendant(of: pencere, matching: find.text('Yakın ekle')), findsOneWidget);
      expect(find.text('SMS kişisi'), findsNothing);
      expect(t.getSize(find.widgetWithText(FilledButton, 'Ekle')).height, greaterThanOrEqualTo(64));
      expect(t.getSize(find.widgetWithText(TextButton, 'Vazgeç')).height, greaterThanOrEqualTo(64));
      // Küçük ekran, en büyük yazı, klavye açık
      t.view.physicalSize = const Size(360, 640);
      t.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });

    testWidgets('afet hazırlığındaki kişi penceresi değişmez', (t) async {
      await ekraniAc(t, _sadeUygulama(sunucu), Builder(builder: (c) => TextButton(onPressed: () => showDialog<void>(context: c, builder: (_) => const SmsKisiPenceresi()), child: const Text('aç'))));
      await t.tap(find.text('aç'));
      await t.pumpAndSettle();
      expect(find.text('SMS kişisi'), findsOneWidget);
    });
  });
}
