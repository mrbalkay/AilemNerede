import 'package:ailemnerede/screens/yolculuk_rizasi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<bool?> ac(WidgetTester tester, String dugme) async {
    bool? sonuc;
    var kapandi = false;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            sonuc = await yolculukRizasiSor(context);
            kapandi = true;
          },
          child: const Text('aç'),
        ),
      ),
    ));
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();
    expect(find.textContaining('anlık hızın ve gidiş yönün'), findsOneWidget);
    expect(find.textContaining('"Araçta" durumun yine görünür'), findsOneWidget);
    await tester.tap(find.text(dugme));
    await tester.pumpAndSettle();
    expect(kapandi, isTrue);
    return sonuc;
  }

  testWidgets('Paylaş seçilirse rıza verilir', (tester) async {
    expect(await ac(tester, 'Paylaş'), isTrue);
  });

  testWidgets('Paylaşma seçilirse rıza verilmez', (tester) async {
    expect(await ac(tester, 'Paylaşma'), isFalse);
  });

  testWidgets('Dışına dokunmak pencereyi kapatmaz', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(onPressed: () => yolculukRizasiSor(context), child: const Text('aç')),
      ),
    ));
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Paylaşma'), findsOneWidget);
  });
}
