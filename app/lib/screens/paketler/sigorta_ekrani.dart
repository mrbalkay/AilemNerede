// Gold ön gösterimi: beş kısa soru ve sana özel sigorta önerileri. Yanıtlar telefonda kalır.

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/dil.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import 'sigorta_onerileri.dart';
import 'teklif_talebi_ekrani.dart';

class SigortaEkrani extends StatefulWidget {
  const SigortaEkrani({super.key});

  @override
  State<SigortaEkrani> createState() => _SigortaEkraniState();
}

class _SigortaEkraniState extends State<SigortaEkrani> {
  var _y = const SigortaYanitlari();

  Widget _evet(String soru, bool deger, void Function(bool) degisti) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(soru),
        value: deger,
        onChanged: (v) => setState(() => degisti(v)),
      );

  @override
  Widget build(BuildContext context) {
    final sigorta = context.watch<AppState>().sigorta;
    final oneriler = sigortaOnerileri(_y);
    return Scaffold(
      appBar: AppBar(title: Text(tx('Sigorta önerileri', 'Insurance suggestions'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Text(tx('Beş kısa soru. Yanıtların yalnızca bu telefonda kalır; bize ya da acenteye gönderilmez.',
            'Five short questions. Your answers stay on this phone only; they are not sent to us or to the agency.'),
            style: const TextStyle(color: Renk.gri, height: 1.4)),
        const SizedBox(height: 8),
        _evet(tx('Aracın var mı?', 'Do you have a car?'), _y.aracVar, (v) => _y = _y.kopya(aracVar: v)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tx('Oturduğun ev', 'The home you live in'), style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 6),
            SegmentedButton<EvDurumu>(
              segments: [
                ButtonSegment(value: EvDurumu.sahibi, label: Text(tx('Benim', 'I own it'))),
                ButtonSegment(value: EvDurumu.kiraci, label: Text(tx('Kira', 'Renting'))),
                ButtonSegment(value: EvDurumu.yok, label: Text(tx('Diğer', 'Other'))),
              ],
              selected: {_y.ev},
              onSelectionChanged: (s) => setState(() => _y = _y.kopya(ev: s.first)),
            ),
          ]),
        ),
        _evet(tx('Çocuğun var mı?', 'Do you have children?'), _y.cocukVar, (v) => _y = _y.kopya(cocukVar: v)),
        _evet(tx('Yurt dışına seyahat eder misin?', 'Do you travel abroad?'), _y.yurtDisiSeyahat, (v) => _y = _y.kopya(yurtDisiSeyahat: v)),
        _evet(tx('Özel sağlık sigortan var mı?', 'Do you have private health insurance?'), _y.ozelSaglikVar, (v) => _y = _y.kopya(ozelSaglikVar: v)),
        const Divider(height: 32),
        Text(tx('Sana önerilenler', 'Suggested for you'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Renk.deniz)),
        const SizedBox(height: 8),
        if (oneriler.isEmpty)
          Text(tx('Yanıtlarına göre şu an öne çıkan bir sigorta yok.', 'Based on your answers, nothing stands out right now.'), style: const TextStyle(color: Renk.gri)),
        for (final o in oneriler)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(sigortaAdi(o.tur), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
                  Text(oncelikAdi(o.oncelik),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: o.oncelik == Oncelik.zorunlu ? Renk.sos : Renk.turkuaz)),
                ]),
                const SizedBox(height: 6),
                for (final n in o.nedenler) Text(n, style: const TextStyle(color: Renk.gri, height: 1.35)),
                if (sigorta.available)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TeklifTalebiEkrani(tur: o.tur))),
                      child: Text(tx('Teklif iste', 'Request a quote')),
                    ),
                  ),
              ]),
            ),
          ),
        const SizedBox(height: 8),
        Text(
          tx('Bu öneriler genel bilgilendirmedir, sigorta tavsiyesi değildir. Teminat ve koşullar poliçeye göre değişir.',
              "These suggestions are general information, not insurance advice. Cover and terms depend on the policy."),
          style: const TextStyle(fontSize: 12, color: Renk.gri),
        ),
        if (!sigorta.available) ...[
          const SizedBox(height: 8),
          Text(tx('Uygulamadan teklif isteme yakında.', 'Requesting quotes in the app is coming soon.'),
              style: const TextStyle(fontSize: 12, color: Renk.gri, fontWeight: FontWeight.w700)),
        ],
      ]),
    );
  }
}
