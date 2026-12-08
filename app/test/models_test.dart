import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/services/hareket.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:ailemnerede/widgets/common.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('hesap alanları', () {
    test('User fotoğraf ve bildirim alanlarını okur', () {
      final u = User.fromJson({'id': 1, 'name': 'Ayşe', 'email': 'a@b.c', 'photo_version': 1700000000123, 'notify_battery_low': false, 'notify_trips': true});
      expect(u.photoVersion, 1700000000123);
      expect(u.notifyBatteryLow, isFalse);
      expect(u.notifyTrips, isTrue);
    });

    test('eksik bildirim alanları açık sayılır', () {
      final u = User.fromJson({'id': 1, 'name': 'Ayşe'});
      expect(u.photoVersion, isNull);
      expect(u.notifyBatteryLow, isTrue);
      expect(u.notifyTrips, isTrue);
    });

    test('Member photo_version okur ve konumla korur', () {
      final m = Member.fromJson({'id': 2, 'name': 'Can', 'photo_version': 42});
      expect(m.photoVersion, 42);
      expect(m.konumla(null).photoVersion, 42);
      expect(Member.fromJson({'id': 2, 'name': 'Can'}).photoVersion, isNull);
    });
  });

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

  group('hareket durumu', () {
    final simdi = DateTime.utc(2026, 12, 8, 12);
    String iso(Duration once) => simdi.subtract(once).toIso8601String();
    Member uye({String? activity, double? speed, Duration once = const Duration(seconds: 20), Map<String, dynamic>? place, bool paylasim = true, bool ben = false, bool konum = true}) =>
        Member.fromJson({
          'id': 5,
          'name': 'Ayşe',
          'is_me': ben,
          'sharing_enabled': paylasim,
          if (konum)
            'location': {'lat': 41, 'lng': 29, 'speed': speed, 'heading': 90, 'activity': activity, 'recorded_at': iso(once)},
          'place': ?place,
        });

    test('konum alanları ayrıştırılır', () {
      final m = uye(activity: 'driving', speed: 17.2, place: {'id': 1, 'name': 'Okul', 'icon': 'school', 'since': '2026-12-08T05:10:00Z'});
      expect(m.location!.activity, Hareket.driving);
      expect(m.location!.heading, 90);
      expect(m.place!.since!.isAtSameMomentAs(DateTime.utc(2026, 12, 8, 5, 10)), isTrue);
      expect(uye(activity: 'ucuyor').location!.activity, isNull);
    });

    test('durum satırı metinleri', () {
      expect(memberStatus(uye(paylasim: false), simdi: simdi), 'Konum paylaşımı kapalı');
      expect(memberStatus(uye(konum: false), simdi: simdi), 'Henüz konum yok');
      expect(memberStatus(uye(activity: 'driving', once: const Duration(minutes: 25)), simdi: simdi), '25 dk önce görüldü');
      expect(memberStatus(uye(activity: 'driving', speed: 17.3), simdi: simdi), 'Araçta · 62 km/sa');
      expect(memberStatus(uye(activity: 'driving', speed: 2), simdi: simdi), 'Araçta · şimdi');
      expect(memberStatus(uye(activity: 'driving'), simdi: simdi), 'Araçta · şimdi');
      expect(memberStatus(uye(activity: 'walking', once: const Duration(minutes: 3)), simdi: simdi), 'Yürüyor · 3 dk önce');
      expect(memberStatus(uye(activity: 'running'), simdi: simdi), 'Koşuyor · şimdi');
      expect(memberStatus(uye(activity: 'cycling'), simdi: simdi), 'Bisiklette · şimdi');
      final okul = {'id': 1, 'name': 'Okul', 'icon': 'school', 'since': DateTime(2026, 12, 8, 8, 10).toUtc().toIso8601String()};
      expect(memberStatus(uye(activity: 'still', place: okul), simdi: simdi), "Okul · 08:10'dan beri");
      expect(memberStatus(uye(activity: 'still', place: {'id': 1, 'name': 'Okul', 'icon': 'school'}, once: const Duration(minutes: 4)), simdi: simdi), 'Okul · 4 dk önce');
      expect(memberStatus(uye(activity: 'driving', speed: 17.3, place: okul), simdi: simdi), 'Araçta · 62 km/sa', reason: 'hareket yerden önce gelir');
      expect(memberStatus(uye(activity: 'still', once: const Duration(minutes: 2)), simdi: simdi), 'Güncellendi: 2 dk önce');
      expect(memberStatus(uye(speed: 3), simdi: simdi), 'Hareket halinde · şimdi', reason: 'eski sunucu/uygulama: durum yok');
    });

    test("saat eki: 'dan/'den/'tan/'ten", () {
      expect(saatBeri(DateTime(2026, 1, 1, 8, 10)), "08:10'dan beri");
      expect(saatBeri(DateTime(2026, 1, 1, 15, 20)), "15:20'den beri");
      expect(saatBeri(DateTime(2026, 1, 1, 14, 45)), "14:45'ten beri");
      expect(saatBeri(DateTime(2026, 1, 1, 9, 0)), "09:00'dan beri");
      expect(saatBeri(DateTime(2026, 1, 1, 12, 0)), "12:00'den beri");
      expect(saatBeri(DateTime(2026, 1, 1, 13, 40)), "13:40'tan beri");
      expect(saatBeri(DateTime(2026, 1, 1, 0, 0)), "00:00'dan beri");
      expect(saatBeri(DateTime(2026, 1, 1, 7, 33)), "07:33'ten beri");
      expect(saatBeri(DateTime(2026, 1, 1, 7, 36)), "07:36'dan beri");
    });

    test('yoklama aralığı: biri hareket ediyorsa 5 sn', () {
      expect(yoklamaAraligi([uye(activity: 'still')], simdi: simdi), const Duration(seconds: 15));
      expect(yoklamaAraligi([uye(activity: 'walking')], simdi: simdi), const Duration(seconds: 5));
      expect(yoklamaAraligi([uye(activity: 'driving', once: const Duration(minutes: 20))], simdi: simdi), const Duration(seconds: 15));
      expect(yoklamaAraligi([uye(activity: 'driving', ben: true)], simdi: simdi), const Duration(seconds: 15), reason: 'kendi hareketim için sık yoklamaya gerek yok');
      expect(yoklamaAraligi([], simdi: simdi), const Duration(seconds: 15));
    });
  });
}

