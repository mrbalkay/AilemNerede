// Çember sohbeti. Sunucudaki chat bayrağı (feature_flags) açılınca görünür.
// Paketler (Pro, Gold) lib/screens/paketler altında.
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
