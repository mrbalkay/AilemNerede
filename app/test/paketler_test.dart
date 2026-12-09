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
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class SahteMagaza implements MagazaKaynagi {
  final akis = StreamController<List<SatinAlma>>.broadcast();
  final tamamlananlar = <String?>[];
  final satinAlinan = <String>[];

  /// satinAl'a verilen değiştirilecek aboneliğin jeton özeti (her satın almada bir)
  final degisecekler = <String?>[];
  Object? satinAlmaHatasi;
  bool hazir = true;
  int geriYuklemeler = 0;
  int bekleyenSorgulari = 0;

  @override
  Future<bool> hazirMi() async => hazir;

  static const _fiyatlar = {
    'ailemnerede_pro_yillik': '₺699,99',
    'ailemnerede_pro_aylik': '₺99,99',
    'ailemnerede_gold_yillik': '₺999,99',
    'ailemnerede_gold_aylik': '₺149,99',
  };

  @override
  Future<List<MagazaUrunu>> urunler(Map<String, String> kimlikler) async => [
        for (final e in _fiyatlar.entries)
          if (kimlikler.containsKey(e.key)) MagazaUrunu(id: e.key, fiyat: e.value, yillik: e.key.endsWith('yillik'), tier: kimlikler[e.key]!),
      ];

  @override
  Stream<List<SatinAlma>> get satinAlmalar => akis.stream;

  @override
  Future<void> satinAl(String urunId, {String? degisecekJetonOzeti}) async {
    if (satinAlmaHatasi != null) throw satinAlmaHatasi!;
    satinAlinan.add(urunId);
    degisecekler.add(degisecekJetonOzeti);
  }

  @override
  Future<void> geriYukle() async => geriYuklemeler++;

  @override
  Future<void> bekleyenleriSor() async => bekleyenSorgulari++;

  @override
  Future<void> tamamla(SatinAlma s) async => tamamlananlar.add(s.ref);
}

SatinAlma _alim(String ref, [SatinAlmaDurumu d = SatinAlmaDurumu.tamam]) =>
    SatinAlma(urunId: 'ailemnerede_pro_aylik', platform: 'apple', ref: ref, durum: d, tamamlanmali: true);

const _proUrunleri = {'ailemnerede_pro_aylik': 'pro', 'ailemnerede_pro_yillik': 'pro'};
const _tumUrunler = {..._proUrunleri, 'ailemnerede_gold_aylik': 'gold', 'ailemnerede_gold_yillik': 'gold'};

GooglePlayPurchaseDetails _playAlimi(String urun) => GooglePlayPurchaseDetails.fromPurchase(PurchaseWrapper(
      orderId: 'GPA.1',
      packageName: 'net.balkay.ailemnerede',
      purchaseTime: 0,
      purchaseToken: 'jeton-$urun',
      signature: '',
      products: [urun],
      isAutoRenewing: true,
      originalJson: '{}',
      isAcknowledged: true,
      purchaseState: PurchaseStateWrapper.purchased,
    )).single;

String _ozet(String jeton) => sha256.convert(utf8.encode(jeton)).toString();

/// Google Play ürün ayrıntısı: temel plan ve (varsa) ücretsiz deneme teklifi
List<GooglePlayProductDetails> _playUrunu(String id, {bool denemeli = false}) => GooglePlayProductDetails.fromProductDetails(ProductDetailsWrapper(
      description: '',
      name: id,
      productId: id,
      productType: ProductType.subs,
      title: id,
      subscriptionOfferDetails: [
        if (denemeli)
          SubscriptionOfferDetailsWrapper(
            basePlanId: 'temel',
            offerId: 'deneme',
            offerTags: const [],
            offerIdToken: 'jeton-deneme',
            pricingPhases: const [
              PricingPhaseWrapper(billingCycleCount: 1, billingPeriod: 'P1W', formattedPrice: 'Ücretsiz', priceAmountMicros: 0, priceCurrencyCode: 'TRY', recurrenceMode: RecurrenceMode.finiteRecurring),
              PricingPhaseWrapper(billingCycleCount: 0, billingPeriod: 'P1M', formattedPrice: '₺99,99', priceAmountMicros: 99990000, priceCurrencyCode: 'TRY', recurrenceMode: RecurrenceMode.infiniteRecurring),
            ],
          ),
        SubscriptionOfferDetailsWrapper(
          basePlanId: 'temel',
          offerTags: const [],
          offerIdToken: 'jeton-temel',
          pricingPhases: const [
            PricingPhaseWrapper(billingCycleCount: 0, billingPeriod: 'P1M', formattedPrice: '₺99,99', priceAmountMicros: 99990000, priceCurrencyCode: 'TRY', recurrenceMode: RecurrenceMode.infiniteRecurring),
          ],
        ),
      ],
    ));

