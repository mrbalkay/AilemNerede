import 'dart:io';
import 'dart:typed_data';

import 'package:ailemnerede/api/api.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('Api.bytes', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('resim baytlarını döndürür', () async {
      final api = Api(client: MockClient((r) async {
        expect(r.url.path, endsWith('/users/7/photo'));
        return http.Response.bytes([1, 2, 3], 200, headers: {'content-type': 'image/jpeg'});
      }));
      expect(await api.bytes('/users/7/photo?v=1'), Uint8List.fromList([1, 2, 3]));
    });

    test('404 null döner', () async {
      final api = Api(client: MockClient((_) async => http.Response('{"error":{"code":"not_found","message":"Yok"}}', 404)));
      expect(await api.bytes('/users/7/photo'), isNull);
    });

    test('diğer hatalar ApiException', () async {
      final api = Api(client: MockClient((_) async => http.Response('{"error":{"code":"server_error","message":"x"}}', 500)));
      expect(api.bytes('/users/7/photo'), throwsA(isA<ApiException>()));
    });
  });

  group('bağlantı hatası nedeni', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('TLS hatasında ileti teknik nedeni söyler', () async {
      final api = Api(client: MockClient((_) async => throw const HandshakeException('CERTIFICATE_VERIFY_FAILED: unable to get local issuer certificate')));
      final e = await api.get('/health').then<ApiException?>((_) => null, onError: (Object e) => e as ApiException);
      expect(e!.isNetwork, isTrue);
      expect(e.code, 'network');
      expect(e.message, startsWith('Sunucuya ulaşılamadı.'));
      expect(e.message, contains('HandshakeException'));
      expect(e.message, contains('CERTIFICATE_VERIFY_FAILED'));
    });

    test('ad çözümleme hatasında ileti nedeni söyler', () async {
      final api = Api(client: MockClient((_) async => throw const SocketException('Failed host lookup: ailemnerede.balkay.net')));
      final e = await api.get('/health').then<ApiException?>((_) => null, onError: (Object e) => e as ApiException);
      expect(e!.message, contains('SocketException'));
      expect(e.message, contains('Failed host lookup'));
    });
  });

  group('ApiException oturum sonu', () {
    test('401 oturumu bitirir', () {
      final e = ApiException(401, 'unauthorized', 'Oturum doldu');
      expect(e.isUnauthorized, isTrue);
      expect(e.isSuspended, isFalse);
    });

    test('askıya alınan hesap (403 account_suspended) oturumu bitirir', () {
      final e = ApiException(403, 'account_suspended', 'Hesabın askıya alındı.');
      expect(e.isUnauthorized, isTrue);
      expect(e.isSuspended, isTrue);
    });

    test('diğer 403 hataları oturumu bitirmez', () {
      final e = ApiException(403, 'forbidden', 'Yetkin yok');
      expect(e.isUnauthorized, isFalse);
      expect(e.isSuspended, isFalse);
    });
  });
}
