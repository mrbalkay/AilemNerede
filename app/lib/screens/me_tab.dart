import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../l10n/dil.dart';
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

  /// Ayarlar'dan dönünce izin değişmiş olabilir: göstergeyi tazele
  late final AppLifecycleListener _yasamDongusu;

  @override
  void initState() {
    super.initState();
    _yasamDongusu = AppLifecycleListener(onResume: _checkAccess);
    _checkAccess();
  }

  @override
  void dispose() {
    _yasamDongusu.dispose();
    super.dispose();
  }

  Future<void> _checkAccess() async {
    final a = await LocationService.access();
    if (mounted) setState(() => _access = a);
  }

  /// İzin sorulabiliyorsa açıklama ekranı ve sistem penceresi, sorulamıyorsa ayarlar
  Future<void> _izniDuzelt(AppState app) async {
    try {
      await konumIzniniDuzelt(context, app);
    } catch (e) {
      if (mounted) showError(context, e);
    }
    await _checkAccess();
  }

  String get _accessText => switch (_access) {
        LocationAccess.always => tx('Her zaman izinli', 'Always allowed'),
        LocationAccess.whileInUse => tx('Yalnızca uygulama açıkken. Varış bildirimleri için "Her zaman" seç.', 'Only while the app is open. Choose "Always" for arrival alerts.'),
        LocationAccess.denied => tx('Konum izni verilmedi', 'Location permission not granted'),
        LocationAccess.serviceOff => tx('Telefonun konum servisi kapalı', "Your phone's location services are off"),
        LocationAccess.unsupported => tx('Web sürümünde konum paylaşılmaz, yalnızca görüntülenir.', "The web version can't share your location, only view others'."),
        null => '...',
      };

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final u = app.user;
    return Scaffold(
      appBar: AppBar(title: Text(tx('Ben', 'Me'))),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        if (u != null)
          ListTile(
            leading: MemberAvatar(name: u.name, color: u.avatarColor, size: 52),
            title: Text(u.name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            subtitle: Text(u.email),
            trailing: const Icon(Icons.edit_rounded),
            onTap: () => _editProfile(context),
          ),
        _Section(tx('Konum paylaşımı', 'Location sharing')),
        if (app.sharingAnywhere && paylasimIzniYok(_access))
          // Sunucuda açık ama telefon izin vermiyor: konum gitmiyor, "açık" demek yanıltır
          ListTile(
            leading: const Icon(Icons.location_disabled_rounded, color: Renk.sos),
            title: Text(paylasimDurakladiMetni(_access), style: const TextStyle(fontWeight: FontWeight.w700, color: Renk.sos)),
            subtitle: Text(tx('Konumun gönderilmiyor. Düzeltmek için dokun.', "Your location isn't being sent. Tap to fix.")),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _izniDuzelt(app),
          )
        else
          ListTile(
            leading: Icon(app.sharingAnywhere ? Icons.location_on_rounded : Icons.location_off_rounded,
                color: app.sharingAnywhere ? Renk.turkuaz : Renk.gri),
            title: Text(app.sharingAnywhere ? tx('Paylaşım açık', 'Sharing on') : tx('Paylaşım kapalı', 'Sharing off'), style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(app.circles.map((c) => '${c.name}: ${c.sharingEnabled ? tx('açık', 'on') : tx('kapalı', 'off')}').join(' · ')),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => showSharingSheet(context),
          ),
        if (LocationService.supported)
          ListTile(
            leading: const Icon(Icons.gps_fixed_rounded),
            title: Text(tx('Konum izni', 'Location permission')),
            subtitle: Text(_accessText),
            trailing: TextButton(
              // iOS'ta reddedilen izin yeniden sorulamaz; o durumda ayarlara gidilir
              onPressed: () => _izniDuzelt(app),
              child: Text(tx('Düzenle', 'Change')),
            ),
          ),
        _Section(tx('Çemberlerim', 'My circles')),
        for (final c in app.circles)
          ListTile(
            leading: const Icon(Icons.groups_rounded),
            title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text([
              if (c.memberCount > 0) tx('${c.memberCount} üye', c.memberCount == 1 ? '1 member' : '${c.memberCount} members'),
              c.isAdmin ? tx('Yönetici', 'Admin') : tx('Üye', 'Member'),
            ].join(' · ')),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CircleManageScreen(circleId: c.id))),
          ),
        ListTile(
          leading: const Icon(Icons.add_circle_outline_rounded),
          title: Text(tx('Çember kur veya koda katıl', 'Create a circle or join with a code')),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CircleSetupScreen(standalone: true))),
        ),
        _Section(tx('Yolculuklar', 'Trips')),
        SwitchListTile(
          secondary: const Icon(Icons.directions_car_rounded),
          title: Text(tx('Yolculuk özetlerimi paylaş', 'Share my trip summaries')),
          subtitle: Text(tx('Araçla bir yere vardığında çemberine mesafe, süre ve en yüksek hız bildirilir. Kapatırsan yolculukların algılanmaz, saklananlar silinir.',
              "When you arrive somewhere by car, your circle is told the distance, duration and top speed. If you turn this off, your trips aren't detected and stored ones are deleted.")),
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
          _Section(tx('Bildirimler', 'Notifications')),
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active_rounded),
            title: Text(tx('Uygulama kapalıyken de bildirim al', 'Get notifications when the app is closed too')),
            subtitle: Text(tx('Bildirim metinleri Google Firebase ve Apple üzerinden (yurt dışı) iletilir. Kapalıyken bildirimleri yalnızca uygulama açıkken görürsün.',
                'Notification text is delivered through Google Firebase and Apple (servers outside Türkiye). When this is off, you only see notifications while the app is open.')),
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
          _Section(tx('Ek özellikler', 'More features')),
          if (app.feature('chat'))
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline_rounded),
              title: Text(tx('Çember sohbeti', 'Circle chat')),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ChatScreen())),
            ),
          if (app.feature('driving'))
            ListTile(
              leading: const Icon(Icons.directions_car_rounded),
              title: Text(tx('Sürüş raporları', 'Driving reports')),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DrivingScreen())),
            ),
          if (app.feature('crash_detection'))
            ListTile(
              leading: const Icon(Icons.car_crash_rounded),
              title: Text(tx('Kaza algılama', 'Crash detection')),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CrashDetectionScreen())),
            ),
          if (app.feature('premium'))
            ListTile(
              leading: const Icon(Icons.workspace_premium_rounded, color: Renk.simit),
              title: Text(app.premium ? tx('Premium üyeliğin aktif', 'Your Premium membership is active') : 'Premium'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PremiumScreen())),
            ),
        ],
        _Section(tx('Uygulama', 'App')),
        ListTile(
          leading: const Icon(Icons.language_rounded),
          title: Text(tx('Dil', 'Language')),
          subtitle: Text(_dilAdi),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _dilSec(context),
        ),
        ListTile(leading: const Icon(Icons.help_outline_rounded), title: Text(tx('Yardım ve destek', 'Help and support')), onTap: () => _open(tx('/destek', '/en/support'))),
        _Section(tx('Gizlilik', 'Privacy')),
        ListTile(leading: const Icon(Icons.privacy_tip_outlined), title: Text(tx('Gizlilik politikası', 'Privacy policy')), onTap: () => _open(tx('/gizlilik', '/en/privacy'))),
        ListTile(leading: const Icon(Icons.gavel_rounded), title: Text(tx('KVKK aydınlatma metni', 'Privacy notice')), onTap: () => _open(tx('/kvkk', '/en/privacy-notice'))),
        ListTile(leading: const Icon(Icons.description_outlined), title: Text(tx('Kullanım koşulları', 'Terms of use')), onTap: () => _open(tx('/kosullar', '/en/terms'))),
        ListTile(
          leading: const Icon(Icons.download_rounded),
          title: Text(tx('Verilerimi indir', 'Download my data')),
          subtitle: Text(tx('Hesabın, rızaların ve konum geçmişin (JSON)', 'Your account, consents and location history (JSON)')),
          onTap: () => _export(context),
        ),
        ListTile(
          leading: const Icon(Icons.delete_forever_rounded, color: Renk.sos),
          title: Text(tx('Hesabımı sil', 'Delete my account'), style: const TextStyle(color: Renk.sos, fontWeight: FontWeight.w700)),
          subtitle: Text(tx('Hesabın ve tüm verilerin kalıcı olarak silinir', 'Your account and all your data are permanently deleted')),
          onTap: () => _delete(context),
        ),
        const Divider(),
        ListTile(leading: const Icon(Icons.logout_rounded), title: Text(tx('Çıkış yap', 'Log out')), onTap: app.logout),
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Ailem Nerede? ${AppConfig.appVersion}', textAlign: TextAlign.center, style: TextStyle(color: Renk.gri)),
        ),
      ]),
    );
  }

  /// Dil satırının alt yazısı: sabitlenen dil ya da telefonun dili
  String get _dilAdi => switch (Dil.secim) {
        'tr' => 'Türkçe',
        'en' => 'English',
        _ => tx('Telefonun dili (Türkçe)', 'Phone language (English)'),
      };

  Future<void> _dilSec(BuildContext context) async {
    const telefon = 'telefon';
    final simdiki = Dil.secim ?? telefon;
    final secilen = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(tx('Dil', 'Language')),
        children: [
          for (final (deger, ad) in [(telefon, tx('Telefonun dili', 'Phone language')), ('tr', 'Türkçe'), ('en', 'English')])
            ListTile(
              leading: Icon(deger == simdiki ? Icons.radio_button_checked : Icons.radio_button_off, color: Renk.deniz),
              title: Text(ad),
              onTap: () => Navigator.pop(ctx, deger),
            ),
        ],
      ),
    );
    if (secilen == null || secilen == simdiki) return;
    // Dil değişince uygulama kökten yeniden kurulur: bundan sonra context kullanılmaz
    await Dil.sec(secilen == telefon ? null : secilen);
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
          title: Text(tx('Profil', 'Profile')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, maxLength: 60, decoration: InputDecoration(labelText: tx('Adın', 'Your name'))),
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
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tx('Vazgeç', 'Cancel'))),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tx('Kaydet', 'Save'))),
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
      final dosya = tx('ailemnerede-verilerim.json', 'ailemnerede-my-data.json');
      final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(data));
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(Uint8List.fromList(bytes), name: dosya, mimeType: 'application/json')],
        fileNameOverrides: [dosya],
        subject: tx('Ailem Nerede? verilerim', 'My Ailem Nerede? data'),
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
        title: Text(tx('Hesabın silinsin mi?', 'Delete your account?')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tx('Hesabın, konum geçmişin, çember üyeliklerin ve tüm verilerin kalıcı olarak silinir. Bu işlem geri alınamaz.',
              "Your account, location history, circle memberships and all your data will be permanently deleted. This can't be undone.")),
          const SizedBox(height: 12),
          TextField(controller: pw, obscureText: true, decoration: InputDecoration(labelText: tx('Şifren', 'Your password'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tx('Vazgeç', 'Cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tx('Kalıcı olarak sil', 'Delete permanently'), style: const TextStyle(color: Renk.sos))),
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
