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
import 'ota_bildirimi.dart';
import 'sade_olcek.dart';

/// SOS akışı: 5 saniyelik iptal edilebilir geri sayım, ardından konumla birlikte gönderim.
/// Harita sekmesindeki basılı tutulan SOS düğmesi ve sade görünümdeki "Yardım çağır" kullanır.
/// [sade]: büyük yazı, düz dil ("ailene") ve yalnızca dev "Vazgeç" düğmesi.
/// Geri sayım ve gönderim bitene kadar "Minik bir güncelleme var" bildirimi çıkmaz.
Future<void> sosGonder(BuildContext context, {bool sade = false}) =>
    KesintisizAlan.surerken(() => _sosGonder(context, sade: sade));

Future<void> _sosGonder(BuildContext context, {required bool sade}) async {
  HapticFeedback.heavyImpact();
  final send = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => sade ? const SadeOlcek(child: SosGeriSayim(sade: true)) : const SosGeriSayim(),
  );
  if (send != true || !context.mounted) return;
  final app = context.read<AppState>();
  try {
    final pos = await LocationService.sendNow();
    await app.api.post('/sos', {
      if (pos != null) 'lat': pos.latitude,
      if (pos != null) 'lng': pos.longitude,
      if (pos != null) 'accuracy': pos.accuracy,
    });
    await app.refreshDetail();
    if (context.mounted) {
      showInfo(
          context,
          sade
              ? tx('Yardım çağrın ailene iletildi.', 'Your call for help was sent to your family.')
              : tx('SOS gönderildi. Çemberindeki üyelere iletildi.', 'SOS sent to your circle.'));
    }
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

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
    await sosGonder(context);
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

/// SOS geri sayım penceresi: süre dolunca ya da "Hemen gönder"le (sade görünümde yok) true, iptalde false döner
class SosGeriSayim extends StatefulWidget {
  const SosGeriSayim({super.key, this.sade = false});

  /// Sade görünüm: düz dil, iptal düğmesi dev "Vazgeç"
  final bool sade;

  @override
  State<SosGeriSayim> createState() => _SosGeriSayimState();
}

class _SosGeriSayimState extends State<SosGeriSayim> {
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

  // Geri sayım sürerken "Minik bir güncelleme var" barı çıkmaz. Android geri tuşu / geri hareketi
  // geri sayımı sessizce iptal etmez: iptal yalnızca "İptal" / "Vazgeç" düğmesiyle olur.
  @override
  Widget build(BuildContext context) => PopScope(canPop: false, child: KesintisizAlan(child: _pencere(context)));

  Widget _pencere(BuildContext context) {
    final sade = widget.sade;
    const beyaz = TextStyle(color: Colors.white);
    return AlertDialog(
      backgroundColor: Renk.sos,
      // Sade görünümde yazı büyük: başlık ve metin kaydırılır, "Vazgeç" (actions) hep ekranda kalır
      scrollable: sade,
      title: Text(sade ? tx('Ailene yardım çağrısı gidiyor', 'Calling your family for help') : tx('SOS gönderiliyor', 'Sending SOS'),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('$_left', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 72, fontWeight: FontWeight.w900)),
        Text(
            sade
                ? tx('Konumun da ailene gönderilecek.', 'Your location will be sent to your family too.')
                : tx('Acil uyarın ve konumun çemberlerine gönderilecek.', 'Your emergency alert and location will be sent to your circles.'),
            textAlign: TextAlign.center,
            style: beyaz),
        const SizedBox(height: 8),
        Text(tx('Hayati tehlikede önce 112\'yi ara.', 'If your life is in danger, call your local emergency number first.'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      ]),
      // Sade: yanlış dokunuşa karşı yalnızca tüm genişlikte dev "Vazgeç"; hemen gönderme düğmesi yok
      // (geri sayım kendiliğinden gönderir)
      actions: sade
          ? [
              Semantics(
                button: true,
                label: tx('Vazgeç: yardım çağrısını gönderme', "Cancel: don't send the call for help"),
                excludeSemantics: true,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Renk.sos,
                    minimumSize: const Size.fromHeight(80),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    textStyle: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
                  ),
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(tx('Vazgeç', 'Cancel')),
                ),
              ),
            ]
          : [
              TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tx('Hemen gönder', 'Send now'), style: beyaz)),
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
