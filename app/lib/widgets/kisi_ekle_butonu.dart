import 'package:material_ui/material_ui.dart';

import '../l10n/dil.dart';
import '../theme.dart';

/// Haritadaki "Kişi ekle" düğmesi: SOS düğmesinin hemen altında, turkuaz geçişli, beyaz
/// çerçeveli yuvarlak ve altında beyaz zeminli etiket (haritanın rengi ne olursa olsun okunur).
/// Yuvarlağa da etikete de dokunmak [onTap]'i çağırır. [onTap] null ise (çember yüklenmemiş)
/// gri ve dokunulmaz. SOS'tan biraz küçüktür (SOS asıl düğme) ve sağdaki sütunu genişletmez:
/// en geniş hâli SOS'un genişliği ([genislik]).
///
/// OTA notu: yalnızca mağaza sürümünde zaten kullanılan simge ve renkler kullanılır (yeni bir
/// `Icons.*` simgesi yazı tipi dosyasını değiştirir ve Shorebird yamayı reddeder).
class KisiEkleButonu extends StatelessWidget {
  const KisiEkleButonu({super.key, required this.onTap});

  final VoidCallback? onTap;

  /// Yuvarlağın çapı (beyaz çerçeve dahil)
  static const cap = 56.0;

  /// En geniş hâl: SOS düğmesinin alanı (widgets/sos.dart, 72). Etiket sığmazsa küçülür.
  static const genislik = 72.0;

  @override
  Widget build(BuildContext context) => EtiketliYuvarlakDugme(
    etiket: tx('Kişi ekle', 'Add person'),
    simge: Icons.person_add_alt_1_rounded,
    renkler: const [Renk.parlak, Renk.turkuaz],
    golge: const Color(0x550A7A70),
    onTap: onTap,
  );
}

/// Haritanın sağ sütunundaki etiketli yuvarlak düğme ([KisiEkleButonu], [DepremDuduguButonu]):
/// geçişli, beyaz çerçeveli yuvarlak ve altında beyaz zeminli etiket. En geniş hâli
/// [KisiEkleButonu.genislik]; büyük yazıda etiket küçülür.
class EtiketliYuvarlakDugme extends StatelessWidget {
  const EtiketliYuvarlakDugme({
    super.key,
    required this.etiket,
    required this.simge,
    required this.renkler,
    required this.golge,
    required this.onTap,
    this.anlam,
  });

  final String etiket;
  final IconData simge;

  /// Etkinken geçiş renkleri (sol üstten sağ alta)
  final List<Color> renkler;
  final Color golge;
  final VoidCallback? onTap;

  /// Ekran okuyucu etiketi; yoksa [etiket]
  final String? anlam;

  static const cap = KisiEkleButonu.cap;
  static const genislik = KisiEkleButonu.genislik;

  @override
  Widget build(BuildContext context) {
    final aktif = onTap != null;
    return Semantics(
      button: true,
      enabled: aktif,
      label: anlam ?? etiket,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: anlam ?? etiket,
        child: GestureDetector(
          // Etikete dokunmak da çalışsın (yuvarlak kendi dalgasıyla ayrıca yakalar)
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: genislik),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: aktif ? renkler : const [Renk.cizgi, Renk.gri],
                    ),
                    border: Border.all(color: Colors.white, width: 3),
                    boxShadow: [
                      BoxShadow(
                        color: aktif ? golge : const Color(0x33000000),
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
                      child: SizedBox(
                        width: cap,
                        height: cap,
                        child: Icon(simge, color: Colors.white, size: 28),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                // Büyük yazı ayarında etiket büyür ama [genislik]'ten genişse küçülür
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 6, offset: Offset(0, 2))],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      child: Text(
                        etiket,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(color: aktif ? renkler.last : Renk.gri, fontSize: 11, fontWeight: FontWeight.w800, height: 1.1),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
