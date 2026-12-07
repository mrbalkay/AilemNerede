import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/dil.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'feed_tab.dart';
import 'map_tab.dart';
import 'me_tab.dart';
import 'places_tab.dart';
import 'yolculuk_rizasi.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _tab = 0;
  bool _yolculukSoruldu = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _yolculukRizasi());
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
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final app = context.read<AppState>();
    if (state == AppLifecycleState.resumed) {
      app.setForeground(true);
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      app.setForeground(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sosActive = context.select<AppState, bool>((a) => a.detail?.members.any((m) => m.sosId != null && !m.isMe) ?? false);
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
