import 'package:material_ui/material_ui.dart';

/// Uygulamanın gösterdiği rıza metninin sürümü. Sunucu (AuthController::TRIP_CONSENT_VERSION)
/// hızı yalnızca bu sürüme verilmiş rızayla gösterir; metin değişirse ikisi birlikte yükseltilir.
const yolculukRizaSurumu = '2026-12-v3';

/// Yolculuk rızası isteği: kararla birlikte gösterilen metnin sürümü gider
Map<String, Object> yolculukRizasi(bool verildi) => {'trip_summary': verildi, 'trip_summary_version': yolculukRizaSurumu};

/// Anlık hız ve yolculuk özeti rızasını soran pencere. Rızası olmayan ya da eski metne (anlık hız
/// eklenmeden önceki) "evet" demiş hesaplara ana ekranda bir kez gösterilir. Seçim yapılmadan kapanmaz: true (Paylaş) ya da false (Paylaşma) döner.
Future<bool?> yolculukRizasiSor(BuildContext context) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => PopScope(
      canPop: false,
      child: AlertDialog(
        icon: const Icon(Icons.directions_car_rounded),
        title: const Text('Hız ve yolculuk özetleri'),
        content: const Text(
          'Araçtayken anlık hızın ve gidiş yönün çemberindekilere görünsün mü? Bir yere vardığında da '
          '"12,4 km yolu 18 dakikada tamamladı" gibi bir özet gider: mesafe, süre ve en yüksek hız. '
          'Bunlar yalnızca konum paylaşımını açık tuttuğun çemberlere gider.\n\n'
          'Paylaşmazsan hızın ve yolculuk özetin paylaşılmaz; "Araçta" durumun yine görünür. '
          'Kararını Ben sekmesinden istediğin an değiştirebilirsin.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Paylaşma')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Paylaş')),
        ],
      ),
    ),
  );
}
