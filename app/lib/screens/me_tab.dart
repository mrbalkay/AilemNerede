import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../l10n/dil.dart';
import '../services/location_service.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'afet_hazirligi_ekrani.dart';
import 'bildirim_sesleri_ekrani.dart';
import 'circle_screen.dart';
import 'hesap_ekrani.dart';
import 'kaza_algilama_ekrani.dart';
import 'map_tab.dart';
import 'onboarding_screens.dart';
import 'paketler/paketler_ekrani.dart';
import 'premium/premium_screens.dart';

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
            leading: MemberAvatar(name: u.name, color: u.avatarColor, size: 52, userId: u.id, photoVersion: u.photoVersion),
            title: Text(u.name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            subtitle: Text(u.email),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HesapEkrani())),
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
        // Afet modu bayrağı açıksa (web'de değil: SMS, 112 ve yerel hatırlatmalar telefonda)
        if (app.afetModu && !kIsWeb) ...[
          _Section(tx('Afet', 'Emergencies')),
          ListTile(
            leading: const Icon(Icons.health_and_safety_rounded, color: Renk.sos),
            title: Text(tx('Afet hazırlığı', 'Emergency preparedness')),
            subtitle: Text(tx('Buluşma noktası, toplanma alanı, afet çantası, son depremler', 'Meeting point, assembly area, emergency kit, recent earthquakes')),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AfetHazirligiEkrani())),
          ),
        ],
        // Kaza algılama (Gold ya da beta, bayrak açıkken; erişim kalksa da rıza geri alınabilsin)
        if (app.kazaAyariGorunur) ...[
          _Section(tx('Sürüş güvenliği', 'Driving safety')),
          const KazaAlgilamaSatiri(),
        ],
        if (app.paketlerGorunur) ...[
          _Section(tx('Paketler', 'Plans')),
          ListTile(
            leading: const Icon(Icons.workspace_premium_rounded, color: Renk.simit),
            title: Text(switch (app.plan.tier) {
              'gold' => tx('Gold etkin', 'Gold is active'),
              'pro' => tx('Pro etkin', 'Pro is active'),
              _ => tx('Pro ve Gold', 'Pro and Gold'),
            }),
            subtitle: Text(switch (app.plan.tier) {
              // Kaza algılama yalnızca özelliği açıkken vaat edilir
              'gold' when app.feature('crash_detection') =>
                tx('90 gün geçmiş, 100 yer, sürüş raporu, kaza algılama', '90 days of history, 100 places, driving report, crash detection'),
              'gold' => tx('90 gün geçmiş, 100 yer, sürüş raporu', '90 days of history, 100 places, driving report'),
              'pro' => tx('90 gün geçmiş, 100 yer, sürüş raporu', '90 days of history, 100 places, driving report'),
              _ => tx('Daha uzun geçmiş, sürüş raporu, sigorta önerileri', 'Longer history, driving report, insurance suggestions'),
            }),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PaketlerEkrani())),
          ),
        ],
        if (app.feature('chat')) ...[
          _Section(tx('Ek özellikler', 'More features')),
          ListTile(
            leading: const Icon(Icons.chat_bubble_outline_rounded),
            title: Text(tx('Çember sohbeti', 'Circle chat')),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ChatScreen())),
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
        // Cihaza özel (sunucuya gitmez); web'de yok: arama, SMS ve konum paylaşımı telefonda
        if (app.feature('sade_gorunum') && !kIsWeb)
          SwitchListTile(
            secondary: const Icon(Icons.accessibility_new_rounded),
            title: Text(tx('Sade görünüm', 'Simple view')),
            subtitle: Text(tx('Büyük yazı ve düğmelerle tek ekran. Yalnızca bu telefonda.', 'One screen with large text and buttons. This phone only.')),
            value: app.sadeGorunum,
            onChanged: app.sadeGorunumAyarla,
          ),
        if (!kIsWeb)
          ListTile(
            leading: const Icon(Icons.music_note_rounded),
            title: Text(tx('Bildirim sesleri', 'Notification sounds')),
            subtitle: Text(tx('Varış, ayrılış, yolculuk ve SOS seslerini dinle', 'Listen to the arrival, departure, trip and SOS sounds')),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BildirimSesleriEkrani())),
          ),
        ListTile(leading: const Icon(Icons.help_outline_rounded), title: Text(tx('Yardım ve destek', 'Help and support')), onTap: () => _open(tx('/destek', '/en/support'))),
        _Section(tx('Gizlilik', 'Privacy')),
        ListTile(leading: const Icon(Icons.privacy_tip_outlined), title: Text(tx('Gizlilik politikası', 'Privacy policy')), onTap: () => _open(tx('/gizlilik', '/en/privacy'))),
        ListTile(leading: const Icon(Icons.gavel_rounded), title: Text(tx('KVKK aydınlatma metni', 'Privacy notice')), onTap: () => _open(tx('/kvkk', '/en/privacy-notice'))),
        ListTile(leading: const Icon(Icons.description_outlined), title: Text(tx('Kullanım koşulları', 'Terms of use')), onTap: () => _open(tx('/kosullar', '/en/terms'))),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.manage_accounts_rounded),
          title: Text(tx('Hesap ayarları', 'Account settings')),
          subtitle: Text(tx('E-posta, şifre, bildirimler, verilerim, çıkış', 'Email, password, notifications, my data, log out')),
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