ProductDetails _urun(String id) => ProductDetails(id: id, title: id, description: '', price: '₺1', rawPrice: 1, currencyCode: 'TRY');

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

    test('kendi Google aboneliğinin jeton özeti okunur', () {
      expect(KendiAbonelik.fromJson({'circle_id': 3, 'circle_name': 'İş', 'platform': 'google', 'token_hash': 'abc'})!.jetonOzeti, 'abc');
      expect(KendiAbonelik.fromJson({'circle_id': 3, 'circle_name': 'İş', 'platform': 'apple'})!.jetonOzeti, isNull);
    });

    test('kendi aboneliğinin paketi okunur; eski sunucuda Pro', () {
      expect(KendiAbonelik.fromJson({'circle_id': 3, 'circle_name': 'İş', 'platform': 'apple', 'tier': 'gold'})!.tier, 'gold');
      expect(KendiAbonelik.fromJson({'circle_id': 3, 'circle_name': 'İş', 'platform': 'apple'})!.tier, 'pro');
    });

    test('mağaza ürünleri paketleriyle okunur; eski sunucunun listesi Pro sayılır', () {
      expect(
          AppState.magazaUrunleriOku({
            'products': ['ailemnerede_pro_aylik'],
            'items': [
              {'id': 'ailemnerede_pro_aylik', 'tier': 'pro'},
              {'id': 'ailemnerede_gold_yillik', 'tier': 'gold'},
              {'id': 'bozuk'},
            ],
          }),
          {'ailemnerede_pro_aylik': 'pro', 'ailemnerede_gold_yillik': 'gold'});
      expect(AppState.magazaUrunleriOku({'products': ['ailemnerede_pro_aylik', 'ailemnerede_pro_yillik']}), _proUrunleri);
      expect(AppState.magazaUrunleriOku(null), isEmpty);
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
    late String abonePaketi;
    late int yenilemeler;
    late PaketSatinAlma s;
    int? cid;
    KendiAbonelik? kendi;

    setUp(() {
      _kurulum();
      magaza = SahteMagaza();
      istekler = [];
      durum = 200;
      aboneDurumu = 'active';
      abonePaketi = 'pro';
      yenilemeler = 0;
      cid = 7;
      final api = Api(client: MockClient((r) async {
        istekler.add({'yol': r.url.path, ...jsonDecode(r.body) as Map<String, dynamic>});
        return http.Response(
          jsonEncode(durum == 200
              ? {'subscription': {'status': aboneDurumu, 'tier': abonePaketi}, 'plan': {'tier': aboneDurumu == 'active' ? abonePaketi : 'free'}}
              : {'error': {'code': durum == 409 ? 'subscription_in_use' : 'store_unavailable', 'message': 'sunucu iletisi'}}),
          durum,
          headers: {'content-type': 'application/json'},
        );
      }));
      kendi = null;
      s = PaketSatinAlma(kaynak: magaza, api: api, cemberId: () => cid, paketYenile: () async => yenilemeler++, kendiAbonelik: () => kendi)..baslat();
    });

    Future<void> bekle() => Future<void>.delayed(const Duration(milliseconds: 20));

    test('Google\'daki kendi aboneliğinin jeton özeti mağazaya verilir (yalnızca o değiştirilir)', () async {
      kendi = const KendiAbonelik(cemberId: 7, cemberAdi: 'Aile', platform: 'google', jetonOzeti: 'h1');
      await s.satinAl('ailemnerede_gold_aylik');
      // Apple aboneliği Google'da değiştirilemez; aboneliği olmayanda değiştirilecek yok
      kendi = const KendiAbonelik(cemberId: 7, cemberAdi: 'Aile', platform: 'apple');
      await s.satinAl('ailemnerede_gold_aylik');
      kendi = null;
      await s.satinAl('ailemnerede_gold_aylik');
      // Eski sunucu özet vermezse hiçbir Play aboneliğiyle eşleşmez: satın alma durur, ikinci abonelik açılmaz
      kendi = const KendiAbonelik(cemberId: 7, cemberAdi: 'Aile', platform: 'google');
      await s.satinAl('ailemnerede_gold_aylik');
      expect(magaza.degisecekler, ['h1', null, null, '']);
    });

    test('mağaza hesabı aboneliği taşımıyorsa satın alma durur ve nedeni söylenir', () async {
      magaza.satinAlmaHatasi = const MagazaHatasi('başka hesap');
      await s.satinAl('ailemnerede_gold_aylik');
      expect(s.hata, 'başka hesap');
      expect(s.isleniyor, isFalse);
    });

    test('ürünler aylık önce sıralanır', () async {
      await s.urunleriYukle(_proUrunleri);
      expect(s.hazir, isTrue);
      expect(s.urunler.map((u) => u.id), ['ailemnerede_pro_aylik', 'ailemnerede_pro_yillik']);
      expect(s.goldUrunleri, isEmpty);
    });

    test('Pro ve Gold ürünleri paketleri sunucudan gelerek ayrılır', () async {
      await s.urunleriYukle(_tumUrunler);
      expect(s.proUrunleri.map((u) => u.id), ['ailemnerede_pro_aylik', 'ailemnerede_pro_yillik']);
      expect(s.goldUrunleri.map((u) => u.id), ['ailemnerede_gold_aylik', 'ailemnerede_gold_yillik']);
      expect(s.goldUrunleri.every((u) => u.tier == 'gold'), isTrue);
    });

    test('Gold satın alımı "Gold etkin" der', () async {
      abonePaketi = 'gold';
      await s.satinAl('ailemnerede_gold_aylik');
      magaza.akis.add([const SatinAlma(urunId: 'ailemnerede_gold_aylik', platform: 'apple', ref: '2000000124', durum: SatinAlmaDurumu.tamam, tamamlanmali: true)]);
      await bekle();
      expect(s.bilgi, contains('Gold etkin'));
      expect(s.bilgi, isNot(contains('Pro etkin')));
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

  group('Google Play\'de paket değişimi', () {
    test('yükseltme hemen (kalan süre hesaba katılır), düşürme dönem sonunda', () {
      expect(degisimModu('pro', 'gold'), ReplacementMode.withTimeProration);
      expect(degisimModu('pro', 'pro'), ReplacementMode.withTimeProration);
      expect(degisimModu('gold', 'pro'), ReplacementMode.deferred);
    });

    test('Android\'de Pro aboneliği olan Gold alınca kendi eski aboneliği yükseltilir', () {
      // Aynı Play hesabında başka bir uygulama kullanıcısının Gold'u da var: ona dokunulmaz
      final p = satinAlmaParametresi(_urun('ailemnerede_gold_aylik'),
          tierler: _tumUrunler,
          android: true,
          kendiJetonOzeti: _ozet('jeton-ailemnerede_pro_yillik'),
          gecmis: [_playAlimi('baska_uygulama_urunu'), _playAlimi('ailemnerede_gold_yillik'), _playAlimi('ailemnerede_pro_yillik')]);
      expect(p, isA<GooglePlayPurchaseParam>());
      final d = (p as GooglePlayPurchaseParam).changeSubscriptionParam!;
      expect(d.oldPurchaseDetails.productID, 'ailemnerede_pro_yillik');
      expect(d.replacementMode, ReplacementMode.withTimeProration);
    });

    test('Gold\'dan Pro\'ya düşürme dönem sonunda', () {
      final p = satinAlmaParametresi(_urun('ailemnerede_pro_aylik'),
          tierler: _tumUrunler, android: true, kendiJetonOzeti: _ozet('jeton-ailemnerede_gold_aylik'), gecmis: [_playAlimi('ailemnerede_gold_aylik')]);
      final d = (p as GooglePlayPurchaseParam).changeSubscriptionParam!;
      expect(d.oldPurchaseDetails.productID, 'ailemnerede_gold_aylik');
      expect(d.replacementMode, ReplacementMode.deferred);
    });

    test('kişinin aboneliği yoksa cihazdaki Play hesabının başka aboneliğine dokunulmaz', () {
      final p = satinAlmaParametresi(_urun('ailemnerede_gold_aylik'), tierler: _tumUrunler, android: true, gecmis: [_playAlimi('ailemnerede_pro_aylik')]);
      expect(p, isA<GooglePlayPurchaseParam>());
      expect((p as GooglePlayPurchaseParam).changeSubscriptionParam, isNull);
    });

    test('kişinin aboneliği bu Play hesabında değilse satın alma durur (iki abonelik ödenmesin)', () {
      expect(
          () => satinAlmaParametresi(_urun('ailemnerede_gold_aylik'),
              tierler: _tumUrunler, android: true, kendiJetonOzeti: _ozet('baska-hesap'), gecmis: [_playAlimi('ailemnerede_pro_aylik')]),
          throwsA(isA<MagazaHatasi>()));
      expect(() => satinAlmaParametresi(_urun('ailemnerede_gold_aylik'), tierler: _tumUrunler, android: true, kendiJetonOzeti: 'x'),
          throwsA(isA<MagazaHatasi>()));
    });

    test('Play\'de ürün başına temel plan seçilir (deneme teklifi ayrı düğme olmaz)', () {
      final secilen = temelPlanlar([..._playUrunu('ailemnerede_pro_aylik', denemeli: true), ..._playUrunu('ailemnerede_pro_yillik')]);
      expect(secilen.map((p) => p.id), ['ailemnerede_pro_aylik', 'ailemnerede_pro_yillik']);
      expect(secilen.map((p) => (p as GooglePlayProductDetails).offerToken), ['jeton-temel', 'jeton-temel']);
      expect(secilen.first.price, '₺99,99');
      // iOS ürünleri olduğu gibi kalır
      expect(temelPlanlar([_urun('ailemnerede_pro_aylik')]).single.id, 'ailemnerede_pro_aylik');
    });

    test('eski abonelik yoksa ya da iOS\'taysa değişim parametresi yok', () {
      final ilk = satinAlmaParametresi(_urun('ailemnerede_gold_aylik'),
          tierler: _tumUrunler, android: true, kendiJetonOzeti: _ozet('jeton-ailemnerede_gold_aylik'), gecmis: [_playAlimi('ailemnerede_gold_aylik')]);
      expect(ilk is GooglePlayPurchaseParam && ilk.changeSubscriptionParam != null, isFalse);
      final ios = satinAlmaParametresi(_urun('ailemnerede_gold_aylik'), tierler: _tumUrunler, gecmis: [_playAlimi('ailemnerede_pro_aylik')]);
      expect(ios, isNot(isA<GooglePlayPurchaseParam>()));
      expect(ios.productDetails.id, 'ailemnerede_gold_aylik');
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
        // Sunucu Gold ürünlerini yalnızca Gold satışı açıkken bildirir
        ..magazaUrunleri = bayraklar['gold_sale'] == true ? _tumUrunler : _proUrunleri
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
      expect(find.text('Aylık · ₺99,99'), findsOneWidget);
      expect(find.text('Yıllık · ₺699,99'), findsOneWidget);
      expect(find.textContaining('kendiliğinden yenilenir'), findsOneWidget);
      expect(find.text('Kullanım koşulları (EULA)'), findsOneWidget);
      expect(find.text('Gizlilik politikası'), findsOneWidget);
      await t.tap(find.text('Yıllık · ₺699,99'));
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

    testWidgets('Gold satışı açıkken Gold kartında kendi aylık ve yıllık düğmeleri ve koşulları', (t) async {
      // İki kart ve ön gösterim: liste tembel kurulur, hepsi görünsün
      t.view.physicalSize = const Size(800, 4000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final magaza = SahteMagaza();
      AppState.magazaKaynagi = () => magaza;
      await ac(t, const PaketlerEkrani(), bayraklar: {'premium': true, 'gold_preview': true, 'gold_sale': true, 'crash_detection': true});
      // Pro kartında yalnızca Pro ürünleri
      expect(find.text('Aylık · ₺99,99'), findsOneWidget);
      expect(find.text('Yıllık · ₺699,99'), findsOneWidget);
      expect(find.text('Aylık · ₺149,99'), findsOneWidget);
      expect(find.text('Yıllık · ₺999,99'), findsOneWidget);
      // Satın alınabilir Gold kartında "yakında" maddesi ve haber ver yok; sigorta ön gösterimi ayrı kartta
      expect(find.text('Gold çıkınca haber ver'), findsNothing);
      // Ön gösterim kartı ücretli Gold'a bağlanmaz ve olmayan özellik vaat etmez
      expect(find.text("Gold'a gelecekler"), findsNothing);
      expect(find.text('Ücretsiz ön gösterim'), findsOneWidget);
      expect(find.text('Yakında'), findsNothing);
      expect(find.text('7/24 yol yardımı'), findsNothing);
      expect(find.text('Güvenli sürüşe sigorta indirimi'), findsNothing);
      expect(find.text('Kaza algılama ve çember uyarısı'), findsOneWidget);
      expect(find.text('Sigorta önerilerini gör'), findsOneWidget);
      expect(find.textContaining('kendiliğinden yenilenir'), findsNWidgets(2));
      expect(find.text('Satın alımları geri yükle'), findsNWidgets(2));
      await t.ensureVisible(find.text('Yıllık · ₺999,99'));
      await t.pumpAndSettle();
      await t.tap(find.text('Yıllık · ₺999,99'));
      await t.pump();
      expect(magaza.satinAlinan, ['ailemnerede_gold_yillik']);
      magaza.akis.add([_alim('x', SatinAlmaDurumu.iptal)]);
      await t.pumpAndSettle();
    });

    // 1.2.5 ile gelen durum: premium açık, gold_sale ve crash_detection kapalı
    testWidgets('Pro satışta, Gold satışı kapalı: Pro satın alınır, abonelik bilgileri tam (Apple 3.1.2)', (t) async {
      t.view.physicalSize = const Size(800, 4000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final magaza = SahteMagaza();
      AppState.magazaKaynagi = () => magaza;
      await ac(t, const PaketlerEkrani(), bayraklar: {'premium': true, 'gold_preview': true, 'gold_sale': false, 'crash_detection': false});
      // Abonelik adı, süresi ve fiyatı
      expect(find.text('Pro'), findsOneWidget);
      expect(find.text('Aylık · ₺99,99'), findsOneWidget);
      expect(find.text('Yıllık · ₺699,99'), findsOneWidget);
      expect(find.text('Pro aylık: 1 ay, ₺99,99'), findsOneWidget);
      expect(find.text('Pro yıllık: 1 yıl, ₺699,99'), findsOneWidget);
      expect(find.text('Çok yakında'), findsNothing);
      // Kendiliğinden yenileme, ödeme ve iptal
      expect(find.textContaining('Apple Kimliği hesabından alınır'), findsOneWidget);
      expect(find.textContaining('en az 24 saat önce iptal edilmezse'), findsOneWidget);
      expect(find.textContaining('kendiliğinden yenilenir'), findsOneWidget);
      // Kullanım koşulları (EULA), gizlilik politikası ve geri yükleme bağlantıları
      expect(find.widgetWithText(TextButton, 'Kullanım koşulları (EULA)'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Gizlilik politikası'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Satın alımları geri yükle'), findsOneWidget);
      expect(kosullarAdresi().toString(), endsWith('/kosullar'));
      expect(gizlilikAdresi().toString(), endsWith('/gizlilik'));
      // Gold satılmaz: fiyatı yok, kartı "Yakında"
      expect(find.textContaining('₺149,99'), findsNothing);
      expect(find.textContaining('₺999,99'), findsNothing);
      expect(find.textContaining('Gold aylık'), findsNothing);
      expect(find.text('Gold çıkınca haber ver'), findsOneWidget);
      await t.tap(find.text('Aylık · ₺99,99'));
      await t.pump();
      expect(magaza.satinAlinan, ['ailemnerede_pro_aylik']);
      magaza.akis.add([_alim('x', SatinAlmaDurumu.iptal)]);
      await t.pumpAndSettle();
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('İngilizce abonelik bilgileri ve koşul bağlantıları', (t) async {
      Dil.testIcin('en');
      t.view.physicalSize = const Size(800, 4000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      AppState.magazaKaynagi = SahteMagaza.new;
      await ac(t, const PaketlerEkrani(), bayraklar: {'premium': true, 'gold_preview': true});
      expect(find.text('Pro monthly: 1 month, ₺99,99'), findsOneWidget);
      expect(find.text('Pro yearly: 1 year, ₺699,99'), findsOneWidget);
      expect(find.textContaining('charged to your Apple Account'), findsOneWidget);
      expect(find.textContaining('renews automatically'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Terms of Use (EULA)'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Privacy Policy'), findsOneWidget);
      expect(kosullarAdresi().toString(), endsWith('/en/terms'));
      expect(gizlilikAdresi().toString(), endsWith('/en/privacy'));
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('kaza algılama kapalıyken Gold satılmaz (Gold\'un tek ücretli farkı)', (t) async {
      t.view.physicalSize = const Size(800, 4000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      AppState.magazaKaynagi = SahteMagaza.new;
      await ac(t, const PaketlerEkrani(), bayraklar: {'premium': true, 'gold_preview': true, 'gold_sale': true, 'crash_detection': false});
      expect(find.text('Aylık · ₺99,99'), findsOneWidget);
      expect(find.text('Aylık · ₺149,99'), findsNothing);
      expect(find.text('Gold çıkınca haber ver'), findsOneWidget);
    });

    testWidgets('iOS\'ta yükseltme metni aboneliğin aynı Apple Kimliği ile alınmış olmasını şart koşar', (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      AppState.magazaKaynagi = SahteMagaza.new;
      await ac(t, const PaketlerEkrani(),
          bayraklar: {'premium': true, 'gold_sale': true, 'crash_detection': true},
          plan: const Plan(tier: 'pro', historyDays: 90, maxPlaces: 100, drivingReport: true),
          kendi: const KendiAbonelik(cemberId: 7, cemberAdi: 'Aile', platform: 'apple'));
      expect(find.textContaining('bu Apple Kimliği ile aldıysan'), findsOneWidget);
      expect(find.textContaining('iki abonelik'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Gold satışı kapalıyken Gold kartında satın alma yok', (t) async {
      // İki kart ve ön gösterim: liste tembel kurulur, hepsi görünsün
      t.view.physicalSize = const Size(800, 4000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      AppState.magazaKaynagi = SahteMagaza.new;
      await ac(t, const PaketlerEkrani(), bayraklar: {'premium': true, 'gold_preview': true});
      expect(find.text('Aylık · ₺149,99'), findsNothing);
      expect(find.text('Gold çıkınca haber ver'), findsOneWidget);
      expect(find.text('Satın alımları geri yükle'), findsOneWidget);
    });

    testWidgets('Pro çemberde Gold\'a yükseltme sunulur', (t) async {
      final magaza = SahteMagaza();
      AppState.magazaKaynagi = () => magaza;
      await ac(t, const PaketlerEkrani(),
          bayraklar: {'premium': true, 'gold_sale': true, 'crash_detection': true},
          plan: const Plan(tier: 'pro', historyDays: 90, maxPlaces: 100, drivingReport: true),
          kendi: const KendiAbonelik(cemberId: 7, cemberAdi: 'Aile', platform: 'google'));
      expect(find.text('Etkin'), findsOneWidget);
      expect(find.text('Aylık · ₺99,99'), findsNothing);
      expect(find.text('Aylık · ₺149,99'), findsOneWidget);
      expect(find.textContaining("Gold'a yükseltilir"), findsOneWidget);
    });

    testWidgets('başka çemberdeki Pro Gold\'a yükseltilince bu çembere geçeceği söylenir; Gold aboneliği taşınır', (t) async {
      t.view.physicalSize = const Size(800, 4000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      AppState.magazaKaynagi = SahteMagaza.new;
      await ac(t, const PaketlerEkrani(), bayraklar: {'premium': true, 'gold_sale': true, 'crash_detection': true}, kendi: const KendiAbonelik(cemberId: 3, cemberAdi: 'İş', platform: 'google'));
      expect(find.textContaining('bu çembere geçer'), findsOneWidget);
      expect(find.text('Aylık · ₺149,99'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await ac(t, const PaketlerEkrani(),
          bayraklar: {'premium': true, 'gold_sale': true, 'crash_detection': true}, kendi: const KendiAbonelik(cemberId: 3, cemberAdi: 'İş', platform: 'google', tier: 'gold'));
      expect(find.textContaining('Gold aboneliğin "İş" çemberinde'), findsNWidgets(2));
      expect(find.textContaining('Aylık ·'), findsNothing);
    });

    testWidgets('Gold çemberde "Gold etkin", Pro kartında "Etkin" yok', (t) async {
      final magaza = SahteMagaza();
      AppState.magazaKaynagi = () => magaza;
      await ac(t, const PaketlerEkrani(),
          bayraklar: {'premium': true, 'gold_sale': true, 'crash_detection': true}, plan: const Plan(tier: 'gold', historyDays: 90, maxPlaces: 100, drivingReport: true));
      expect(find.text('Gold etkin'), findsOneWidget);
      expect(find.text('Etkin'), findsNothing);
      expect(find.text("Gold'a dahil"), findsOneWidget);
      expect(find.textContaining('Aylık ·'), findsNothing);
      expect(find.textContaining('çemberi Gold'), findsOneWidget);
      expect(find.text('Aboneliği yönet'), findsOneWidget);
    });

    test('Gold satışı açıkken paketler görünür', () {
      _kurulum();
      final app = AppState()..features = {'premium': false, 'gold_preview': false, 'gold_sale': true};
      expect(app.paketlerGorunur, isTrue);
      app.features = {'premium': false, 'gold_preview': false, 'gold_sale': false};
      expect(app.paketlerGorunur, isFalse);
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
