import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/models.dart';
import '../l10n/dil.dart';
import '../services/location_service.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'common.dart';

/// SOS butonu: yanlışlıkla basılmasın diye 2 saniye basılı tutulur, ardından 5 saniyelik
/// iptal edilebilir geri sayım başlar.
class SosButton extends StatefulWidget {
  const SosButton({super.key});

  @override
  State<SosButton> createState() => _SosButtonState();
}

class _SosButtonState extends State<SosButton> with SingleTickerProviderStateMixin {
  late final _hold = AnimationController(vsync: this, duration: const Duration(seconds: 2))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _trigger();
    });

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  Future<void> _trigger() async {
    _hold.reset();
    HapticFeedback.heavyImpact();
    final send = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => const _SosCountdown());
    if (send != true || !mounted) return;
    final app = context.read<AppState>();
    try {
      final pos = await LocationService.sendNow();
      await app.api.post('/sos', {
        if (pos != null) 'lat': pos.latitude,
        if (pos != null) 'lng': pos.longitude,
        if (pos != null) 'accuracy': pos.accuracy,
      });
      await app.refreshDetail();
      if (mounted) showInfo(context, tx('SOS gönderildi. Çemberindeki herkese bildirim gitti.', 'SOS sent. Everyone in your circle has been notified.'));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tx('SOS. Göndermek için 2 saniye basılı tutun.', 'SOS. Press and hold for 2 seconds to send.'),
      child: GestureDetector(
        onTapDown: (_) => _hold.forward(),
        onTapUp: (_) => _hold.reverse(),
        onTapCancel: () => _hold.reverse(),
        onTap: () => showInfo(context, tx('SOS için butonu 2 saniye basılı tut.', 'Press and hold the button for 2 seconds to send an SOS.')),
        child: AnimatedBuilder(
          animation: _hold,
          builder: (_, _) => Stack(alignment: Alignment.center, children: [
            SizedBox(
              width: 72,
              height: 72,
              child: CircularProgressIndicator(value: _hold.value, strokeWidth: 5, color: Renk.sos, backgroundColor: Colors.white),
            ),
            Container(
              width: 60,
              height: 60,
              decoration: const BoxDecoration(
                color: Renk.sos,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: Color(0x55E5484D), blurRadius: 12, offset: Offset(0, 4))],
              ),
              alignment: Alignment.center,
              child: const Text('SOS', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18, letterSpacing: 1)),
            ),
          ]),
        ),
      ),
    );
  }
}

class _SosCountdown extends StatefulWidget {
  const _SosCountdown();

  @override
  State<_SosCountdown> createState() => _SosCountdownState();
}

class _SosCountdownState extends State<_SosCountdown> {
  int _left = 5;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_left <= 1) {
        t.cancel();
        Navigator.of(context).pop(true);
      } else {
        setState(() => _left--);
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Renk.sos,
      title: Text(tx('SOS gönderiliyor', 'Sending SOS'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('$_left', style: const TextStyle(color: Colors.white, fontSize: 72, fontWeight: FontWeight.w900)),
        Text(tx('Çemberlerindeki herkese acil bildirim ve konumun gidecek.', 'Everyone in your circles will get an emergency alert with your location.'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
        const SizedBox(height: 8),
        Text(tx('Hayati tehlikede önce 112\'yi ara.', 'If your life is in danger, call your local emergency number first.'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tx('Hemen gönder', 'Send now'), style: const TextStyle(color: Colors.white))),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Renk.sos, minimumSize: const Size(120, 48)),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(tx('İptal', 'Cancel')),
        ),
      ],
    );
  }
}

/// Başka bir üyenin aktif SOS'u
class SosBanner extends StatelessWidget {
  const SosBanner({super.key, required this.member, required this.onShow});

  final Member member;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    return Material(
      color: Renk.sos,
      borderRadius: BorderRadius.circular(16),
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(children: [
          const Icon(Icons.warning_amber_rounded, color: Colors.white),
          const SizedBox(width: 10),
          Expanded(
            child: Text(tx('${member.name} yardım istiyor!', '${member.name} needs help!'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          TextButton(onPressed: onShow, child: Text(tx('Göster', 'Show'), style: const TextStyle(color: Colors.white))),
          TextButton(
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: Text(tx('SOS kapatılsın mı?', 'Close this SOS?')),
                  content: Text(tx('${member.name} ile ilgilendiğini çemberin görecek.', 'Your circle will see that you\'re helping ${member.name}.')),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tx('Vazgeç', 'Cancel'))),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tx('İlgileniyorum', 'I\'m on it'))),
                  ],
                ),
              );
              if (ok != true) return;
              try {
                await app.api.post('/sos/${member.sosId}/resolve');
                await app.refreshDetail();
              } catch (e) {
                if (context.mounted) showError(context, e);
              }
            },
            child: Text(tx('İlgileniyorum', 'I\'m on it'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
    );
  }
}

/// Kendi aktif SOS'um: "Güvendeyim" ile iptal
class MySosBanner extends StatelessWidget {
  const MySosBanner({super.key, required this.sosId});

  final int sosId;

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(children: [
          const Icon(Icons.sos_rounded, color: Renk.sos),
          const SizedBox(width: 10),
          Expanded(child: Text(tx('SOS uyarın aktif', 'Your SOS alert is active'), style: const TextStyle(fontWeight: FontWeight.w800, color: Renk.sos))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
            onPressed: () async {
              try {
                await app.api.post('/sos/$sosId/resolve');
                await app.refreshDetail();
              } catch (e) {
                if (context.mounted) showError(context, e);
              }
            },
            child: Text(tx('Güvendeyim', 'I\'m safe')),
          ),
        ]),
      ),
    );
  }
}
