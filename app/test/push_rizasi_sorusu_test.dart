// Uygulama kapalıyken bildirim (push_abroad) rızasının bir kez sorulması: rıza varsayılan kapalıdır,
// Firebase'siz eski sürümlerle açılmış hesaplara hiç sorulmadı; rıza yoksa SOS uygulama kapalıyken gelmez.
// Ana ekrana ilk varışta (ilk sorulardan sonra, küçük güncelleme sorusundan önce) bir kez sorulur;
// "Evet, aç" rızayı verir ve jetonu kaydeder, "Hayır" ya da kişinin kapatması hiçbir şey göndermez.
// Engeller küçük güncelleme sorusundakiyle aynıdır; sade görünümde de sorulur (SOS kritik).
import 'dart:async';
import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/screens/ota_rizasi_sorusu.dart';
import 'package:ailemnerede/screens/push_rizasi_sorusu.dart';
import 'package:ailemnerede/services/bildirim_yonlendirme.dart';
import 'package:ailemnerede/services/kaza_algilama.dart';
import 'package:ailemnerede/services/kaza_yonlendirme.dart';
import 'package:ailemnerede/services/ota_guncelleme.dart';
import 'package:ailemnerede/services/push.dart';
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

const _baslik = 'Uygulama kapalıyken de bildirim alınsın mı?';
const _otaBaslik = 'Küçük güncellemeleri otomatik al?';

class _SahtePush extends PushArka {
  var izinIstendi = 0;

  @override
  Future<void> izinIste() async => izinIstendi++;

  @override
  Future<String?> jeton() async => 'J';

  @override
  Future<void> jetonuSil() async {}
}

