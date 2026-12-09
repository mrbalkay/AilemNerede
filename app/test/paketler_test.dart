import 'dart:async';
import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/screens/paketler/paketler_ekrani.dart';
import 'package:ailemnerede/screens/paketler/sigorta_onerileri.dart';
import 'package:ailemnerede/screens/paketler/surus_raporu_ekrani.dart';
import 'package:ailemnerede/screens/paketler/teklif_talebi_ekrani.dart';
import 'package:ailemnerede/services/magaza.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class SahteMagaza implements MagazaKaynagi {
  final akis = StreamController<List<SatinAlma>>.broadcast();
  final tamamlananlar = <String?>[];
  final satinAlinan = <String>[];
  bool hazir = true;
  int geriYuklemeler = 0;
  int bekleyenSorgulari = 0;

  @override
  Future<bool> hazirMi() async => hazir;

  @override
  Future<List<MagazaUrunu>> urunler(Set<String> kimlikler) async => [
        const MagazaUrunu(id: 'ailemnerede_pro_yillik', fiyat: '₺499,99', yillik: true),
        const MagazaUrunu(id: 'ailemnerede_pro_aylik', fiyat: '₺49,99', yillik: false),
      ];

  @override
  Stream<List<SatinAlma>> get satinAlmalar => akis.stream;

  @override
  Future<void> satinAl(String urunId) async => satinAlinan.add(urunId);

  @override
  Future<void> geriYukle() async => geriYuklemeler++;

  @override
  Future<void> bekleyenleriSor() async => bekleyenSorgulari++;

  @override
  Future<void> tamamla(SatinAlma s) async => tamamlananlar.add(s.ref);
}

SatinAlma _alim(String ref, [SatinAlmaDurumu d = SatinAlmaDurumu.tamam]) =>
    SatinAlma(urunId: 'ailemnerede_pro_aylik', platform: 'apple', ref: ref, durum: d, tamamlanmali: true);

CircleDetail _cember({Plan plan = Plan.ucretsiz}) => CircleDetail(id: 7, name: 'Aile', myRole: 'admin', mySharingEnabled: true, invite: null, members: const [], plan: plan);

void _kurulum() {
  FlutterSecureStorage.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
}

