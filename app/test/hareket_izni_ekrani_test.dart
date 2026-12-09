import 'package:ailemnerede/screens/onboarding_screens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Hareket izni ekranı açıklamayı ve iki seçeneği gösterir; "Şimdi değil" kapatır', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HareketIzniEkrani())),
          child: const Text('aç'),
        ),
      ),
    ));
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();

    expect(find.text('Hareket algılama'), findsOneWidget);
    expect(find.textContaining('Çemberindekiler haritada'), findsOneWidget);
    expect(find.textContaining('pilin korunur'), findsOneWidget);
    expect(find.textContaining('kimseyle paylaşılmaz'), findsOneWidget);
    expect(find.text('İzin ver'), findsOneWidget);

    // Üstte Geri satırı var: küçük test ekranında düğme kaydırılarak görünür
    await tester.ensureVisible(find.text('Şimdi değil'));
    await tester.pump();
    await tester.tap(find.text('Şimdi değil'));
    await tester.pumpAndSettle();
    expect(find.byType(HareketIzniEkrani), findsNothing);
    expect(find.text('aç'), findsOneWidget);
  });
}
