import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/screens/hesap_ekrani.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _ac(WidgetTester t, Widget w) => t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));

void main() {
  test('fotoğraf boyutu denetimi', () {
    expect(fotoBoyutHatasi(120000), isNull);
    expect(fotoBoyutHatasi(700000), isNull);
    expect(fotoBoyutHatasi(700001), contains('çok büyük'));
  });

  testWidgets('hesap ekranı açıkken oturum kapanırsa ekran kapanır', (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final app = AppState()..user = User(id: 1, name: 'Ayşe', email: 'a@b.c', avatarColor: '#0E7C7B', ageGroup: 'adult');
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HesapEkrani())),
            child: const Text('kök'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('kök'));
    await t.pumpAndSettle();
    expect(find.byType(HesapEkrani), findsOneWidget);
    app.user = null; // başka cihazda şifre değişti, hesap askıya alındı vb.
    app.notifyListeners();
    await t.pumpAndSettle();
    expect(find.byType(HesapEkrani), findsNothing);
    expect(find.text('kök'), findsOneWidget);
  });

  testWidgets('İngilizce seçiliyken şifre formu İngilizce', (t) async {
    Dil.testIcin('en');
    addTearDown(() => Dil.testIcin('tr'));
    await _ac(t, SifreFormu(kaydet: (m, y) async {}, bitti: () {}));
    expect(find.widgetWithText(TextField, 'Current password'), findsOneWidget);
    await t.tap(find.text('Change password'));
    await t.pumpAndSettle();
    expect(find.text('Enter your current password.'), findsOneWidget);
    expect(fotoBoyutHatasi(700001), contains('too large'));
  });

  group('şifre', () {
    late List<(String, String)> kayitlar;
    late int bitti;

    Future<void> ac(WidgetTester t) {
      kayitlar = [];
      bitti = 0;
      return _ac(t, SifreFormu(kaydet: (m, y) async => kayitlar.add((m, y)), bitti: () => bitti++));
    }

    Future<void> doldur(WidgetTester t, String mevcut, String yeni, String tekrar) async {
      await t.enterText(find.widgetWithText(TextField, 'Mevcut şifre'), mevcut);
      await t.enterText(find.widgetWithText(TextField, 'Yeni şifre'), yeni);
      await t.enterText(find.widgetWithText(TextField, 'Yeni şifre (tekrar)'), tekrar);
      await t.tap(find.text('Şifreyi değiştir'));
      await t.pumpAndSettle();
    }

    testWidgets('kısa şifre kaydetmez', (t) async {
      await ac(t);
      await doldur(t, 'eski-sifre', 'kisa', 'kisa');
      expect(find.text('Yeni şifre en az 8 karakter olmalı.'), findsOneWidget);
      expect(kayitlar, isEmpty);
    });

    testWidgets('şifreler aynı değilse kaydetmez', (t) async {
      await ac(t);
      await doldur(t, 'eski-sifre', 'yeni-sifre-1', 'yeni-sifre-2');
      expect(find.text('Şifreler aynı değil.'), findsOneWidget);
      expect(kayitlar, isEmpty);
    });

    testWidgets('mevcut şifre boşsa kaydetmez', (t) async {
      await ac(t);
      await doldur(t, '', 'yeni-sifre-1', 'yeni-sifre-1');
      expect(find.text('Mevcut şifreni yaz.'), findsOneWidget);
      expect(kayitlar, isEmpty);
    });

    testWidgets('geçerli şifre kaydeder', (t) async {
      await ac(t);
      await doldur(t, 'eski-sifre', 'yeni-sifre-1', 'yeni-sifre-1');
      expect(kayitlar, [('eski-sifre', 'yeni-sifre-1')]);
      expect(bitti, 1);
    });

    testWidgets('sunucu hatası gösterilir, akış bitmez', (t) async {
      await _ac(t, SifreFormu(kaydet: (m, y) async => throw ApiException(400, 'invalid_credentials', 'Mevcut şifre hatalı.'), bitti: () => fail('bitmemeli')));
      await doldur(t, 'yanlis', 'yeni-sifre-1', 'yeni-sifre-1');
      expect(find.text('Mevcut şifre hatalı.'), findsOneWidget);
    });
  });

  group('e-posta', () {
    late List<(String, String)> istekler;
    late List<String> kodlar;
    late int bitti;

    Future<void> ac(WidgetTester t) {
      istekler = [];
      kodlar = [];
      bitti = 0;
      return _ac(
        t,
        EpostaDegistirAkisi(
          kodIste: (e, s) async => istekler.add((e, s)),
          dogrula: (k) async => kodlar.add(k),
          bitti: () => bitti++,
        ),
      );
    }

    Future<void> kodGonder(WidgetTester t) async {
      await t.enterText(find.widgetWithText(TextField, 'Yeni e-posta adresi'), 'yeni@ornek.com');
      await t.enterText(find.widgetWithText(TextField, 'Mevcut şifre'), 'gizli-sifre');
      await t.tap(find.text('Kod gönder'));
      await t.pumpAndSettle();
    }

    testWidgets('e-posta akışı kod adımına geçer', (t) async {
      await ac(t);
      await kodGonder(t);
      expect(istekler, [('yeni@ornek.com', 'gizli-sifre')]);
      expect(find.textContaining('yeni@ornek.com adresine 6 haneli bir kod gönderdik'), findsOneWidget);
      expect(find.textContaining('15 dakika'), findsOneWidget);
    });

    testWidgets('geçersiz adres kod istemez', (t) async {
      await ac(t);
      await t.enterText(find.widgetWithText(TextField, 'Yeni e-posta adresi'), 'adres-degil');
      await t.enterText(find.widgetWithText(TextField, 'Mevcut şifre'), 'gizli-sifre');
      await t.tap(find.text('Kod gönder'));
      await t.pumpAndSettle();
      expect(find.text('Geçerli bir e-posta adresi yaz.'), findsOneWidget);
      expect(istekler, isEmpty);
    });

    testWidgets('kod altı hane değilse doğrulamaz', (t) async {
      await ac(t);
      await kodGonder(t);
      await t.enterText(find.widgetWithText(TextField, 'Doğrulama kodu'), '123');
      await t.tap(find.text('Doğrula'));
      await t.pumpAndSettle();
      expect(find.text('Kod 6 haneli olmalı.'), findsOneWidget);
      expect(kodlar, isEmpty);
    });

    testWidgets('doğru kod akışı bitirir', (t) async {
      await ac(t);
      await kodGonder(t);
      await t.enterText(find.widgetWithText(TextField, 'Doğrulama kodu'), '123456');
      await t.tap(find.text('Doğrula'));
      await t.pumpAndSettle();
      expect(kodlar, ['123456']);
      expect(bitti, 1);
    });

    testWidgets('kod yeniden gönderilir', (t) async {
      await ac(t);
      await kodGonder(t);
      await t.tap(find.text('Kodu yeniden gönder'));
      await t.pumpAndSettle();
      expect(istekler, hasLength(2));
    });
  });
}
