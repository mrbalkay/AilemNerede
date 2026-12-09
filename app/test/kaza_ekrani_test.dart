// Tam ekran "İyi misin?" sayfası: büyük sayaç, İyiyim / Yardım çağır, gönderildikten sonra
// kişinin kendisinin basacağı 112 düğmesi, SMS yedeği ve "Aslında iyiyim".
import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/screens/kaza_ekrani.dart';
import 'package:ailemnerede/services/kaza_algilama.dart';
import 'package:ailemnerede/services/kaza_dedektoru.dart';
import 'package:ailemnerede/services/kaza_yonlendirme.dart';
import 'package:ailemnerede/services/sms_yedek.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  late List<Object> giden;
  late List<Uri> acilan;
  late List<http.Request> istekler;
  final aday = KazaAdayi(darbeZamani: DateTime.utc(2026, 12, 9, 10), tepeG: 9, lat: 41.01, lng: 29.02);

  setUp(() {
    giden = [];
    acilan = [];
    istekler = [];
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    KazaYonlendirme.testIcinSifirla();
    KazaYonlendirme.goreveGonder = giden.add;
  });
  tearDown(KazaYonlendirme.testIcinSifirla);

  Future<AppState> ac(WidgetTester t, KazaEkranDurumu d) async {
    final app = AppState(
      istemci: Api(client: MockClient((r) async {
        istekler.add(r);
        return http.Response('{"ok": true}', 200);
      })),
    );
    KazaYonlendirme.durumGeldi(d);
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => KazaEkrani(adresAcici: (u) async {
                acilan.add(u);
                return true;
              }),
            )),
            child: const Text('kök'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('kök'));
    await t.pumpAndSettle();
    return app;
  }

  testWidgets('geri sayım: büyük sayaç ve iki düğme; geri tuşu kapatmaz', (t) async {
    final bitis = DateTime.now().add(const Duration(seconds: 30));
    await ac(t, KazaEkranDurumu(asama: KazaAsama.geriSayim, aday: aday, bitis: bitis));
    expect(find.text('İyi misin?'), findsOneWidget);
    expect(find.text('30'), findsOneWidget);
    expect(find.text('İyiyim'), findsOneWidget);
    expect(find.text('Yardım çağır'), findsOneWidget);
    expect(find.textContaining("112'nin yerini tutmaz"), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    expect(find.text('27'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pump();
    expect(find.byType(KazaEkrani), findsOneWidget);
  });

  testWidgets('İyiyim ve Yardım çağır yanıtı algılamaya iletir', (t) async {
    await ac(t, KazaEkranDurumu(asama: KazaAsama.geriSayim, aday: aday, bitis: DateTime.now().add(const Duration(seconds: 30))));
    await t.tap(find.text('Yardım çağır'));
    await t.pump();
    await t.tap(find.text('İyiyim'));
    await t.pump();
    expect(giden, [
      {'kaza_yanit': 'yardim'},
      {'kaza_yanit': 'iyiyim'},
    ]);
  });

  testWidgets('durum kapanınca ekran kapanır', (t) async {
    await ac(t, KazaEkranDurumu(asama: KazaAsama.geriSayim, aday: aday, bitis: DateTime.now().add(const Duration(seconds: 30))));
    KazaYonlendirme.durumGeldi(const KazaEkranDurumu(asama: KazaAsama.kapandi));
    await t.pumpAndSettle();
    expect(find.byType(KazaEkrani), findsNothing);
    expect(find.text('kök'), findsOneWidget);
  });

  testWidgets('gönderildi: 112 düğmesine kişi basar, uygulama kendiliğinden aramaz', (t) async {
    await ac(t, KazaEkranDurumu(asama: KazaAsama.gonderildi, aday: aday, kayitId: 12));
    expect(find.text('Çemberine haber verildi'), findsOneWidget);
    expect(acilan, isEmpty);
    await t.tap(find.text("112'yi ara"));
    await t.pump();
    expect(acilan, [acilAramaAdresi]);
  });

  testWidgets('gönderildi: Aslında iyiyim → false_alarm ve ekran kapanır', (t) async {
    await ac(t, KazaEkranDurumu(asama: KazaAsama.gonderildi, aday: aday, kayitId: 12));
    await t.runAsync(() async {
      await t.tap(find.text('Aslında iyiyim'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pumpAndSettle();
    final r = istekler.single;
    expect(r.url.path, endsWith('/crash-events/12/status'));
    expect(jsonDecode(r.body), {'status': 'false_alarm'});
    expect(giden, [
      {'kaza_kapat': true},
    ]);
    expect(find.byType(KazaEkrani), findsNothing);
  });

  testWidgets('gönderilemedi: SMS yedeği kişileri ve 112', (t) async {
    await t.runAsync(() => SmsKisileri.kaydet(const [SmsKisisi(ad: 'Annem', telefon: '0532 111 22 33')]));
    await ac(t, KazaEkranDurumu(asama: KazaAsama.gonderilemedi, aday: aday));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(find.text('Çemberine haber verilemedi'), findsOneWidget);
    expect(find.text("112'yi ara"), findsOneWidget);
    expect(find.text('Aslında iyiyim'), findsNothing);
    await t.tap(find.text('Annem'));
    await t.pump();
    final sms = acilan.single;
    expect(sms.scheme, 'sms');
    expect(sms.toString(), contains('05321112233'));
    final govde = Uri.decodeComponent(sms.toString().split('body=').last);
    expect(govde, contains('Yardım lazım'));
    expect(govde, contains('Kaza geçirmiş olabilirim'));
    expect(govde, contains('41.01000,29.02000'));
  });

  testWidgets('SMS kişisi yoksa nereden ekleneceği söylenir', (t) async {
    await ac(t, KazaEkranDurumu(asama: KazaAsama.gonderilemedi, aday: aday));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(find.textContaining('SMS kişisi yok'), findsOneWidget);
  });

  testWidgets('Kapat: ekran kapanır, hizmete haber verilir', (t) async {
    await ac(t, KazaEkranDurumu(asama: KazaAsama.gonderildi, aday: aday, kayitId: 12));
    await t.tap(find.text('Kapat'));
    await t.pumpAndSettle();
    expect(find.byType(KazaEkrani), findsNothing);
    expect(giden, [
      {'kaza_kapat': true},
    ]);
  });
  testWidgets('erişim yok: algılamanın kapandığı söylenir, 112 ve SMS yedeği kalır', (t) async {
    await ac(t, KazaEkranDurumu(asama: KazaAsama.erisimYok, aday: aday));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(find.text('Çemberine haber verilemedi'), findsOneWidget);
    expect(find.textContaining('Kaza algılama bu hesapta artık açık değil'), findsOneWidget);
    expect(find.textContaining('İnternet'), findsNothing);
    expect(find.text("112'yi ara"), findsOneWidget);
    expect(find.text('SMS ile haber ver'), findsOneWidget);
    expect(find.text('Aslında iyiyim'), findsNothing);
  });

  testWidgets('geri sayımın süresi çoktan geçti ve durum gelmiyor (hizmet kapandı): ekran kapatılabilir', (t) async {
    await ac(t, KazaEkranDurumu(asama: KazaAsama.geriSayim, aday: aday, bitis: DateTime.now().subtract(const Duration(seconds: 20))));
    expect(find.text('0'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(KazaEkrani), findsNothing);
  });
}
