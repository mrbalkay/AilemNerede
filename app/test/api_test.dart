import 'package:ailemnerede/api/api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
