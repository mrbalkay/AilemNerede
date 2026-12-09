import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hareket_algilama/hareket_algilama.dart';
import 'package:provider/provider.dart';

import '../l10n/dil.dart';
import '../services/location_service.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/geri.dart';
import '../widgets/ota_bildirimi.dart';

/// Çember oluştur veya davet koduyla katıl
class CircleSetupScreen extends StatefulWidget {
  const CircleSetupScreen({super.key, this.standalone = false});

  /// Ana ekrandan "yeni çember" için açıldıysa true (geri tuşu görünür)
  final bool standalone;

  @override
  State<CircleSetupScreen> createState() => _CircleSetupScreenState();
}

class _CircleSetupScreenState extends State<CircleSetupScreen> {
  // Varsayılan ad ekran açıldığı andaki dile göre bir kez yazılır; kullanıcı değiştirebilir.
  late final _name = TextEditingController(text: tx('Ailem', 'My family'));
  late final _code = TextEditingController(text: context.read<AppState>().pendingJoinCode ?? '');

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.standalone ? tx('Çember ekle', 'Add a circle') : tx('Merhaba ${app.user?.name ?? ''}', 'Hello ${app.user?.name ?? ''}')),
        automaticallyImplyLeading: widget.standalone,
        actions: [
          if (!widget.standalone) TextButton(onPressed: app.logout, child: Text(tx('Çıkış', 'Log out'))),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(tx('Davet kodun var mı?', 'Have an invite code?'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Renk.deniz)),
          const SizedBox(height: 6),
          Text(tx('Aile üyen sana 6 karakterlik bir kod gönderdiyse buraya yaz.', 'If a family member sent you a 6-character code, enter it here.'), style: const TextStyle(color: Renk.gri)),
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
            label: tx('Çembere katıl', 'Join circle'),
            onPressed: () async {
              await app.joinCircle(_code.text.trim());
              if (context.mounted && widget.standalone) Navigator.of(context).pop();
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Row(children: [const Expanded(child: Divider()), Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(tx('ya da', 'or'))), const Expanded(child: Divider())]),
          ),
          Text(tx('Yeni bir çember kur', 'Start a new circle'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Renk.deniz)),
          const SizedBox(height: 6),
          Text(tx('Çemberi kurduktan sonra ailene davet kodunu gönderirsin.', 'Once the circle is set up, you can send the invite code to your family.'), style: const TextStyle(color: Renk.gri)),
          const SizedBox(height: 14),
          TextField(controller: _name, maxLength: 60, decoration: InputDecoration(labelText: tx('Çember adı', 'Circle name'), counterText: '')),
          const SizedBox(height: 12),
          BusyButton(
            outlined: true,
            label: tx('Çemberi kur', 'Create circle'),
            onPressed: () async {
              await app.createCircle(_name.text.trim().isEmpty ? tx('Ailem', 'My family') : _name.text.trim());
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

  // Haritadan açıldığında da (izin sonradan verilecekse) "Minik bir güncelleme var" barı çıkmaz
  @override
  Widget build(BuildContext context) => KesintisizAlan(child: _govde(context));

  Widget _govde(BuildContext context) {
    final app = context.read<AppState>();
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          // Haritadan / Ben sekmesinden açıldıysa üstte Geri; kök ekranken (ilk açılış) görünmez
          const GeriSatiri(),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(24, GeriButonu.gorunur(context) ? 4 : 32, 24, 24),
              children: [
                const Icon(Icons.share_location_rounded, size: 56, color: Renk.turkuaz),
                const SizedBox(height: 16),
                Text(tx('Konumunu çemberinle paylaş', 'Share your location with your circle'), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: Renk.deniz, height: 1.1)),
                const SizedBox(height: 16),
                Text(
                  tx(
                    'Ailem Nerede?, uygulama kapalıyken veya kullanılmıyorken bile konum verilerini toplar. '
                        'Bu veriler; çemberindekilerin seni haritada görebilmesi, okula veya eve vardığında ve ayrıldığında '
                        'bildirim alabilmesi ve günlük konum geçmişinin oluşturulması için kullanılır.',
                    'Ailem Nerede? collects location data even when the app is closed or not in use. '
                        'This data is shared with the people in your circle and is used so that they can see you on the map, '
                        'get notified when you arrive at or leave school or home, and so that your daily location history can be created.',
                  ),
                  style: const TextStyle(fontSize: 16.5, height: 1.5),
                ),
                const SizedBox(height: 20),
                _Bullet(icon: Icons.visibility_rounded, text: tx('Konumunu yalnızca katıldığın çemberlerin üyeleri görür.', 'Only the members of the circles you join can see your location.')),
                _Bullet(
                  icon: Icons.notifications_active_rounded,
                  text: android
                      ? tx('Paylaşım açıkken bildirim alanında her zaman "Konumun çemberinle paylaşılıyor" yazar.',
                          'While sharing is on, a notification is always shown telling you that your location is being shared with your circle.')
                      : tx('Paylaşım durumun Ben sekmesinde, seçili çemberdeki durumun haritanın üstünde her zaman yazar.',
                          'Your sharing status is always shown on the Me tab, and your status in the selected circle is always shown above the map.'),
                ),
                _Bullet(icon: Icons.toggle_off_rounded, text: tx('Ben sekmesinden paylaşımı istediğin an kapatabilirsin. Kapattığında çemberin bunu görür.', 'You can turn sharing off at any time from the Me tab. When you do, your circle can see that it is off.')),
                _Bullet(icon: Icons.delete_sweep_rounded, text: tx('Konum geçmişi 30 gün sonra (Pro pakette 90 gün) otomatik silinir. Reklam veya satış için kullanılmaz.', 'Location history is deleted automatically after 30 days (90 days with Pro). It is never used for advertising or sold.')),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: Renk.turkuazAcik, borderRadius: BorderRadius.circular(14)),
                  child: Text(
                    android
                        ? tx('Sıradaki adımda konum izni istenecek. "Her zaman izin ver" seçeneği için telefon seni ayarlara götürebilir.',
                            'The next step asks for location permission. Your phone may take you to settings for the "Allow all the time" option.')
                        : tx('Sıradaki adımda konum izni istenecek. Bildirimlerin uygulama kapalıyken de çalışması için "Her zaman" seçeneğini seç.',
                            'The next step asks for location permission. Choose "Always" so that notifications also work while the app is closed.'),
                    style: const TextStyle(color: Renk.deniz, height: 1.4),
                  ),
                ),
                const SizedBox(height: 24),
                BusyButton(
                  label: tx('Devam et', 'Continue'),
                  onPressed: () async {
                    var access = LocationAccess.denied;
                    try {
                      access = await LocationService.requestPermissions();
                      // Konum izni verildiyse hareket algılama ayrı ve atlanabilir bir ekranla sorulur
                      if ((access == LocationAccess.always || access == LocationAccess.whileInUse) &&
                          context.mounted &&
                          await HareketIzniEkrani.sorulmali() &&
                          context.mounted) {
                        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HareketIzniEkrani()));
                      }
                    } finally {
                      // İzin isteği hata verse de ekran kapanmalı (kullanıcı burada takılı kalmasın)
                      await app.markPermissionIntroDone();
                      if (context.mounted) _kapat(context);
                    }
                    if (!context.mounted) return;
                    if (access == LocationAccess.denied || access == LocationAccess.serviceOff) {
                      showInfo(context, tx('Konum izni verilmedi. Çemberin seni haritada göremeyecek; Ben sekmesinden sonra açabilirsin.', 'Location permission was not granted. Your circle will not see you on the map; you can turn it on later from the Me tab.'));
                    } else if (access == LocationAccess.whileInUse) {
                      showInfo(context, tx('Konum yalnızca uygulama açıkken paylaşılacak. Varış bildirimleri için ayarlardan "Her zaman" seç.', 'Your location will only be shared while the app is open. For arrival notifications, choose "Always" in settings.'));
                    }
                  },
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () async {
                    await app.markPermissionIntroDone();
                    if (context.mounted) _kapat(context);
                  },
                  child: Text(tx('Şimdi değil', 'Not now')),
                ),
              ],
            ),
          ),
        ]),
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
        child: Column(children: [
          // Konum izni ekranından açılır: Geri, "Şimdi değil" ile aynı (atlanabilir adım)
          const GeriSatiri(),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(24, GeriButonu.gorunur(context) ? 4 : 32, 24, 24),
              children: [
                const Icon(Icons.directions_walk_rounded, size: 56, color: Renk.turkuaz),
                const SizedBox(height: 16),
                Text(tx('Hareket algılama', 'Motion detection'), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: Renk.deniz, height: 1.1)),
                const SizedBox(height: 16),
                Text(
                  tx('Telefonunun hareket algılaması araçta, yürürken ya da dururken olduğunu daha doğru anlamamızı sağlar.',
                      "Your phone's motion detection helps us tell more accurately whether you're driving, walking or still."),
                  style: const TextStyle(fontSize: 16.5, height: 1.5),
                ),
                const SizedBox(height: 20),
                _Bullet(icon: Icons.directions_car_rounded, text: tx('Çemberindekiler haritada "Araçta" ya da "Yürüyor" olduğunu görür.', 'Your circle sees on the map whether you are "Driving" or "Walking".')),
                _Bullet(icon: Icons.battery_saver_rounded, text: tx('Dururken konum daha seyrek gönderilir, pilin korunur.', 'While you are still, your location is sent less often to save battery.')),
                _Bullet(icon: Icons.lock_rounded, text: tx('Hareket verin kimseyle paylaşılmaz; yalnızca durumun (ör. "Araçta") görünür.', 'Your motion data is not shared with anyone; only your status (e.g. "Driving") is shown.')),
                _Bullet(icon: Icons.toggle_off_rounded, text: tx('Ben > Hesap ayarları\'ndan istediğin an kapatabilirsin.', 'You can turn it off at any time in Me > Account settings.')),
                const SizedBox(height: 24),
                BusyButton(
                  label: tx('İzin ver', 'Allow'),
                  onPressed: () async {
                    await LocationService.hareketIzniIste();
                    if (context.mounted) Navigator.of(context).pop();
                  },
                ),
                const SizedBox(height: 8),
                TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tx('Şimdi değil', 'Not now'))),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// Ekran bir rota olarak açıldıysa (Ben sekmesi / harita çipi) yalnızca kendi rotasını kapat;
/// kök ekransa (_Root) durum değişince zaten yerini ana ekrana bırakır. Başka rotalara dokunulmaz.
void _kapat(BuildContext context) {
  final rota = ModalRoute.of(context);
  if (rota == null || rota.isFirst) return;
  final nav = Navigator.of(context);
  rota.isCurrent ? nav.pop() : nav.removeRoute(rota);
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
