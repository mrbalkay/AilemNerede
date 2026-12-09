import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/screens/auth_screens.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => Dil.testIcin('tr'));

  Map<String, dynamic> govde({required bool minor}) => AppState.kayitGovdesi(
        name: 'Ada',
        email: 'ada@example.com',
        password: '12345678',
        minor: minor,
        guardian: minor,
        pushAbroad: false,
        otaAbroad: false,
        tripSummary: false,
      );

  test('13-17 yaş kaydında veli izni ve 13+ beyanı gönderilir', () {
    final g = govde(minor: true);
    expect(g['age_group'], 'minor');
    final c = g['consents'] as Map;
    expect(c['guardian'], isTrue);
    expect(c['age_13_plus'], isTrue);
  });

  test('yetişkin kaydında veli izni ve 13+ beyanı gönderilmez', () {
    final g = govde(minor: false);
    expect(g['age_group'], 'adult');
    final c = g['consents'] as Map;
    expect(c.containsKey('guardian'), isFalse);
    expect(c.containsKey('age_13_plus'), isFalse);
  });

  Future<void> kur(WidgetTester t) async {
    t.view.physicalSize = const Size(1200, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: RegisterScreen()));
  }

  FilledButton hesapDugmesi(WidgetTester t) =>
      t.widget<FilledButton>(find.ancestor(of: find.text('Hesabı oluştur'), matching: find.byType(FilledButton)));

  /// Metnin yanındaki onay kutusu (metindeki bağlantılara dokunmamak için kutuya basılır)
  Finder kutu(String metin) => find.descendant(
        of: find.ancestor(of: find.textContaining(metin, findRichText: true), matching: find.byType(Row)).first,
        matching: find.byType(Checkbox),
      );

  Future<void> rizalariVer(WidgetTester t) async {
    await t.tap(kutu('KVKK aydınlatma metnini'));
    await t.tap(kutu('açık rıza veriyorum. Paylaşımı'));
    await t.pump();
  }

  testWidgets('13 yaşından küçük seçilince mesaj görünür ve Hesabı oluştur kapalı kalır', (t) async {
    await kur(t);
    await rizalariVer(t);
    expect(hesapDugmesi(t).onPressed, isNull, reason: 'yaş seçilmeden kayıt olunmaz');

    await t.tap(find.text("13'ten küçük"));
    await t.pump();
    expect(find.textContaining('13 yaşından küçükler hesap açamaz'), findsOneWidget);
    expect(find.textContaining('Velim veya vasim'), findsNothing);
    expect(hesapDugmesi(t).onPressed, isNull);

    await t.tap(find.text('18 ve üstü'));
    await t.pump();
    expect(find.textContaining('13 yaşından küçükler hesap açamaz'), findsNothing);
    expect(hesapDugmesi(t).onPressed, isNotNull);
  });

  testWidgets('13-17 yaş: veli izni olmadan Hesabı oluştur kapalı', (t) async {
    await kur(t);
    await rizalariVer(t);
    await t.tap(find.text('13–17'));
    await t.pump();
    expect(hesapDugmesi(t).onPressed, isNull);
    await t.tap(kutu('Velim veya vasim'));
    await t.pump();
    expect(hesapDugmesi(t).onPressed, isNotNull);
  });

  testWidgets('İngilizcede Under 13 mesajı', (t) async {
    Dil.testIcin('en');
    await kur(t);
    await t.tap(find.text('Under 13'));
    await t.pump();
    expect(find.textContaining("Children under 13 can't create an account"), findsOneWidget);
  });
}
