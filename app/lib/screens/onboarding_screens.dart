import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hareket_algilama/hareket_algilama.dart';
import 'package:provider/provider.dart';

import '../services/location_service.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Çember oluştur veya davet koduyla katıl
class CircleSetupScreen extends StatefulWidget {
  const CircleSetupScreen({super.key, this.standalone = false});

  /// Ana ekrandan "yeni çember" için açıldıysa true (geri tuşu görünür)
  final bool standalone;

  @override
  State<CircleSetupScreen> createState() => _CircleSetupScreenState();
}

class _CircleSetupScreenState extends State<CircleSetupScreen> {
  final _name = TextEditingController(text: 'Ailem');
  late final _code = TextEditingController(text: context.read<AppState>().pendingJoinCode ?? '');

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.standalone ? 'Çember ekle' : 'Merhaba ${app.user?.name ?? ''}'),
        automaticallyImplyLeading: widget.standalone,
        actions: [
          if (!widget.standalone) TextButton(onPressed: app.logout, child: const Text('Çıkış')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text('Davet kodun var mı?', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Renk.deniz)),
          const SizedBox(height: 6),
          const Text('Aile üyen sana 6 karakterlik bir kod gönderdiyse buraya yaz.', style: TextStyle(color: Renk.gri)),
          const SizedBox(height: 14),
          TextField(
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            maxLength: 7,
            style: const TextStyle(fontSize: 26, letterSpacing: 6, fontWeight: FontWeight.w800),
            decoration: const InputDecoration(hintText: 'K7M2QP', counterText: ''),
          ),
          const SizedBox(height: 12),
          BusyButton(
            label: 'Çembere katıl',
            onPressed: () async {
              await app.joinCircle(_code.text.trim());
              if (context.mounted && widget.standalone) Navigator.of(context).pop();
            },
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Row(children: [Expanded(child: Divider()), Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('ya da')), Expanded(child: Divider())]),
          ),
          const Text('Yeni bir çember kur', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Renk.deniz)),
          const SizedBox(height: 6),
          const Text('Çemberi kurduktan sonra ailene davet kodunu gönderirsin.', style: TextStyle(color: Renk.gri)),
          const SizedBox(height: 14),
          TextField(controller: _name, maxLength: 60, decoration: const InputDecoration(labelText: 'Çember adı', counterText: '')),
          const SizedBox(height: 12),
          BusyButton(
            outlined: true,
            label: 'Çemberi kur',
            onPressed: () async {
              await app.createCircle(_name.text.trim().isEmpty ? 'Ailem' : _name.text.trim());
              if (context.mounted && widget.standalone) Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
  }
}

