import 'dart:convert';

import 'package:ailemnerede/map/aile_haritasi.dart';
import 'package:ailemnerede/map/harita_turu.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

String _stil({bool uydu = true}) => jsonEncode({
      'version': 8,
      'sources': {
        'openmaptiles': {'type': 'vector'},
        if (uydu) 'esri-uydu': {'type': 'raster'},
      },
      'layers': [
        {'id': 'background', 'type': 'background'},
        if (uydu) {'id': 'esri-uydu', 'type': 'raster', 'source': 'esri-uydu', 'layout': {'visibility': 'none'}},
        {'id': 'water', 'type': 'fill', 'source': 'openmaptiles', 'source-layer': 'water'},
        {'id': 'road_motorway', 'type': 'line', 'source': 'openmaptiles', 'source-layer': 'transportation'},
        {'id': 'boundary_2', 'type': 'line', 'source': 'openmaptiles', 'source-layer': 'boundary'},
        {'id': 'waterway', 'type': 'line', 'source': 'openmaptiles', 'source-layer': 'waterway'},
        {'id': 'building-3d', 'type': 'fill-extrusion', 'source': 'openmaptiles', 'source-layer': 'building'},
        {'id': 'label_city', 'type': 'symbol', 'source': 'openmaptiles', 'source-layer': 'place'},
      ],
    });

