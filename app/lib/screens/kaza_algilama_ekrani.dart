import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/dil.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ota_bildirimi.dart';

/// Uygulamanın gösterdiği kaza algılama rıza metninin sürümü (yolculuk rızasından ayrı). Sunucu
/// (AuthController::CRASH_CONSENT_VERSION) algılamayı yalnızca bu sürüme verilmiş rızayla kabul
/// eder; metin değişirse ikisi birlikte yükseltilir.
const kazaRizaSurumu = '2026-12-v1';

/// Kaza algılama rızası isteği (PUT /me/consents): kararla birlikte gösterilen metnin sürümü gider
Map<String, Object> kazaRizasiGovdesi(bool verildi) => {'crash_detection': verildi, 'crash_detection_version': kazaRizaSurumu};

/// Uygulamada ve rızada aynı uyarı
String get kazaUyariMetni => tx(
      "Her kazayı algılamaz; 112'nin yerini tutmaz. Acil durumda 112'yi ara.",
      'It does not detect every crash and does not replace emergency services. In an emergency, call 112.',
    );

String get _rizaMetni => tx(
      'Araç kullanırken telefonun ciddi bir darbe ve ardından aracın durduğunu algılarsa sana "İyi misin?" diye sorulur. '
          '30 saniye içinde yanıt vermezsen ya da "Yardım çağır" dersen bütün çemberlerine konumunla birlikte acil bildirim gider. '
          "Uygulama 112'yi kendiliğinden aramaz.\n\n"
          '$kazaUyariMetni\n\n'
          'Sensör yalnızca araç kullanırken çalışır; ham sensör verisi telefonundan çıkmaz. Sunucuya yalnızca zaman, konum, '
          'darbe büyüklüğü, hız ve bildirimin nasıl tetiklendiği gider; kayıtlar 90 gün saklanır. '
          'Kaza verisi sigortacıya verilmez, satılmaz.\n\n'
          'Rızanı istediğin an buradan geri alabilirsin; geri alınca kaza kayıtların silinir.',
      'While you are driving, if your phone detects a severe impact followed by the vehicle stopping, you are asked "Are you OK?". '
          'If you don\'t respond within 30 seconds, or you choose "Call for help", all your circles get an emergency alert with your location. '
          'The app never calls 112 on its own.\n\n'
          '$kazaUyariMetni\n\n'
          'The sensor only runs while you are driving; raw sensor data never leaves your phone. Only the time, location, '
          'impact strength, speed and how the alert was triggered are sent to our server, and records are kept for 90 days. '
          'Crash data is never shared with insurers or sold.\n\n'
          'You can withdraw your consent here at any time; your crash records are then deleted.',
    );

/// Rıza penceresi: true (Kabul) ya da false/null (Vazgeç)
Future<bool?> kazaRizasiSor(BuildContext context) => showDialog<bool>(
      context: context,
      // Rıza sorulurken "Minik bir güncelleme var" barı çıkmaz
      builder: (context) => KesintisizAlan(child: AlertDialog(
        icon: const Icon(Icons.car_crash_rounded),
        title: Text(tx('Kaza algılama', 'Crash detection')),
        content: SingleChildScrollView(child: Text(_rizaMetni)),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tx('Vazgeç', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tx('Kabul ediyorum, aç', 'I agree, turn on'))),
        ],
      )),
    );

/// Ben sekmesindeki satır: kaza algılama bu hesapta kullanılabilirken (bayrak + Gold/beta) ya da
/// erişim kalktığı hâlde rıza verilmişken (geri alınabilsin)
class KazaAlgilamaSatiri extends StatelessWidget {
  const KazaAlgilamaSatiri({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (!app.kazaAyariGorunur) return const SizedBox.shrink();
    return ListTile(
      leading: Icon(Icons.car_crash_rounded, color: app.kazaAlgilamaEtkin ? Renk.sos : Renk.gri),
      title: Text(tx('Kaza algılama', 'Crash detection')),
      subtitle: Text(app.kazaAlgilamaEtkin
          ? tx('Açık: araç kullanırken', 'On: while driving')
          : app.kazaAlgilamaKullanilabilir
              ? tx('Kapalı', 'Off')
              : tx('Kullanılamıyor: rızanı geri alabilirsin', 'Unavailable: you can withdraw your consent')),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const KazaAlgilamaEkrani())),
    );
  }
}

