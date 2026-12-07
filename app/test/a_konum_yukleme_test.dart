import 'dart:async';
import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/services/uploader.dart';
import 'package:ailemnerede/state/session_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'a_sahteler.dart';

/// Sunucu: gelen her POST /locations isteğinin nokta listesini kaydeder
class SahteSunucu {
  final List<List<Map<String, dynamic>>> istekler = [];
  int durum = 200;
  Map<String, String> basliklar = const {};

  /// true: başlıkları gönderir, gövde hiç bitmez (ölü bağlantı)
  bool govdeTakilsin = false;

  int get sayi => istekler.length;
  List<String> zamanlar(int i) => [for (final p in istekler[i]) p['recorded_at'] as String];

  MockClient istemci() => MockClient.streaming((req, body) async {
        final govde = jsonDecode(utf8.decode(await body.toBytes())) as Map<String, dynamic>;
        istekler.add((govde['points'] as List).cast<Map<String, dynamic>>());
        if (govdeTakilsin) return http.StreamedResponse(StreamController<List<int>>().stream, 200);
        final yanit = durum == 200 ? '{"accepted":1}' : '{"error":{"code":"e","message":"m"}}';
        return http.StreamedResponse(Stream.value(utf8.encode(yanit)), durum, headers: basliklar);
      });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SahteAnahtarlik kc;
  late SahteSunucu sunucu;
  final t0 = DateTime.utc(2026, 12, 7, 10);

  setUp(() async {
    await ortakKurulum();
    SessionStore.testIcinSifirla();
    kc = SahteAnahtarlik({'an_token': 'T', 'an_user_id': '2'})..kur();
    sunucu = SahteSunucu();
    LocationUploader.testIcinSifirla(api: Api(client: sunucu.istemci()));
  });
  tearDown(() => LocationUploader.testIcinSifirla());

  group('iPhone kilitliyken (anahtarlık okunamaz)', () {
    test('önbellek boşken (kilitliyken yeniden başlatma): noktalar SİLİNMEZ, kilit açılınca hepsi gider', () async {
      var oturumDustu = false;
      LocationUploader.onSessionLost = () => oturumDustu = true;
      kc.kilitli = true;
      await LocationUploader.add(konum(t0), force: true);
      await LocationUploader.add(konum(t0.add(const Duration(seconds: 20))), force: true);
      expect(sunucu.sayi, 0);
      expect(await LocationUploader.pendingCount(), 2, reason: 'noktalar sırada beklemeli');
      expect(oturumDustu, isFalse, reason: 'okuma hatası çıkış değildir');

      kc.kilitli = false; // kullanıcı telefonu açtı
      expect(await LocationUploader.flush(), isTrue);
      expect(sunucu.sayi, 1);
      expect(sunucu.istekler.single, hasLength(2), reason: 'kilitliyken biriken iki nokta da gönderildi');
      expect(await LocationUploader.pendingCount(), 0);
    });

    test('ana isolate önbellekteki jetonu kullanır: kilitliyken de gönderir', () async {
      expect(await SessionStore.token(), 'T'); // açılışta (kilit açık) okundu
      kc.kilitli = true;
      final once = kc.okumalar;
      await LocationUploader.add(konum(t0), force: true);
      expect(sunucu.sayi, 1);
      expect(kc.okumalar, once, reason: 'her gönderimde anahtarlık okunmamalı');
      expect(await LocationUploader.pendingCount(), 0);
    });

    test('Android servis isolate\'i (jeton her seferinde okunur): okuma hatası sırayı silmez', () async {
      LocationUploader.jetonuHerSeferOku = true;
      var oturumDustu = false;
      LocationUploader.onSessionLost = () => oturumDustu = true;
      expect(await SessionStore.token(), 'T');
      kc.kilitli = true;
      await LocationUploader.add(konum(t0), force: true);
      expect(sunucu.sayi, 0);
      expect(await LocationUploader.pendingCount(), 1);
      expect(oturumDustu, isFalse);
      kc.kilitli = false;
      expect(await LocationUploader.flush(), isTrue);
      expect(sunucu.sayi, 1);
    });
  });