void main() {
  group('görünürlükler', () {
    test('harita türünde uydu gizli', () {
      final g = turGorunurlukleri(_stil(), HaritaTuru.harita);
      expect(g['esri-uydu'], isFalse);
      expect(g.entries.where((e) => e.key != 'esri-uydu').every((e) => e.value), isTrue);
      expect(g.length, 8);
    });

    test('uydu türünde yalnız uydu görünür', () {
      final g = turGorunurlukleri(_stil(), HaritaTuru.uydu);
      expect(g.entries.where((e) => e.value).map((e) => e.key), ['esri-uydu']);
    });

    test('hibritte yazılar ve yollar uydunun üstünde kalır, binalar gizli', () {
      final g = turGorunurlukleri(_stil(), HaritaTuru.hibrit);
      expect(g.entries.where((e) => e.value).map((e) => e.key).toSet(), {'esri-uydu', 'road_motorway', 'boundary_2', 'label_city'});
      expect(g['building-3d'], isFalse);
      expect(g['background'], isFalse);
    });

    test('stil adresiyse uydu yok', () {
      expect(uyduVar('https://tiles.openfreemap.org/styles/liberty'), isFalse);
      expect(turGorunurlukleri('https://tiles.openfreemap.org/styles/liberty', HaritaTuru.uydu), isEmpty);
      expect(uyduVar(_stil(uydu: false)), isFalse);
      expect(uyduVar(_stil()), isTrue);
      expect(uyduVar('{bozuk'), isFalse);
    });
  });

  group('seçim', () {
    setUp(() {
      SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
      HaritaTuruSecimi.sifirla();
      UyduDenetimi.sifirla();
    });
    tearDown(() {
      HaritaTuruSecimi.sifirla();
      UyduDenetimi.sifirla();
    });

    test('kayıtlı tür anahtar varsa geri yüklenir', () async {
      HaritaTuruSecimi.anahtar = 'K';
      UyduDenetimi.istemci = () => MockClient((_) async => http.Response('', 200, headers: {'content-type': 'image/jpeg'}));
      expect(await HaritaTuruSecimi.sec(HaritaTuru.hibrit), isTrue);
      HaritaTuruSecimi.secili.value = HaritaTuru.harita;
      await HaritaTuruSecimi.yukle();
      expect(HaritaTuruSecimi.secili.value, HaritaTuru.hibrit);
    });

    test('anahtar yoksa kayıtlı uydu haritaya düşer', () async {
      HaritaTuruSecimi.anahtar = 'K';
      UyduDenetimi.istemci = () => MockClient((_) async => http.Response('', 200, headers: {'content-type': 'image/jpeg'}));
      await HaritaTuruSecimi.sec(HaritaTuru.uydu);
      HaritaTuruSecimi.anahtar = '';
      await HaritaTuruSecimi.yukle();
      expect(HaritaTuruSecimi.secili.value, HaritaTuru.harita);
    });

    test('kare alınamazsa uydu seçilmez; sonuç oturumda bir kez denetlenir', () async {
      HaritaTuruSecimi.anahtar = 'K';
      var n = 0;
      UyduDenetimi.istemci = () => MockClient((r) async {
        n++;
        expect(r.url.toString(), contains('/tile/0/0/0?token=K'));
        return http.Response('{"error":{"code":498}}', 403, headers: {'content-type': 'application/json'});
      });
      expect(await HaritaTuruSecimi.sec(HaritaTuru.uydu), isFalse);
      expect(await HaritaTuruSecimi.sec(HaritaTuru.hibrit), isFalse);
      expect(HaritaTuruSecimi.secili.value, HaritaTuru.harita);
      expect(n, 1);
      expect(await HaritaTuruSecimi.sec(HaritaTuru.harita), isTrue);
    });
  });

  group('kayıtlı türün denetimi', () {
    setUp(() {
      SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
      HaritaTuruSecimi.sifirla();
      UyduDenetimi.sifirla();
      HaritaTuruSecimi.anahtar = 'K';
    });
    tearDown(() {
      HaritaTuruSecimi.sifirla();
      UyduDenetimi.sifirla();
    });

    test('kayıtlı uydu, kareler alınamıyorsa haritaya döner', () async {
      HaritaTuruSecimi.secili.value = HaritaTuru.uydu;
      // Kota dolu ya da anahtar geçersiz: Esri 200 ve JSON döndürür
      UyduDenetimi.istemci = () => MockClient((_) async => http.Response('{"error":{"code":498}}', 200, headers: {'content-type': 'application/json'}));
      expect(await HaritaTuruSecimi.dogrula(), isTrue);
      expect(HaritaTuruSecimi.secili.value, HaritaTuru.harita);
    });

    test('kayıtlı uydu kullanılabiliyorsa kalır', () async {
      HaritaTuruSecimi.secili.value = HaritaTuru.hibrit;
      UyduDenetimi.istemci = () => MockClient((_) async => http.Response('', 200, headers: {'content-type': 'image/jpeg'}));
      expect(await HaritaTuruSecimi.dogrula(), isFalse);
      expect(HaritaTuruSecimi.secili.value, HaritaTuru.hibrit);
    });

    test('kayıtlı uydu ya da hibrit düz (3B kapalı) açılır', () {
      expect(ucbAcilir(HaritaTuru.harita), isTrue);
      expect(ucbAcilir(HaritaTuru.uydu), isFalse);
      expect(ucbAcilir(HaritaTuru.hibrit), isFalse);
    });

    test('normal haritada denetim yapılmaz', () async {
      var n = 0;
      UyduDenetimi.istemci = () => MockClient((_) async {
        n++;
        return http.Response('', 403);
      });
      expect(await HaritaTuruSecimi.dogrula(), isFalse);
      expect(n, 0);
    });
  });

  group('atıf', () {
    Future<void> ac(WidgetTester t, HaritaTuru tur) async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.bottomLeft, child: HaritaAtfi(tur: tur)))));
    }

    testWidgets('açılışta OSM atfı 5 sn görünür, sonra ⓘ içine katlanır', (t) async {
      await ac(t, HaritaTuru.harita);
      expect(find.text('© OpenStreetMap katkıcıları'), findsOneWidget);
      expect(find.textContaining('OpenFreeMap'), findsNothing);
      await t.pump(const Duration(seconds: 4));
      expect(find.text('© OpenStreetMap katkıcıları'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(find.text('© OpenStreetMap katkıcıları'), findsNothing);
    });

    testWidgets('normal haritada yazı yok, ⓘ kaynakları gösterir', (t) async {
      await ac(t, HaritaTuru.harita);
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      expect(find.textContaining('OpenFreeMap'), findsNothing);
      expect(find.text('Powered by Esri'), findsNothing);
      await t.tap(find.byTooltip('Harita kaynakları'));
      await t.pumpAndSettle();
      expect(find.textContaining('OpenStreetMap katkıcıları'), findsOneWidget);
      expect(find.textContaining('Esri, Maxar'), findsNothing);
      expect(find.text('OpenStreetMap telif bilgisi'), findsOneWidget);
    });

    testWidgets('uyduda Esri yazısı sürekli görünür, kaynaklarda Esri var', (t) async {
      await ac(t, HaritaTuru.uydu);
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      expect(find.text('Powered by Esri'), findsOneWidget);
      await t.tap(find.byTooltip('Harita kaynakları'));
      await t.pumpAndSettle();
      expect(find.textContaining('Esri, Maxar, Earthstar Geographics'), findsOneWidget);
    });
  });
}
