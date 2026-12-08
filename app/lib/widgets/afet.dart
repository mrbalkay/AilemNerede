import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../l10n/dil.dart';
import '../theme.dart';

/// Afet modu renkleri: iyi yeşil, yardım kırmızı, bekleniyor gri, bant turuncu
abstract final class AfetRenk {
  static const iyi = Color(0xFF2E8B57);
  static const yardim = Renk.sos;
  static const bekliyor = Color(0xFF7A8A87);
  static const bant = Color(0xFFD9692B);
  static const deneme = Color(0xFF8A5A00);
}

/// Afet ekranlarındaki zorunlu uyarı metni
String get afetUyariMetni => tx(
      "Bu bir erken uyarı sistemi değildir. Deprem bilgisi AFAD'ın yayımladığı resmî veridir. Acil durumda 112'yi arayın.",
      'This is not an early warning system. Earthquake information is official data published by AFAD. In an emergency, call 112.',
    );

/// "Kaynak: AFAD Deprem Dairesi Başkanlığı" (kurum adı çevrilmez)
String afadKaynak([String? atif]) => tx('Kaynak: ${atif ?? Deprem.afadAtfi}', 'Source: ${atif ?? Deprem.afadAtfi}');

/// Toplanma alanlarının kaynak atıfları (CC BY 4.0 verinin gösterildiği yerde atıf ister): her
/// kaynak bir kez, "Kaynak:" öneki yoksa eklenir, boş atıf atlanır. Hazırlık ve afet ekranı kullanır.
List<String> toplanmaAtiflari(Iterable<ToplanmaAlani> alanlar) => [
      for (final at in {
        for (final a in alanlar)
          if (a.attribution?.trim() case final t? when t.isNotEmpty) t,
      })
        at.startsWith('Kaynak') || at.startsWith('Source') ? at : tx('Kaynak: $at', 'Source: $at'),
    ];

/// SS:dd (yerel saat)
String saatMetni(DateTime t) {
  final y = t.toLocal();
  return '${y.hour.toString().padLeft(2, '0')}:${y.minute.toString().padLeft(2, '0')}';
}

/// GG.AA.YYYY (yerel)
String tarihMetni(DateTime t) {
  final y = t.toLocal();
  return '${y.day.toString().padLeft(2, '0')}.${y.month.toString().padLeft(2, '0')}.${y.year}';
}

/// Bugün değilse tarihle birlikte saat
String zamanMetni(DateTime t, {DateTime? simdi}) {
  final y = t.toLocal(), s = (simdi ?? DateTime.now()).toLocal();
  final bugun = y.year == s.year && y.month == s.month && y.day == s.day;
  return bugun ? saatMetni(y) : '${tarihMetni(y)} ${saatMetni(y)}';
}

/// Üyenin afet durumu: renk, simge ve metin birlikte (yalnızca renge dayanılmaz)
({Color renk, IconData simge, String metin}) afetDurumu(AfetUye? u) {
  if (u == null) return (renk: AfetRenk.bekliyor, simge: Icons.help_outline_rounded, metin: tx('Bilgi yok', 'No information'));
  if (u.iyi) return (renk: AfetRenk.iyi, simge: Icons.check_circle_rounded, metin: tx('İyi', 'Safe'));
  if (u.yardim) return (renk: AfetRenk.yardim, simge: Icons.sos_rounded, metin: tx('Yardım lazım', 'Needs help'));
  if (u.asked) return (renk: AfetRenk.bekliyor, simge: Icons.schedule_rounded, metin: tx('Yanıt bekleniyor', 'Waiting for reply'));
  return (renk: AfetRenk.bekliyor, simge: Icons.remove_circle_outline_rounded, metin: tx('Sorulmadı (etki alanı dışında)', 'Not asked (outside the affected area)'));
}

/// Durum rozeti: simge + metin
class AfetDurumRozeti extends StatelessWidget {
  const AfetDurumRozeti({super.key, required this.uye});

  final AfetUye? uye;

  @override
  Widget build(BuildContext context) {
    final d = afetDurumu(uye);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(d.simge, size: 18, color: d.renk),
      const SizedBox(width: 4),
      Flexible(child: Text(d.metin, style: TextStyle(color: d.renk, fontWeight: FontWeight.w800))),
    ]);
  }
}

/// "DENEME" etiketi
class DenemeEtiketi extends StatelessWidget {
  const DenemeEtiketi({super.key, this.buyuk = false});

  final bool buyuk;