  test('jeton gerçekten yoksa (çıkış yapılmış) sıra silinir ve onSessionLost çağrılır', () async {
    LocationUploader.jetonuHerSeferOku = true;
    var oturumDustu = false;
    LocationUploader.onSessionLost = () => oturumDustu = true;
    kc.depo.clear();
    await LocationUploader.add(konum(t0), force: true);
    expect(sunucu.sayi, 0);
    expect(await LocationUploader.pendingCount(), 0);
    expect(oturumDustu, isTrue);
  });

  test('401: sıra silinir ve onSessionLost çağrılır', () async {
    var oturumDustu = false;
    LocationUploader.onSessionLost = () => oturumDustu = true;
    sunucu.durum = 401;
    await LocationUploader.add(konum(t0), force: true);
    expect(sunucu.sayi, 1);
    expect(await LocationUploader.pendingCount(), 0);
    expect(oturumDustu, isTrue);
  });

  testWidgets('aralık sonunda bekleyen son noktalar ~15 sn içinde gönderilir (10 dk nabız beklenmez)', (tester) async {
    LocationUploader.saat = () => tester.binding.clock.now();
    await LocationUploader.add(konum(t0));
    expect(sunucu.sayi, 1);
    await tester.pump(const Duration(seconds: 2));
    await LocationUploader.add(konum(t0.add(const Duration(seconds: 2))));
    await tester.pump(const Duration(seconds: 2));
    await LocationUploader.add(konum(t0.add(const Duration(seconds: 4)))); // kişi vardı ve durdu
    expect(sunucu.sayi, 1, reason: '15 sn aralığı dolmadı');
    await tester.pump(const Duration(seconds: 10)); // 14. sn
    expect(sunucu.sayi, 1);
    expect(await LocationUploader.pendingCount(), 2);
    await tester.pump(const Duration(seconds: 2)); // 16. sn
    expect(sunucu.sayi, 2, reason: 'aralık sonunda kendiliğinden gönderildi');
    expect(sunucu.zamanlar(1), hasLength(2));
    expect(await LocationUploader.pendingCount(), 0);
    LocationUploader.testIcinSifirla();
  });

  testWidgets('gövde takılırsa istek 20 sn sonra biter, kilit (_busy) bırakılır, sonra yeniden denenir', (tester) async {
    LocationUploader.saat = () => tester.binding.clock.now();
    sunucu.govdeTakilsin = true;
    bool? sonuc;
    unawaited(LocationUploader.add(konum(t0), force: true).then((_) => sonuc = true));
    await tester.pump(const Duration(seconds: 19));
    expect(sonuc, isNull, reason: 'henüz zaman aşımı yok');
    await tester.pump(const Duration(seconds: 2));
    expect(sonuc, isTrue, reason: 'toplam süre sınırı gövdeyi de kapsar');
    expect(await LocationUploader.pendingCount(), 1, reason: 'zaman aşımında nokta korunur');

    sunucu.govdeTakilsin = false;
    // Kilit bırakıldı: zorunlu gönderim hemen çalışır (takılı kalsaydı false dönerdi)
    expect(await LocationUploader.flush(), isTrue);
    expect(sunucu.sayi, 2);
    expect(await LocationUploader.pendingCount(), 0);
    LocationUploader.testIcinSifirla();
  });

