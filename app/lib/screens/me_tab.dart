import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../services/location_service.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'circle_screen.dart';
import 'hesap_ekrani.dart';
import 'map_tab.dart';
import 'onboarding_screens.dart';
import 'premium/premium_screens.dart';

class MeTab extends StatefulWidget {
  const MeTab({super.key});

  @override
  State<MeTab> createState() => _MeTabState();
}

class _MeTabState extends State<MeTab> {
  LocationAccess? _access;

  @override
  void initState() {
    super.initState();
    _checkAccess();
  }

  Future<void> _checkAccess() async {
    final a = await LocationService.access();
    if (mounted) setState(() => _access = a);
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
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HesapEkrani())),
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
        const Divider(),
        ListTile(
          leading: const Icon(Icons.manage_accounts_rounded),
          title: const Text('Hesap ayarları'),
          subtitle: const Text('E-posta, şifre, bildirimler, verilerim, çıkış'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HesapEkrani())),
        ),
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Ailem Nerede? ${AppConfig.appVersion}', textAlign: TextAlign.center, style: TextStyle(color: Renk.gri)),
        ),
      ]),
    );
  }

  void _open(String path) => launchUrl(Uri.parse('${AppConfig.siteBase}$path'), mode: LaunchMode.externalApplication);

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
