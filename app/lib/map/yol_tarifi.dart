import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme.dart';
import '../l10n/dil.dart';

/// Yol tarifi için açılabilecek harita uygulaması
class YolTarifi {
  const YolTarifi(this.ad, this.adres, this.simge);

  final String ad;
  final Uri adres;
  final IconData simge;
}

/// Yol tarifi seçenekleri: Google Haritalar her zaman (yüklü değilse tarayıcıda açılır),
/// Apple Haritalar yalnızca iOS'ta, Yandex Navigasyon yüklüyse.
List<YolTarifi> yolTarifleri(double lat, double lng, {required bool ios, required bool yandexVar}) => [
      YolTarifi(tx('Google Haritalar', 'Google Maps'), Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng'), Icons.map_rounded),
      if (ios) YolTarifi(tx('Apple Haritalar', 'Apple Maps'), Uri.parse('https://maps.apple.com/?daddr=$lat,$lng'), Icons.map_outlined),
      if (yandexVar) YolTarifi(tx('Yandex Navigasyon', 'Yandex Navigator'), Uri.parse('yandexnavi://build_route_on_map?lat_to=$lat&lon_to=$lng'), Icons.navigation_rounded),
    ];

/// Tek seçenek varsa doğrudan açar, birden fazlaysa alt sayfada seçtirir.
Future<void> yolTarifiAc(BuildContext context, double lat, double lng) async {
  final mobil = !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
  var yandex = false;
  if (mobil) {
    try {
      yandex = await canLaunchUrl(Uri.parse('yandexnavi://'));
    } catch (_) {}
  }
  final secenekler = yolTarifleri(lat, lng, ios: !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS, yandexVar: yandex);
  if (!context.mounted) return;
  final secilen = secenekler.length == 1
      ? secenekler.single
      : await showModalBottomSheet<YolTarifi>(
          context: context,
          builder: (context) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                child: Align(alignment: Alignment.centerLeft, child: Text(tx('Yol tarifi', 'Directions'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Renk.deniz))),
              ),
              for (final s in secenekler)
                ListTile(leading: Icon(s.simge), title: Text(s.ad), onTap: () => Navigator.of(context).pop(s)),
            ]),
          ),
        );
  if (secilen != null) await launchUrl(secilen.adres, mode: LaunchMode.externalApplication);
}
