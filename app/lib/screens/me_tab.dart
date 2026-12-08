import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hareket_algilama/hareket_algilama.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../services/location_service.dart';
import '../services/push.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'circle_screen.dart';
import 'map_tab.dart';
import 'onboarding_screens.dart';
import 'premium/premium_screens.dart';

const _colors = ['#0E7C7B', '#F2724B', '#6C5CE7', '#E84393', '#00A8E8', '#F5A623', '#27AE60', '#8E44AD'];

class MeTab extends StatefulWidget {
  const MeTab({super.key});

  @override
  State<MeTab> createState() => _MeTabState();
}

class _MeTabState extends State<MeTab> {
  LocationAccess? _access;
  bool? _hareket;

  @override
  void initState() {
    super.initState();
    _checkAccess();
  }

  Future<void> _checkAccess() async {
    final a = await LocationService.access();
    final h = await LocationService.hareketAcik();
    if (mounted) {
      setState(() {
        _access = a;
        _hareket = h;
      });
    }
  }

  Future<void> _hareketDegistir(bool acik) async {
    if (!acik) {
      await LocationService.hareketAyarla(false);
    } else if (!await HareketAlgilama.izinVar()) {
      final verildi = await LocationService.hareketIzniIste();
      if (!verildi && mounted) {
        showInfo(context, 'Hareket izni verilmedi. Telefonun ayarlarından "Fiziksel etkinlik" ya da "Hareket ve Fitness" iznini açabilirsin.');
        await openAppSettings();
      }
    } else {
      await LocationService.hareketAyarla(true);
    }
    await _checkAccess();
  }

