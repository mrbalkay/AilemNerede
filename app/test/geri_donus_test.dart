// Geri dönüş: ortak Geri düğmesi (yalnızca geri gidilebilen ekranlarda), sol kenardan sağa çekerek
// geri dönme (iOS ve Android), haritalı ekranlarda kenar şeridi; geri dönülmemesi gereken ekranlar
// (kaza geri sayımı, SOS geri sayımı, yolculuk rızası, kök/onboarding) kapanmaz.
import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/map/aile_haritasi.dart';
import 'package:ailemnerede/screens/kaza_ekrani.dart';
import 'package:ailemnerede/screens/member_screen.dart';
import 'package:ailemnerede/screens/onboarding_screens.dart';
import 'package:ailemnerede/screens/places_tab.dart';
import 'package:ailemnerede/screens/yolculuk_rizasi.dart';
import 'package:ailemnerede/services/kaza_algilama.dart';
import 'package:ailemnerede/services/kaza_dedektoru.dart';
import 'package:ailemnerede/services/kaza_yonlendirme.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:ailemnerede/theme.dart';
import 'package:ailemnerede/widgets/geri.dart';
import 'package:ailemnerede/widgets/sade_olcek.dart';
import 'package:ailemnerede/widgets/sos.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'afet_ortak.dart' show SahteSunucu, afetKurulum, afetTemizle, afetUygulamasi;

/// Uygulamanın teması ve [sayfa]yı açan "aç" düğmeli kök ekran
Widget _uygulama(Widget Function() sayfa, {AppState? app, bool tamEkranPencere = false}) {
  final kok = MaterialApp(
    theme: buildTheme(),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: tamEkranPencere, builder: (_) => sayfa())),
            child: const Text('aç'),
          ),
        ),
      ),
    ),
  );
  return app == null ? kok : ChangeNotifierProvider<AppState>.value(value: app, child: kok);
}

Future<void> _ac(WidgetTester t) async {
  await t.tap(find.text('aç'));
  await t.pumpAndSettle();
}

/// Sol kenardan ([x]) sağa doğru ekranın yarısından fazla çekme
Future<void> _kenardanCek(WidgetTester t, {double x = 5, double? y}) async {
  final boyut = t.view.physicalSize / t.view.devicePixelRatio;
  final g = await t.startGesture(Offset(x, y ?? boyut.height / 2));
  for (var i = 0; i < 10; i++) {
    await g.moveBy(Offset(boyut.width * 0.07, 0));
    await t.pump(const Duration(milliseconds: 16));
  }
  await g.up();
  await t.pumpAndSettle();
}

final _androidVeIos = TargetPlatformVariant(const {TargetPlatform.android, TargetPlatform.iOS});

