import 'dart:ui';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/l10n/dil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => Dil.testIcin('tr'));

  test('tx varsayılan olarak Türkçe, dil en olunca İngilizce döner', () {
    expect(Dil.kod, 'tr');
    expect(tx('Kaydet', 'Save'), 'Kaydet');
    Dil.testIcin('en');
    expect(Dil.ingilizce, isTrue);
    expect(tx('Kaydet', 'Save'), 'Save');
  });

  test('telefon dili: Türkçe tr, diğer bütün diller en', () {
    expect(Dil.sistemDili(const Locale('tr')), 'tr');
    expect(Dil.sistemDili(const Locale('de')), 'en');
  });

  test('her istek geçerli dili Accept-Language ile gönderir', () async {
    final diller = <String?>[];
    final api = Api(
      client: MockClient((r) async {
        diller.add(r.headers['Accept-Language']);
        return http.Response('{}', 200);
      }),
    );
    await api.get('/me');
    Dil.testIcin('en');
    await api.post('/sos', {'lat': 1});
    expect(diller, ['tr', 'en']);
  });

  test('ağ hatası mesajı geçerli dilde', () async {
    final api = Api(client: MockClient((_) async => throw Exception('yok')));
    Dil.testIcin('en');
    await expectLater(
      api.get('/me'),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('Check your internet connection'))),
    );
  });
}
