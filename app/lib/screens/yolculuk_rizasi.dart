import 'package:material_ui/material_ui.dart';

import '../l10n/dil.dart';

/// Yolculuk özeti rızasını soran pencere. Bu özellik gelmeden önce açılmış hesaplara ana ekranda bir
/// kez gösterilir. Seçim yapılmadan kapanmaz: true (Paylaş) ya da false (Paylaşma) döner.
Future<bool?> yolculukRizasiSor(BuildContext context) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => PopScope(
      canPop: false,
      child: AlertDialog(
        icon: const Icon(Icons.directions_car_rounded),
        title: Text(tx('Yolculuk özetleri', 'Trip summaries')),
        content: Text(tx(
          'Araçla bir yere vardığında çemberindekilere "12,4 km yolu 18 dakikada tamamladı" gibi bir özet gidebilir: '
              'mesafe, süre ve en yüksek hız. Özet yalnızca konum paylaşımını açık tuttuğun çemberlere gider, '
              'harita konumu içermez.\n\n'
              'Paylaşmak istemezsen yolculukların algılanmaz. Kararını Ben sekmesinden istediğin an değiştirebilirsin.',
          'When you arrive somewhere by vehicle, the people in your circle can get a summary such as "completed 12.4 km in 18 minutes": '
              'distance, duration and top speed. The summary only goes to circles where you keep location sharing on, '
              'and it does not include a map location.\n\n'
              'If you choose not to share, your trips are not detected. You can change your decision at any time from the Me tab.',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tx('Paylaşma', 'Don\'t share'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tx('Paylaş', 'Share'))),
        ],
      ),
    ),
  );
}
