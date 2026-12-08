import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'services/notifications.dart';
import 'services/push.dart';
import 'state/app_state.dart';
import 'map/harita_turu.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) FlutterForegroundTask.initCommunicationPort();
  await initializeDateFormatting('tr');
  await LocalNotifications.init();
  await PushService.initFirebase();
  await HaritaTuruSecimi.yukle();

  final state = AppState();
  runApp(ChangeNotifierProvider.value(value: state, child: const AilemNeredeApp()));
  await state.bootstrap();
}