void main() {
  late List<http.Request> istekler;
  late bool sunucuHatasi;
  late _SahtePush push;

  AppState uygulama({bool riza = false, int kullanici = 1, bool sade = false}) => AppState(
        istemci: Api(
          client: MockClient((r) async {
            istekler.add(r);
            if (sunucuHatasi) return http.Response('{"error":{"code":"x","message":"Kaydedilemedi"}}', 500);
            final b = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
            final govde = r.url.path.endsWith('/devices')
                ? {'ok': true, 'device_id': 1, 'push_token_saved': true}
                : {'consents': b};
            return http.Response(jsonEncode(govde), 200, headers: {'content-type': 'application/json; charset=utf-8'});
          }),
        ),
      )
        ..user = User(id: kullanici, name: 'Ayşe', email: 'a@b.c', avatarColor: '#0E7C7B', ageGroup: 'adult')
        ..status = AppStatus.ready
        ..pushAbroadConsent = riza
        ..sadeGorunum = sade
        ..features = {'sade_gorunum': true};

  Future<void> kur(WidgetTester t, AppState app, {bool etkin = true, VoidCallback? bitti, Widget? child}) async {
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(
        home: PushRizasiSorusu(etkin: etkin, bitti: bitti, child: child ?? const Scaffold(body: Text('ana ekran'))),
      ),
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
    FlutterSecureStorage.setMockInitialValues({'an_token': 'T', 'an_user_id': '1', 'an_install_id': '0b8f7d6e-1111-4222-8333-944455556666'});
    SessionStore.testIcinSifirla();
    PushService.testIcinSifirla();
    push = _SahtePush();
    PushService.arka = push;
    istekler = [];
    sunucuHatasi = false;
  });

  tearDown(() {
    Dil.testIcin('tr');
    KazaYonlendirme.ekran.value = null;
    BildirimYonlendirme.uyeIslendi();
    PushRizasiSorusu.kullanilabilir = PushRizasiSorusu.varsayilanKullanilabilir;
    PushService.testIcinSifirla();
  });

  testWidgets('rıza yoksa bir kez sorulur: SOS, yurt dışı aktarım ve nereden değiştirileceği; evet ve hayır eşit ağırlıkta', (t) async {
    await kur(t, uygulama());
    expect(find.text(_baslik), findsOneWidget);
    expect(find.text(pushRizaSorusuMetni()), findsOneWidget);
    expect(find.textContaining('SOS'), findsOneWidget);
    expect(find.textContaining('Google Firebase ve Apple'), findsOneWidget);
    expect(find.textContaining('(yurt dışı)'), findsOneWidget);
    expect(find.textContaining('Ben > Hesap ayarları > Bildirimler'), findsOneWidget);
    // Karanlık desen yok: iki düğme aynı türde (aynı görsel ağırlık)
    final evet = t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Evet, aç'));
    final hayir = t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Hayır'));
    expect(evet.style, hayir.style);
    expect(t.getSize(find.widgetWithText(FilledButton, 'Evet, aç')).height,
        t.getSize(find.widgetWithText(FilledButton, 'Hayır')).height);
    expect(istekler, isEmpty);
  });

  testWidgets('İngilizcede', (t) async {
    Dil.testIcin('en');
    await kur(t, uygulama());
    expect(find.text('Get notifications when the app is closed too?'), findsOneWidget);
    expect(find.textContaining('Google Firebase and Apple'), findsOneWidget);
    expect(find.textContaining('Me > Account settings > Notifications'), findsOneWidget);
    expect(find.text('Yes, turn on'), findsOneWidget);
    expect(find.text('No'), findsOneWidget);
  });

  testWidgets('rıza zaten verilmişse sorulmaz, sıradaki soruya geçilir', (t) async {
    var bitti = 0;
    await kur(t, uygulama(riza: true), bitti: () => bitti++);
    expect(find.text(_baslik), findsNothing);
    expect(istekler, isEmpty);
    expect(bitti, 1);
  });

  testWidgets('push bu cihazda kurulamıyorsa (web, Firebase yok) sorulmaz, sıradaki soruya geçilir', (t) async {
    PushRizasiSorusu.kullanilabilir = () => false;
    var bitti = 0;
    await kur(t, uygulama(), bitti: () => bitti++);
    expect(find.text(_baslik), findsNothing);
    expect(bitti, 1);
    expect(await PushRizaSorusuKaydi.soruldu(1), isFalse);
  });

  testWidgets('"Evet, aç" rızayı yazar, bildirim izni ister, jetonu kaydeder; bir daha sorulmaz', (t) async {
    final app = uygulama();
    var bitti = 0;
    await kur(t, app, bitti: () => bitti++);
    expect(bitti, 0, reason: 'soru açıkken sıradaki soru beklemeli');
    await t.tap(find.text('Evet, aç'));
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(istekler.first.method, 'PUT');
    expect(istekler.first.url.path, endsWith('/me/consents'));
    // Rıza bu sorunun metin sürümüyle kaydedilir (kayıttaki metinden ayırt edilebilsin)
    expect(jsonDecode(istekler.first.body), {'push_abroad': true, 'push_abroad_version': PushRizaSorusuKaydi.metinSurumu});
    expect(app.pushAbroadConsent, isTrue);
    expect(push.izinIstendi, 1, reason: 'işletim sistemi bildirim izni de istenir');
    final kayit = istekler.where((r) => r.url.path.endsWith('/devices')).single;
    expect(jsonDecode(kayit.body)['push_token'], 'J');
    expect(PushService.active, isTrue);
    expect(await PushRizaSorusuKaydi.soruldu(1), isTrue);
    expect(await OtaRizaSorusuKaydi.soruldu(1), isFalse, reason: 'ayrı kayıt');
    expect(bitti, 1);

    // Rıza sonra başka yerden geri alınsa da bu cihazda yeniden sorulmaz
    app.pushAbroadConsent = false;
    await yenidenAc(t, app);
    expect(find.text(_baslik), findsNothing);
    await PushService.disable();
    // Yoklama zamanlayıcısı kapansın
    app.dispose();
  });

  testWidgets('"Hayır" hiçbir şey göndermez, bir daha sorulmaz', (t) async {
    final app = uygulama();
    var bitti = 0;
    await kur(t, app, bitti: () => bitti++);
    await t.tap(find.text('Hayır'));
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(istekler, isEmpty);
    expect(push.izinIstendi, 0);
    expect(app.pushAbroadConsent, isFalse);
    expect(await PushRizaSorusuKaydi.soruldu(1), isTrue);
    expect(bitti, 1);

    await yenidenAc(t, app);
    expect(find.text(_baslik), findsNothing);
  });

  testWidgets('dışına dokunup kapatmak ve geri tuşu "Hayır" sayılır', (t) async {
    final app = uygulama();
    await kur(t, app);
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(istekler, isEmpty);
    expect(await PushRizaSorusuKaydi.soruldu(1), isTrue);

    await t.pumpWidget(const SizedBox());
    await kur(t, uygulama(kullanici: 2));
    expect(find.text(_baslik), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(istekler, isEmpty);
    expect(await PushRizaSorusuKaydi.soruldu(2), isTrue);
  });

  testWidgets('rıza kaydedilemezse hata gösterilir, sorulmuş sayılmaz (sonraki açılışta yeniden)', (t) async {
    final app = uygulama();
    sunucuHatasi = true;
    var bitti = 0;
    await kur(t, app, bitti: () => bitti++);
    await t.tap(find.text('Evet, aç'));
    await t.pumpAndSettle();
    expect(find.text('Kaydedilemedi'), findsOneWidget);
    expect(app.pushAbroadConsent, isFalse);
    expect(await PushRizaSorusuKaydi.soruldu(1), isFalse);
    expect(bitti, 0, reason: 'hatanın üstüne başka soru açılmaz');

    sunucuHatasi = false;
    await yenidenAc(t, app);
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('ilk sorular (yolculuk rızası, bildirim izni) bitmeden sorulmaz', (t) async {
    final app = uygulama();
    await kur(t, app, etkin: false);
    expect(find.text(_baslik), findsNothing);
    await kur(t, app);
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('kaza ekranı açıksa sorulmaz; kapanınca da bu oturumda ne bu ne sıradaki soru sorulur', (t) async {
    KazaYonlendirme.ekran.value = KazaEkranDurumu(asama: KazaAsama.geriSayim, bitis: DateTime(2026));
    final app = uygulama();
    var bitti = 0;
    await kur(t, app, bitti: () => bitti++);
    expect(find.text(_baslik), findsNothing);

    KazaYonlendirme.ekran.value = null;
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(await PushRizaSorusuKaydi.soruldu(1), isFalse);
    expect(bitti, 0);

    await yenidenAc(t, app);
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('SOS (kesintisiz alan) açıkken sorulmaz; kapanınca bu oturumda sorulmaz', (t) async {
    final app = uygulama();
    await kur(t, app, child: const Scaffold(body: KesintisizAlan(child: Text('SOS'))));
    expect(find.text(_baslik), findsNothing);
    await kur(t, app);
    expect(find.text(_baslik), findsNothing);
    expect(await PushRizaSorusuKaydi.soruldu(1), isFalse);

    await yenidenAc(t, app);
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('soru beklerken başlayan SOS gönderimi bitince de bu oturumda sorulmaz', (t) async {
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
    expect(await PushRizaSorusuKaydi.soruldu(1), isFalse);
  });

  testWidgets('pencere açıkken kaza ekranı açılırsa yanıt kaydedilir ama sıradaki soru sorulmaz', (t) async {
    final app = uygulama();
    var bitti = 0;
    await kur(t, app, bitti: () => bitti++);
    expect(find.text(_baslik), findsOneWidget);
    KazaYonlendirme.ekran.value = KazaEkranDurumu(asama: KazaAsama.geriSayim, bitis: DateTime(2026));
    await t.pump();
    await t.tap(find.text('Hayır'));
    await t.pumpAndSettle();
    expect(await PushRizaSorusuKaydi.soruldu(1), isTrue);
    expect(bitti, 0);
  });

  testWidgets('ilk sorulardaki pencere kapanırken (kesintisiz alan azalırken) etkinleşince yine sorulur', (t) async {
    final app = uygulama();
    await kur(t, app, etkin: false, child: const Scaffold(body: KesintisizAlan(child: Text('rıza'))));
    await kur(t, app);
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('pencereyi uygulama kapatırsa (bildirim yönlendirmesi) yanıt sayılmaz; sonraki açılışta yeniden sorulur', (t) async {
    final app = uygulama();
    var bitti = 0;
    await kur(t, app, bitti: () => bitti++);
    Navigator.of(t.element(find.text('ana ekran'))).popUntil((r) => r.isFirst);
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(istekler, isEmpty);
    expect(await PushRizaSorusuKaydi.soruldu(1), isFalse);
    expect(bitti, 0, reason: 'kişi bildirimin ekranına gitti: başka soru açılmaz');
    await t.pump(const Duration(seconds: 2));
    expect(find.text(_baslik), findsNothing);

    await yenidenAc(t, app);
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('uygulama ön planda değilse sorulmaz; öne gelince sorulur', (t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    final app = uygulama();
    await kur(t, app);
    expect(find.text(_baslik), findsNothing);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('sade görünümde de sorulur (SOS kritik); yazılar sade ölçekte', (t) async {
    final app = uygulama(sade: true);
    expect(app.sadeGorunumEtkin, isTrue);
    await kur(t, app);
    expect(find.text(_baslik), findsOneWidget);
    final olcek = MediaQuery.textScalerOf(t.element(find.text(_baslik)));
    expect(olcek.scale(10), greaterThanOrEqualTo(13));
    // Sade görünümde "Ben" sekmesi yok: geri alma yolu normal görünümden geçer
    expect(find.text(pushRizaSorusuMetni(sade: true)), findsOneWidget);
    expect(find.textContaining('normal görünüme geçip Ben > Hesap ayarları > Bildirimler'), findsOneWidget);
    // Düğmeler sade görünümdeki gibi büyük ve yine eşit ağırlıkta
    final evet = find.widgetWithText(FilledButton, 'Evet, aç');
    final hayir = find.widgetWithText(FilledButton, 'Hayır');
    expect(t.getSize(evet).height, greaterThanOrEqualTo(64));
    expect(t.getSize(hayir).height, t.getSize(evet).height);
    expect(t.widget<FilledButton>(evet).style, t.widget<FilledButton>(hayir).style);
  });

  test('metin: seçeneği olduğundan kötü göstermez, normal görünümde Ben sekmesinden', () {
    expect(pushRizaSorusuMetni(), contains('güvenilir biçimde yalnızca uygulama açıkken'));
    expect(pushRizaSorusuMetni(), contains("Sonradan Ben > Hesap ayarları > Bildirimler'den"));
    expect(pushRizaSorusuMetni(), isNot(contains('normal görünüm')));
  });

  testWidgets('kişi Hesap > Bildirimler\'den rızayı geri aldıysa (açık ret) yeniden sorulmaz', (t) async {
    final app = uygulama(riza: true);
    await app.setPushConsent(false);
    expect(await PushRizaSorusuKaydi.soruldu(1), isTrue);
    await kur(t, app);
    expect(find.text(_baslik), findsNothing);
    app.dispose();
  });

  testWidgets('Hesap anahtarından açıp sonra kapatan da sorulmuş sayılır', (t) async {
    final app = uygulama();
    await app.setPushConsent(true);
    expect(await PushRizaSorusuKaydi.soruldu(1), isTrue);
    expect(jsonDecode(istekler.first.body), {'push_abroad': true}, reason: 'anahtar kendi metniyle (genel sürüm)');
    await app.setPushConsent(false);
    await kur(t, app);
    expect(find.text(_baslik), findsNothing);
    app.dispose();
  });

  Member uye(int id, {int? sos, bool ben = false}) =>
      Member(id: id, name: 'Üye $id', avatarColor: '#0E7C7B', role: 'member', isMe: ben, sharingEnabled: true, sosId: sos);

  CircleDetail cember(List<Member> uyeler) =>
      CircleDetail(id: 7, name: 'Aile', myRole: 'admin', mySharingEnabled: true, invite: null, members: uyeler);

  testWidgets('çemberde etkin SOS varken sorulmaz; bu oturumda vazgeçilir, sonraki açılışta sorulur', (t) async {
    final app = uygulama()
      ..circles = [CircleSummary(id: 7, name: 'Aile', role: 'admin', sharingEnabled: true)]
      ..detail = cember([uye(1, ben: true), uye(2, sos: 55)]);
    var bitti = 0;
    await kur(t, app, bitti: () => bitti++);
    expect(find.text(_baslik), findsNothing);

    // SOS bitti: bu oturumda yine sorulmaz (kişi az önce acil durumla uğraştı)
    app.detail = cember([uye(1, ben: true), uye(2)]);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    app.notifyListeners();
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(bitti, 0, reason: 'sıradaki soru da sorulmaz');
    expect(await PushRizaSorusuKaydi.soruldu(1), isFalse);

    await yenidenAc(t, app);
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('seçili çemberin üyeleri yüklenene dek beklenir (etkin SOS bilinmeden sorulmaz)', (t) async {
    final app = uygulama()..circles = [CircleSummary(id: 7, name: 'Aile', role: 'admin', sharingEnabled: true)];
    await kur(t, app);
    expect(find.text(_baslik), findsNothing);
    app.detail = cember([uye(1, ben: true)]);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    app.notifyListeners();
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsOneWidget);
  });

  testWidgets('pencere açıkken SOS başlarsa yanıt kaydedilir ama sıradaki soru sorulmaz', (t) async {
    final app = uygulama()
      ..circles = [CircleSummary(id: 7, name: 'Aile', role: 'admin', sharingEnabled: true)]
      ..detail = cember([uye(1, ben: true), uye(2)]);
    var bitti = 0;
    await kur(t, app, bitti: () => bitti++);
    expect(find.text(_baslik), findsOneWidget);
    app.detail = cember([uye(1, ben: true), uye(2, sos: 56)]);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    app.notifyListeners();
    await t.pump();
    await t.tap(find.text('Hayır'));
    await t.pumpAndSettle();
    expect(await PushRizaSorusuKaydi.soruldu(1), isTrue);
    expect(bitti, 0);
  });

  testWidgets('uygulama bir üyenin SOS bildirimine dokunularak açıldıysa bu oturumda sorulmaz', (t) async {
    BildirimYonlendirme.yukDokunuldu(BildirimYonlendirme.yuk('sos', 7, uyeId: 2));
    expect(BildirimYonlendirme.bekleyenUye.value, isNotNull);
    final app = uygulama();
    var bitti = 0;
    await kur(t, app, bitti: () => bitti++);
    // Ana ekran bildirimi işler (haritaya odaklanır)
    BildirimYonlendirme.uyeIslendi();
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(bitti, 0);
    expect(await PushRizaSorusuKaydi.soruldu(1), isFalse);
  });

  testWidgets('soru beklerken bir üyenin SOS bildirimine dokunulursa bu oturumda sorulmaz', (t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    final app = uygulama();
    await kur(t, app);
    BildirimYonlendirme.yukDokunuldu(BildirimYonlendirme.yuk('sos', 7, uyeId: 2));
    BildirimYonlendirme.uyeIslendi();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
  });

  testWidgets('giriş yapılmamışsa ya da uygulama hazır değilse sorulmaz', (t) async {
    await kur(t, uygulama()..status = AppStatus.needsCircle);
    expect(find.text(_baslik), findsNothing);
    await kur(t, uygulama()..user = null);
    expect(find.text(_baslik), findsNothing);
  });

  testWidgets('önce push sorusu, bitince küçük güncelleme sorusu (üst üste binmez)', (t) async {
    final app = uygulama();
    var pushBitti = false;
    late StateSetter yenile;
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(
        home: StatefulBuilder(builder: (context, setState) {
          yenile = setState;
          return PushRizasiSorusu(
            etkin: true,
            bitti: () => yenile(() => pushBitti = true),
            child: OtaRizasiSorusu(etkin: pushBitti, child: const Scaffold(body: Text('ana ekran'))),
          );
        }),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsOneWidget);
    expect(find.text(_otaBaslik), findsNothing);
    await t.tap(find.text('Hayır'));
    await t.pumpAndSettle();
    expect(find.text(_baslik), findsNothing);
    expect(find.text(_otaBaslik), findsOneWidget);
  });

  test('sorulduğu bilgisi cihazda hesap başına, güncelleme sorusundan ayrı saklanır', () async {
    await PushRizaSorusuKaydi.isaretle(7);
    expect(await SharedPreferencesAsync().getBool('an_push_soruldu_7'), isTrue);
    expect(await PushRizaSorusuKaydi.soruldu(7), isTrue);
    expect(await PushRizaSorusuKaydi.soruldu(8), isFalse);
    expect(await OtaRizaSorusuKaydi.soruldu(7), isFalse);
  });
}
