import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:ailemnerede/state/session_store.dart';
import 'package:ailemnerede/widgets/baglanti_yok.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  tearDown(() => Dil.testIcin('tr'));

  testWidgets('Bağlantı yok ekranı: metin ve Tekrar dene düğmesi', (t) async {
    var denendi = 0;
    var cikildi = 0;
    await t.pumpWidget(MaterialApp(home: BaglantiYokEkrani(onTekrarDene: () async => denendi++, onCikis: () async => cikildi++)));
    expect(find.text('Bağlantı yok'), findsOneWidget);
    expect(find.textContaining('İnternet bağlantını'), findsOneWidget);
    await t.tap(find.text('Tekrar dene'));
    await t.pump();
    expect(denendi, 1);
    await t.tap(find.text('Çıkış yap'));
    await t.pump();
    expect(cikildi, 1);
  });

  testWidgets('Sunucu mesajı varsa genel metin yerine o gösterilir', (t) async {
    await t.pumpWidget(MaterialApp(home: BaglantiYokEkrani(onTekrarDene: () async {}, onCikis: () async {}, mesaj: 'Bakımdayız')));
    expect(find.text('Bakımdayız'), findsOneWidget);
    expect(find.textContaining('İnternet bağlantını'), findsNothing);
  });

  testWidgets('İngilizcede No connection / Try again', (t) async {
    Dil.testIcin('en');
    await t.pumpWidget(MaterialApp(home: BaglantiYokEkrani(onTekrarDene: () async {}, onCikis: () async {})));
    expect(find.text('No connection'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Log out'), findsOneWidget);
  });

  testWidgets('Açılışta sunucu hatası (401 değil): oturum kapanmaz, offline durumuna geçilir', (t) async {
    // flutter_test her HTTP isteğine 400 döner: ağ/sunucu hatası yerine geçer
    FlutterSecureStorage.setMockInitialValues({'an_token': 'deneme-token'});
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final app = AppState();
    await t.runAsync(app.bootstrap);
    expect(app.status, AppStatus.offline);
    expect(await t.runAsync(SessionStore.token), 'deneme-token', reason: 'token korunmalı');
  });
}