  @override
  Widget build(BuildContext context) => Semantics(
        label: tx('Deneme: gerçek bir afet bildirimi değil', 'Test: not a real emergency alert'),
        excludeSemantics: true,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: buyuk ? 12 : 8, vertical: buyuk ? 6 : 2),
          decoration: BoxDecoration(color: const Color(0xFFFFE9B0), borderRadius: BorderRadius.circular(8), border: Border.all(color: AfetRenk.deneme)),
          child: Text(tx('DENEME', 'TEST'), style: TextStyle(color: AfetRenk.deneme, fontWeight: FontWeight.w900, letterSpacing: 1, fontSize: buyuk ? 16 : 12)),
        ),
      );
}

/// Bant metni: "Afet modu · 3/5 yanıt"
String afetBantMetni(AfetKontrol k) => tx('Afet modu · ${k.yanitSayisi}/${k.askedCount} yanıt', 'Emergency mode · ${k.yanitSayisi}/${k.askedCount} replied');

/// Harita sekmesinde SOS bandının altındaki afet bandı: yardım isteyen varsa kırmızı, yoksa turuncu
class AfetBandi extends StatelessWidget {
  const AfetBandi({super.key, required this.kontrol, required this.onTap});

  final AfetKontrol kontrol;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final yardim = kontrol.helpCount > 0;
    final renk = yardim ? AfetRenk.yardim : AfetRenk.bant;
    final metin = afetBantMetni(kontrol);
    final ek = yardim ? tx(' · ${kontrol.helpCount} yardım istiyor', ' · ${kontrol.helpCount} need help') : '';
    return Semantics(
      button: true,
      label: '${kontrol.isTest ? '${tx('Deneme', 'Test')}. ' : ''}$metin$ek. ${tx('Afet ekranını aç', 'Open the emergency screen')}',
      excludeSemantics: true,
      child: Material(
        color: renk,
        borderRadius: BorderRadius.circular(16),
        elevation: 4,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              child: Row(children: [
                Icon(yardim ? Icons.sos_rounded : Icons.health_and_safety_rounded, color: Colors.white),
                const SizedBox(width: 10),
                if (kontrol.isTest) ...[const DenemeEtiketi(), const SizedBox(width: 8)],
                Expanded(
                  child: Text('$metin$ek', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15.5)),
                ),
                const Icon(Icons.chevron_right_rounded, color: Colors.white),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Uyarı metni ve (deprem varsa) AFAD atfı
class AfetUyarisi extends StatelessWidget {
  const AfetUyarisi({super.key, this.atif = true});

  /// "Kaynak: AFAD ..." satırı da gösterilsin
  final bool atif;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: Renk.cizgi)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.info_outline_rounded, color: Renk.gri),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(afetUyariMetni, style: const TextStyle(color: Renk.murekkep, height: 1.35)),
              if (atif) ...[
                const SizedBox(height: 6),
                Text(afadKaynak(), style: const TextStyle(color: Renk.gri, fontSize: 12.5, fontWeight: FontWeight.w600)),
              ],
            ]),
          ),
        ]),
      );
}

/// Deprem özeti: büyüklük, yer, AFAD saati (yerel saatle) ve atıf
class DepremOzeti extends StatelessWidget {
  const DepremOzeti({super.key, required this.deprem});

  final Deprem deprem;

  @override
  Widget build(BuildContext context) {
    final t = deprem.occurredAt;
    return Semantics(
      container: true,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 64,
          height: 64,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: AfetRenk.bant, borderRadius: BorderRadius.circular(14)),
          child: Text(deprem.buyuklukMetni, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(deprem.location.isEmpty ? tx('Deprem', 'Earthquake') : deprem.location,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Renk.deniz)),
            const SizedBox(height: 2),
            Text(
              [
                tx('Büyüklük ${deprem.buyuklukMetni}${deprem.magType == null ? '' : ' (${deprem.magType})'}', 'Magnitude ${deprem.buyuklukMetni}${deprem.magType == null ? '' : ' (${deprem.magType})'}'),
                if (t != null) tx('Saat ${zamanMetni(t)} (yerel)', 'Time ${zamanMetni(t)} (local)'),
                if (deprem.depthKm != null) tx('Derinlik ${deprem.depthKm!.toStringAsFixed(1)} km', 'Depth ${deprem.depthKm!.toStringAsFixed(1)} km'),
              ].join(' · '),
              style: const TextStyle(color: Renk.murekkep),
            ),
            const SizedBox(height: 4),
            Text(afadKaynak(deprem.attribution), style: const TextStyle(color: Renk.gri, fontSize: 12.5, fontWeight: FontWeight.w600)),
          ]),
        ),
      ]),
    );
  }
}
