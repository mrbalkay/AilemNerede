import 'package:ailemnerede/services/hareket.dart';
import 'package:ailemnerede/services/hareket_takibi.dart';
import 'package:ailemnerede/services/uploader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hareket_algilama/hareket_algilama.dart';

Position konum({double hiz = 0, double dogruluk = 10, DateTime? zaman}) => Position(
      latitude: 41,
      longitude: 29,
      timestamp: zaman ?? DateTime.utc(2026, 12, 8, 9),
      accuracy: dogruluk,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: hiz,
      speedAccuracy: 0,
    );

void main() {
  final t0 = DateTime.utc(2026, 12, 8, 9);
  DateTime sn(int s) => t0.add(Duration(seconds: s));

  group('HareketTakibi', () {
    test('yerel yanıt çözülür; bozuk yanıt yok sayılır', () {
      expect(HareketAlgilama.cozumle({'durum': 'driving', 'zaman': 1765184400000}), (durum: 'driving', zaman: DateTime.fromMillisecondsSinceEpoch(1765184400000, isUtc: true)));
      expect(HareketAlgilama.cozumle(null), isNull);
      expect(HareketAlgilama.cozumle('driving'), isNull);
      expect(HareketAlgilama.cozumle({'durum': 'driving'}), isNull);
    });

    test('park edince zaman aşımı araçtan çıkarır ve ayar değişir', () async {
      final t = HareketTakibi(cihaz: () async => null);
      await t.nokta(konum(hiz: 14, zaman: t0));
      expect(t.ayarDegisti(sn(0)), isTrue);
      expect(t.zamanAsimi(sn(100)), isFalse);
      expect(t.zamanAsimi(sn(200)), isTrue);
      expect(t.durum, Hareket.still);
      expect(t.ayarDegisti(sn(200)), isTrue);
      expect(t.ayar, gonderimAyari(Hareket.still));
    });

    test('araca geçince ayar değişir', () async {
      final t = HareketTakibi(cihaz: () async => null);
      expect(await t.nokta(konum(hiz: 0, zaman: t0)), Hareket.still);
      expect(t.ayarDegisti(sn(0)), isFalse);
      expect(await t.nokta(konum(hiz: 14, zaman: sn(70))), Hareket.driving);
      expect(t.ayarDegisti(sn(70)), isTrue);
      expect(t.ayar, gonderimAyari(Hareket.driving));
    });

    test('60 sn içinde ikinci değişiklik bildirilmez', () async {
      final t = HareketTakibi(cihaz: () async => null);
      await t.nokta(konum(hiz: 14, zaman: t0));
      expect(t.ayarDegisti(sn(0)), isTrue);
      await t.nokta(konum(hiz: 1.0, zaman: sn(10)));
      await t.nokta(konum(hiz: 1.0, zaman: sn(200)));
      expect(t.ayarDegisti(sn(30)), isFalse);
      expect(t.ayarDegisti(sn(200)), isTrue);
      expect(t.ayar, gonderimAyari(Hareket.walking));
    });

    test('cihazın algıladığı durum kullanılır', () async {
      final t = HareketTakibi(cihaz: () async => (durum: 'cycling', zaman: t0));
      expect(await t.nokta(konum(hiz: 4, zaman: t0)), Hareket.cycling);
    });

    test('negatif hız (bilinmiyor) hız sayılmaz', () async {
      final t = HareketTakibi(cihaz: () async => null);
      await t.nokta(konum(hiz: 1.2, zaman: t0));
      expect(await t.nokta(konum(hiz: -1, zaman: sn(10))), Hareket.walking);
    });
  });

  group('LocationUploader', () {
    test('gonderilsinMi: kötü nokta iyi noktadan kısa süre sonra gönderilmez', () {
      expect(LocationUploader.gonderilsinMi(konum(dogruluk: 200, zaman: sn(60)), t0), isFalse);
      expect(LocationUploader.gonderilsinMi(konum(dogruluk: 200, zaman: sn(200)), t0), isTrue);
      expect(LocationUploader.gonderilsinMi(konum(dogruluk: 200, zaman: sn(60)), null), isTrue);
      expect(LocationUploader.gonderilsinMi(konum(dogruluk: 40, zaman: sn(60)), t0), isTrue);
    });

    test('noktada hareket durumu', () {
      expect(LocationUploader.toPoint(konum(), activity: 'driving')['activity'], 'driving');
      expect(LocationUploader.toPoint(konum()).containsKey('activity'), isFalse);
    });
  });
}
