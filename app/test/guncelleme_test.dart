import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/services/guncelleme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Api _api(Object? govde, {int durum = 200}) =>
    Api(client: MockClient((_) async => http.Response(jsonEncode(govde), durum, headers: {'content-type': 'application/json'})));

void main() {
  // Bağlama kurulu: anahtarlık eklentisi yok (MissingPluginException) → jeton yok; kurulu değilse
  // okuma hatası "anahtarlık okunamadı" sayılır ve istek gönderilmez.
  TestWidgetsFlutterBinding.ensureInitialized();

  group('sürüm ayıklama ve karşılaştırma', () {
    test('derleme numaralı sürümden x.y.z ayıklanır', () {
      expect(surumAyikla('1.0.0 (35)'), [1, 0, 0]);
      expect(surumAyikla('2.13'), [2, 13, 0]);
      expect(surumAyikla('geliştirme'), isNull);
    });

    test('daha yeni sürüm tanınır', () {
      expect(surumDahaYeni('1.0.1', '1.0.0 (35)'), isTrue);
      expect(surumDahaYeni('1.10.0', '1.9.9'), isTrue);
      expect(surumDahaYeni('2.0', '1.9.9'), isTrue);
    });

    test('aynı ya da eski sürüm güncelleme sayılmaz', () {
      expect(surumDahaYeni('1.0.0', '1.0.0 (35)'), isFalse);
      expect(surumDahaYeni('0.9.9', '1.0.0'), isFalse);
    });

    test('okunamayan sürüm güncelleme sayılmaz', () {
      expect(surumDahaYeni('', '1.0.0'), isFalse);
      expect(surumDahaYeni('1.0.1', 'geliştirme'), isFalse);
    });
  });

  group('Guncelleme.denetle', () {
    test('mağazadaki sürüm yeniyse bilgi döner', () async {
      final g = await Guncelleme.denetle(_api({'latest': '1.1.0', 'url': 'https://apps.apple.com/app/id1'}), platform: 'ios', kurulu: '1.0.0 (35)');
      expect(g?.surum, '1.1.0');
      expect(g?.adres, 'https://apps.apple.com/app/id1');
    });

    test('sürüm aynıysa bilgi dönmez', () async {
      expect(await Guncelleme.denetle(_api({'latest': '1.0.0', 'url': 'https://x'}), platform: 'ios', kurulu: '1.0.0 (35)'), isNull);
    });

    test('mağaza adresi yoksa bar gösterilmez', () async {
      expect(await Guncelleme.denetle(_api({'latest': '1.1.0', 'url': null}), platform: 'ios', kurulu: '1.0.0'), isNull);
    });

    test('sunucu hatası ya da eski sunucu (404) sessizce geçilir', () async {
      expect(await Guncelleme.denetle(_api({'error': {'code': 'not_found', 'message': 'yok'}}, durum: 404), platform: 'ios', kurulu: '1.0.0'), isNull);
      final kopuk = Api(client: MockClient((_) async => throw Exception('ağ yok')));
      expect(await Guncelleme.denetle(kopuk, platform: 'ios', kurulu: '1.0.0'), isNull);
    });
  });
}
