// Tam paket ekranları. Sunucudaki özellik bayrakları (feature_flags) açılınca görünür.
// Sohbet çalışır durumdadır; sürüş, kaza algılama ve abonelik altyapı + yer tutucu olarak hazırdır.
// Yol haritası: docs/TAM-PAKET.md

import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/dil.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _text = TextEditingController();
  final _messages = <Map<String, dynamic>>[];
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _load(newer: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load({bool newer = false}) async {
    final app = context.read<AppState>();
    final after = newer && _messages.isNotEmpty ? '?after_id=${_messages.last['id']}' : '';
    try {
      final r = await app.api.get('/circles/${app.selectedCircleId}/messages$after');
      final list = (r['messages'] as List).cast<Map<String, dynamic>>();
      if (!mounted) return;
      setState(() {
        if (!newer) _messages.clear();
        _messages.addAll(list);
      });
    } catch (_) {}
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    _text.clear();
    final app = context.read<AppState>();
    try {
      await app.api.post('/circles/${app.selectedCircleId}/messages', {'body': body});
      await _load(newer: true);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: Text(app.selectedCircle?.name ?? tx('Sohbet', 'Chat'))),
      body: Column(children: [
        Expanded(
          child: ListView.builder(
            reverse: true,
            padding: const EdgeInsets.all(12),
            itemCount: _messages.length,
            itemBuilder: (_, i) {
              final m = _messages[_messages.length - 1 - i];
              final mine = m['sender_id'] == app.user?.id;
              final at = DateTime.tryParse(m['created_at'] as String? ?? '')?.toLocal();
              return Align(
                alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  constraints: const BoxConstraints(maxWidth: 300),
                  decoration: BoxDecoration(
                    color: mine ? Renk.deniz : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (!mine) Text(m['sender_name'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w800, color: Renk.turkuaz, fontSize: 13)),
                    Text(m['body'] as String? ?? '', style: TextStyle(color: mine ? Colors.white : Renk.murekkep, fontSize: 15.5)),
                    if (at != null)
                      Text(DateFormat.Hm(Dil.kod).format(at), style: TextStyle(color: mine ? Colors.white70 : Renk.gri, fontSize: 11)),
                  ]),
                ),
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
            child: Row(children: [
              Expanded(child: TextField(controller: _text, minLines: 1, maxLines: 4, decoration: InputDecoration(hintText: tx('Mesaj yaz', 'Write a message')))),
              IconButton(onPressed: _send, icon: const Icon(Icons.send_rounded, color: Renk.deniz)),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _ComingSoon extends StatelessWidget {
  const _ComingSoon({required this.title, required this.icon, required this.points});

  final String title;
  final IconData icon;
  final List<String> points;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        Icon(icon, size: 64, color: Renk.turkuaz),
        const SizedBox(height: 16),
        Text(title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Renk.deniz)),
        const SizedBox(height: 12),
        for (final p in points)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.check_circle_rounded, color: Renk.turkuaz, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(p, style: const TextStyle(fontSize: 16, height: 1.4))),
            ]),
          ),
        const SizedBox(height: 16),
        Text(tx('Bu özellik geliştirme aşamasında.', 'This feature is still in development.'), style: const TextStyle(color: Renk.gri)),
      ]),
    );
  }
}

class DrivingScreen extends StatelessWidget {
  const DrivingScreen({super.key});

  @override
  Widget build(BuildContext context) => _ComingSoon(
        title: tx('Sürüş raporları', 'Driving reports'),
        icon: Icons.directions_car_rounded,
        points: [
          tx('Her yolculuğun başlangıcı, bitişi, mesafesi ve en yüksek hızı', 'Start, end, distance and top speed of every trip'),
          tx('Sert fren, ani hızlanma ve hız aşımı olayları', 'Hard braking, rapid acceleration and speeding events'),
          tx('Sürüş sırasında telefon kullanımı', 'Phone use while driving'),
          tx('Haftalık sürüş puanı', 'Weekly driving score'),
        ],
      );
}

class CrashDetectionScreen extends StatelessWidget {
  const CrashDetectionScreen({super.key});

  @override
  Widget build(BuildContext context) => _ComingSoon(
        title: tx('Kaza algılama', 'Crash detection'),
        icon: Icons.car_crash_rounded,
        points: [
          tx('Araçtayken ani darbe algılanınca telefon seni arar ve sorar', "If a sudden impact is detected while you're in a vehicle, your phone checks in with you"),
          tx('Yanıt vermezsen çemberine konumunla birlikte acil bildirim gider', "If you don't respond, your circle gets an emergency alert with your location"),
          tx('Yanlış alarmı tek dokunuşla iptal edebilirsin', 'You can cancel a false alarm with one tap'),
        ],
      );
}

class PremiumScreen extends StatelessWidget {
  const PremiumScreen({super.key});

  @override
  Widget build(BuildContext context) => _ComingSoon(
        title: 'Ailem Nerede? Premium',
        icon: Icons.workspace_premium_rounded,
        points: [
          tx('Tek abonelik tüm çemberi kapsar', 'One subscription covers the whole circle'),
          tx('30 yerine 90 günlük konum geçmişi', '90 days of location history instead of 30'),
          tx('Sınırsız yer tanımı', 'Unlimited places'),
          tx('Sürüş raporları ve kaza algılama', 'Driving reports and crash detection'),
        ],
      );
}
