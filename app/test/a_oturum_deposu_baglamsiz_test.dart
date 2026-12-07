// Bağlama (binding) kurulmadan: eklenti çağrısı MissingPluginException dışında bir hatayla
// (başlatma sırası) başarısız olur. Bu "öğe yok" sayılmamalı; aksi halde arka plan isolate'i
// oturumu kapanmış sanıp kuyruğu siler.
import 'package:ailemnerede/state/session_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(SessionStore.testIcinSifirla);

  test('beklenmeyen okuma hatası SessionStoreUnavailable olur, null değil', () async {
    await expectLater(SessionStore.token(), throwsA(isA<SessionStoreUnavailable>()));
    await expectLater(SessionStore.freshToken(), throwsA(isA<SessionStoreUnavailable>()));
    await expectLater(SessionStore.userId(), throwsA(isA<SessionStoreUnavailable>()));
  });
}
