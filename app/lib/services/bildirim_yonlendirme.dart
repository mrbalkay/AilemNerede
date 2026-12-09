import 'package:flutter/foundation.dart';

/// Bildirime dokununca açılacak ekran: `afet_*` türleri ilgili çemberin afet ekranını, kaza
/// bildirimi (crash_detected) ve SOS kişiyi haritada açar. Diğer bildirimler uygulamayı açar.
///
/// Kaynaklar: push (FCM, uygulama kapalıyken ya da arka plandayken dokunulan bildirim) ve yerel
/// bildirimler (uygulama içi yoklama, ön planda gelen push). Ana ekran [bekleyen]'i dinler; oturum
/// açılmadan gelen dokunuş ana ekran kurulunca işlenir.
class BildirimYonlendirme {
  /// Açılmayı bekleyen afet ekranının çemberi
  static final bekleyen = ValueNotifier<int?>(null);

  /// Haritada gösterilmeyi bekleyen üye (kaza bildirimi)
  static final bekleyenUye = ValueNotifier<({int cember, int uye})?>(null);

  /// Dokununca kişiyi haritada açan türler (kaza ve SOS: gönderen kişi)
  static const uyeTurleri = {'crash_detected', 'sos'};

  /// Afet bildirimi türleri (sunucudaki Events türleriyle aynı)
  static const afetTurleri = {'afet_soru', 'afet_durum', 'afet_basladi', 'afet_iyi', 'afet_yardim', 'afet_duzeltme'};

  static bool afetTuru(String? tur) => tur != null && afetTurleri.contains(tur);

  /// Yerel bildirimin dokunma yükü: "afet:<çember>" ya da (kaza, SOS) "uye:<çember>:<üye>"; yoksa null
  static String? yuk(String tur, int cemberId, {int? uyeId}) {
    if (afetTuru(tur)) return 'afet:$cemberId';
    if (uyeTurleri.contains(tur) && uyeId != null) return 'uye:$cemberId:$uyeId';
    return null;
  }

  /// Yerel bildirimin yükünden çember ve üye; üye yükü değilse null
  static ({int cember, int uye})? yuktenUye(String? yuk) {
    final p = yuk?.split(':');
    if (p == null || p.length != 3 || p[0] != 'uye') return null;
    final c = int.tryParse(p[1]), u = int.tryParse(p[2]);
    return c == null || u == null ? null : (cember: c, uye: u);
  }

  /// Push verisinden (type, circle_id, actor_id) çember ve üye; kaza ya da SOS bildirimi değilse null
  static ({int cember, int uye})? veridenUye(Map<String, dynamic> veri) {
    if (!uyeTurleri.contains(veri['type']?.toString())) return null;
    final c = int.tryParse(veri['circle_id']?.toString() ?? ''), u = int.tryParse(veri['actor_id']?.toString() ?? '');
    return c == null || u == null || c <= 0 || u <= 0 ? null : (cember: c, uye: u);
  }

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
  static void yukDokunuldu(String? yuk) {
    _ac(yuktenCember(yuk));
    _uyeAc(yuktenUye(yuk));
  }

  /// Push bildirimine dokunuldu
  static void veriDokunuldu(Map<String, dynamic> veri) {
    _ac(veridenCember(veri));
    _uyeAc(veridenUye(veri));
  }

  static void _uyeAc(({int cember, int uye})? u) {
    if (u == null) return;
    if (bekleyenUye.value == u) bekleyenUye.value = null;
    bekleyenUye.value = u;
  }

  static void _ac(int? cember) {
    if (cember == null) return;
    // Aynı çember yeniden gelse de dinleyiciler uyansın
    if (bekleyen.value == cember) bekleyen.value = null;
    bekleyen.value = cember;
  }

  /// Ana ekran isteği üstlendi
  static void islendi() => bekleyen.value = null;

  /// Ana ekran üye isteğini üstlendi
  static void uyeIslendi() => bekleyenUye.value = null;
}