  String get _accessText => switch (_access) {
        LocationAccess.always => 'Her zaman izinli',
        LocationAccess.whileInUse => 'Yalnızca uygulama açıkken. Varış bildirimleri için "Her zaman" seç.',
        LocationAccess.denied => 'Konum izni verilmedi',
        LocationAccess.serviceOff => 'Telefonun konum servisi kapalı',
        LocationAccess.unsupported => 'Web sürümünde konum paylaşılmaz, yalnızca görüntülenir.',
        null => '...',
      };

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final u = app.user;
    return Scaffold(
      appBar: AppBar(title: const Text('Ben')),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        if (u != null)
          ListTile(
            leading: MemberAvatar(name: u.name, color: u.avatarColor, size: 52, userId: u.id, photoVersion: u.photoVersion),
            title: Text(u.name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            subtitle: Text(u.email),
            trailing: const Icon(Icons.edit_rounded),
            onTap: () => _editProfile(context),
          ),
        const _Section('Konum paylaşımı'),
        ListTile(
          leading: Icon(app.sharingAnywhere ? Icons.location_on_rounded : Icons.location_off_rounded,
              color: app.sharingAnywhere ? Renk.turkuaz : Renk.gri),
          title: Text(app.sharingAnywhere ? 'Paylaşım açık' : 'Paylaşım kapalı', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(app.circles.map((c) => '${c.name}: ${c.sharingEnabled ? 'açık' : 'kapalı'}').join(' · ')),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => showSharingSheet(context),
        ),
        if (LocationService.supported)
          ListTile(
            leading: const Icon(Icons.gps_fixed_rounded),
            title: const Text('Konum izni'),
            subtitle: Text(_accessText),
            trailing: TextButton(
              onPressed: () async {
                if (!app.permissionIntroDone || _access == LocationAccess.denied) {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PermissionIntroScreen()));
                } else {
                  await openAppSettings();
                }
                await _checkAccess();
                await app.syncTracking();
              },
              child: const Text('Düzenle'),
            ),
          ),
        if (LocationService.supported)
          SwitchListTile(
            secondary: const Icon(Icons.directions_walk_rounded),
            title: const Text('Hareket algılama'),
            subtitle: const Text('Araçta ya da yürürken olduğunu daha doğru algılar, dururken pili korur. Kapalıyken durumun hızından tahmin edilir.'),
            value: _hareket ?? false,
            onChanged: _hareket == null ? null : _hareketDegistir,
          ),
        const _Section('Çemberlerim'),
        for (final c in app.circles)
          ListTile(
            leading: const Icon(Icons.groups_rounded),
            title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${c.memberCount} üye · ${c.isAdmin ? 'Yönetici' : 'Üye'}'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CircleManageScreen(circleId: c.id))),
          ),
        ListTile(
          leading: const Icon(Icons.add_circle_outline_rounded),
          title: const Text('Çember kur veya koda katıl'),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CircleSetupScreen(standalone: true))),
        ),
        const _Section('Yolculuklar'),
        SwitchListTile(
          secondary: const Icon(Icons.directions_car_rounded),
          title: const Text('Hızımı ve yolculuk özetlerimi paylaş'),
          subtitle: const Text('Araçtayken anlık hızın ve gidiş yönün, vardığında yolculuk özetin (mesafe, süre, en yüksek hız) çemberine gösterilir. Kapatırsan bunlar paylaşılmaz, saklanan özetler silinir; "Araçta" durumun yine görünür.'),
          value: app.tripSummaryConsent ?? false,
          onChanged: (v) async {
            try {
              await app.setTripSummaryConsent(v);
            } catch (e) {
              if (context.mounted) showError(context, e);
            }
          },
        ),
        if (PushService.available) ...[
          const _Section('Bildirimler'),
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active_rounded),
            title: const Text('Uygulama kapalıyken de bildirim al'),
            subtitle: const Text('Bildirim metinleri Google Firebase ve Apple üzerinden (yurt dışı) iletilir. Kapalıyken bildirimleri yalnızca uygulama açıkken görürsün.'),
            value: app.pushAbroadConsent,
            onChanged: (v) async {
              try {
                await app.setPushConsent(v);
              } catch (e) {
                if (context.mounted) showError(context, e);
              }
            },
          ),
        ],
        if (app.feature('driving') || app.feature('chat') || app.feature('crash_detection') || app.feature('premium')) ...[
          const _Section('Ek özellikler'),
          if (app.feature('chat'))
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline_rounded),
              title: const Text('Çember sohbeti'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ChatScreen())),
            ),
          if (app.feature('driving'))
            ListTile(
              leading: const Icon(Icons.directions_car_rounded),
              title: const Text('Sürüş raporları'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DrivingScreen())),
            ),
          if (app.feature('crash_detection'))
            ListTile(
              leading: const Icon(Icons.car_crash_rounded),
              title: const Text('Kaza algılama'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CrashDetectionScreen())),
            ),
          if (app.feature('premium'))
            ListTile(
              leading: const Icon(Icons.workspace_premium_rounded, color: Renk.simit),
              title: Text(app.premium ? 'Premium üyeliğin aktif' : 'Premium'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PremiumScreen())),
            ),
        ],
        const _Section('Gizlilik'),
        ListTile(leading: const Icon(Icons.privacy_tip_outlined), title: const Text('Gizlilik politikası'), onTap: () => _open('/gizlilik')),
        ListTile(leading: const Icon(Icons.gavel_rounded), title: const Text('KVKK aydınlatma metni'), onTap: () => _open('/kvkk')),
        ListTile(leading: const Icon(Icons.description_outlined), title: const Text('Kullanım koşulları'), onTap: () => _open('/kosullar')),
        ListTile(
          leading: const Icon(Icons.download_rounded),
          title: const Text('Verilerimi indir'),
          subtitle: const Text('Hesabın, rızaların ve konum geçmişin (JSON)'),
          onTap: () => _export(context),
        ),
        ListTile(
          leading: const Icon(Icons.delete_forever_rounded, color: Renk.sos),
          title: const Text('Hesabımı sil', style: TextStyle(color: Renk.sos, fontWeight: FontWeight.w700)),
          subtitle: const Text('Hesabın ve tüm verilerin kalıcı olarak silinir'),
          onTap: () => _delete(context),
        ),
        const Divider(),
        ListTile(leading: const Icon(Icons.logout_rounded), title: const Text('Çıkış yap'), onTap: app.logout),
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Ailem Nerede? ${AppConfig.appVersion}', textAlign: TextAlign.center, style: TextStyle(color: Renk.gri)),
        ),
      ]),
    );
  }

  void _open(String path) => launchUrl(Uri.parse('${AppConfig.siteBase}$path'), mode: LaunchMode.externalApplication);

  Future<void> _editProfile(BuildContext context) async {
    final app = context.read<AppState>();
    final name = TextEditingController(text: app.user?.name);
    var color = app.user?.avatarColor ?? _colors.first;
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Profil'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, maxLength: 60, decoration: const InputDecoration(labelText: 'Adın')),
            const SizedBox(height: 8),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final c in _colors)
                GestureDetector(
                  onTap: () => setS(() => color = c),
                  child: CircleAvatar(
                    radius: 18,
                    backgroundColor: Renk.hex(c),
                    child: color == c ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
                  ),
                ),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Kaydet')),
          ],
        ),
      ),
    );
    if (save != true) return;
    try {
      await app.api.patch('/me', {'name': name.text.trim(), 'avatar_color': color});
      await app.bootstrap();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _export(BuildContext context) async {
    final app = context.read<AppState>();
    try {
      final data = await app.api.get('/me/export');
      final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(data));
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(Uint8List.fromList(bytes), name: 'ailemnerede-verilerim.json', mimeType: 'application/json')],
        fileNameOverrides: const ['ailemnerede-verilerim.json'],
        subject: 'Ailem Nerede? verilerim',
      ));
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _delete(BuildContext context) async {
    final pw = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hesabın silinsin mi?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Hesabın, konum geçmişin, çember üyeliklerin ve tüm verilerin kalıcı olarak silinir. Bu işlem geri alınamaz.'),
          const SizedBox(height: 12),
          TextField(controller: pw, obscureText: true, decoration: const InputDecoration(labelText: 'Şifren')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Kalıcı olarak sil', style: TextStyle(color: Renk.sos))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await context.read<AppState>().deleteAccount(pw.text);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 6),
        child: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Renk.deniz)),
      );
}
