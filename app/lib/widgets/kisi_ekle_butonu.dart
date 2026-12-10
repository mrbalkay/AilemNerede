import 'package:material_ui/material_ui.dart';

import '../l10n/dil.dart';
import '../theme.dart';

/// Haritadaki "Kişi ekle" düğmesi: SOS düğmesinin hemen altında, onunla aynı boyda yuvarlak
/// (turkuaz geçişli, beyaz çerçeveli) ve altında beyaz etiket. Haritanın rengi ne olursa olsun
/// okunsun diye etiket beyaz zeminde durur. Yuvarlağa da etikete de dokunmak [onTap]'i çağırır.
/// [onTap] null ise (çember yüklenmemiş) gri ve dokunulmaz.
///
/// OTA notu: yalnızca mağaza sürümünde zaten kullanılan simge ve renkler kullanılır (yeni bir
/// `Icons.*` simgesi yazı tipi dosyasını değiştirir ve Shorebird yamayı reddeder).
class KisiEkleButonu extends StatelessWidget {
  const KisiEkleButonu({super.key, required this.onTap});

  final VoidCallback? onTap;

  /// SOS düğmesiyle aynı ölçüler (widgets/sos.dart): 72'lik alan, 60'lık yuvarlak
  static const alan = 72.0;
  static const cap = 60.0;

  /// Etiketin en geniş hâli (büyük yazıda bundan genişse küçültülür)
  static const etiketGenisligi = 96.0;

  @override
  Widget build(BuildContext context) {
    final etiket = tx('Kişi ekle', 'Add person');
    final aktif = onTap != null;
    return Semantics(
      button: true,
      enabled: aktif,
      label: etiket,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: etiket,
        child: GestureDetector(
          // Etikete dokunmak da çalışsın (yuvarlak kendi dalgasıyla ayrıca yakalar)
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: alan,
                height: alan,
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: aktif ? const [Renk.turkuaz, Renk.deniz] : const [Renk.cizgi, Renk.gri],
                      ),
                      border: Border.all(color: Colors.white, width: 3),
                      boxShadow: [
                        BoxShadow(
                          color: aktif ? const Color(0x5517A398) : const Color(0x33000000),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: onTap,
                        child: const SizedBox(
                          width: cap,
                          height: cap,
                          child: Icon(Icons.person_add_alt_1_rounded, color: Colors.white, size: 30),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              // Büyük yazı ayarında etiket büyür ama sağdaki düğme sütununu genişletmez: en çok
              // [etiketGenisligi], sığmazsa küçülür
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: etiketGenisligi),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 6, offset: Offset(0, 2))],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      child: Text(
                        etiket,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(color: aktif ? Renk.deniz : Renk.gri, fontSize: 12, fontWeight: FontWeight.w800, height: 1.1),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
