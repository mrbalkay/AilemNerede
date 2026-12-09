// "Minik bir güncelleme var" bildirimi: her ekranın üstünde ince bir bar; geri sayım (SOS, kaza),
// rıza pencereleri ve açılış akışı sürerken görünmez; sade görünümde büyük ve sade.
import 'dart:async';

import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/screens/kaza_algilama_ekrani.dart';
import 'package:ailemnerede/screens/yolculuk_rizasi.dart';
import 'package:ailemnerede/services/kaza_algilama.dart';
import 'package:ailemnerede/services/kaza_yonlendirme.dart';
import 'package:ailemnerede/services/ota_guncelleme.dart';
import 'package:ailemnerede/widgets/ota_bildirimi.dart';
import 'package:ailemnerede/widgets/sos.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'ota_guncelleme_test.dart' show SahteGuncelleyici;

void main() {
  late int yenidenBaslatma;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    yenidenBaslatma = 0;
  });

  tearDown(() {
    Dil.testIcin('tr');
    KazaYonlendirme.ekran.value = null;
  });

  Future<OtaGuncelleme> hazirOta({bool android = true}) async {
    final ota = OtaGuncelleme(
      guncelleyici: SahteGuncelleyici(mevcut: 1, sonraki: 2),
      android: android,
      izinli: true,
      yenidenBaslat: () async => yenidenBaslatma++,
    );
    await ota.denetle();
    return ota;
  }

  // Gerçek uygulamadaki gibi MaterialApp.builder içinde, Navigator'ın Overlay'inin ÜSTÜNDE.
  // [bekle]: bar çıktıktan sonra yanlış dokunma korumasının bitmesi beklenir.
  Future<void> kur(WidgetTester t, OtaGuncelleme ota,
      {bool sade = false, bool engelli = false, Widget? ev, double olcek = 1, bool bekle = true}) async {
    final gozlemci = PencereGozlemcisi();
    await t.pumpWidget(MaterialApp(
      navigatorObservers: [gozlemci],
      // ignore: deprecated_member_use
      builder: (c, child) => MaterialUiCompatibilityBridge(
        child: MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(olcek)),
          child: OtaKatmani(ota: ota, sade: sade, engelli: engelli, acikPencere: gozlemci.acik, child: child!),
        ),
      ),
      home: ev ?? const Scaffold(body: Text('içerik')),
    ));
    if (bekle) await t.pump(OtaKatmani.dokunmaGecikmesi);
  }

  Widget pencereAcan({bool kesintisiz = false}) => Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (c) {
                final pencere = AlertDialog(content: TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('kapat')));
                return kesintisiz ? KesintisizAlan(child: pencere) : pencere;
              },
            ),
            child: const Text('aç'),
          ),
        ),
      );

  testWidgets('güncelleme yoksa bar yok', (t) async {
    final ota = OtaGuncelleme(guncelleyici: SahteGuncelleyici(mevcut: 1, sonraki: 1), android: true, izinli: true);
    await ota.denetle();
    await kur(t, ota);
    expect(find.text('Minik bir güncelleme var'), findsNothing);
    expect(find.text('içerik'), findsOneWidget);
  });

  testWidgets('Android: bar çıkar, "Şimdi uygula" uygulamayı yeniden açar', (t) async {
    final ota = await hazirOta();
    await kur(t, ota);
    expect(t.takeException(), isNull);
    expect(find.text('Minik bir güncelleme var'), findsOneWidget);
    expect(find.text('içerik'), findsOneWidget);
    await t.tap(find.text('Şimdi uygula'));
    await t.pump();
    expect(yenidenBaslatma, 1);
  });

  testWidgets('Android: kapat düğmesi barı kaldırır (yama sonraki açılışta etkinleşir)', (t) async {
    final ota = await hazirOta();
    await kur(t, ota);
    await t.tap(find.bySemanticsLabel('Sonra'));
    await t.pump();
    expect(find.text('Minik bir güncelleme var'), findsNothing);
    expect(yenidenBaslatma, 0);
  });

  testWidgets('iOS: uygulama kapatılmaz; "tamamen kapatıp yeniden açınca etkin olur" denir, Tamam barı kapatır', (t) async {
    final ota = await hazirOta(android: false);
    await kur(t, ota);
    expect(find.textContaining('tamamen kapatıp'), findsOneWidget);
    expect(find.textContaining('uygulama değiştiriciden'), findsOneWidget);
    expect(find.text('Şimdi uygula'), findsNothing);
    await t.tap(find.text('Tamam'));
    await t.pump();
    expect(find.text('Minik bir güncelleme var'), findsNothing);
    expect(yenidenBaslatma, 0);
  });

  testWidgets('İngilizce metinler', (t) async {
    Dil.testIcin('en');
    final ota = await hazirOta();
    await kur(t, ota);
    expect(find.text('A small update is ready'), findsOneWidget);
    expect(find.text('Apply now'), findsOneWidget);
  });

  testWidgets('açılış akışı / giriş sürerken (engelli) görünmez', (t) async {
    final ota = await hazirOta();
    await kur(t, ota, engelli: true);
    expect(find.text('Minik bir güncelleme var'), findsNothing);
  });

  testWidgets('kaza "İyi misin?" geri sayımı sürerken görünmez, bitince görünür', (t) async {
    final ota = await hazirOta();
    KazaYonlendirme.ekran.value = KazaEkranDurumu(asama: KazaAsama.geriSayim, bitis: DateTime(2026));
    await kur(t, ota);
    expect(find.text('Minik bir güncelleme var'), findsNothing);
    KazaYonlendirme.ekran.value = null;
    await t.pump();
    expect(find.text('Minik bir güncelleme var'), findsOneWidget);
  });

  testWidgets('kesintisiz alan (SOS geri sayımı, rıza penceresi) açıkken görünmez, kapanınca görünür', (t) async {
    final ota = await hazirOta();
    await kur(t, ota, ev: pencereAcan(kesintisiz: true));
    expect(find.text('Minik bir güncelleme var'), findsOneWidget);
    await t.tap(find.text('aç'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Minik bir güncelleme var'), findsNothing);
    await t.tap(find.text('kapat'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Minik bir güncelleme var'), findsOneWidget);
  });

  testWidgets('sade görünüm: büyük yazı, iki büyük düğme (Şimdi uygula, Sonra)', (t) async {
    final ota = await hazirOta();
    await kur(t, ota, sade: true);
    final yazi = t.widget<Text>(find.text('Minik bir güncelleme var'));
    expect(yazi.style?.fontSize, greaterThanOrEqualTo(20));
    expect(find.text('Şimdi uygula'), findsOneWidget);
    await t.tap(find.text('Sonra'));
    await t.pump();
    expect(find.text('Minik bir güncelleme var'), findsNothing);
  });

  testWidgets('yeni yama etkinleştiyse kısa süre "Güncelleme uygulandı" görünür', (t) async {
    final ota = OtaGuncelleme(guncelleyici: SahteGuncelleyici(mevcut: 2, sonraki: 2), android: true);
    ota.uygulandi = true;
    await kur(t, ota);
    expect(find.text('Güncelleme uygulandı'), findsOneWidget);
    ota.uygulandiyiKapat();
    await t.pump();
    expect(find.text('Güncelleme uygulandı'), findsNothing);
  });

  testWidgets('herhangi bir pencere (onay, form) açıkken bar yerinde kalır ama dokunulamaz', (t) async {
    final ota = await hazirOta();
    await kur(t, ota, ev: pencereAcan());
    await t.tap(find.text('aç'));
    await t.pumpAndSettle();
    expect(find.text('Minik bir güncelleme var'), findsOneWidget, reason: 'içerik zıplamasın');
    await t.tap(find.text('Şimdi uygula'), warnIfMissed: false);
    await t.pump();
    expect(yenidenBaslatma, 0, reason: 'pencere sürerken uygulama yeniden açılmaz');
    await t.tap(find.text('kapat'));
    await t.pumpAndSettle();
    await t.tap(find.text('Şimdi uygula'));
    await t.pump();
    expect(yenidenBaslatma, 1);
  });

  testWidgets('bar yeni çıktığında kısa süre dokunulamaz (içerik kayarken yanlış dokunma)', (t) async {
    final ota = await hazirOta();
    await kur(t, ota, bekle: false);
    await t.tap(find.text('Şimdi uygula'), warnIfMissed: false);
    await t.pump();
    expect(yenidenBaslatma, 0);
    await t.pump(OtaKatmani.dokunmaGecikmesi);
    await t.tap(find.text('Şimdi uygula'));
    await t.pump();
    expect(yenidenBaslatma, 1);
  });

  testWidgets('en büyük yazı boyutunda bar ekranı kaplamaz, taşmaz', (t) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (final sade in [true, false]) {
      final ota = await hazirOta(android: false);
      await kur(t, ota, sade: sade, olcek: 3.1);
      expect(t.takeException(), isNull);
      // Yazı telefonun 3,1 ölçeğiyle değil sınırla çarpılır (testin yazı tipi gerçekten çok daha geniş:
      // yükseklik yerine ölçek denetlenir)
      final baslik = find.descendant(of: find.text('Minik bir güncelleme var'), matching: find.byType(RichText));
      final olcek = t.widget<RichText>(baslik).textScaler.scale(10) / 10;
      expect(olcek, sade ? OtaKatmani.sadeEnCokOlcek : OtaKatmani.enCokOlcek, reason: 'sade: $sade');
      expect(t.getSize(find.byKey(const ValueKey('ota-bar'))).height, lessThan(568), reason: 'sade: $sade');
    }
  });

  testWidgets('bar çıkınca ekran okuyucuya duyurulur (canlı bölge)', (t) async {
    final semantik = t.ensureSemantics();
    final ota = await hazirOta();
    await kur(t, ota);
    expect(t.getSemantics(find.byKey(const ValueKey('ota-bar'))), isSemantics(isLiveRegion: true));
    semantik.dispose();
  });

  testWidgets('ekran okuyucu barı görür (sayfa rotasının altında kalmaz)', (t) async {
    final ota = await hazirOta();
    await kur(t, ota);
    final semantik = t.ensureSemantics();
    await t.pump();
    expect(find.bySemanticsLabel('Minik bir güncelleme var'), findsOneWidget);
    expect(find.bySemanticsLabel('Sonra'), findsOneWidget);
    semantik.dispose();
  });

  group('kesintisiz alanlar', kesintisizAlanlar);
}

// SOS geri sayımı ve rıza pencereleri bildirim barını bastırır
void kesintisizAlanlar() {
  Future<void> ac(WidgetTester t, Future<Object?> Function(BuildContext) pencere) async {
    await t.pumpWidget(MaterialApp(
      home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => pencere(c), child: const Text('aç')))),
    ));
    await t.tap(find.text('aç'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
  }

  test('süren kesintisiz iş (SOS gönderimi) bitince ya da hata verince bastırma kalkar', () async {
    final once = KesintisizAlan.sayac.value;
    final bitti = Completer<int>();
    final is_ = KesintisizAlan.surerken(() => bitti.future);
    expect(KesintisizAlan.sayac.value, once + 1);
    bitti.complete(7);
    expect(await is_, 7);
    expect(KesintisizAlan.sayac.value, once);

    await expectLater(KesintisizAlan.surerken<void>(() async => throw Exception('ağ yok')), throwsException);
    expect(KesintisizAlan.sayac.value, once);
  });

  testWidgets('SOS geri sayımı kesintisiz alan', (t) async {
    await ac(t, (c) => showDialog<bool>(context: c, builder: (_) => const SosGeriSayim()));
    expect(find.byType(KesintisizAlan), findsOneWidget);
    expect(KesintisizAlan.sayac.value, 1);
    await t.tap(find.text('İptal'));
    await t.pumpAndSettle();
    expect(KesintisizAlan.sayac.value, 0);
  });

  testWidgets('yolculuk rızası penceresi kesintisiz alan', (t) async {
    await ac(t, yolculukRizasiSor);
    expect(find.byType(KesintisizAlan), findsOneWidget);
  });

  testWidgets('kaza algılama rıza penceresi kesintisiz alan', (t) async {
    await ac(t, kazaRizasiSor);
    expect(find.byType(KesintisizAlan), findsOneWidget);
  });
}
