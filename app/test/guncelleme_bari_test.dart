import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/services/guncelleme.dart';
import 'package:ailemnerede/widgets/guncelleme_bari.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const bilgi = GuncellemeBilgisi(surum: '1.1.0', adres: 'https://apps.apple.com/app/id1');

  Future<void> kur(WidgetTester t, {GuncellemeBilgisi? b = bilgi, VoidCallback? guncelle, VoidCallback? kapat}) =>
      t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: GuncellemeKatmani(
            bilgi: b,
            onGuncelle: guncelle ?? () {},
            onKapat: kapat ?? () {},
            child: const Text('içerik'),
          ),
        ),
      ));

  tearDown(() => Dil.testIcin('tr'));

  testWidgets('yeni sürüm varsa bar ve Güncelle düğmesi görünür, içerik altta kalır', (t) async {
    var basildi = false;
    await kur(t, guncelle: () => basildi = true);
    expect(find.textContaining('1.1.0'), findsOneWidget);
    expect(find.text('içerik'), findsOneWidget);
    await t.tap(find.text('Güncelle'));
    expect(basildi, isTrue);
  });

  testWidgets('kapatma düğmesi çağrılır', (t) async {
    var kapandi = false;
    await kur(t, kapat: () => kapandi = true);
    await t.tap(find.bySemanticsLabel('Kapat'));
    expect(kapandi, isTrue);
  });

  testWidgets('güncelleme yoksa bar görünmez', (t) async {
    await kur(t, b: null);
    expect(find.text('Güncelle'), findsNothing);
    expect(find.text('içerik'), findsOneWidget);
  });

  testWidgets('İngilizcede düğme Update', (t) async {
    Dil.testIcin('en');
    await kur(t);
    expect(find.text('Update'), findsOneWidget);
    expect(find.bySemanticsLabel('Close'), findsOneWidget);
  });

  // Gerileme: app.dart barı MaterialApp.builder içinde, Navigator'ın Overlay'inin ÜSTÜNDE kurar.
  // Orada Tooltip gibi Overlay isteyen bir parça "No Overlay widget found" ile çöker.
  testWidgets('MaterialApp.builder içinde (Overlay üstünde) çökmeden kurulur ve kapanır', (t) async {
    var bilgiNow = bilgi as GuncellemeBilgisi?;
    var guncellendi = false;
    late StateSetter yenile;
    await t.pumpWidget(StatefulBuilder(builder: (context, setState) {
      yenile = setState;
      return MaterialApp(
        // ignore: deprecated_member_use
        builder: (c, child) => MaterialUiCompatibilityBridge(
          child: GuncellemeKatmani(
            bilgi: bilgiNow,
            onGuncelle: () => guncellendi = true,
            onKapat: () => yenile(() => bilgiNow = null),
            child: child!,
          ),
        ),
        home: const Scaffold(body: Text('içerik')),
      );
    }));
    expect(t.takeException(), isNull);
    expect(find.textContaining('1.1.0'), findsOneWidget);

    await t.tap(find.text('Güncelle'));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(guncellendi, isTrue);

    // Kapat düğmesi tooltip'siz ama ekran okuyucu için etiketli; dokununca bar kapanır
    final semantik = t.ensureSemantics();
    await t.pump();
    // Sayfa rotasının BlockSemantics'i barı ekran okuyucudan gizlememeli
    expect(find.bySemanticsLabel('Kapat'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('1.1.0')), findsOneWidget);
    semantik.dispose();
    await t.tap(find.byIcon(Icons.close_rounded));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.textContaining('1.1.0'), findsNothing);
    expect(find.text('içerik'), findsOneWidget);
  });
}
