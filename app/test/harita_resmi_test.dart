import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/map/aile_haritasi.dart';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

bool _png(List<int> b) => b.length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47;

void main() {
  testWidgets('üye ve yer simgeleri 3x PNG olarak çizilir', (tester) async {
    await tester.runAsync(() async {
      final m = Member.fromJson({'id': 1, 'name': 'İrem', 'avatar_color': '#C2410C', 'sos_id': 4,
        'location': {'lat': 41, 'lng': 29, 'recorded_at': DateTime.now().toUtc().toIso8601String()}});
      final uye = await HaritaResmi.uye(m);
      final yer = await HaritaResmi.yer('school');
      expect(_png(uye), isTrue);
      expect(_png(yer), isTrue);
      // PNG genişliği bayt 16-19: 56 mantıksal piksel × 3
      expect((uye[16] << 24) | (uye[17] << 16) | (uye[18] << 8) | uye[19], 168);
    });
  });

  testWidgets('fotoğraflı üye işareti fotoğrafla çizilir', (tester) async {
    await tester.runAsync(() async {
      final kayit = ui.PictureRecorder();
      Canvas(kayit).drawRect(const Rect.fromLTWH(0, 0, 64, 64), Paint()..color = const Color(0xFF00FF00));
      final foto = await kayit.endRecording().toImage(64, 64);
      final m = Member.fromJson({'id': 1, 'name': 'İrem', 'avatar_color': '#C2410C', 'photo_version': 5,
        'location': {'lat': 41, 'lng': 29, 'recorded_at': DateTime.now().toUtc().toIso8601String()}});
      final fotolu = await HaritaResmi.uye(m, foto: foto);
      final fotosuz = await HaritaResmi.uye(m);
      expect(_png(fotolu), isTrue);
      expect(fotolu, isNot(fotosuz));
      // Merkez piksel yeşil (fotoğraf), baş harfli turuncu değil
      final resim = await (await ui.instantiateImageCodec(fotolu)).getNextFrame();
      final veri = (await resim.image.toByteData())!;
      final i = ((27 * 3) * resim.image.width + (20 * 3)) * 4;
      expect(veri.getUint8(i + 1), greaterThan(200), reason: 'yeşil kanal');
      expect(veri.getUint8(i), lessThan(60), reason: 'kırmızı kanal');
    });
  });
}
