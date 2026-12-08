// Afet ekranı: yanıt bekleniyor, yanıtlandı, deneme ve çevrimdışı durumları; ağ yokken SMS yedeği.
import 'dart:async';
import 'dart:convert';

import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/screens/afet_ekrani.dart';
import 'package:ailemnerede/services/sms_yedek.dart';
import 'package:ailemnerede/widgets/afet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'afet_ortak.dart';

void main() {
  late SahteSunucu sunucu;

  setUp(() async {
    await afetKurulum();
    sunucu = SahteSunucu();
    sunucu.yanitlar['GET /circles/1/meeting-points'] = (_) => {
          'meeting_points': [
            {'id': 4, 'circle_id': 1, 'name': 'Okul bahçesi', 'lat': 38.41, 'lng': 27.13, 'note': null},
          ],
        };
    sunucu.yanitlar['GET /assembly-areas'] = (_) => {'areas': [], 'coverage': false};
  });
  tearDown(afetTemizle);

  Finder dugme(String metin) => find.widgetWithText(FilledButton, metin);

  testWidgets('yanıt bekleniyor: deprem özeti, atıf, uyarı ve büyük iki düğme', (t) async {
    sunucu.yanitlar['GET /circles/1/disaster'] = (_) => {'disaster': kontrolJson()};
    final app = afetUygulamasi(sunucu, disaster: kontrolJson());
    await ekraniAc(t, app, const AfetEkrani(circleId: 1));
    await t.pumpAndSettle();

    expect(find.text('Sındırgı (Balıkesir)'), findsOneWidget);
    expect(find.textContaining('Büyüklük 5,2 (ML)'), findsOneWidget);
    expect(find.text('Kaynak: AFAD Deprem Dairesi Başkanlığı'), findsWidgets);
    expect(find.text(afetUyariMetni), findsOneWidget);
    expect(find.text('İyi misin?'), findsOneWidget);
    expect(dugme('İyiyim'), findsOneWidget);
    expect(dugme('Yardım lazım'), findsOneWidget);
    expect(find.text('DENEME'), findsNothing);
    expect(find.text('Sunucuya ulaşılamıyor. Son güncelleme: '), findsNothing);
    // Üyeler: durum metinle birlikte; paylaşımı kapalı üyenin konumu yok
    expect(find.text('Can'), findsOneWidget);
    expect(find.text('“Evdeyim”'), findsOneWidget);
    expect(find.text('Konum paylaşımı kapalı'), findsOneWidget);
    expect(find.text('Sorulmadı (etki alanı dışında)'), findsOneWidget);
    expect(find.text('1/2 yanıt'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, "112'yi ara"), findsOneWidget);
    expect(find.text('Afet modunu bitir'), findsOneWidget);
    // Düğmeler en az 48 dp
    expect(t.getSize(dugme('İyiyim')).height, greaterThanOrEqualTo(48));
    expect(find.bySemanticsLabel(RegExp('^İyiyim: ailene')), findsOneWidget);
  });

  testWidgets('İyiyim: yanıt ve konum gönderilir, ekran yanıtlandı durumuna geçer', (t) async {
    sunucu.yanitlar['GET /circles/1/disaster'] = (_) => {'disaster': kontrolJson()};
    sunucu.yanitlar['POST /disaster/12/respond'] = (_) => {'disaster': kontrolJson(ben: 'safe')};
    final app = afetUygulamasi(sunucu, disaster: kontrolJson());
    await ekraniAc(t, app, const AfetEkrani(circleId: 1));
    await t.pumpAndSettle();

    await t.enterText(find.byType(TextField), 'Bahçedeyiz');
    await t.tap(dugme('İyiyim'));
    await t.pumpAndSettle();

    final govde = jsonDecode(sunucu.yol('POST', '/disaster/12/respond').single.body) as Map<String, dynamic>;
    expect(govde['status'], 'safe');
    expect(govde['note'], 'Bahçedeyiz');
    expect(govde['lat'], 38.42);
    expect(govde['accuracy'], 12);
    expect(find.text('İyi misin?'), findsNothing);
    expect(find.text('Durumun'), findsOneWidget);
    expect(app.afet!.uye(1)!.iyi, isTrue);
    expect(find.text('Ailene iyi olduğun bildirildi.'), findsOneWidget);
  });

  testWidgets('yanıtlandı: düğmeler yerine durum ve "Değiştir"', (t) async {
    sunucu.yanitlar['GET /circles/1/disaster'] = (_) => {'disaster': kontrolJson(ben: 'help')};
    final app = afetUygulamasi(sunucu, disaster: kontrolJson(ben: 'help'));
    await ekraniAc(t, app, const AfetEkrani(circleId: 1));
    await t.pumpAndSettle();

    expect(find.text('İyi misin?'), findsNothing);
    expect(dugme('İyiyim'), findsNothing);
    expect(find.text('Durumun'), findsOneWidget);
    expect(find.text('2/2 yanıt'), findsOneWidget);
    await t.tap(find.text('Değiştir'));
    await t.pumpAndSettle();
    expect(dugme('İyiyim'), findsOneWidget);
    expect(find.text('Durumunu bildir'), findsOneWidget);
  });

  testWidgets('deneme: DENEME etiketi ve açıklaması; elle başlatan gösterilir', (t) async {
    final k = kontrolJson(deneme: true, trigger: 'manual');
    sunucu.yanitlar['GET /circles/1/disaster'] = (_) => {'disaster': k};
    final app = afetUygulamasi(sunucu, disaster: k);
    await ekraniAc(t, app, const AfetEkrani(circleId: 1));
    await t.pumpAndSettle();

    expect(find.text('DENEME'), findsWidgets);
    expect(find.text('Bu bir deneme. Gerçek bir afet bildirimi değil.'), findsOneWidget);
    expect(find.text('Can başlattı'), findsOneWidget);
    expect(find.text('Sındırgı (Balıkesir)'), findsNothing);
  });

  testWidgets('çevrimdışı: önbellekten açılır; yanıt gidemezse SMS paneli', (t) async {
    // Önceki açılıştan kalan kontrol ve SMS kişisi cihazda
    await SharedPreferencesAsync().setString('an_afet_1', jsonEncode(kontrolJson()));
    await SmsKisileri.kaydet([const SmsKisisi(ad: 'Anne', telefon: '05551112233')]);
    sunucu.agYok = true;
    final app = afetUygulamasi(sunucu);
    await ekraniAc(t, app, const AfetEkrani(circleId: 1));
    await t.pumpAndSettle();

    expect(find.text('Sındırgı (Balıkesir)'), findsOneWidget, reason: 'önbellekteki kontrol');
    expect(find.text('Sunucuya ulaşılamıyor. Son kaydedilen bilgiler gösteriliyor.'), findsOneWidget);

    await t.tap(dugme('Yardım lazım'));
    await t.pumpAndSettle();

    expect(find.text('İnternet yok gibi görünüyor. Durumunu SMS ile bildir'), findsOneWidget);
    final metin = t.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(metin, startsWith('Ailem Nerede: Yardım lazım.'));
    expect(metin, contains('https://maps.google.com/?q=38.42000,27.14000'));
    expect(find.text('Anne'), findsOneWidget);
    expect(dugme('Gönder'), findsOneWidget);
    expect(find.textContaining('SMS ücreti ve şebeke gerekir'), findsOneWidget);
  });

  testWidgets('etkin kontrol yoksa bilgi, 112 ve SMS yine kullanılabilir', (t) async {
    sunucu.yanitlar['GET /circles/1/disaster'] = (_) => {'disaster': null};
    final app = afetUygulamasi(sunucu);
    await ekraniAc(t, app, const AfetEkrani(circleId: 1));
    await t.pumpAndSettle();

    expect(find.text('Şu an etkin bir afet modu yok.'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, "112'yi ara"), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'SMS ile de bildir'), findsOneWidget);
    expect(find.text('Afet modunu bitir'), findsNothing);
  });

  testWidgets('bitir: onaydan sonra sunucuya gider', (t) async {
    sunucu.yanitlar['GET /circles/1/disaster'] = (_) => {'disaster': kontrolJson(ben: 'safe')};
    sunucu.yanitlar['POST /disaster/12/end'] = (_) => {'disaster': null};
    final app = afetUygulamasi(sunucu, disaster: kontrolJson(ben: 'safe'));
    await ekraniAc(t, app, const AfetEkrani(circleId: 1));
    await t.pumpAndSettle();

    await t.tap(find.text('Afet modunu bitir'));
    await t.pumpAndSettle();
    expect(find.text('Afet modu bitirilsin mi?'), findsOneWidget);
    await t.tap(find.text('Vazgeç'));
    await t.pumpAndSettle();
    expect(sunucu.yol('POST', '/disaster/12/end'), isEmpty);

    await t.tap(find.text('Afet modunu bitir'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Bitir'));
    await t.pumpAndSettle();
    expect(sunucu.yol('POST', '/disaster/12/end'), hasLength(1));
    expect(app.afet, isNull);
  });

  testWidgets('harita bandı: yanıt sayısı, yardım varsa kırmızı ve metinle', (t) async {
    var acildi = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          AfetBandi(kontrol: AfetKontrol.fromJson(kontrolJson()), onTap: () => acildi++),
          AfetBandi(kontrol: AfetKontrol.fromJson(kontrolJson(ben: 'help', deneme: true)), onTap: () {}),
        ]),
      ),
    ));
    expect(find.text('Afet modu · 1/2 yanıt'), findsOneWidget);
    expect(find.text('Afet modu · 2/2 yanıt · 1 yardım istiyor'), findsOneWidget);
    expect(find.text('DENEME'), findsOneWidget);
    expect(t.getSize(find.byType(AfetBandi).first).height, greaterThanOrEqualTo(48));
    await t.tap(find.text('Afet modu · 1/2 yanıt'));
    expect(acildi, 1);
  });

  test('harita verisi: paylaşımı kapalı üyenin konumu gösterilmez, durum rengi ve adı', () {
    final d = CircleDetail.fromJson({
      'circle': {'id': 1, 'name': 'Ailem'},
      'members': [
        ...uyelerJson(),
        {'id': 4, 'name': 'Deniz', 'sharing_enabled': false, 'location': {'lat': 38.5, 'lng': 27.2}},
      ],
    });
    final v = afetHaritaVerisi(
      uyeler: d.members,
      kontrol: AfetKontrol.fromJson(kontrolJson()),
      noktalar: const [BulusmaNoktasi(id: 4, name: 'Okul bahçesi', lat: 38.41, lng: 27.13)],
      alanlar: const [],
    );
    final uyeler = (v['afet-uyeler']!['features'] as List).cast<Map<String, dynamic>>();
    expect(uyeler.map((f) => (f['properties'] as Map)['ad']), ['Ayşe · Yanıt bekleniyor', 'Can · İyi']);
    expect((uyeler.last['properties'] as Map)['renk'], '#2e8b57');
    expect((v['afet-bulusma']!['features'] as List).single['properties']['ad'], 'Buluşma: Okul bahçesi');
    expect((v['afet-deprem']!['features'] as List).single['geometry']['coordinates'], [28.1, 39.2]);
  });

  test('harita verisi: yanıt anındaki konum son konumdan yeniyse o gösterilir', () {
    final d = CircleDetail.fromJson({
      'circle': {'id': 1, 'name': 'Ailem'},
      'members': [
        ...uyelerJson(),
        // Son konumu hiç yok ama yanıtla konum gönderdi
        {'id': 5, 'name': 'Ece', 'sharing_enabled': true},
        // Son konumu yanıtından yeni
        {'id': 6, 'name': 'Mert', 'sharing_enabled': true, 'location': {'lat': 38.30, 'lng': 27.30, 'recorded_at': '2026-12-08T21:30:00Z'}},
      ],
    });
    final j = kontrolJson();
    final uyeler = (j['members'] as List).cast<Map<String, dynamic>>();
    // Can 21:01'de yanıtladı (son konumu 20:50)
    uyeler[1] = {...uyeler[1], 'location': {'lat': 38.50, 'lng': 27.50, 'accuracy': 8}};
    // Elif paylaşımı kapalı: sunucu null döndürür; dönse bile gösterilmez
    uyeler[2] = {...uyeler[2], 'status': 'safe', 'responded_at': '2026-12-08T21:05:00Z', 'location': {'lat': 38.60, 'lng': 27.60}};
    uyeler.add({'user_id': 5, 'asked': true, 'status': 'help', 'responded_at': '2026-12-08T21:04:00Z', 'location': {'lat': 38.70, 'lng': 27.70}});
    uyeler.add({'user_id': 6, 'asked': true, 'status': 'safe', 'responded_at': '2026-12-08T21:10:00Z', 'location': {'lat': 38.80, 'lng': 27.80}});
    final v = afetHaritaVerisi(uyeler: d.members, kontrol: AfetKontrol.fromJson(j), noktalar: const [], alanlar: const []);
    final f = {
      for (final x in (v['afet-uyeler']!['features'] as List).cast<Map<String, dynamic>>())
        ((x['properties'] as Map)['ad'] as String).split(' · ').first: (x['geometry'] as Map)['coordinates'],
    };
    expect(f.keys, unorderedEquals(['Ayşe', 'Can', 'Ece', 'Mert']), reason: 'paylaşımı kapalı Elif gösterilmez');
    expect(f['Can'], [27.50, 38.50], reason: 'yanıt anındaki konum son konumdan yeni');
    expect(f['Ece'], [27.70, 38.70], reason: 'son konum yok, yanıt konumu var');
    expect(f['Mert'], [27.30, 38.30], reason: 'son konum yanıttan yeni');
    expect(f['Ayşe'], [27.14, 38.42], reason: 'yanıt yok: son konum');
  });

  testWidgets('üye satırında yanıttaki konum ve yaşı görünür', (t) async {
    final j = kontrolJson();
    final uyeler = (j['members'] as List).cast<Map<String, dynamic>>();
    uyeler[1] = {...uyeler[1], 'location': {'lat': 38.50, 'lng': 27.50, 'accuracy': 8}};
    sunucu.yanitlar['GET /circles/1/disaster'] = (_) => {'disaster': j};
    final app = afetUygulamasi(sunucu, disaster: j);
    await ekraniAc(t, app, const AfetEkrani(circleId: 1));
    await t.pumpAndSettle();
    expect(find.textContaining('Yanıttaki konum: '), findsOneWidget);
    expect(find.textContaining('Son konum: '), findsOneWidget, reason: 'yalnızca Ayşe (yanıt konumu yok)');
  });

  testWidgets('GPS geç kalırsa yanıt son bilinen konumla gönderilir', (t) async {
    smsKonumuBulucu = () => Completer<SmsKonumu?>().future;
    sonBilinenKonumBulucu = () async => SmsKonumu(lat: 38.40, lng: 27.10, dogruluk: 30, zaman: DateTime(2026, 12, 8, 23, 50));
    sunucu.yanitlar['GET /circles/1/disaster'] = (_) => {'disaster': kontrolJson()};
    sunucu.yanitlar['POST /disaster/12/respond'] = (_) => {'disaster': kontrolJson(ben: 'safe')};
    final app = afetUygulamasi(sunucu, disaster: kontrolJson());
    await ekraniAc(t, app, const AfetEkrani(circleId: 1));
    await t.pumpAndSettle();

    await t.tap(dugme('İyiyim'));
    await t.pump(const Duration(seconds: 11));
    await t.pumpAndSettle();
    final govde = jsonDecode(sunucu.yol('POST', '/disaster/12/respond').single.body) as Map<String, dynamic>;
    expect(govde['lat'], 38.40);
    expect(govde['lng'], 27.10);
    expect(govde['accuracy'], 30);
  });

  testWidgets('ağ yokken GPS geç kalırsa SMS son bilinen konumu içerir', (t) async {
    smsKonumuBulucu = () => Completer<SmsKonumu?>().future;
    sonBilinenKonumBulucu = () async => SmsKonumu(lat: 38.40, lng: 27.10, dogruluk: 30, zaman: DateTime(2026, 12, 8, 23, 50));
    await SharedPreferencesAsync().setString('an_afet_1', jsonEncode(kontrolJson()));
    sunucu.agYok = true;
    final app = afetUygulamasi(sunucu);
    await ekraniAc(t, app, const AfetEkrani(circleId: 1));
    await t.pumpAndSettle();

    await t.tap(dugme('Yardım lazım'));
    await t.pump(const Duration(seconds: 11));
    await t.pumpAndSettle();
    final metin = t.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(metin, contains('Konumum: https://maps.google.com/?q=38.40000,27.10000'));
    expect(find.text('Konum alınamadı; mesaj konumsuz gider.'), findsNothing);
  });

  testWidgets('SMS paneli konumsuz açılırsa konum arka planda yeniden denenir', (t) async {
    var deneme = 0;
    smsKonumuBulucu = () async => ++deneme == 1 ? null : SmsKonumu(lat: 38.45, lng: 27.12, dogruluk: 15, zaman: DateTime(2026, 12, 8, 23, 55));
    sonBilinenKonumBulucu = () async => null;
    await SharedPreferencesAsync().setString('an_afet_1', jsonEncode(kontrolJson()));
    sunucu.agYok = true;
    final app = afetUygulamasi(sunucu);
    await ekraniAc(t, app, const AfetEkrani(circleId: 1));
    await t.pumpAndSettle();

    await t.tap(dugme('İyiyim'));
    await t.pumpAndSettle();
    expect(deneme, greaterThanOrEqualTo(2));
    final metin = t.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(metin, contains('Konumum: https://maps.google.com/?q=38.45000,27.12000'));
    expect(find.text('Konum alınamadı; mesaj konumsuz gider.'), findsNothing);
  });

  testWidgets('toplanma alanı varsa kaynağın atfı afet ekranında da görünür', (t) async {
    sunucu.yanitlar['GET /assembly-areas'] = (_) => {
          'areas': [
            {'id': 9, 'name': 'Kültürpark', 'lat': 38.43, 'lng': 27.15, 'distance_m': 812, 'source': 'izmir', 'license': 'CC BY 4.0', 'attribution': 'Kaynak: İzmir Büyükşehir Belediyesi Açık Veri Portalı (CC BY 4.0)'},
            {'id': 10, 'name': 'Fuar', 'lat': 38.44, 'lng': 27.16, 'distance_m': 990, 'source': 'izmir', 'license': 'CC BY 4.0', 'attribution': 'Kaynak: İzmir Büyükşehir Belediyesi Açık Veri Portalı (CC BY 4.0)'},
          ],
          'coverage': true,
        };
    sunucu.yanitlar['GET /circles/1/disaster'] = (_) => {'disaster': kontrolJson()};
    final app = afetUygulamasi(sunucu, disaster: kontrolJson());
    await ekraniAc(t, app, const AfetEkrani(circleId: 1));
    await t.pumpAndSettle();
    expect(find.text('Kaynak: İzmir Büyükşehir Belediyesi Açık Veri Portalı (CC BY 4.0)'), findsOneWidget);
  });

  testWidgets('toplanma alanı yoksa toplanma atfı da yok', (t) async {
    sunucu.yanitlar['GET /circles/1/disaster'] = (_) => {'disaster': kontrolJson()};
    final app = afetUygulamasi(sunucu, disaster: kontrolJson());
    await ekraniAc(t, app, const AfetEkrani(circleId: 1));
    await t.pumpAndSettle();
    expect(find.textContaining('İzmir Büyükşehir'), findsNothing);
  });

  test('toplanma atıfları: tekilleştirilir, "Kaynak:" öneki gerekirse eklenir, boş atıf atlanır', () {
    const a = ToplanmaAlani(id: 1, name: 'A', lat: 0, lng: 0, attribution: 'Kaynak: İzmir Büyükşehir Belediyesi Açık Veri Portalı (CC BY 4.0)');
    const b = ToplanmaAlani(id: 2, name: 'B', lat: 0, lng: 0, attribution: 'Kaynak: İzmir Büyükşehir Belediyesi Açık Veri Portalı (CC BY 4.0)');
    const c = ToplanmaAlani(id: 3, name: 'C', lat: 0, lng: 0, attribution: 'Örnek Belediyesi (CC BY 4.0)');
    const d = ToplanmaAlani(id: 4, name: 'D', lat: 0, lng: 0);
    expect(toplanmaAtiflari([a, b, c, d]), [
      'Kaynak: İzmir Büyükşehir Belediyesi Açık Veri Portalı (CC BY 4.0)',
      'Kaynak: Örnek Belediyesi (CC BY 4.0)',
    ]);
    expect(toplanmaAtiflari(const []), isEmpty);
  });
}
