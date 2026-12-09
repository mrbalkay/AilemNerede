// Küçük güncelleme rızasının (ota_abroad) mevcut hesaplara bir kez sorulması: kayıttan önce açılmış
// hesaplar rızayı hiç görmedi. Mobilde, ana ekrana ilk varışta (ilk sorulardan sonra) bir kez sorulur;
// "Evet, al" rızayı verir, "Hayır" ya da kişinin kapatması hiçbir şey göndermez. Geri sayım, rıza pencereleri,
// sade görünüm sürerken ve ön planda değilken sorulmaz; kaza ekranı ya da SOS açıldıysa o oturumda vazgeçilir.
// Pencereyi uygulama kapatırsa (bildirim yönlendirmesi) yanıt sayılmaz.
import 'dart:async';
import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/screens/ota_rizasi_sorusu.dart';
import 'package:ailemnerede/services/kaza_algilama.dart';
import 'package:ailemnerede/services/kaza_yonlendirme.dart';
import 'package:ailemnerede/services/ota_guncelleme.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:ailemnerede/state/session_store.dart';
import 'package:ailemnerede/widgets/ota_bildirimi.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'a_sahteler.dart';

const _baslik = 'Küçük güncellemeleri otomatik al?';

void main() {
  late List<http.Request> istekler;
  late bool sunucuHatasi;

  AppState uygulama({bool riza = false, int kullanici = 1, bool sade = false}) => AppState(
        istemci: Api(
          client: MockClient((r) async {
            istekler.add(r);
            if (sunucuHatasi) return http.Response('{"error":{"code":"x","message":"Kaydedilemedi"}}', 500);
            final b = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
            return http.Response(jsonEncode({'consents': b}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
          }),
        ),
      )
        ..user = User(id: kullanici, name: 'Ayşe', email: 'a@b.c', avatarColor: '#0E7C7B', ageGroup: 'adult')
        ..status = AppStatus.ready
        ..otaAbroadConsent = riza
        ..sadeGorunum = sade;

  Future<void> kur(WidgetTester t, AppState app, {bool etkin = true}) async {
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(home: OtaRizasiSorusu(etkin: etkin, child: const Scaffold(body: Text('ana ekran')))),
    ));
    await t.pumpAndSettle();
  }

  /// Aynı cihazda uygulamanın yeniden açılması: soru bileşeni sıfırdan kurulur
  Future<void> yenidenAc(WidgetTester t, AppState app) async {
    await t.pumpWidget(const SizedBox());
    await kur(t, app);
  }

  setUp(() async {
    await ortakKurulum();
    FlutterSecureStorage.setMockInitialValues({'an_token': 'T', 'an_user_id': '1'});
    SessionStore.testIcinSifirla();
    istekler = [];
    sunucuHatasi = false;
  });

  tearDown(() {
    Dil.testIcin('tr');
    KazaYonlendirme.ekran.value = null;
    OtaRizasiSorusu.platformVar = OtaRizasiSorusu.varsayilanPlatform;
  });

  testWidgets('rıza yoksa kayıttaki açık metinle bir kez sorulur; evet ve hayır eşit ağırlıkta', (t) async {
    await kur(t, uygulama());
    expect(find.text(_baslik), findsOneWidget);
    expect(find.text(otaRizaMetni()), findsOneWidget);
    expect(find.textContaining('Shorebird (ABD)'), findsOneWidget);
    // Karanlık desen yok: iki düğme aynı türde (aynı görsel ağırlık)
    expect(find.widgetWithText(FilledButton, 'Evet, al'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Hayır'), findsOneWidget);
    final evet = t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Evet, al'));
    final hayir = t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Hayır'));
    expect(evet.style, hayir.style);
    expect(t.getSize(find.widgetWithText(FilledButton, 'Evet, al')).height,
        t.getSize(find.widgetWithText(FilledButton, 'Hayır')).height);
  });

  testWidgets('İngilizcede', (t) async {
    Dil.testIcin('en');
    await kur(t, uygulama());
    expect(find.text('Get small updates automatically?'), findsOneWidget);
    expect(find.textContaining('Shorebird service (United States)'), findsOneWidget);
    expect(find.text('Yes, get them'), findsOneWidget);
    expect(find.text('No'), findsOneWidget);
  });

  testWidgets('rıza zaten verilmişse sorulmaz', (t) async {
    await kur(t, uygulama(riza: true));
    expect(find.text(_baslik), findsNothing);
    expect(istekler, isEmpty);
  });

  testWidgets('"Evet, al" rızayı sunucuya yazar, bir daha sorulmaz', (t) async {
    final app = uygulama();
    await kur(t, app);
    await t.tap(find.text('Evet, al'));
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(istekler, hasLength(1));
    expect(istekler.single.method, 'PUT');
    expect(istekler.single.url.path, endsWith('/me/consents'));
    expect(jsonDecode(istekler.single.body), {'ota_abroad': true});
    expect(app.otaAbroadConsent, isTrue);
    expect(app.otaSorulabilir, isTrue);
    expect(await OtaRizaSorusuKaydi.soruldu(1), isTrue);

    // Rıza sonra başka yerden geri alınsa da bu cihazda yeniden sorulmaz
    app.otaAbroadConsent = false;
    await yenidenAc(t, app);
    expect(find.text(_baslik), findsNothing);
  });

  testWidgets('"Hayır" hiçbir şey göndermez, bir daha sorulmaz', (t) async {
    final app = uygulama();
    await kur(t, app);
    await t.tap(find.text('Hayır'));
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(istekler, isEmpty);
    expect(app.otaAbroadConsent, isFalse);
    expect(await OtaRizaSorusuKaydi.soruldu(1), isTrue);

    await yenidenAc(t, app);
    expect(find.text(_baslik), findsNothing);
  });

  testWidgets('dışına dokunup kapatmak "Hayır" sayılır', (t) async {
    final app = uygulama();
    await kur(t, app);
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(istekler, isEmpty);
    expect(await OtaRizaSorusuKaydi.soruldu(1), isTrue);
    await yenidenAc(t, app);
    expect(find.text(_baslik), findsNothing);
  });

  testWidgets('rıza kaydedilemezse hata gösterilir, sorulmuş sayılmaz (sonraki açılışta yeniden)', (t) async {
    final app = uygulama();
    sunucuHatasi = true;
    await kur(t, app);
    await t.tap(find.text('Evet, al'));
    await t.pumpAndSettle();
    expect(find.text('Kaydedilemedi'), findsOneWidget);
    expect(app.otaAbroadConsent, isFalse);
    expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse);

    sunucuHatasi = false;
    await yenidenAc(t, app);
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('web\'de sorulmaz', (t) async {
    OtaRizasiSorusu.platformVar = () => false;
    await kur(t, uygulama());
    expect(find.text(_baslik), findsNothing);
    expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse);
  });

  testWidgets('ilk sorular (yolculuk rızası, bildirim izni) bitmeden sorulmaz', (t) async {
    final app = uygulama();
    await kur(t, app, etkin: false);
    expect(find.text(_baslik), findsNothing);
    await kur(t, app);
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('kaza ekranı açıksa sorulmaz; kapanınca da bu oturumda sorulmaz, sonraki açılışta sorulur', (t) async {
    KazaYonlendirme.ekran.value = KazaEkranDurumu(asama: KazaAsama.geriSayim, bitis: DateTime(2026));
    final app = uygulama();
    await kur(t, app);
    expect(find.text(_baslik), findsNothing);
    expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse);

    // "Gönderildi" ekranı kapandı: aileye kaza uyarısı gitmiş birine hemen rıza sorulmaz
    KazaYonlendirme.ekran.value = null;
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse);

    await yenidenAc(t, app);
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('kaza ekranı ilk sorular sürerken açılıp kapandıysa bu oturumda sorulmaz', (t) async {
    final app = uygulama();
    await kur(t, app, etkin: false);
    KazaYonlendirme.ekran.value = KazaEkranDurumu(asama: KazaAsama.geriSayim, bitis: DateTime(2026));
    await t.pump();
    KazaYonlendirme.ekran.value = null;
    await t.pump();
    await kur(t, app);
    expect(find.text(_baslik), findsNothing);
    expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse);
  });

  testWidgets('SOS geri sayımı ya da rıza penceresi (kesintisiz alan) açıkken sorulmaz; kapanınca bu oturumda sorulmaz', (t) async {
    final app = uygulama();
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: const MaterialApp(home: OtaRizasiSorusu(etkin: true, child: Scaffold(body: KesintisizAlan(child: Text('SOS'))))),
    ));
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);

    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: const MaterialApp(home: OtaRizasiSorusu(etkin: true, child: Scaffold(body: Text('ana ekran')))),
    ));
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse);

    await yenidenAc(t, app);
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('soru beklerken başlayan SOS gönderimi bitince de bu oturumda sorulmaz', (t) async {
    // Ön planda değil: soru bekliyor
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    final app = uygulama();
    await kur(t, app);
    final bitir = Completer<void>();
    final is_ = KesintisizAlan.surerken(() => bitir.future);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    bitir.complete();
    await is_;
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse);
  });

  testWidgets('ilk sorulardaki pencere kapanırken (kesintisiz alan azalırken) etkinleşince yine sorulur', (t) async {
    final app = uygulama();
    // Yolculuk rızası penceresi açık, ilk sorular sürüyor
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: const MaterialApp(home: OtaRizasiSorusu(etkin: false, child: Scaffold(body: KesintisizAlan(child: Text('rıza'))))),
    ));
    await t.pumpAndSettle();
    // Pencere kapanırken ilk sorular biter
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: const MaterialApp(home: OtaRizasiSorusu(etkin: true, child: Scaffold(body: Text('ana ekran')))),
    ));
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('pencereyi uygulama kapatırsa (bildirim yönlendirmesi) yanıt sayılmaz; sonraki açılışta yeniden sorulur', (t) async {
    final app = uygulama();
    await kur(t, app);
    expect(find.text(_baslik), findsOneWidget);
    // Afet ya da üye bildirimine dokunuldu: ana ekran üstündeki her şey kapatılır
    Navigator.of(t.element(find.text('ana ekran'))).popUntil((r) => r.isFirst);
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(istekler, isEmpty);
    expect(app.otaAbroadConsent, isFalse);
    expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse);
    // Aynı oturumda yeniden açılmaz (kişi bildirimin ekranına gitti)
    await t.pump(const Duration(seconds: 2));
    expect(find.text(_baslik), findsNothing);

    await yenidenAc(t, app);
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('geri tuşuyla kapatmak "Hayır" sayılır', (t) async {
    final app = uygulama();
    await kur(t, app);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(istekler, isEmpty);
    expect(await OtaRizaSorusuKaydi.soruldu(1), isTrue);
  });

  testWidgets('uygulama ön planda değilse sorulmaz; öne gelince sorulur', (t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    final app = uygulama();
    await kur(t, app);
    expect(find.text(_baslik), findsNothing);
    expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse);

    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('sade görünümde sorulmaz', (t) async {
    await kur(t, uygulama(sade: true));
    expect(find.text(_baslik), findsNothing);
    expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse);
  });

  testWidgets('giriş yapılmamışsa ya da uygulama hazır değilse sorulmaz', (t) async {
    await kur(t, uygulama()..status = AppStatus.needsCircle);
    expect(find.text(_baslik), findsNothing);
    await kur(t, uygulama()..user = null);
    expect(find.text(_baslik), findsNothing);
  });

  testWidgets('aynı telefonda başka hesap için ayrıca sorulur (rıza kişiye ait)', (t) async {
    await kur(t, uygulama(kullanici: 1));
    await t.tap(find.text('Hayır'));
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox());
    await kur(t, uygulama(kullanici: 2));
    expect(find.text(_baslik), findsOneWidget);
  });

  test('sorulduğu bilgisi cihazda hesap başına saklanır', () async {
    await OtaRizaSorusuKaydi.isaretle(7);
    expect(await SharedPreferencesAsync().getBool('an_ota_soruldu_7'), isTrue);
    expect(await OtaRizaSorusuKaydi.soruldu(7), isTrue);
    expect(await OtaRizaSorusuKaydi.soruldu(8), isFalse);
  });
}
