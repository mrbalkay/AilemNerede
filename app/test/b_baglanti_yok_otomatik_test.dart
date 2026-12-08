// Bağlantı yok ekranı kendiliğinden yeniden dener: belirli aralıkla ve uygulama öne gelince.
import 'package:ailemnerede/widgets/baglanti_yok.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('20 sn arayla kendiliğinden yeniden dener', (t) async {
    var denendi = 0;
    await t.pumpWidget(MaterialApp(home: BaglantiYokEkrani(onTekrarDene: () async => denendi++, onCikis: () async {})));
    await t.pump(const Duration(seconds: 19));
    expect(denendi, 0);
    await t.pump(const Duration(seconds: 1));
    expect(denendi, 1);
    await t.pump(const Duration(seconds: 20));
    expect(denendi, 2);
  });

  testWidgets('Deneme sürerken yenisi başlamaz; hata ekranı bozmaz', (t) async {
    var denendi = 0;
    await t.pumpWidget(MaterialApp(
      home: BaglantiYokEkrani(
        otomatikAralik: const Duration(seconds: 5),
        onTekrarDene: () async {
          denendi++;
          await Future<void>.delayed(const Duration(seconds: 12));
          throw Exception('ağ yok');
        },
        onCikis: () async {},
      ),
    ));
    await t.pump(const Duration(seconds: 5));
    await t.pump(const Duration(seconds: 5));
    await t.pump(const Duration(seconds: 5));
    expect(denendi, 1, reason: 'ilk deneme 12 sn sürüyor');
    await t.pump(const Duration(seconds: 5));
    expect(denendi, 2);
    await t.pump(const Duration(seconds: 15));
    expect(find.text('Bağlantı yok'), findsOneWidget);
    // Süren denemenin bitmesi beklenir
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 12));
  });

  testWidgets('Uygulama öne gelince hemen dener; arka plandayken zamanlayıcı istek atmaz', (t) async {
    var denendi = 0;
    await t.pumpWidget(MaterialApp(home: BaglantiYokEkrani(onTekrarDene: () async => denendi++, onCikis: () async {})));
    for (final d in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      t.binding.handleAppLifecycleStateChanged(d);
    }
    await t.pump(const Duration(seconds: 60));
    expect(denendi, 0, reason: 'arka planda boşuna istek yok');
    for (final d in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(d);
    }
    await t.pump();
    expect(denendi, 1);
  });

  testWidgets('Ekran kapanınca zamanlayıcı durur', (t) async {
    var denendi = 0;
    await t.pumpWidget(MaterialApp(home: BaglantiYokEkrani(onTekrarDene: () async => denendi++, onCikis: () async {})));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 2));
    expect(denendi, 0);
  });
}
