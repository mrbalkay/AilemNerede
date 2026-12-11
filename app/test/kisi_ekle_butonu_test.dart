// Haritadaki "Kişi ekle" düğmesi: etiket (Türkçe/İngilizce), yuvarlağa ve etikete dokunma,
// pasif hâl, erişilebilirlik etiketi, büyük yazıda taşmama ve OTA'ya uygun simge.
import 'dart:io';

import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/screens/map_tab.dart' show sagSutunYuksekligi;
import 'package:ailemnerede/widgets/kisi_ekle_butonu.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _sar(Widget w, {double olcek = 1}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(olcek)),
    child: Scaffold(
      body: Align(alignment: Alignment.bottomRight, child: w),
    ),
  ),
);

void main() {
  setUp(() => Dil.testIcin('tr'));
  tearDown(() => Dil.testIcin('tr'));

  testWidgets('etiket görünür; yuvarlağa ve etikete dokunmak çağırır', (t) async {
    var sayi = 0;
    await t.pumpWidget(_sar(KisiEkleButonu(onTap: () => sayi++)));
    expect(find.text('Kişi ekle'), findsOneWidget);
    expect(find.byIcon(Icons.person_add_alt_1_rounded), findsOneWidget);

    await t.tap(find.byIcon(Icons.person_add_alt_1_rounded));
    await t.pump();
    expect(sayi, 1, reason: 'yuvarlağa dokunma bir kez çağırmalı');

    await t.tap(find.text('Kişi ekle'));
    await t.pump();
    expect(sayi, 2, reason: 'etikete dokunma da çağırmalı');
  });

  testWidgets('İngilizce etiket', (t) async {
    Dil.testIcin('en');
    await t.pumpWidget(_sar(KisiEkleButonu(onTap: () {})));
    expect(find.text('Add person'), findsOneWidget);
  });

  testWidgets('onTap yoksa pasif: dokunma bir şey yapmaz, erişilebilirlikte pasif düğme', (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(_sar(const KisiEkleButonu(onTap: null)));
    await t.tap(find.byType(KisiEkleButonu), warnIfMissed: false);
    await t.pump();
    expect(
      t.getSemantics(find.byType(KisiEkleButonu)),
      matchesSemantics(label: 'Kişi ekle', isButton: true, hasEnabledState: true, isEnabled: false),
    );
    h.dispose();
  });

  testWidgets('erişilebilirlik: etkin düğme, tek etiket', (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(_sar(KisiEkleButonu(onTap: () {})));
    expect(
      t.getSemantics(find.byType(KisiEkleButonu)),
      matchesSemantics(label: 'Kişi ekle', isButton: true, hasEnabledState: true, isEnabled: true, hasTapAction: true),
    );
    h.dispose();
  });

  testWidgets('büyük yazıda taşmaz, sütunu genişletmez', (t) async {
    for (final (dil, olcek) in [('tr', 1.0), ('en', 1.0), ('tr', 2.5), ('en', 2.5)]) {
      Dil.testIcin(dil);
      await t.pumpWidget(_sar(KisiEkleButonu(onTap: () {}), olcek: olcek));
      expect(t.takeException(), isNull);
      final g = t.getSize(find.byType(KisiEkleButonu)).width;
      expect(g, lessThanOrEqualTo(KisiEkleButonu.genislik), reason: '$dil: sağdaki düğme sütununu genişletmesin ($g)');
    }
  });

  test('OTA: yalnızca mağaza sürümünde de kullanılan simge (yeni Icons.* yazı tipini değiştirir)', () {
    final kod = File('lib/widgets/kisi_ekle_butonu.dart').readAsStringSync();
    final simgeler = RegExp(r'Icons\.(\w+)').allMatches(kod).map((m) => m.group(1)).toSet();
    expect(simgeler, {'person_add_alt_1_rounded'});
  });

  test('sağ sütun yüksekliği: üst çubuğun altında kalır, çok küçük ekranda en az 160', () {
    MediaQueryData mq(double h, {double ust = 0, double alt = 0}) => MediaQueryData(
      size: Size(375, h),
      padding: EdgeInsets.only(top: ust, bottom: alt),
    );
    // iPhone SE/8: 667 - 80 (gezinme) - 108 (kapalı üye paneli ve boşluk) - 20 - 72 (üst çubuk)
    expect(sagSutunYuksekligi(mq(667, ust: 20)), 387);
    // Çentikli büyük telefon: 932 - 34 - 80 - 108 - 59 - 72
    expect(sagSutunYuksekligi(mq(932, ust: 59, alt: 34)), 579);
    expect(sagSutunYuksekligi(mq(400, ust: 20)), 160);
  });
}
