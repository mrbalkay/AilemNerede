import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/dil.dart';
import '../services/bildirim_yonlendirme.dart';
import '../services/kaza_yonlendirme.dart';
import '../services/notifications.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'afet_ekrani.dart';
import 'feed_tab.dart';
import 'kaza_ekrani.dart';
import 'map_tab.dart' show MapTab, haritaOdakIstegi;
import 'me_tab.dart';
import 'ota_rizasi_sorusu.dart';
import 'places_tab.dart';
import 'push_rizasi_sorusu.dart';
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

  /// Yolculuk rızası soruldu (ya da sorulması gerekmedi)
  bool _yolculukBitti = false;

  /// Yolculuk rızası ve bildirim izni soruldu: push rızası sorulabilir (PushRizasiSorusu).
  /// Bildirim izni uygulama etkin değilken ertelendiyse izin sorulana dek beklenir: kişi uygulamayı
  /// açınca sistem izin penceresi sonraki soruların üstüne binmesin.
  bool _ilkSorularBitti = false;

  /// Push rızası sorusu bu oturumda tamamlandı (ya da gerekmedi): küçük güncelleme rızası sorulabilir
  /// (OtaRizasiSorusu). Acil durum yüzünden vazgeçildiyse bu oturumda false kalır.
  bool _pushSorusuBitti = false;

  /// Bildirim izni uygulama etkin değilken sorulamadı: öne gelince sorulur
  AppLifecycleListener? _izinDinleyici;
  bool _izinSoruluyor = false;

  /// Tam ekran "İyi misin?" açık
  bool _kazaEkraniAcik = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ilkSorular();
      // Uygulama bir afet ya da kaza bildirimine dokunularak açıldıysa
      _afetBildirimi();
      _uyeBildirimi();
      _kazaEkrani();
    });
    BildirimYonlendirme.bekleyen.addListener(_afetBildirimi);
    BildirimYonlendirme.bekleyenUye.addListener(_uyeBildirimi);
    KazaYonlendirme.ekran.addListener(_kazaEkrani);
  }

  /// Kaza algılandı (bu telefonda): tam ekran "İyi misin?" açılır
  void _kazaEkrani() {
    if (KazaYonlendirme.ekran.value == null || _kazaEkraniAcik || !mounted) return;
    _kazaEkraniAcik = true;
    Navigator.of(context)
        .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const KazaEkrani()))
        .whenComplete(() => _kazaEkraniAcik = false);
  }

  /// Kaza (crash_detected) ya da SOS bildirimine dokunuldu: çember seçilir, kişi haritada gösterilir. Kişinin
  /// konumu görünmüyorsa (paylaşımı kapalı) akış açılır: kazanın / SOS'un yeri oradaki olayda.
  Future<void> _uyeBildirimi() async {
    final u = BildirimYonlendirme.bekleyenUye.value;
    if (u == null || !mounted) return;
    BildirimYonlendirme.uyeIslendi();
    final app = context.read<AppState>();
    if (!app.circles.any((c) => c.id == u.cember)) return;
    if (app.selectedCircleId != u.cember) {
      try {
        await app.selectCircle(u.cember);
      } catch (e) {
        debugPrint('Çember seçilemedi: $e');
      }
      if (!mounted) return;
    }
    final uye = app.detail?.id == u.cember ? app.detail?.members.where((m) => m.id == u.uye).firstOrNull : null;
    final konumsuz = uye != null && uye.location == null;
    setState(() => _tab = konumsuz ? _akisSekmesi : 0);
    Navigator.of(context).popUntil((r) => r.isFirst);
    if (!konumsuz) haritaOdakIstegi.value = u.uye;
  }

  /// Sekme sırası: harita, yerler, akış, ben
  static const _akisSekmesi = 2;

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

  /// Ana ekran ilk açılınca: önce yolculuk özeti rızası, sonra (konum akışından bağımsız) bildirim izni,
  /// sonra (rızası yoksa bir kez) uygulama kapalıyken bildirim (push) rızası, en son (kayıttan önce
  /// açılmış hesaplara bir kez) küçük güncelleme rızası. Yalnızca izleyen aile üyesi konum iznini atlasa
  /// da bildirimleri alabilsin.
  Future<void> _ilkSorular() async {
    try {
      await _yolculukRizasi();
      if (!mounted) return;
      await _bildirimIzni();
    } finally {
      _yolculukBitti = true;
      _ilkSorularGuncelle();
    }
  }

  /// İlk sorular bitti mi: yolculuk rızası soruldu, bildirim izni sorulmayı beklemiyor
  void _ilkSorularGuncelle() {
    final bitti = _yolculukBitti && _izinDinleyici == null && !_izinSoruluyor;
    if (mounted && bitti != _ilkSorularBitti) setState(() => _ilkSorularBitti = bitti);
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
      _ilkSorularGuncelle();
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
    BildirimYonlendirme.bekleyenUye.removeListener(_uyeBildirimi);
    KazaYonlendirme.ekran.removeListener(_kazaEkrani);
    _izinDinleyici?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sosActive = context.select<AppState, bool>((a) => a.detail?.members.any((m) => m.sosId != null && !m.isMe) ?? false);
    // Sade görünüm: sekmeler yerine tek ekran. Afet bildirimi yine afet ekranını üstüne açar.
    // Küçük güncelleme rızası yalnızca sekmeli görünümde sorulur (sade görünümün kökünde sorulmaz).
    final govde = context.select<AppState, bool>((a) => a.sadeGorunumEtkin)
        ? const SadeEkran()
        : OtaRizasiSorusu(etkin: _pushSorusuBitti, child: _sekmeler(sosActive));
    // Push rızası SOS için kritik: sade görünümde de sorulur; bitince küçük güncelleme sorusu gelir
    return PushRizasiSorusu(etkin: _ilkSorularBitti, bitti: _pushSorusuTamam, child: govde);
  }

  void _pushSorusuTamam() {
    if (mounted && !_pushSorusuBitti) setState(() => _pushSorusuBitti = true);
  }

  Widget _sekmeler(bool sosActive) {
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
