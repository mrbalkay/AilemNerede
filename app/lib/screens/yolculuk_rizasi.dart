import 'package:material_ui/material_ui.dart';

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
        title: const Text('Yolculuk özetleri'),
        content: const Text(
          'Araçla bir yere vardığında çemberindekilere "12,4 km yolu 18 dakikada tamamladı" gibi bir özet gidebilir: '
          'mesafe, süre ve en yüksek hız. Özet yalnızca konum paylaşımını açık tuttuğun çemberlere gider, '
          'harita konumu içermez.\n\n'
          'Paylaşmak istemezsen yolculukların algılanmaz. Kararını Ben sekmesinden istediğin an değiştirebilirsin.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Paylaşma')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Paylaş')),
        ],
      ),
    ),
  );
}
