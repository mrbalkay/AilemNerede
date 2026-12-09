import 'package:material_ui/material_ui.dart';

import '../l10n/dil.dart';
import '../widgets/ota_bildirimi.dart';

/// Uygulamanın gösterdiği rıza metninin sürümü. Sunucu (AuthController::TRIP_CONSENT_VERSION)
/// hızı yalnızca bu sürüme verilmiş rızayla gösterir; metin değişirse ikisi birlikte yükseltilir.
const yolculukRizaSurumu = '2026-12-v4';

/// Yolculuk rızası isteği: kararla birlikte gösterilen metnin sürümü gider
Map<String, Object> yolculukRizasi(bool verildi) => {'trip_summary': verildi, 'trip_summary_version': yolculukRizaSurumu};

/// Anlık hız ve yolculuk özeti rızasını soran pencere. Rızası olmayan ya da eski metne (anlık hız
/// eklenmeden önceki) "evet" demiş hesaplara ana ekranda bir kez gösterilir. Seçim yapılmadan kapanmaz: true (Paylaş) ya da false (Paylaşma) döner.
Future<bool?> yolculukRizasiSor(BuildContext context) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    // Rıza sorulurken "Minik bir güncelleme var" barı çıkmaz
    builder: (context) => KesintisizAlan(child: PopScope(
      canPop: false,
      child: AlertDialog(
        icon: const Icon(Icons.directions_car_rounded),
        title: Text(tx('Hız ve yolculuk özetleri', 'Speed and trip summaries')),
        content: Text(tx(
          'Araçtayken anlık hızın ve gidiş yönün çemberindekilere görünsün mü? Bir yere vardığında da '
              '"12,4 km yolu 18 dakikada tamamladı" gibi bir özet gider: mesafe, süre ve en yüksek hız. '
              'Bunlar yalnızca konum paylaşımını açık tuttuğun çemberlere gider.\n\n'
              'Paylaşmazsan hızın ve yolculuk özetin paylaşılmaz; "Araçta" durumun yine görünür. '
              'Kararını Ben > Hesap ayarları\'ndan istediğin an değiştirebilirsin.',
          'Should the people in your circle see your live speed and heading while you are in a vehicle? When you arrive somewhere, '
              'a summary such as "completed 12.4 km in 18 minutes" is also sent: distance, duration and top speed. '
              'These only go to circles where you keep location sharing on.\n\n'
              'If you choose not to share, your speed and trip summaries are not shared; your "Driving" status is still visible. '
              'You can change your decision at any time in Me > Account settings.',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tx('Paylaşma', 'Don\'t share'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tx('Paylaş', 'Share'))),
        ],
      ),
    )),
  );
}