void main() {
  setUp(() {
    Dil.testIcin('tr');
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  });

  group('tema', () {
    test('iOS, Android ve macOS sayfa geçişi iOS tarzı: sol kenardan sağa çekince geri döner', () {
      final b = buildTheme().pageTransitionsTheme.builders;
      for (final p in [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS]) {
        expect(b[p], isA<CupertinoPageTransitionsBuilder>(), reason: '$p');
      }
    });
  });

  group('Geri düğmesi', () {
    testWidgets('açılan ekranda görünür, "Geri" der, 48dp, dokununca geri döner', (t) async {
      final anlam = t.ensureSemantics();
      await t.pumpWidget(_uygulama(() => const Scaffold(body: SafeArea(child: GeriButonu()))));
      await _ac(t);
      final dugme = find.byType(GeriButonu);
      expect(dugme, findsOneWidget);
      expect(find.byTooltip('Geri'), findsOneWidget);
      // Ekran okuyucu: "Geri" düğmesi (AppBar'ın Geri düğmesi gibi ipucu olarak okunur)
      expect(t.getSemantics(find.descendant(of: dugme, matching: find.byType(IconButton))), isSemantics(tooltip: 'Geri', isButton: true, hasTapAction: true));
      final boyut = t.getSize(find.descendant(of: dugme, matching: find.byType(IconButton)));
      expect(boyut.width, greaterThanOrEqualTo(48));
      expect(boyut.height, greaterThanOrEqualTo(48));
      await t.tap(dugme);
      await t.pumpAndSettle();
      expect(find.text('aç'), findsOneWidget);
      expect(dugme, findsNothing);
      anlam.dispose();
    });

    testWidgets('İngilizcede "Back"', (t) async {
      Dil.testIcin('en');
      await t.pumpWidget(_uygulama(() => const Scaffold(body: GeriButonu())));
      await _ac(t);
      expect(find.byTooltip('Back'), findsOneWidget);
    });

    testWidgets('kök ekranda (geri gidilecek yer yok) görünmez', (t) async {
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: GeriButonu())));
      expect(find.byType(IconButton), findsNothing);
      expect(find.byTooltip('Geri'), findsNothing);
    });

    testWidgets('iOS\'ta iOS oku, Android\'de Material oku', (t) async {
      await t.pumpWidget(_uygulama(() => const Scaffold(body: GeriButonu())));
      await _ac(t);
      final ios = defaultTargetPlatform == TargetPlatform.iOS;
      expect(find.byIcon(ios ? Icons.arrow_back_ios_new_rounded : Icons.arrow_back_rounded), findsOneWidget);
    }, variant: _androidVeIos);

    testWidgets('sade görünümde yazı ölçeğiyle büyür', (t) async {
      await t.pumpWidget(_uygulama(() => const SadeOlcek(child: Scaffold(body: GeriButonu()))));
      await _ac(t);
      final boyut = t.getSize(find.descendant(of: find.byType(GeriButonu), matching: find.byType(IconButton)));
      expect(boyut.height, greaterThanOrEqualTo(48 * sadeEnAzOlcek));
    });
  });

  group('özel başlıklı ekranlar', () {
    testWidgets('Hareket izni ekranının üstünde Geri düğmesi var, geri döndürür', (t) async {
      await t.pumpWidget(_uygulama(() => const HareketIzniEkrani()));
      await _ac(t);
      expect(find.byType(GeriButonu), findsOneWidget);
      expect(find.byTooltip('Geri'), findsOneWidget);
      // Ekranın üst kısmında, başlıktan önce
      expect(t.getTopLeft(find.byTooltip('Geri')).dy, lessThan(t.getTopLeft(find.text('Hareket algılama')).dy));
      await t.tap(find.byTooltip('Geri'));
      await t.pumpAndSettle();
      expect(find.byType(HareketIzniEkrani), findsNothing);
    });

    testWidgets('konum izni ekranı haritadan açılınca Geri düğmesi var; kök ekranken yok', (t) async {
      final app = AppState(istemci: Api(client: MockClient((_) async => http.Response('{}', 200))));
      await t.pumpWidget(_uygulama(() => const PermissionIntroScreen(), app: app));
      await _ac(t);
      expect(find.byTooltip('Geri'), findsOneWidget);
      await t.tap(find.byTooltip('Geri'));
      await t.pumpAndSettle();
      expect(find.byType(PermissionIntroScreen), findsNothing);

      await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
        value: app,
        child: MaterialApp(theme: buildTheme(), home: const PermissionIntroScreen()),
      ));
      await t.pumpAndSettle();
      expect(find.byType(PermissionIntroScreen), findsOneWidget);
      expect(find.byTooltip('Geri'), findsNothing);
    });
  });

  group('sağa çekerek geri dönme', () {
    testWidgets('sol kenardan sağa çekince açılan ekran kapanır (iOS ve Android)', (t) async {
      await t.pumpWidget(_uygulama(() => const HareketIzniEkrani()));
      await _ac(t);
      expect(find.byType(HareketIzniEkrani), findsOneWidget);
      await _kenardanCek(t);
      expect(find.byType(HareketIzniEkrani), findsNothing);
      expect(find.text('aç'), findsOneWidget);
    }, variant: _androidVeIos);

    testWidgets('ekranın ortasından sağa çekmek geri döndürmez', (t) async {
      await t.pumpWidget(_uygulama(() => const HareketIzniEkrani()));
      await _ac(t);
      await _kenardanCek(t, x: 150);
      expect(find.byType(HareketIzniEkrani), findsOneWidget);
    }, variant: _androidVeIos);

    testWidgets('AppBar\'lı ekranda Geri düğmesi ve kenardan çekme çalışır', (t) async {
      await t.pumpWidget(_uygulama(() => Scaffold(appBar: AppBar(title: const Text('Alt ekran')), body: const SizedBox.expand())));
      await _ac(t);
      expect(find.byType(BackButton), findsOneWidget);
      await _kenardanCek(t);
      expect(find.text('Alt ekran'), findsNothing);
    }, variant: _androidVeIos);
  });

  group('geri dönülmemesi gereken ekranlar', () {
    tearDown(KazaYonlendirme.testIcinSifirla);

    testWidgets('kaza geri sayımında Geri düğmesi yok, kenardan çekmek kapatmaz', (t) async {
      KazaYonlendirme.testIcinSifirla();
      KazaYonlendirme.goreveGonder = (_) {};
      final app = AppState(istemci: Api(client: MockClient((_) async => http.Response('{"ok": true}', 200))));
      KazaYonlendirme.durumGeldi(KazaEkranDurumu(
        asama: KazaAsama.geriSayim,
        aday: KazaAdayi(darbeZamani: DateTime.utc(2026, 12, 9, 10), tepeG: 9, lat: 41.01, lng: 29.02),
        bitis: DateTime.now().add(const Duration(seconds: 30)),
      ));
      await t.pumpWidget(_uygulama(() => const KazaEkrani(), app: app, tamEkranPencere: true));
      await _ac(t);
      expect(find.text('İyi misin?'), findsOneWidget);
      expect(find.byType(GeriButonu), findsNothing);
      expect(find.byType(BackButton), findsNothing);
      expect(find.byType(CloseButton), findsNothing);
      await _kenardanCek(t);
      expect(find.byType(KazaEkrani), findsOneWidget);
    }, variant: _androidVeIos);

    testWidgets('yolculuk rızası penceresi kenardan çekmekle kapanmaz', (t) async {
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Builder(builder: (context) => TextButton(onPressed: () => yolculukRizasiSor(context), child: const Text('aç'))),
      ));
      await _ac(t);
      expect(find.byType(GeriButonu), findsNothing);
      expect(find.byType(BackButton), findsNothing);
      await _kenardanCek(t);
      expect(find.textContaining('anlık hızın'), findsOneWidget);
    }, variant: _androidVeIos);

    testWidgets('SOS geri sayımında Geri düğmesi yok, kenardan çekmek iptal etmez', (t) async {
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => const SosGeriSayim()),
            child: const Text('aç'),
          ),
        ),
      ));
      await t.tap(find.text('aç'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(SosGeriSayim), findsOneWidget);
      expect(find.byType(GeriButonu), findsNothing);
      expect(find.byType(BackButton), findsNothing);
      final g = await t.startGesture(const Offset(5, 300));
      for (var i = 0; i < 10; i++) {
        await g.moveBy(const Offset(40, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(SosGeriSayim), findsOneWidget);
      // Geri sayım kendiliğinden biter
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
    });

    for (final sade in [false, true]) {
      testWidgets('SOS geri sayımı sistem geri tuşuyla iptal olmaz (sade: $sade)', (t) async {
        bool? sonuc;
        var kapandi = false;
        await t.pumpWidget(MaterialApp(
          theme: buildTheme(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                sonuc = await showDialog<bool>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => sade ? const SadeOlcek(child: SosGeriSayim(sade: true)) : const SosGeriSayim(),
                );
                kapandi = true;
              },
              child: const Text('aç'),
            ),
          ),
        ));
        await t.tap(find.text('aç'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(find.byType(SosGeriSayim), findsOneWidget);
        // Android geri tuşu / geri hareketi
        await t.binding.handlePopRoute();
        await t.pump(const Duration(milliseconds: 300));
        expect(find.byType(SosGeriSayim), findsOneWidget);
        expect(kapandi, isFalse);
        // Geri sayım kendiliğinden biter ve gönderir
        await t.pump(const Duration(seconds: 6));
        await t.pumpAndSettle();
        expect(kapandi, isTrue);
        expect(sonuc, isTrue);
      }, variant: _androidVeIos);
    }

    testWidgets('kök (onboarding) ekranda Geri düğmesi yok, kenardan çekmek bir şey yapmaz', (t) async {
      final app = AppState(istemci: Api(client: MockClient((_) async => http.Response('{}', 200))));
      await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
        value: app,
        child: MaterialApp(theme: buildTheme(), home: const CircleSetupScreen()),
      ));
      await t.pumpAndSettle();
      expect(find.byType(BackButton), findsNothing);
      expect(find.byType(GeriButonu), findsNothing);
      await _kenardanCek(t);
      expect(find.byType(CircleSetupScreen), findsOneWidget);
    }, variant: _androidVeIos);
  });

  group('haritalı ekranlar', () {
    setUp(afetKurulum);
    tearDown(afetTemizle);

    testWidgets('kenar şeridi: haritaya kenardan başlayan çekme geri döndürür, haritanın kendisi kaydırılabilir', (t) async {
      var haritaHareketi = 0;
      // Gerçek harita (platform görünümü) dokunuşu hemen kapar: EagerGestureRecognizer ile taklit edilir
      Widget harita() => Scaffold(
            body: GeriKaydirmaKorumasi(
              child: RawGestureDetector(
                behavior: HitTestBehavior.opaque,
                gestures: {
                  EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(EagerGestureRecognizer.new, (_) {}),
                },
                child: Listener(behavior: HitTestBehavior.opaque, onPointerMove: (_) => haritaHareketi++, child: const SizedBox.expand(key: ValueKey('harita'))),
              ),
            ),
          );
      await t.pumpWidget(_uygulama(harita));
      await _ac(t);

      // Ortadan çekmek haritayı kaydırır, geri dönmez
      await _kenardanCek(t, x: 100);
      expect(find.byKey(const ValueKey('harita')), findsOneWidget);
      expect(haritaHareketi, greaterThan(0));

      // Kenardan çekmek geri döndürür (şerit olmasa harita kapardı)
      await _kenardanCek(t, x: 5);
      expect(find.byKey(const ValueKey('harita')), findsNothing);
      expect(find.text('aç'), findsOneWidget);
    }, variant: _androidVeIos);

    testWidgets('kök ekrandaki haritada şerit yok: kenardaki dokunuş haritaya gider', (t) async {
      var haritaHareketi = 0;
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: GeriKaydirmaKorumasi(
            child: Listener(behavior: HitTestBehavior.opaque, onPointerMove: (_) => haritaHareketi++, child: const SizedBox.expand()),
          ),
        ),
      ));
      await _kenardanCek(t, x: 5);
      expect(haritaHareketi, greaterThan(0));
    });

    testWidgets('yer düzenleme: harita kenar şeridiyle korunur; kenardan çekme geri döndürür, ortadan çekme döndürmez', (t) async {
      final app = AppState(istemci: Api(client: MockClient((_) async => http.Response('{}', 200))));
      await t.pumpWidget(_uygulama(() => const PlaceEditScreen(), app: app));
      await _ac(t);
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.descendant(of: find.byType(TemelHarita), matching: find.byType(GeriKaydirmaKorumasi)), findsOneWidget);
      final haritaOrtasi = t.getCenter(find.byType(TemelHarita));

      await _kenardanCek(t, x: 100, y: haritaOrtasi.dy);
      expect(find.byType(PlaceEditScreen), findsOneWidget);

      await _kenardanCek(t, x: 5, y: haritaOrtasi.dy);
      expect(find.byType(PlaceEditScreen), findsNothing);
    }, variant: _androidVeIos);
  });

  group('kenara yakın yatay denetimler (kaydırıcı, yatay liste)', () {
    setUp(() async {
      await afetKurulum();
      await initializeDateFormatting('tr');
    });
    tearDown(afetTemizle);

    /// Kaydırıcıyı sol ucundan (en küçük değerin yanından) tutup sağa çeker
    Future<void> soldanSurukle(WidgetTester t, Finder kaydirici) async {
      final r = t.getRect(kaydirici);
      final g = await t.startGesture(Offset(r.left + 4, r.center.dy));
      for (var i = 0; i < 10; i++) {
        await g.moveBy(Offset(r.width * 0.06, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await t.pumpAndSettle();
    }

    void seritteDegil(WidgetTester t, Finder f, String ad) {
      final r = t.getRect(f);
      expect(r.left, greaterThanOrEqualTo(geriKaydirmaGenisligi), reason: '$ad sol kenar şeridine taşmamalı');
      final genislik = (t.view.physicalSize / t.view.devicePixelRatio).width;
      expect(r.right, lessThanOrEqualTo(genislik - geriKaydirmaGenisligi), reason: '$ad sağ kenar şeridine (sağdan sola yazımda) taşmamalı');
    }

    testWidgets('yer düzenleme: yarıçap kaydırıcısı soldan sürüklenince değişir, ekran kapanmaz; simge listesi şeritte değil', (t) async {
      t.view.physicalSize = const Size(400, 1600);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      final app = AppState(istemci: Api(client: MockClient((_) async => http.Response('{}', 200))));
      await t.pumpWidget(_uygulama(() => const PlaceEditScreen(), app: app));
      await _ac(t);
      final kaydirici = find.byType(Slider);
      seritteDegil(t, kaydirici, 'Yarıçap kaydırıcısı');
      seritteDegil(t, find.byWidgetPredicate((w) => w is ListView && w.scrollDirection == Axis.horizontal), 'Simge listesi');
      expect(find.text('Yarıçap: 150 m'), findsOneWidget);
      await soldanSurukle(t, kaydirici);
      expect(find.byType(PlaceEditScreen), findsOneWidget);
      expect(find.text('Yarıçap: 150 m'), findsNothing);
    }, variant: _androidVeIos);

    testWidgets('üye ekranı: zaman çizelgesi soldan sürüklenince zaman değişir, ekran kapanmaz; gün listesi şeritte değil', (t) async {
      t.view.physicalSize = const Size(400, 2400);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      final s = SahteSunucu();
      s.yanitlar['GET /circles/1/members/2/history'] = (_) => {
            'points': [
              {'lat': 38.43, 'lng': 27.15, 'recorded_at': '2026-12-09T05:00:00Z'},
              {'lat': 38.44, 'lng': 27.16, 'recorded_at': '2026-12-09T09:00:00Z'},
            ],
            'events': [],
          };
      final app = afetUygulamasi(s, bayrak: false);
      await t.pumpWidget(_uygulama(() => const MemberScreen(circleId: 1, memberId: 2), app: app));
      await _ac(t);
      final kaydirici = find.byType(Slider);
      expect(kaydirici, findsOneWidget);
      seritteDegil(t, kaydirici, 'Zaman çizelgesi');
      seritteDegil(t, find.byWidgetPredicate((w) => w is ListView && w.scrollDirection == Axis.horizontal), 'Gün listesi');
      final once = t.widget<Slider>(kaydirici).value;
      await soldanSurukle(t, kaydirici);
      expect(find.byType(MemberScreen), findsOneWidget);
      expect(t.widget<Slider>(kaydirici).value, isNot(once));
      // Sayfanın yenileme zamanlayıcısı kapansın
      await t.pumpWidget(const SizedBox());
    }, variant: _androidVeIos);

    testWidgets('GeriKenarPayi: çentikli yatay ekranda kenar boşluğu kadar içeri alır', (t) async {
      await t.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(800, 400), padding: EdgeInsets.only(left: 44, right: 30)),
          child: Scaffold(body: GeriKenarPayi(child: Container(key: const ValueKey('ic'), height: 40))),
        ),
      ));
      final r = t.getRect(find.byKey(const ValueKey('ic')));
      expect(r.left, 44);
      expect(r.right, 800 - 30);
    });

    testWidgets('GeriKenarPayi: üstteki boşluk düşülür', (t) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: GeriKenarPayi(ustBosluk: 8, child: Container(key: const ValueKey('ic'), height: 40)),
          ),
        ),
      ));
      final r = t.getRect(find.byKey(const ValueKey('ic')));
      expect(r.left, geriKaydirmaGenisligi);
    });
  });

}
