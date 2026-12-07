import 'package:material_ui/material_ui.dart';

import '../l10n/dil.dart';
import '../services/guncelleme.dart';
import '../theme.dart';

/// Mağazada yeni sürüm varsa her ekranın üstünde ince bir "Güncelle" barı gösterir;
/// içerik barın altına itilir (haritanın üst düğmeleri örtülmez).
class GuncellemeKatmani extends StatelessWidget {
  const GuncellemeKatmani({super.key, required this.bilgi, required this.onGuncelle, required this.onKapat, required this.child});

  /// null: güncelleme yok ya da kullanıcı bu oturumda kapattı
  final GuncellemeBilgisi? bilgi;
  final VoidCallback onGuncelle;
  final VoidCallback onKapat;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final b = bilgi;
    if (b == null) return child;
    return Column(children: [
      Material(
        color: Renk.deniz,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
            child: Row(children: [
              const Icon(Icons.system_update_rounded, color: Renk.simit, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tx('Yeni sürüm hazır (${b.surum})', 'A new version is available (${b.surum})'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ),
              TextButton(
                onPressed: onGuncelle,
                style: TextButton.styleFrom(foregroundColor: Renk.simit, textStyle: const TextStyle(fontWeight: FontWeight.w800)),
                child: Text(tx('Güncelle', 'Update')),
              ),
              IconButton(
                onPressed: onKapat,
                tooltip: tx('Kapat', 'Close'),
                icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 20),
              ),
            ]),
          ),
        ),
      ),
      // Bar üstteki güvenli alanı kullandı; alttaki ekranlar onu yeniden boşluk saymasın
      Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: child)),
    ]);
  }
}
