import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/map/aile_haritasi.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
