// Sürüş raporu (Pro): üyenin yolculukları, toplam km, toplam süre ve en yüksek hız.
// Yolculuklar yalnızca üyenin yolculuk özeti rızasıyla oluşur.

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../api/api.dart';
import '../../api/models.dart';
import '../../l10n/dil.dart';
import '../../state/app_state.dart';
import '../../theme.dart';

String kmMetni(int metre) {
  final km = metre / 1000;
  return '${NumberFormat(km >= 100 ? '#,##0' : '#,##0.0', Dil.kod).format(km)} km';
}

String sureMetni(int saniye) {
  final dk = (saniye / 60).round();
  if (dk < 60) return tx('$dk dk', '$dk min');
  final sa = dk ~/ 60;
  final kalan = dk % 60;
  return kalan == 0 ? tx('$sa sa', '$sa h') : tx('$sa sa $kalan dk', '$sa h $kalan min');
}

class SurusRaporuEkrani extends StatefulWidget {
  const SurusRaporuEkrani({super.key, required this.circleId, required this.uye});

  final int circleId;
  final Member uye;

  @override
  State<SurusRaporuEkrani> createState() => _SurusRaporuEkraniState();
}

class _SurusRaporuEkraniState extends State<SurusRaporuEkrani> {
  SurusRaporu? _rapor;
  String? _hata;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    try {
      final r = await context.read<AppState>().api.get('/circles/${widget.circleId}/members/${widget.uye.id}/trips');
      if (mounted) setState(() => _rapor = SurusRaporu.fromJson(r));
    } on ApiException catch (e) {
      if (mounted) setState(() => _hata = e.message);
    }
  }

  Widget _kutu(String etiket, String deger) => Expanded(
        child: Container(
          margin: const EdgeInsets.all(4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Renk.kagit, borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(etiket, style: const TextStyle(fontSize: 12, color: Renk.gri)),
            const SizedBox(height: 4),
            Text(deger, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Renk.deniz)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final r = _rapor;
    final hiz = NumberFormat('#,##0', Dil.kod);
    return Scaffold(
      appBar: AppBar(title: Text(tx('${widget.uye.name} · Sürüş raporu', '${widget.uye.name} · Driving report'))),
      body: _hata != null
          ? Padding(padding: const EdgeInsets.all(24), child: Text(_hata!, style: const TextStyle(fontSize: 16)))
          : r == null
              ? const Center(child: CircularProgressIndicator())
              : !r.riza
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        tx('${widget.uye.name} yolculuk özetlerini paylaşmıyor. Kendisi "Ben > Hesap ayarları" bölümünden açabilir.',
                            "${widget.uye.name} doesn't share trip summaries. They can turn it on in Me > Account settings."),
                        style: const TextStyle(fontSize: 16, height: 1.4),
                      ),
                    )
                  : ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 32), children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                        child: Text(tx('Son ${r.gun} gün', 'Last ${r.gun} days'), style: const TextStyle(color: Renk.gri)),
                      ),
                      Row(children: [
                        _kutu(tx('Yolculuk', 'Trips'), '${r.yolculukSayisi}'),
                        _kutu(tx('Toplam', 'Distance'), kmMetni(r.toplamM)),
                      ]),
                      Row(children: [
                        _kutu(tx('Süre', 'Time'), sureMetni(r.toplamSn)),
                        _kutu(tx('En yüksek hız', 'Top speed'), r.enHizKmh != null ? '${hiz.format(r.enHizKmh)} ${tx('km/sa', 'km/h')}' : '–'),
                      ]),
                      const SizedBox(height: 12),
                      if (r.yolculuklar.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(tx('Bu dönemde yolculuk yok.', 'No trips in this period.'), style: const TextStyle(color: Renk.gri)),
                        ),
                      for (final y in r.yolculuklar)
                        ListTile(
                          leading: const Icon(Icons.directions_car_rounded, color: Renk.turkuaz),
                          title: Text('${DateFormat.MMMd(Dil.kod).format(y.basladi)} · ${DateFormat.Hm(Dil.kod).format(y.basladi)}–${DateFormat.Hm(Dil.kod).format(y.bitti)}'),
                          subtitle: Text([
                            kmMetni(y.mesafeM),
                            sureMetni(y.sureSn),
                            if (y.enHizKmh != null) tx('en yüksek ${hiz.format(y.enHizKmh)} km/sa', 'top ${hiz.format(y.enHizKmh)} km/h'),
                          ].join(' · ')),
                        ),
                    ]),
    );
  }
}
