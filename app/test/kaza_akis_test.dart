// Çember üyelerinin kaza bildiriminde kazanın yerini görmesi: akıştaki crash_detected olayının
// konumu (paylaşım kapalı olsa da sunucu ekler) yol tarifiyle açılır.
import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/screens/feed_tab.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

FeedEvent _olay(String tur, Map<String, dynamic> veri, {int id = 1}) => FeedEvent.fromJson({
      'id': id,
      'circle_id': 5,
      'type': tur,
      'actor_id': 9,
      'ref_id': 3,
      'title': '🚑 Ayşe kaza geçirmiş olabilir',
      'body': '',
      'data': veri,
      'created_at': '2026-12-09T10:00:00Z',
    });

void main() {
  test('kaza yeri: yalnızca crash_detected ve konumu olan olayda', () {
    expect(kazaYeri(_olay('crash_detected', {'name': 'Ayşe', 'lat': 41.01, 'lng': 29.02})), (lat: 41.01, lng: 29.02));
    expect(kazaYeri(_olay('crash_detected', {'name': 'Ayşe', 'lat': null, 'lng': null})), isNull);
    expect(kazaYeri(_olay('crash_detected', {'name': 'Ayşe', 'lat': '41.01', 'lng': '29.02'})), (lat: 41.01, lng: 29.02));
    expect(kazaYeri(_olay('sos', {'lat': 41.0, 'lng': 29.0})), isNull);
  });

  testWidgets('akışta kaza olayının yerine yol tarifi açılabilir', (t) async {
    await initializeDateFormatting('tr');
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final app = AppState(
      istemci: Api(client: MockClient((r) async {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'events': [
              {
                'id': 2,
                'circle_id': 5,
                'type': 'crash_detected',
                'actor_id': 9,
                'title': '🚑 Ayşe kaza geçirmiş olabilir',
                'body': '',
                'data': {'name': 'Ayşe', 'lat': 41.01, 'lng': 29.02},
                'created_at': '2026-12-09T10:00:00Z',
              },
              {
                'id': 1,
                'circle_id': 5,
                'type': 'arrive',
                'actor_id': 9,
                'data': {'name': 'Ayşe', 'place_name': 'Ev'},
                'created_at': '2026-12-09T09:00:00Z',
              },
            ],
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      })),
    )..selectedCircleId = 5;
    await t.runAsync(() async {
      await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: app, child: const MaterialApp(home: FeedTab())));
      await t.pump();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump();
    expect(find.text('🚑 Ayşe kaza geçirmiş olabilir'), findsOneWidget);
    expect(find.byTooltip('Kaza yerine yol tarifi'), findsOneWidget);
    expect(find.textContaining('Kaza yeri'), findsOneWidget);
  });
}
