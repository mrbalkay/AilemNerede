import 'dart:convert';

import 'package:ailemnerede/config.dart';
import 'package:ailemnerede/map/harita_stili.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _stil() => {
      'version': 8,
      'layers': [
        {'id': 'label_city', 'type': 'symbol', 'layout': {'text-field': ['coalesce', ['get', 'name_en'], ['get', 'name']], 'text-size': 14}},
        {'id': 'water_name', 'type': 'symbol', 'layout': {'text-field': ['case', ['has', 'name:nonlatin'], ['get', 'name:latin'], ['get', 'name']]}},
        {'id': 'highway-shield', 'type': 'symbol', 'layout': {'text-field': ['to-string', ['get', 'ref']]}},
        {'id': 'poi', 'type': 'symbol', 'layout': {'icon-image': 'x'}},
        {'id': 'building-3d', 'type': 'fill-extrusion', 'paint': {'fill-extrusion-color': 'hsl(35,8%,85%)', 'fill-extrusion-opacity': 0.8}},
      ],
    };

void main() {
  test('ad gösteren etiketler Türkçe adı, yoksa yerel adı yazar; diğer ayarlar korunur', () {
    final s = stiliUyarla(_stil());
    final l = (s['layers'] as List).cast<Map<String, dynamic>>();
    expect(l[0]['layout']['text-field'], ['coalesce', ['get', 'name:tr'], ['get', 'name']]);
    expect(l[0]['layout']['text-size'], 14);
    expect(l[1]['layout']['text-field'], ['coalesce', ['get', 'name:tr'], ['get', 'name']]);
  });

  test('yol numarası ve yazısız katmanlar değişmez', () {
    final l = (stiliUyarla(_stil())['layers'] as List).cast<Map<String, dynamic>>();
    expect(l[2]['layout']['text-field'], ['to-string', ['get', 'ref']]);
    expect(l[3]['layout'], {'icon-image': 'x'});
  });

  test('3B binalar uygulamanın açık tonunda ve daha belirgin', () {
    final b = (stiliUyarla(_stil())['layers'] as List).cast<Map<String, dynamic>>().last;
    expect(b['paint']['fill-extrusion-color'], '#E4EAE8');
    expect(b['paint']['fill-extrusion-opacity'], 0.92);
  });

  group('Esri uydu', () {
    Map<String, dynamic> arkaPlanli() => {
          'version': 8,
          'sources': {'openmaptiles': {'type': 'vector'}},
          'layers': [
            {'id': 'background', 'type': 'background'},
            {'id': 'water', 'type': 'fill', 'source': 'openmaptiles', 'source-layer': 'water'},
          ],
        };

    test('esri anahtarıyla uydu kaynağı arka planın üstüne gizli eklenir', () {
      final s = stiliUyarla(arkaPlanli(), esriAnahtar: 'ANAHTAR');
      final kaynak = (s['sources'] as Map)['esri-uydu'] as Map;
      expect(kaynak['type'], 'raster');
      expect(kaynak['tileSize'], 256);
      expect((kaynak['tiles'] as List).single, contains('World_Imagery/MapServer/tile/{z}/{y}/{x}?token=ANAHTAR'));
      final l = (s['layers'] as List).cast<Map<String, dynamic>>();
      expect(l.map((k) => k['id']), ['background', 'esri-uydu', 'water']);
      expect(l[1]['type'], 'raster');
      expect(l[1]['layout'], {'visibility': 'none'});
    });

    test('anahtarsız uydu eklenmez', () {
      final s = stiliUyarla(arkaPlanli());
      expect((s['sources'] as Map).containsKey('esri-uydu'), isFalse);
      expect((s['layers'] as List).length, 2);
    });
  });

  group('yukle', () {
    tearDown(HaritaStili.sifirla);

    test('indirilen stil uyarlanır ve oturum boyunca bir kez indirilir', () async {
      var n = 0;
      HaritaStili.istemci = () => MockClient((_) async {
        n++;
        return http.Response(jsonEncode(_stil()), 200);
      });
      final s = await HaritaStili.yukle();
      await HaritaStili.yukle();
      expect(n, 1);
      expect(s, contains('name:tr'));
    });

    test('indirilemezse adres döner; sonraki harita yeniden dener', () async {
      var n = 0;
      HaritaStili.istemci = () => MockClient((_) async {
        n++;
        return http.Response('', 503);
      });
      expect(await HaritaStili.yukle(), AppConfig.mapStyleUrl);
      expect(await HaritaStili.yukle(), AppConfig.mapStyleUrl);
      expect(n, 2);
    });
  });
}
