import 'package:flutter/foundation.dart';

/// Bildirime dokununca açılacak ekran. Şimdilik yalnızca afet bildirimleri yönlendirilir:
/// `afet_*` türleri ilgili çemberin afet ekranını açar. Diğer bildirimler uygulamayı açar.
///
/// Kaynaklar: push (FCM, uygulama kapalıyken ya da arka plandayken dokunulan bildirim) ve yerel
/// bildirimler (uygulama içi yoklama, ön planda gelen push). Ana ekran [bekleyen]'i dinler; oturum
/// açılmadan gelen dokunuş ana ekran kurulunca işlenir.
class BildirimYonlendirme {
  /// Açılmayı bekleyen afet ekranının çemberi
  static final bekleyen = ValueNotifier<int?>(null);

  /// Afet bildirimi türleri (sunucudaki Events türleriyle aynı)
  static const afetTurleri = {'afet_soru', 'afet_durum', 'afet_basladi', 'afet_iyi', 'afet_yardim', 'afet_duzeltme'};

  static bool afetTuru(String? tur) => tur != null && afetTurleri.contains(tur);

  /// Yerel bildirimin dokunma yükü: "afet:<çember>"; afet türü değilse null
  static String? yuk(String tur, int cemberId) => afetTuru(tur) ? 'afet:$cemberId' : null;

  /// Yerel bildirimin yükünden çember; afet yükü değilse null
  static int? yuktenCember(String? yuk) {
    if (yuk == null || !yuk.startsWith('afet:')) return null;
    return int.tryParse(yuk.substring(5));
  }

  /// Push verisinden (type, circle_id) çember; afet bildirimi değilse null
  static int? veridenCember(Map<String, dynamic> veri) {
    if (!afetTuru(veri['type']?.toString())) return null;
    final c = int.tryParse(veri['circle_id']?.toString() ?? '');
    return c == null || c <= 0 ? null : c;
  }

  /// Yerel bildirime dokunuldu
  static void yukDokunuldu(String? yuk) => _ac(yuktenCember(yuk));

  /// Push bildirimine dokunuldu
  static void veriDokunuldu(Map<String, dynamic> veri) => _ac(veridenCember(veri));

  static void _ac(int? cember) {
    if (cember == null) return;
    // Aynı çember yeniden gelse de dinleyiciler uyansın
    if (bekleyen.value == cember) bekleyen.value = null;
    bekleyen.value = cember;
  }

  /// Ana ekran isteği üstlendi
  static void islendi() => bekleyen.value = null;
}
