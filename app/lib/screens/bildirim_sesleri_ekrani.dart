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

  static bool get _android => defaultTargetPlatform == TargetPlatform.android;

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
            aciklama: _android
                ? tx('Biri yardım istediğinde. Telefon sessizdeyken de duyulsun diye alarm ses düzeyinde çalar.',
                    'When someone asks for help. Plays at alarm volume so it is heard even when the phone is on silent.')
                : tx('Biri yardım istediğinde. Odak ve Uyku modunda da gelir; telefon sessizdeyse ses çıkmaz.',
                    'When someone asks for help. Comes through Focus and Sleep; no sound if the phone is on silent.')),
      ];

  Future<void> _dinle(BuildContext context, String kanal) async {
    final sonuc = await LocalNotifications.ornekCal(kanal);
    if (sonuc == OrnekSonuc.calindi || !context.mounted) return;
    final mesaj = sonuc == OrnekSonuc.kanalKapali
        ? tx('Bu bildirim türü telefonun ayarlarında kapalı. Duymak için Bildirimler bölümünden aç.',
            'This kind of alert is turned off in your phone settings. Turn it on under Notifications to hear it.')
        : tx('Bildirim izni kapalı. Sesleri duymak için telefonun ayarlarından aç.',
            'Notifications are turned off. Turn them on in your phone settings to hear the sounds.');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(mesaj),
      action: SnackBarAction(label: tx('Ayarlar', 'Settings'), onPressed: openAppSettings),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tx('Bildirim sesleri', 'Notification sounds'))),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            [
              tx('Her bildirim türünün kendine özgü bir sesi var: telefona bakmadan ne olduğunu anlarsın. Dinlemek için dokun.',
                  'Each kind of alert has its own sound, so you know what happened without looking. Tap to listen.'),
              if (!_android) tx('Sesleri duymak için telefon sessizde olmamalı.', 'To hear the sounds, your phone must not be on silent.'),
            ].join(' '),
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
          subtitle: Text(_android
              ? tx('Uygulama ayarları açılır. Bildirimler bölümünde her türü ayrı ayrı açıp kapatabilir, sesini değiştirebilirsin.',
                  'Opens the app settings. Under Notifications you can turn each kind on or off and change its sound.')
              : tx('Uygulama ayarları açılır. Bildirimler bölümünden sesleri ve kilit ekranında görünmeyi yönetirsin.',
                  'Opens the app settings. Under Notifications you can manage sounds and lock screen alerts.')),
          trailing: const Icon(Icons.open_in_new_rounded),
          onTap: openAppSettings,
        ),
      ]),
    );
  }
}