void main() {
  group('modeller', () {
    test('plan çember ayrıntısından okunur; yoksa ücretsiz', () {
      final d = CircleDetail.fromJson({
        'circle': {'id': 1, 'name': 'A', 'plan': {'tier': 'pro', 'history_days': 90, 'max_places': 100, 'driving_report': true}},
        'members': [],
      });
      expect(d.plan.pro, isTrue);
      expect(d.plan.historyDays, 90);
      expect(d.plan.maxPlaces, 100);
      final eski = CircleDetail.fromJson({'circle': {'id': 1, 'name': 'A'}, 'members': []});
      expect(eski.plan.tier, 'free');
      expect(eski.plan.historyDays, 30);
      expect(eski.plan.pro, isFalse);
      expect(const Plan(tier: 'gold', historyDays: 90, maxPlaces: 100, drivingReport: true).pro, isTrue);
    });

    test('sürüş raporu okunur', () {
      final r = SurusRaporu.fromJson({
        'days': 90,
        'consent': true,
        'summary': {'trips': 2, 'distance_m': 22000, 'duration_s': 2400, 'max_speed_kmh': 92.4},
        'trips': [
          {'started_at': '2026-12-06T08:00:00Z', 'ended_at': '2026-12-06T08:30:00Z', 'duration_s': 1800, 'distance_m': 18000, 'max_speed_kmh': 92.4, 'avg_speed_kmh': 36},
        ],
      });
      expect(r.yolculukSayisi, 2);
      expect(r.toplamM, 22000);
      expect(r.enHizKmh, 92.4);
      expect(r.yolculuklar.single.mesafeM, 18000);
      expect(SurusRaporu.fromJson({'consent': false, 'trips': []}).riza, isFalse);
    });

    test('km ve süre metinleri', () {
      expect(kmMetni(18000), '18,0 km');
      expect(kmMetni(123456), '123 km');
      expect(sureMetni(1800), '30 dk');
      expect(sureMetni(5400), '1 sa 30 dk');
      expect(sureMetni(7200), '2 sa');
    });
  });

  group('sigorta önerileri', () {
    List<String> turler(SigortaYanitlari y) => sigortaOnerileri(y).map((o) => o.tur).toList();

    test('özel sağlık sigortası olan ve başka bir şeyi olmayana öneri yok', () {
      expect(sigortaOnerileri(const SigortaYanitlari(ozelSaglikVar: true)), isEmpty);
    });

    test('özel sağlık sigortası yoksa tamamlayıcı önerilir', () {
      expect(turler(const SigortaYanitlari()), ['tamamlayici_saglik']);
    });

    test('yasal zorunluluklar önce gelir', () {
      final o = sigortaOnerileri(const SigortaYanitlari(aracVar: true, ev: EvDurumu.sahibi, ozelSaglikVar: true));
      expect(o.map((x) => x.tur), ['trafik', 'dask', 'kasko', 'konut']);
      expect(o.take(2).every((x) => x.oncelik == Oncelik.zorunlu), isTrue);
    });

    test('kiracıya DASK önerilmez, konut önerilir', () {
      expect(turler(const SigortaYanitlari(ev: EvDurumu.kiraci, ozelSaglikVar: true)), ['konut']);
    });

    test('çocuk ve seyahat', () {
      final t = turler(const SigortaYanitlari(cocukVar: true, yurtDisiSeyahat: true));
      expect(t, ['tamamlayici_saglik', 'seyahat', 'saglik', 'ferdi_kaza']);
      expect(turler(const SigortaYanitlari(cocukVar: true, ozelSaglikVar: true)), ['ferdi_kaza']);
    });

    test('her önerinin adı ve gerekçesi var; türler sunucudakilerle aynı', () {
      const sunucu = {'trafik', 'kasko', 'konut', 'dask', 'saglik', 'tamamlayici_saglik', 'seyahat', 'ferdi_kaza', 'diger'};
      final hepsi = sigortaOnerileri(const SigortaYanitlari(aracVar: true, ev: EvDurumu.sahibi, cocukVar: true, yurtDisiSeyahat: true));
      for (final o in hepsi) {
        expect(sunucu, contains(o.tur));
        expect(sigortaAdi(o.tur), isNot('Diğer'));
        expect(o.nedenler, isNotEmpty);
      }
    });

    test('telefon denetimi sunucuyla aynı', () {
      expect(telefonHatasi('+90 532 111 22 33'), isNull);
      expect(telefonHatasi('0532 111 22 33'), isNull);
      expect(telefonHatasi('532-111'), isNotNull);
      expect(telefonHatasi('12ab345678901'), isNotNull);
      expect(telefonHatasi('+90 532 111 22 33 44 55'), isNotNull);
    });
  });

  group('satın alma akışı', () {
    late SahteMagaza magaza;
    late List<Map<String, dynamic>> istekler;
    late int durum;
    late String aboneDurumu;
    late int yenilemeler;
    late PaketSatinAlma s;
    int? cid;

    setUp(() {
      _kurulum();
      magaza = SahteMagaza();
      istekler = [];
      durum = 200;
      aboneDurumu = 'active';
      yenilemeler = 0;
      cid = 7;
      final api = Api(client: MockClient((r) async {
        istekler.add({'yol': r.url.path, ...jsonDecode(r.body) as Map<String, dynamic>});
        return http.Response(
          jsonEncode(durum == 200
              ? {'subscription': {'status': aboneDurumu}, 'plan': {'tier': aboneDurumu == 'active' ? 'pro' : 'free'}}
              : {'error': {'code': durum == 409 ? 'subscription_in_use' : 'store_unavailable', 'message': 'sunucu iletisi'}}),
          durum,
          headers: {'content-type': 'application/json'},
        );
      }));
      s = PaketSatinAlma(kaynak: magaza, api: api, cemberId: () => cid, paketYenile: () async => yenilemeler++)..baslat();
    });

    Future<void> bekle() => Future<void>.delayed(const Duration(milliseconds: 20));

    test('ürünler aylık önce sıralanır', () async {
      await s.urunleriYukle(['ailemnerede_pro_aylik', 'ailemnerede_pro_yillik']);
      expect(s.hazir, isTrue);
      expect(s.urunler.map((u) => u.id), ['ailemnerede_pro_aylik', 'ailemnerede_pro_yillik']);
    });

    test('satın alım sunucuda doğrulanır, sonra mağazada tamamlanır ve çembere taşınır', () async {
      await s.satinAl('ailemnerede_pro_aylik');
      expect(magaza.satinAlinan, ['ailemnerede_pro_aylik']);
      magaza.akis.add([_alim('2000000123')]);
      await bekle();
      expect(istekler.single, {'yol': '/api/v1/subscriptions/verify', 'circle_id': 7, 'platform': 'apple', 'transaction_id': '2000000123', 'move': true});
      expect(magaza.tamamlananlar, ['2000000123']);
      expect(yenilemeler, 1);
      expect(s.isleniyor, isFalse);
      expect(s.bilgi, contains('Pro etkin'));
    });

    test('kendiliğinden gelen yenileme aboneliği çembere taşımaz', () async {
      magaza.akis.add([_alim('2000000456', SatinAlmaDurumu.geriYuklendi)]);
      await bekle();
      expect(istekler.single['move'], isFalse);
    });

    test('Google satın alımında jeton gönderilir', () async {
      magaza.akis.add([const SatinAlma(urunId: 'ailemnerede_pro_aylik', platform: 'google', ref: 'jeton-abc', durum: SatinAlmaDurumu.tamam, tamamlanmali: true)]);
      await bekle();
      expect(istekler.single['purchase_token'], 'jeton-abc');
      expect(istekler.single.containsKey('transaction_id'), isFalse);
    });

    test('sunucuya ulaşılamazsa tamamlanmaz (mağaza yeniden iletir)', () async {
      durum = 502;
      magaza.akis.add([_alim('2000000789')]);
      await bekle();
      expect(magaza.tamamlananlar, isEmpty);
      expect(s.hata, 'sunucu iletisi');
      expect(yenilemeler, 0);
    });

    test('başka hesaba bağlı abonelik tamamlanır, ileti gösterilir', () async {
      durum = 409;
      magaza.akis.add([_alim('2000000999')]);
      await bekle();
      expect(magaza.tamamlananlar, ['2000000999']);
      expect(s.hata, 'sunucu iletisi');
    });

    test('açılışta onaylanmamış satın alımlar sorulur (Android iade etmesin)', () async {
      expect(magaza.bekleyenSorgulari, 1);
      // Zaten onaylanmış eski abonelik: sunucuya her açılışta sorulmaz
      magaza.akis.add([const SatinAlma(urunId: 'ailemnerede_pro_aylik', platform: 'google', ref: 'eski', durum: SatinAlmaDurumu.geriYuklendi, tamamlanmali: false)]);
      await bekle();
      expect(istekler, isEmpty);
      // Doğrulanamamış satın alım: taşımadan doğrulanır
      magaza.akis.add([const SatinAlma(urunId: 'ailemnerede_pro_aylik', platform: 'google', ref: 'yarim', durum: SatinAlmaDurumu.geriYuklendi, tamamlanmali: true)]);
      await bekle();
      expect(istekler.single['purchase_token'], 'yarim');
      expect(istekler.single['move'], isFalse);
    });

    test('vazgeçilen satın almadan sonra gelen yenileme çembere taşınmaz', () async {
      await s.satinAl('ailemnerede_pro_aylik');
      magaza.akis.add([_alim('x', SatinAlmaDurumu.iptal)]);
      await bekle();
      magaza.akis.add([_alim('2000000555', SatinAlmaDurumu.geriYuklendi)]);
      await bekle();
      expect(istekler.single['move'], isFalse);
    });

    test('süresi dolmuş satın alım "Pro etkin" demez', () async {
      aboneDurumu = 'expired';
      await s.satinAl('ailemnerede_pro_aylik');
      magaza.akis.add([_alim('2000000777')]);
      await bekle();
      expect(s.bilgi, isNull);
      expect(s.hata, contains('süresi dolmuş'));
      expect(magaza.tamamlananlar, ['2000000777']);
    });

    test('çember seçili değilse işlem takılı kalmaz, hata gösterilir', () async {
      cid = null;
      await s.satinAl('ailemnerede_pro_aylik');
      magaza.akis.add([_alim('2000000666')]);
      await bekle();
      expect(s.isleniyor, isFalse);
      expect(s.hata, isNotNull);
      expect(istekler, isEmpty);
      expect(magaza.tamamlananlar, isEmpty);
    });

    test('iptal edilen satın alma sessizce kapanır', () async {
      await s.satinAl('ailemnerede_pro_aylik');
      magaza.akis.add([_alim('x', SatinAlmaDurumu.iptal)]);
      await bekle();
      expect(istekler, isEmpty);
      expect(s.isleniyor, isFalse);
      expect(s.hata, isNull);
    });
  });

  group('ekranlar', () {
    setUp(_kurulum);
    tearDown(() {
      Dil.testIcin('tr');
      AppState.magazaKaynagi = IapMagaza.new;
    });

    Future<AppState> ac(WidgetTester t, Widget ekran,
        {Map<String, bool> bayraklar = const {}, Plan plan = Plan.ucretsiz, SigortaAyari? sigorta, Api? api, KendiAbonelik? kendi}) async {
      final app = AppState(istemci: api)
        ..features = bayraklar
        ..kendiAbonelik = kendi
        ..magazaUrunleri = const ['ailemnerede_pro_aylik', 'ailemnerede_pro_yillik']
        ..sigorta = sigorta ?? const SigortaAyari()
        ..detail = _cember(plan: plan);
      await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: app, child: MaterialApp(home: ekran)));
      await t.pumpAndSettle();
      return app;
    }

    testWidgets('satın alma kapalıyken Pro "çok yakında", Gold "yakında"', (t) async {
      await ac(t, const PaketlerEkrani(), bayraklar: {'premium': false, 'gold_preview': true});
      expect(find.text('Çok yakında'), findsOneWidget);
      expect(find.text('Gold'), findsOneWidget);
      expect(find.text('Yakında'), findsWidgets);
      expect(find.text('Ön gösterimde'), findsOneWidget); // sigorta önerileri; teklif talebi acente yokken yakında
      expect(find.text('Satın alımları geri yükle'), findsNothing);
      expect(find.text('Teklif iste'), findsNothing);
      expect(find.text('Sigorta önerilerini gör'), findsOneWidget);
      expect(find.text('Kaza algılama ve çember uyarısı'), findsOneWidget);
    });

    testWidgets('Gold ön gösterimi kapalıysa Gold kartı yok', (t) async {
      await ac(t, const PaketlerEkrani(), bayraklar: {'premium': false, 'gold_preview': false});
      expect(find.text('Gold'), findsNothing);
      expect(find.text('Pro'), findsOneWidget);
    });

    testWidgets('satın alma açıkken mağaza fiyatları, koşullar ve geri yükleme', (t) async {
      final magaza = SahteMagaza();
      AppState.magazaKaynagi = () => magaza;
      await ac(t, const PaketlerEkrani(), bayraklar: {'premium': true, 'gold_preview': true});
      expect(find.text('Aylık · ₺49,99'), findsOneWidget);
      expect(find.text('Yıllık · ₺499,99'), findsOneWidget);
      expect(find.textContaining('kendiliğinden yenilenir'), findsOneWidget);
      expect(find.text('Kullanım koşulları'), findsOneWidget);
      expect(find.text('Gizlilik politikası'), findsOneWidget);
      await t.tap(find.text('Yıllık · ₺499,99'));
      await t.pump();
      expect(magaza.satinAlinan, ['ailemnerede_pro_yillik']);
      // Satın alma sürerken düğmeler kapalı; kişi vazgeçince açılır
      magaza.akis.add([_alim('x', SatinAlmaDurumu.iptal)]);
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Satın alımları geri yükle'));
      await t.pumpAndSettle();
      await t.tap(find.text('Satın alımları geri yükle'));
      await t.pump();
      expect(magaza.geriYuklemeler, 1);
      await t.pump(const Duration(seconds: 9));
    });

    testWidgets('mağazaya ulaşılamazsa satın alma düğmesi yok', (t) async {
      AppState.magazaKaynagi = () => SahteMagaza()..hazir = false;
      await ac(t, const PaketlerEkrani(), bayraklar: {'premium': true});
      expect(find.textContaining('Mağazaya şu an ulaşılamıyor'), findsOneWidget);
      expect(find.textContaining('Aylık'), findsNothing);
    });

    testWidgets('Pro çemberde "Etkin" ve abonelik yönetimi', (t) async {
      await ac(t, const PaketlerEkrani(), bayraklar: {'premium': true}, plan: const Plan(tier: 'pro', historyDays: 90, maxPlaces: 100, drivingReport: true));
      expect(find.text('Etkin'), findsOneWidget);
      expect(find.text('Aboneliği yönet'), findsOneWidget);
      expect(find.textContaining('Aylık'), findsNothing);
    });

    testWidgets('başka çemberde aboneliği olana ikinci abonelik yerine taşıma sunulur', (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final magaza = SahteMagaza();
      AppState.magazaKaynagi = () => magaza;
      await ac(t, const PaketlerEkrani(), bayraklar: {'premium': true}, kendi: const KendiAbonelik(cemberId: 3, cemberAdi: 'İş', platform: 'apple'));
      expect(find.textContaining('Pro aboneliğin "İş" çemberinde'), findsOneWidget);
      expect(find.textContaining('Aylık ·'), findsNothing);
      await t.tap(find.text('Aboneliği bu çembere taşı'));
      await t.pump();
      expect(magaza.geriYuklemeler, 1);
      await t.pump(const Duration(seconds: 9));
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('abonelik başka mağazadaysa taşıma düğmesi yok, nereden taşınacağı söylenir', (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      AppState.magazaKaynagi = SahteMagaza.new;
      await ac(t, const PaketlerEkrani(), bayraklar: {'premium': true}, kendi: const KendiAbonelik(cemberId: 3, cemberAdi: 'İş', platform: 'google'));
      expect(find.textContaining('Google Play'), findsWidgets);
      expect(find.text('Aboneliği bu çembere taşı'), findsNothing);
      expect(find.textContaining('Aylık ·'), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    test('kendi aboneliği özelliklerden okunur', () {
      final k = KendiAbonelik.fromJson({'circle_id': 3, 'circle_name': 'İş', 'platform': 'google', 'tier': 'pro'})!;
      expect(k.cemberId, 3);
      expect(k.cemberAdi, 'İş');
      expect(k.platform, 'google');
    });

    testWidgets('İngilizce paketler ekranı', (t) async {
      Dil.testIcin('en');
      await ac(t, const PaketlerEkrani(), bayraklar: {'premium': false, 'gold_preview': true});
      expect(find.text('Plans'), findsOneWidget);
      expect(find.text('Coming very soon'), findsOneWidget);
      expect(find.text('Notify me when Gold launches'), findsOneWidget);
      expect(find.text('Crash detection and circle alert'), findsOneWidget);
    });

    testWidgets('teklif talebi açık rıza ister, sonra acenteye iletir', (t) async {
      final istekler = <Map<String, dynamic>>[];
      final api = Api(client: MockClient((r) async {
        istekler.add(jsonDecode(r.body) as Map<String, dynamic>);
        return http.Response(jsonEncode({'id': 1, 'agency_name': 'Test Sigorta'}), 201, headers: {'content-type': 'application/json'});
      }));
      await ac(t, const TeklifTalebiEkrani(tur: 'kasko'),
          api: api,
          sigorta: const SigortaAyari(available: true, agencyName: 'Test Sigorta', agencyLicense: 'T123', types: ['trafik', 'kasko']));
      expect(find.textContaining('Test Sigorta acentesine iletilmesine açık rıza'), findsOneWidget);
      expect(find.text('Acente levha no: T123'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, '0532 111 22 33');
      await t.ensureVisible(find.widgetWithText(FilledButton, 'Teklif iste'));
      await t.tap(find.widgetWithText(FilledButton, 'Teklif iste'));
      await t.pumpAndSettle();
      expect(find.textContaining('onay vermelisin'), findsOneWidget);
      expect(istekler, isEmpty);
      await t.tap(find.byType(Checkbox));
      await t.tap(find.widgetWithText(FilledButton, 'Teklif iste'));
      await t.pumpAndSettle();
      expect(istekler.single, {'type': 'kasko', 'phone': '0532 111 22 33', 'consent': true});
      expect(find.text('Talebin iletildi'), findsOneWidget);
    });

    testWidgets('acente yokken teklif talebi "yakında"', (t) async {
      await ac(t, const TeklifTalebiEkrani());
      expect(find.textContaining('yakında'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });
  });
}
