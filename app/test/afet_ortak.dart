// Afet modu testleri için ortak kurulum (test dosyası değil: adı _test ile bitmez).
import 'dart:async';
import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/map/aile_haritasi.dart';
import 'package:ailemnerede/services/sms_yedek.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'a_sahteler.dart';

/// Sahte sunucu: yol → yanıt gövdesi (ya da hazır http.Response, ya da bunlardan birinin Future'ı). [agYok] ise her istek ağ hatasıyla düşer.
class SahteSunucu {
  final istekler = <http.Request>[];
  final yanitlar = <String, Object? Function(http.Request r)>{};
  bool agYok = false;

  Api api() => Api(
        client: MockClient((r) async {
          istekler.add(r);
          if (agYok) throw const SocketExceptionBenzeri();
          final yol = r.url.path.replaceFirst(RegExp(r'^.*/api/v1'), '');
          final anahtar = '${r.method} $yol';
          final f = yanitlar[anahtar];
          if (f == null) return http.Response('{"error":{"code":"not_found","message":"Yok"}}', 404);
          var yanit = f(r);
          // Yanıtı bekletmek için Future verilebilir (ör. istek sürerken ekranı denetlemek)
          if (yanit is Future) yanit = await yanit;
          // Hata yanıtı denemek için doğrudan http.Response verilebilir
          if (yanit is http.Response) return yanit;
          return http.Response(jsonEncode(yanit), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }),
      );

  Iterable<http.Request> yol(String method, String yol) => istekler.where((r) => r.method == method && r.url.path.endsWith(yol));
}

class SocketExceptionBenzeri implements Exception {
  const SocketExceptionBenzeri();

  @override
  String toString() => 'SocketException: Failed host lookup';
}

/// Testlerin üye listesi: Ayşe (ben, konum var), Can (konum var), Elif (paylaşım kapalı)
List<Map<String, dynamic>> uyelerJson() => [
      {'id': 1, 'name': 'Ayşe', 'is_me': true, 'sharing_enabled': true, 'location': {'lat': 38.42, 'lng': 27.14, 'accuracy': 12, 'recorded_at': '2026-12-08T20:58:00Z'}},
      {'id': 2, 'name': 'Can', 'is_me': false, 'sharing_enabled': true, 'location': {'lat': 38.43, 'lng': 27.15, 'recorded_at': '2026-12-08T20:50:00Z'}},
      {'id': 3, 'name': 'Elif', 'is_me': false, 'sharing_enabled': false},
    ];

/// Deprem kaynaklı kontrol; [ben] kendi durumum (pending | safe | help)
Map<String, dynamic> kontrolJson({String ben = 'pending', bool deneme = false, String trigger = 'earthquake'}) => {
      'id': 12,
      'trigger': trigger,
      'is_test': deneme,
      'created_at': '2026-12-08T21:00:05Z',
      'ended_at': null,
      'started_by': trigger == 'manual' ? 2 : null,
      'earthquake': trigger == 'manual'
          ? null
          : {
              'id': 3,
              'source': 'afad',
              'event_id': '736590',
              'magnitude': 5.2,
              'mag_type': 'ML',
              'location': 'Sındırgı (Balıkesir)',
              'lat': 39.2,
              'lng': 28.1,
              'depth_km': 9.6,
              'occurred_at': '2026-12-08T20:59:41Z',
              'radius_km': 80,
              'attribution': 'AFAD Deprem Dairesi Başkanlığı',
            },
      'members': [
        {'user_id': 1, 'asked': true, 'status': ben, 'note': null, 'responded_at': ben == 'pending' ? null : '2026-12-08T21:02:00Z', 'distance_km': 34.2},
        {'user_id': 2, 'asked': true, 'status': 'safe', 'note': 'Evdeyim', 'responded_at': '2026-12-08T21:01:00Z', 'distance_km': 35.0},
        {'user_id': 3, 'asked': false, 'status': 'pending', 'note': null, 'responded_at': null, 'distance_km': null},
      ],
      'counts': {'asked': 2, 'safe': ben == 'safe' ? 2 : 1, 'help': ben == 'help' ? 1 : 0, 'pending': ben == 'pending' ? 1 : 0},
    };

/// Kurulum: bellek içi tercihler, anahtarlık, harita stili hiç yüklenmez (yerel harita yok), sahte konum
Future<void> afetKurulum() async {
  await ortakKurulum();
  FlutterSecureStorage.setMockInitialValues({});
  Dil.testIcin('tr');
  final bekle = Completer<String>();
  haritaStiliYukleyici = () => bekle.future;
  smsKonumuBulucu = () async => SmsKonumu(lat: 38.42, lng: 27.14, dogruluk: 12, zaman: DateTime(2026, 12, 8, 23, 59));
  sonBilinenKonumBulucu = () async => null;
}

void afetTemizle() {
  haritaStiliYukleyici = varsayilanStilYukleyici;
  smsKonumuBulucu = gpsKonumu;
  sonBilinenKonumBulucu = sonBilinenKonum;
}

/// Seçili çember 1, ayrıntısı [disaster] ile
AppState afetUygulamasi(SahteSunucu s, {bool bayrak = true, Map<String, dynamic>? disaster}) {
  final app = AppState(istemci: s.api())
    ..user = User(id: 1, name: 'Ayşe', email: 'a@b.c', avatarColor: '#0E7C7B', ageGroup: 'adult')
    ..features = {if (bayrak) 'afet_modu': true}
    ..circles = [CircleSummary(id: 1, name: 'Ailem', role: 'admin', sharingEnabled: true)]
    ..selectedCircleId = 1;
  app.detail = CircleDetail.fromJson({
    'circle': {'id': 1, 'name': 'Ailem', 'my_role': 'admin'},
    'members': uyelerJson(),
    'disaster': disaster,
  });
  return app;
}

/// Ekranı uzun bir yüzeyde açar (liste öğelerinin hepsi kurulsun)
Future<void> ekraniAc(WidgetTester t, AppState app, Widget ekran) async {
  t.view.physicalSize = const Size(900, 4200);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: app, child: MaterialApp(home: ekran)));
}
