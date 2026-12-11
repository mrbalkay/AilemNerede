import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'l10n/dil.dart';
import 'services/deprem_dudugu.dart';
import 'services/kaza_yonlendirme.dart';
import 'services/notifications.dart';
import 'services/ota_guncelleme.dart';
import 'services/push.dart';
import 'services/yasam_dongusu.dart';
import 'state/app_state.dart';
import 'map/harita_turu.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) {
    FlutterForegroundTask.initCommunicationPort();
    // Android: kaza algılama konum paylaşımının ön plan hizmetinde çalışır; durumu buradan gelir
    FlutterForegroundTask.addTaskDataCallback(KazaYonlendirme.gorevVerisi);
  }
  await Dil.yukle();
  await initializeDateFormatting('tr');
  await initializeDateFormatting('en');
  await LocalNotifications.init();
  await PushService.initFirebase();
  // Afet bildirimine dokununca ilgili çemberin afet ekranı açılır
  await PushService.dokunmalariDinle();
  await HaritaTuruSecimi.yukle();

  final state = AppState()..yasamDongusunuIzle();
  // Uzaktan küçük güncelleme: yalnızca giriş yapmış ve "Küçük güncellemeleri otomatik al" rızasını
  // (ota_abroad, yurt dışı aktarım) vermiş kişi için, sonra öne gelişte sessizce denetlenir; açılışı
  // hiç bekletmez. Rıza yoksa, geri alınınca ya da çıkışta Shorebird'e sorulmaz, bar kalkar.
  final ota = OtaGuncelleme()..izle();
  state.addListener(() => ota.rizaDurumu(state.otaSorulabilir));
  runApp(ChangeNotifierProvider.value(value: state, child: AilemNeredeApp(ota: ota)));
  // iOS: deprem düdüğü sesi açılıştan sonra boşta üretilir; düğmeye ilk basışta beklenmesin
  Timer(const Duration(seconds: 20), () => unawaited(DepremDudugu.onceHazirla()));
  await state.bootstrap();
}

/// iOS başsız motor kanalı (AppDelegate): arayüz motoru gelince bu motor kapatılmadan önce
/// "arkaPlanKapat" çağrılır; konum akışı ve zamanlayıcılar durdurulur.
const arkaPlanKanali = MethodChannel('ailemnerede/arkaplan');

/// iOS konum olayıyla (önemli konum değişikliği) uygulamayı arka planda yeniden başlattığında
/// sahne bağlanmazsa AppDelegate bu giriş noktasını başsız bir motorda çalıştırır.
/// Arayüz yok (runApp yok): izin sorulmaz, pencere açılmaz; yalnızca oturum açılır, konum paylaşımı
/// ve (push yoksa) seyrek olay yoklaması sürer.
@pragma('vm:entry-point')
Future<void> arkaPlanMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  YasamDongusu.arkaPlanMotoru = true;
  await Dil.yukle();
  await LocalNotifications.init();
  await PushService.initFirebase();

  final state = AppState(arkaPlan: true);
  arkaPlanKanali.setMethodCallHandler((call) async {
    // Sürmekte olan istekler motorla birlikte biter; durum nesnesi bu yüzden dispose edilmez
    if (call.method == 'arkaPlanKapat') await state.arkaPlanKapat();
    return null;
  });
  await state.bootstrap();
}