class KazaAlgilamaEkrani extends StatefulWidget {
  const KazaAlgilamaEkrani({super.key});

  @override
  State<KazaAlgilamaEkrani> createState() => _KazaAlgilamaEkraniState();
}

class _KazaAlgilamaEkraniState extends State<KazaAlgilamaEkrani> {
  bool _kaydediliyor = false;

  Future<void> _degistir(AppState app, bool ac) async {
    if (ac) {
      final karar = await kazaRizasiSor(context);
      if (karar != true || !mounted) return;
    }
    setState(() => _kaydediliyor = true);
    try {
      await app.setKazaRizasi(ac);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _kaydediliyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: Text(tx('Kaza algılama', 'Crash detection'))),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        SwitchListTile(
          secondary: const Icon(Icons.car_crash_rounded),
          title: Text(tx('Kaza algılama', 'Crash detection'), style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(tx('Yalnızca araç kullanırken çalışır', 'Only runs while you are driving')),
          value: app.kazaRizasi == true,
          // Erişim kalktıysa açılamaz; verilmiş rıza her zaman geri alınabilir
          onChanged: _kaydediliyor || (!app.kazaAlgilamaKullanilabilir && app.kazaRizasi != true) ? null : (v) => _degistir(app, v),
        ),
        if (!app.kazaAlgilamaKullanilabilir)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              tx('Kaza algılama bu hesapta şu an kullanılamıyor. Rızanı geri alırsan kaza kayıtların silinir.',
                  'Crash detection is currently unavailable for this account. If you withdraw your consent, your crash records are deleted.'),
              style: const TextStyle(color: Renk.gri),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Renk.sos.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.info_outline_rounded, color: Renk.sos),
              const SizedBox(width: 10),
              Expanded(child: Text(kazaUyariMetni, style: const TextStyle(fontWeight: FontWeight.w700))),
            ]),
          ),
        ),
        for (final (ikon, metin) in [
          (
            Icons.sensors_rounded,
            tx('Ciddi bir darbe ve ardından aracın durduğu algılanırsa telefon "İyi misin?" diye sorar.',
                'If a severe impact followed by the vehicle stopping is detected, your phone asks "Are you OK?".'),
          ),
          (
            Icons.timer_outlined,
            tx('30 saniye içinde yanıt vermezsen ya da "Yardım çağır" dersen çemberlerine konumunla acil bildirim gider.',
                'If you don\'t respond within 30 seconds or choose "Call for help", your circles get an emergency alert with your location.'),
          ),
          (
            Icons.thumb_up_alt_outlined,
            tx('"İyiyim" dersen kimseye bir şey gitmez.', 'If you choose "I\'m OK", nothing is sent to anyone.'),
          ),
          (
            Icons.lock_outline_rounded,
            tx('Ham sensör verisi telefonundan çıkmaz. Kaza verisi sigortacıya verilmez, satılmaz.',
                'Raw sensor data never leaves your phone. Crash data is never shared with insurers or sold.'),
          ),
        ])
          ListTile(dense: true, leading: Icon(ikon, color: Renk.deniz), title: Text(metin)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextButton(onPressed: () => kazaRizasiMetniGoster(context), child: Text(tx('Rıza metnini oku', 'Read the consent text'))),
        ),
      ]),
    );
  }
}

/// Rıza metnini (karar istemeden) gösterir
Future<void> kazaRizasiMetniGoster(BuildContext context) => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tx('Kaza algılama', 'Crash detection')),
        content: SingleChildScrollView(child: Text(_rizaMetni)),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tx('Kapat', 'Close')))],
      ),
    );
