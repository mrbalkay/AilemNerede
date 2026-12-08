import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../l10n/dil.dart';
import '../services/notifications.dart';
import '../theme.dart';

/// Bildirim türlerinin özgün seslerini dinletir; sesleri ve önceliği değiştirmek için telefonun
/// bildirim ayarlarına götürür.
class BildirimSesleriEkrani extends StatelessWidget {
  const BildirimSesleriEkrani({super.key});

  static List<({String kanal, IconData ikon, Color renk, String ad, String aciklama})> get _sesler => [
        (kanal: 'varis', ikon: Icons.where_to_vote_rounded, renk: Renk.turkuaz, ad: tx('Varış', 'Arrival'),
            aciklama: tx('Biri okula, eve ya da kayıtlı bir yere vardığında', 'When someone arrives at school, home or a saved place')),
        (kanal: 'ayrilis', ikon: Icons.directions_walk_rounded, renk: Renk.deniz, ad: tx('Ayrılış', 'Departure'),
            aciklama: tx('Biri kayıtlı bir yerden ayrıldığında', 'When someone leaves a saved place')),
        (kanal: 'surus', ikon: Icons.directions_car_rounded, renk: Renk.deniz, ad: tx('Yolculuk tamamlandı', 'Trip completed'),
            aciklama: tx('Araç yolculuğu bittiğinde', 'When a drive ends')),
        (kanal: 'uyari', ikon: Icons.notifications_rounded, renk: Renk.gri, ad: tx('Diğer çember bildirimleri', 'Other circle alerts'),
            aciklama: tx('Düşük pil, çembere katılma, paylaşımı durdurma', 'Low battery, joining the circle, pausing sharing')),
        (kanal: 'acil', ikon: Icons.sos_rounded, renk: Renk.sos, ad: 'SOS',
            aciklama: tx('Biri yardım istediğinde. Sessizdeyken de duyulsun diye alarm ses düzeyinde çalar.',
                'When someone asks for help. Plays at alarm volume so it is heard even on silent.')),
      ];

  Future<void> _dinle(BuildContext context, String kanal) async {
    final calindi = await LocalNotifications.ornekCal(kanal);
    if (calindi || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(tx('Bildirim izni kapalı. Sesleri duymak için telefonun ayarlarından aç.',
          'Notifications are turned off. Turn them on in your phone settings to hear the sounds.')),
      action: SnackBarAction(label: tx('Ayarlar', 'Settings'), onPressed: openAppSettings),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final android = defaultTargetPlatform == TargetPlatform.android;
    return Scaffold(
      appBar: AppBar(title: Text(tx('Bildirim sesleri', 'Notification sounds'))),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            tx('Her bildirim türünün kendine özgü bir sesi var: telefona bakmadan ne olduğunu anlarsın. Dinlemek için dokun.',
                'Each kind of alert has its own sound, so you know what happened without looking. Tap to listen.'),
            style: const TextStyle(color: Renk.gri),
          ),
        ),
        for (final s in _sesler)
          ListTile(
            leading: CircleAvatar(backgroundColor: s.renk.withValues(alpha: 0.12), child: Icon(s.ikon, color: s.renk)),
            title: Text(s.ad, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(s.aciklama),
            trailing: IconButton(
              icon: const Icon(Icons.play_circle_fill_rounded, size: 34, color: Renk.turkuaz),
              tooltip: '${tx('Dinle', 'Play')}: ${s.ad}',
              onPressed: () => _dinle(context, s.kanal),
            ),
            onTap: () => _dinle(context, s.kanal),
          ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.tune_rounded),
          title: Text(tx('Telefonun bildirim ayarları', 'Phone notification settings')),
          subtitle: Text(android
              ? tx('Her türü ayrı ayrı açıp kapatabilir, sesini ve önceliğini değiştirebilirsin.',
                  'Turn each kind on or off and change its sound and priority separately.')
              : tx('Bildirimleri, sesleri ve kilit ekranında görünmeyi buradan yönetirsin.',
                  'Manage notifications, sounds and how they appear on the lock screen.')),
          trailing: const Icon(Icons.open_in_new_rounded),
          onTap: openAppSettings,
        ),
      ]),
    );
  }
}
