import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/dil.dart';
import '../services/bildirim_yonlendirme.dart';
import '../services/notifications.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'afet_ekrani.dart';
import 'feed_tab.dart';
import 'map_tab.dart';
import 'me_tab.dart';
import 'places_tab.dart';
import 'sade_ekran.dart';
import 'yolculuk_rizasi.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

// Ön/arka plan geçişleri AppState'te izlenir (AppState.yasamDongusunuIzle).
class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  bool _yolculukSoruldu = false;

  /// Bildirim izni uygulama etkin değilken sorulamadı: öne gelince sorulur
  AppLifecycleListener? _izinDinleyici;
  bool _izinSoruluyor = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ilkSorular();
      // Uygulama bir afet bildirimine dokunularak açıldıysa
      _afetBildirimi();
    });
    BildirimYonlendirme.bekleyen.addListener(_afetBildirimi);
  }

  /// Afet bildirimine dokunuldu: ilgili çember seçilir ve afet ekranı açılır
  void _afetBildirimi() {
    final cid = BildirimYonlendirme.bekleyen.value;
    if (cid == null || !mounted) return;
    BildirimYonlendirme.islendi();
    final app = context.read<AppState>();
    if (!app.afetModu || !app.circles.any((c) => c.id == cid)) return;
    if (app.selectedCircleId != cid) {
      app.selectCircle(cid).catchError((Object e) => debugPrint('Çember seçilemedi: $e'));
    }
    setState(() => _tab = 0);
    final nav = Navigator.of(context);
    nav.popUntil((r) => r.isFirst);
    nav.push(MaterialPageRoute<void>(builder: (_) => AfetEkrani(circleId: cid)));
  }

  /// Ana ekran ilk açılınca: önce yolculuk özeti rızası, sonra (konum akışından bağımsız) bildirim izni.
  /// Yalnızca izleyen aile üyesi konum iznini atlasa da bildirimleri alabilsin.
  Future<void> _ilkSorular() async {
    await _yolculukRizasi();
    if (!mounted) return;
    await _bildirimIzni();
  }

  Future<void> _bildirimIzni() async {
    if (_izinSoruluyor) return;
    _izinSoruluyor = true;
    try {
      final soruldu = await LocalNotifications.izniBirKezIste();
      if (!mounted) return;
      if (soruldu) {
        _izinDinleyici?.dispose();
        _izinDinleyici = null;
      } else {
        _izinDinleyici ??= AppLifecycleListener(onResume: () {
          if (mounted) _bildirimIzni();
        });
      }
    } finally {
      _izinSoruluyor = false;
    }
  }

  /// Bu özellikten önce açılmış hesaplara yolculuk özeti rızası bir kez sorulur.
  Future<void> _yolculukRizasi() async {
    final app = context.read<AppState>();
    if (_yolculukSoruldu || !mounted || app.user == null || app.tripSummaryConsent != null) return;
    _yolculukSoruldu = true;
    final karar = await yolculukRizasiSor(context);
    if (karar == null || !mounted) return;
    try {
      await app.setTripSummaryConsent(karar);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  void dispose() {
    BildirimYonlendirme.bekleyen.removeListener(_afetBildirimi);
    _izinDinleyici?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sosActive = context.select<AppState, bool>((a) => a.detail?.members.any((m) => m.sosId != null && !m.isMe) ?? false);
    // Sade görünüm: sekmeler yerine tek ekran. Afet bildirimi yine afet ekranını üstüne açar.
    if (context.select<AppState, bool>((a) => a.sadeGorunumEtkin)) return const SadeEkran();
    return Scaffold(
      body: IndexedStack(index: _tab, children: const [MapTab(), PlacesTab(), FeedTab(), MeTab()]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(
            icon: Badge(isLabelVisible: sosActive, backgroundColor: Renk.sos, child: const Icon(Icons.map_outlined)),
            selectedIcon: const Icon(Icons.map_rounded),
            label: tx('Harita', 'Map'),
          ),
          NavigationDestination(icon: const Icon(Icons.place_outlined), selectedIcon: const Icon(Icons.place_rounded), label: tx('Yerler', 'Places')),
          NavigationDestination(icon: const Icon(Icons.notifications_none_rounded), selectedIcon: const Icon(Icons.notifications_rounded), label: tx('Akış', 'Activity')),
          NavigationDestination(icon: const Icon(Icons.person_outline_rounded), selectedIcon: const Icon(Icons.person_rounded), label: tx('Ben', 'Me')),
        ],
      ),
    );
  }
}