  testWidgets('ağ hatasından sonra kendiliğinden yeniden dener (her GPS noktasında değil)', (tester) async {
    LocationUploader.saat = () => tester.binding.clock.now();
    sunucu.durum = 503;
    await LocationUploader.add(konum(t0));
    expect(sunucu.sayi, 1);
    for (var i = 1; i <= 7; i++) {
      await tester.pump(const Duration(seconds: 2));
      await LocationUploader.add(konum(t0.add(Duration(seconds: 2 * i))));
    }
    expect(sunucu.sayi, 1, reason: 'bekleme sürerken yeni noktalar istek atmaz');
    sunucu.durum = 200;
    await tester.pump(const Duration(seconds: 2)); // 16. sn: 15 sn'lik bekleme bitti
    expect(sunucu.sayi, 2, reason: 'bekleme sonunda kendiliğinden yeniden denendi');
    expect(sunucu.istekler[1], hasLength(8));
    expect(await LocationUploader.pendingCount(), 0);
    LocationUploader.testIcinSifirla();
  });

  testWidgets('5xx üst üste: bekleme iki katına çıkar; zorunlu gönderim (nabız) beklemeyi aşar', (tester) async {
    LocationUploader.saat = () => tester.binding.clock.now();
    sunucu.durum = 500;
    await LocationUploader.add(konum(t0)); // 1. istek → 15 sn
    await tester.pump(const Duration(seconds: 16));
    expect(sunucu.sayi, 2); // 15. sn'de 2. istek → 30 sn bekleme (45. sn)
    await tester.pump(const Duration(seconds: 28)); // 44. sn
    expect(sunucu.sayi, 2);
    await tester.pump(const Duration(seconds: 2));
    expect(sunucu.sayi, 3); // 46. sn; sıradaki bekleme 60 sn
    await LocationUploader.add(konum(t0.add(const Duration(minutes: 1))), force: true);
    expect(sunucu.sayi, 4, reason: 'nabız/uygulama açılışı ağ beklemesini beklemez');
    LocationUploader.testIcinSifirla();
  });

  testWidgets('429: 1 dk beklenir, zorunlu gönderim de beklemeyi aşmaz', (tester) async {
    LocationUploader.saat = () => tester.binding.clock.now();
    sunucu.durum = 429;
    await LocationUploader.add(konum(t0), force: true);
    expect(sunucu.sayi, 1);
    for (var i = 1; i <= 10; i++) {
      await tester.pump(const Duration(seconds: 3));
      await LocationUploader.add(konum(t0.add(Duration(seconds: 3 * i))));
    }
    await LocationUploader.add(konum(t0.add(const Duration(seconds: 31))), force: true);
    expect(await LocationUploader.flush(), isFalse);
    expect(sunucu.sayi, 1, reason: '10 nokta + zorunlu gönderim: hiçbiri istek atmadı');
    sunucu.durum = 200;
    await tester.pump(const Duration(seconds: 30)); // 61. sn
    expect(sunucu.sayi, 2);
    expect(await LocationUploader.pendingCount(), 0);
    LocationUploader.testIcinSifirla();
  });

  testWidgets('429 + Retry-After: sunucunun verdiği süre kadar beklenir', (tester) async {
    LocationUploader.saat = () => tester.binding.clock.now();
    sunucu
      ..durum = 429
      ..basliklar = {'retry-after': '20'};
    await LocationUploader.add(konum(t0), force: true);
    sunucu.durum = 200;
    await tester.pump(const Duration(seconds: 19));
    expect(sunucu.sayi, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(sunucu.sayi, 2);
    LocationUploader.testIcinSifirla();
  });

  test('yeniNoktaMi: zaten sıraya eklenmiş (eski) konum yeni sayılmaz', () async {
    expect(LocationUploader.yeniNoktaMi(konum(t0)), isTrue);
    await LocationUploader.add(konum(t0), force: true);
    expect(LocationUploader.yeniNoktaMi(konum(t0)), isFalse);
    expect(LocationUploader.yeniNoktaMi(konum(t0.subtract(const Duration(minutes: 5)))), isFalse);
    expect(LocationUploader.yeniNoktaMi(konum(t0.add(const Duration(seconds: 1)))), isTrue);
  });
}
