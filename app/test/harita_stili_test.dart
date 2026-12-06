import 'package:ailemnerede/map/harita_stili.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
