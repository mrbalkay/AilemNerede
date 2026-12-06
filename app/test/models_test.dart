import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/widgets/common.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('initialOf', () {
    test('Türkçe büyük harf kuralı', () {
      expect(initialOf('irem'), 'İ');
      expect(initialOf('ılgın'), 'I');
      expect(initialOf('  zeynep'), 'Z');
      expect(initialOf(''), '?');
    });
  });

  group('FeedEvent', () {
    test('varış olayı metni', () {
      final e = FeedEvent.fromJson({
        'id': 1,
        'circle_id': 2,
        'type': 'arrive',
        'actor_id': 3,
        'ref_id': 4,
        'title': null,
        'body': '',
        'data': {'name': 'Ali', 'place_name': 'Okul'},
        'created_at': '2026-12-05T08:00:00Z',
      });
      expect(e.display, 'Ali vardı: Okul');
      expect(e.createdAt, isNotNull);
    });

    test('başlıklı olay metni', () {
      final e = FeedEvent.fromJson({
        'id': 1,
        'circle_id': 2,
        'type': 'sos',
        'title': 'Acil durum',
        'body': 'Ayşe yardım istiyor',
        'data': [],
        'created_at': '2026-12-05T08:00:00Z',
      });
      expect(e.display, 'Acil durum · Ayşe yardım istiyor');
    });

    test('sürüş özeti: ad ve özet tek cümle', () {
      final e = FeedEvent.fromJson({
        'id': 1,
        'circle_id': 2,
        'type': 'trip_completed',
        'title': '🚗 Murat',
        'body': '9,0 km yolu 10 dakikada tamamladı. En yüksek hız 90 km/sa.',
        'data': {'name': 'Murat', 'distance_m': 9000},
        'created_at': '2026-12-05T08:00:00Z',
      });
      expect(e.display, 'Murat 9,0 km yolu 10 dakikada tamamladı. En yüksek hız 90 km/sa.');
    });
  });

  group('timeAgo', () {
    test('göreli zaman', () {
      final now = DateTime.now();
      expect(timeAgo(null), 'bilinmiyor');
      expect(timeAgo(now), 'şimdi');
      expect(timeAgo(now.subtract(const Duration(minutes: 5))), '5 dk önce');
      expect(timeAgo(now.subtract(const Duration(hours: 3))), '3 sa önce');
      expect(timeAgo(now.subtract(const Duration(days: 1, hours: 2))), 'dün');
      expect(isStale(now.subtract(const Duration(hours: 2))), isTrue);
    });
  });
}