/// Konum izni öncesi açık bilgilendirme (Google Play "prominent disclosure" ve App Store kuralı).
/// Sistem izin penceresinden ÖNCE gösterilir; kullanıcı "Şimdi değil" diyebilir.
class PermissionIntroScreen extends StatelessWidget {
  const PermissionIntroScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
          children: [
            const Icon(Icons.share_location_rounded, size: 56, color: Renk.turkuaz),
            const SizedBox(height: 16),
            const Text('Konumunu çemberinle paylaş', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: Renk.deniz, height: 1.1)),
            const SizedBox(height: 16),
            const Text(
              'Ailem Nerede?, uygulama kapalıyken veya kullanılmıyorken bile konum verilerini toplar. '
              'Bu veriler; çemberindekilerin seni haritada görebilmesi, okula veya eve vardığında ve ayrıldığında '
              'bildirim alabilmesi ve günlük konum geçmişinin oluşturulması için kullanılır.',
              style: TextStyle(fontSize: 16.5, height: 1.5),
            ),
            const SizedBox(height: 20),
            const _Bullet(icon: Icons.visibility_rounded, text: 'Konumunu yalnızca katıldığın çemberlerin üyeleri görür.'),
            _Bullet(
              icon: Icons.notifications_active_rounded,
              text: android
                  ? 'Paylaşım açıkken bildirim alanında her zaman "Konumun çemberinle paylaşılıyor" yazar.'
                  : 'Paylaşım durumun Ben sekmesinde, seçili çemberdeki durumun haritanın üstünde her zaman yazar.',
            ),
            const _Bullet(icon: Icons.toggle_off_rounded, text: 'Ben sekmesinden paylaşımı istediğin an kapatabilirsin. Kapattığında çemberin bunu görür.'),
            const _Bullet(icon: Icons.delete_sweep_rounded, text: 'Konum geçmişi 30 gün sonra otomatik silinir. Reklam veya satış için kullanılmaz.'),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Renk.turkuazAcik, borderRadius: BorderRadius.circular(14)),
              child: Text(
                android
                    ? 'Sıradaki adımda konum izni istenecek. "Her zaman izin ver" seçeneği için telefon seni ayarlara götürebilir.'
                    : 'Sıradaki adımda konum izni istenecek. Bildirimlerin uygulama kapalıyken de çalışması için "Her zaman" seçeneğini seç.',
                style: const TextStyle(color: Renk.deniz, height: 1.4),
              ),
            ),
            const SizedBox(height: 24),
            BusyButton(
              label: 'Devam et',
              onPressed: () async {
                final access = await LocationService.requestPermissions();
                // Konum izni verildiyse hareket algılama ayrı ve atlanabilir bir ekranla sorulur
                if ((access == LocationAccess.always || access == LocationAccess.whileInUse) &&
                    context.mounted &&
                    await HareketIzniEkrani.sorulmali()) {
                  if (!context.mounted) return;
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HareketIzniEkrani()));
                }
                await app.markPermissionIntroDone();
                if (!context.mounted) return;
                if (access == LocationAccess.denied || access == LocationAccess.serviceOff) {
                  showInfo(context, 'Konum izni verilmedi. Çemberin seni haritada göremeyecek; Ben sekmesinden sonra açabilirsin.');
                } else if (access == LocationAccess.whileInUse) {
                  showInfo(context, 'Konum yalnızca uygulama açıkken paylaşılacak. Varış bildirimleri için ayarlardan "Her zaman" seç.');
                }
              },
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: app.markPermissionIntroDone, child: const Text('Şimdi değil')),
          ],
        ),
      ),
    );
  }
}

/// Hareket algılama izni öncesi açıklama. Konum izninden sonra gösterilir; atlanabilir.
class HareketIzniEkrani extends StatelessWidget {
  const HareketIzniEkrani({super.key});

  /// Cihaz destekliyor ve izin henüz verilmemişse
  static Future<bool> sorulmali() async =>
      LocationService.supported && await HareketAlgilama.destekleniyor() && !await HareketAlgilama.izinVar();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
          children: [
            const Icon(Icons.directions_walk_rounded, size: 56, color: Renk.turkuaz),
            const SizedBox(height: 16),
            const Text('Hareket algılama', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: Renk.deniz, height: 1.1)),
            const SizedBox(height: 16),
            const Text(
              'Telefonunun hareket algılaması araçta, yürürken ya da dururken olduğunu daha doğru anlamamızı sağlar.',
              style: TextStyle(fontSize: 16.5, height: 1.5),
            ),
            const SizedBox(height: 20),
            const _Bullet(icon: Icons.directions_car_rounded, text: 'Çemberindekiler haritada "Araçta" ya da "Yürüyor" olduğunu görür.'),
            const _Bullet(icon: Icons.battery_saver_rounded, text: 'Dururken konum daha seyrek gönderilir, pilin korunur.'),
            const _Bullet(icon: Icons.lock_rounded, text: 'Hareket verin kimseyle paylaşılmaz; yalnızca durumun (ör. "Araçta") görünür.'),
            const _Bullet(icon: Icons.toggle_off_rounded, text: 'Ben sekmesinden istediğin an kapatabilirsin.'),
            const SizedBox(height: 24),
            BusyButton(
              label: 'İzin ver',
              onPressed: () async {
                await LocationService.hareketIzniIste();
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Şimdi değil')),
          ],
        ),
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: Renk.turkuaz, size: 24),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 15.5, height: 1.4))),
      ]),
    );
  }
}
