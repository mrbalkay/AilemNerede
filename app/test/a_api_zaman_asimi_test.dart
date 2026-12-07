import 'dart:async';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/state/session_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'a_sahteler.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SahteAnahtarlik kc;

  setUp(() async {
    await ortakKurulum();
    SessionStore.testIcinSifirla();
    kc = SahteAnahtarlik({'an_token': 'T'})..kur();
  });

  testWidgets('başlıklar gelip gövde takılırsa 20 sn sonra zaman aşımı (ApiException 0)', (tester) async {
    final api = Api(
      client: MockClient.streaming((req, body) async => http.StreamedResponse(StreamController<List<int>>().stream, 200)),
    );
    Object? hata;
    unawaited(api.post('/locations', {'points': []}).then((_) {}, onError: (Object e) => hata = e));
    await tester.pump(const Duration(seconds: 19));
    expect(hata, isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(hata, isA<ApiException>().having((e) => e.status, 'status', 0).having((e) => e.code, 'code', 'timeout'));
  });

  test('429 Retry-After başlığı ApiException.retryAfter olarak gelir', () async {
    final api = Api(client: MockClient((r) async => http.Response('{}', 429, headers: {'retry-after': '120'})));
    await expectLater(
      api.post('/locations', {}),
      throwsA(isA<ApiException>().having((e) => e.retryAfter, 'retryAfter', const Duration(seconds: 120))),
    );
  });

  test('anahtarlık okunamazsa jetonsuz istek atılmaz, oturum kapatılmaz (ağ hatası gibi)', () async {
    var istek = 0;
    var oturumDustu = false;
    final api = Api(client: MockClient((r) async {
      istek++;
      return http.Response('{}', 401);
    }))
      ..onUnauthorized = (_) => oturumDustu = true;
    kc.kilitli = true;
    await expectLater(api.get('/me'), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'isNetwork', isTrue)));
    expect(istek, 0);
    expect(oturumDustu, isFalse);
  });
}
