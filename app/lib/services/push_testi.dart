import '../l10n/dil.dart';

/// POST /me/push-test yanıtındaki bir cihazın sonucu (jeton sunucudan dönmez)
class PushTestCihazi {
  const PushTestCihazi({required this.platform, this.surum, this.buCihaz = false, required this.ok, required this.durum, this.hata});

  factory PushTestCihazi.fromJson(Map<String, dynamic> j) => PushTestCihazi(
        platform: j['platform']?.toString() ?? '',
        surum: j['app_version']?.toString(),
        buCihaz: j['current'] == true,
        ok: j['ok'] == true,
        durum: (j['status'] as num?)?.toInt() ?? 0,
        hata: j['error']?.toString(),
      );

  final String platform;
  final String? surum;

  /// Denemeyi yapan cihaz (bu telefon); eski sunucu göndermez: false
  final bool buCihaz;
  final bool ok;

  /// FCM'in HTTP durumu; ağ hatasında 0
  final int durum;

  /// FCM hata kodu (UNREGISTERED, THIRD_PARTY_AUTH_ERROR…), NETWORK, SERVER_CONFIG, AUTH_TOKEN ya da SKIPPED
  final String? hata;
}

/// Bildirim denemesinin sonucu (Ben > Hesap ayarları > Bildirimler > "Test bildirimi gönder")
class PushTestSonucu {
  const PushTestSonucu({
    required this.fcmAcik,
    required this.riza,
    required this.cihaz,
    required this.jetonlu,
    this.buCihazJetonlu,
    required this.sonuclar,
  });

  factory PushTestSonucu.fromJson(Map<String, dynamic> j) => PushTestSonucu(
        fcmAcik: j['fcm_enabled'] == true,
        riza: j['consent'] == true,
        cihaz: (j['devices'] as num?)?.toInt() ?? 0,
        jetonlu: (j['with_token'] as num?)?.toInt() ?? 0,
        buCihazJetonlu: j['current_has_token'] is bool ? j['current_has_token'] as bool : null,
        sonuclar: [
          for (final r in (j['results'] as List?) ?? const [])
            if (r is Map) PushTestCihazi.fromJson(r.cast<String, dynamic>()),
        ],
      );

  /// Sunucuda Firebase açık
  final bool fcmAcik;

  /// Sunucudaki push_abroad rızası
  final bool riza;

  /// Web dışı cihaz sayısı
  final int cihaz;

  /// Bildirim jetonu kayıtlı cihaz sayısı
  final int jetonlu;

  /// Bu telefonun jetonu sunucuda var mı; sunucu bu telefonu tanımıyorsa ya da eski sunucuysa null
  final bool? buCihazJetonlu;
  final List<PushTestCihazi> sonuclar;

  /// Bu telefonun sonucu (sunucu bu telefona gönderdiyse)
  PushTestCihazi? get buCihaz => sonuclar.where((s) => s.buCihaz).firstOrNull;

  /// Bildirim kaydı olmayan (jetonsuz) cihaz sayısı
  int get kayitsiz => cihaz > jetonlu ? cihaz - jetonlu : 0;

  /// Deneme başarılı: bu telefon biliniyorsa ona gitti; bilinmiyorsa (eski sunucu) hepsine gitti
  bool get basarili {
    final bu = buCihaz;
    if (bu != null) return bu.ok;
    if (buCihazJetonlu == false) return false;
    return sonuclar.isNotEmpty && sonuclar.every((s) => s.ok);
  }

  /// Sunucu bu telefonun jetonunu kayıtsız bulup sildi: yeniden kayıt gerekir
  bool get buCihazJetonuSilindi {
    final bu = buCihaz;
    return bu != null && !bu.ok && (bu.hata == 'UNREGISTERED' || bu.durum == 404);
  }
}

/// Sonucun özeti: kişinin ne yapması gerektiği. Önce bu telefona bakılır (asıl soru "bu telefona neden
/// gelmiyor"); başka cihazların sonucu bu telefonunkini örtmez.
String pushTestOzeti(PushTestSonucu s) {
  if (!s.fcmAcik) {
    return tx(
      'Sunucuda anlık bildirim hizmeti kapalı (uygulamanın sunucu ayarı; senin yapacağın bir şey yok). Bildirimler şimdilik yalnızca uygulama açıkken gelir.',
      "The push notification service is turned off on the server (a server setting of the app; there's nothing for you to do). For now, notifications only arrive while the app is open.",
    );
  }
  if (!s.riza) {
    return tx(
      'Bildirim rızası sunucuda kapalı görünüyor. Anahtarı kapatıp yeniden aç.',
      'Notification consent appears to be off on the server. Turn the switch off and on again.',
    );
  }
  final kayitsizTelefon = tx(
    'Bu telefon bildirim kaydını tamamlamadı; uygulamayı kapatıp aç, bildirim iznini kontrol et.',
    "This phone hasn't finished registering for notifications; close and reopen the app and check the notification permission.",
  );
  final bu = s.buCihaz;
  if (s.buCihazJetonlu == false || s.jetonlu == 0) {
    if (s.sonuclar.any((c) => c.ok)) {
      return '$kayitsizTelefon ${tx('Deneme yalnızca diğer cihazlarına gönderildi.', 'The test was only sent to your other devices.')}';
    }
    return kayitsizTelefon;
  }
  if (bu != null) {
    if (bu.ok) return _gonderildi();
    return tx('Bu telefona gönderilemedi: ${pushTestCihazMetni(bu)}', "Couldn't send to this phone: ${pushTestCihazMetni(bu)}");
  }
  // Sunucu bu telefonu belirtmedi (eski sunucu ya da oturumun cihazı bilinmiyor)
  if (s.sonuclar.isEmpty) return kayitsizTelefon;
  if (s.sonuclar.every((c) => c.ok)) return _gonderildi();
  if (s.sonuclar.any((c) => c.ok)) {
    return tx('Bazı cihazlara gönderildi, bazılarına gönderilemedi. Ayrıntılar aşağıda.', 'Sent to some devices but not to others. Details below.');
  }
  return tx('Bildirim gönderilemedi. Ayrıntılar aşağıda.', "The notification couldn't be sent. Details below.");
}

/// Deneme uygulama açıkken yapılır: bildirim ön planda gelir. Firebase kabul ettiyse uygulama kapalıyken
/// de gelmesi beklenir (kapalıyken teslim ayrıca sınanamaz).
String _gonderildi() => tx(
      'Gönderildi, birkaç saniye içinde gelmeli. Bildirim hizmeti kabul ettiği için uygulama kapalıyken de gelmesi beklenir.',
      'Sent, it should arrive within a few seconds. Since the notification service accepted it, notifications are also expected to arrive while the app is closed.',
    );

/// Bildirim kaydı olmayan cihazlar için not (yoksa null)
String? pushTestKayitsizNotu(PushTestSonucu s) {
  final n = s.kayitsiz;
  if (n == 0) return null;
  return n == 1
      ? tx('Hesabındaki 1 cihazın bildirim kaydı yok; ona gönderilemedi.', "1 device on your account isn't registered for notifications; nothing could be sent to it.")
      : tx('Hesabındaki $n cihazın bildirim kaydı yok; onlara gönderilemedi.', "$n devices on your account aren't registered for notifications; nothing could be sent to them.");
}

/// Cihazın adı ve sürümü: "iPhone (iOS) · 1.2.5"; denemeyi yapan cihaz için "· bu telefon"
String pushTestCihazAdi(PushTestCihazi c) {
  final ad = switch (c.platform) {
    'ios' => 'iPhone (iOS)',
    'android' => 'Android',
    _ => c.platform,
  };
  final surum = c.surum;
  final tam = surum == null || surum.isEmpty ? ad : '$ad · $surum';
  return c.buCihaz ? '$tam · ${tx('bu telefon', 'this phone')}' : tam;
}

/// Cihazın sonucu, anlaşılır metinle
String pushTestCihazMetni(PushTestCihazi c) {
  if (c.ok) return tx('Gönderildi', 'Sent');
  final sunucuAyari = tx(
    'Uygulamanın sunucu ayarı; senin yapacağın bir şey yok. Ben > Yardım ve destek üzerinden bize bildir.',
    "A server setting of the app; there's nothing for you to do. Please let us know via Me > Help and support.",
  );
  return switch (c.hata) {
    'THIRD_PARTY_AUTH_ERROR' => tx(
        "Apple bildirim anahtarı Firebase'de reddedildi. $sunucuAyari",
        'The Apple notification key was rejected in Firebase. $sunucuAyari',
      ),
    'UNREGISTERED' => tx(
        'Bu cihazın bildirim kaydı geçersizdi ve silindi; uygulamayı kapatıp aç.',
        "This device's notification registration was invalid and has been removed; close and reopen the app.",
      ),
    'SENDER_ID_MISMATCH' => tx(
        'Uygulama başka bir Firebase projesine kayıtlı. $sunucuAyari',
        'The app is registered with a different Firebase project. $sunucuAyari',
      ),
    'INVALID_ARGUMENT' => tx(
        'Bildirim kaydı geçersiz; uygulamayı kapatıp aç.',
        'The notification registration is invalid; close and reopen the app.',
      ),
    'NETWORK' => tx(
        "Sunucu Firebase'e ulaşamadı; biraz sonra yeniden dene.",
        "The server couldn't reach Firebase; try again in a little while.",
      ),
    'SERVER_CONFIG' => tx(
        'Sunucuda Firebase hizmet hesabı okunamadı. $sunucuAyari',
        "The server couldn't read its Firebase service account. $sunucuAyari",
      ),
    'AUTH_TOKEN' => tx(
        'Sunucu Firebase erişim izni alamadı; biraz sonra yeniden dene. Sürerse Ben > Yardım ve destek üzerinden bize bildir.',
        "The server couldn't get Firebase access; try again in a little while. If it persists, please let us know via Me > Help and support.",
      ),
    'SKIPPED' => tx(
        'Süre yetmediği için bu cihaza denenmedi; biraz sonra yeniden dene.',
        "This device wasn't tried because time ran out; try again in a little while.",
      ),
    'QUOTA_EXCEEDED' || 'UNAVAILABLE' || 'INTERNAL' => tx(
        'Firebase şu an yanıt vermedi; biraz sonra yeniden dene.',
        "Firebase didn't respond right now; try again in a little while.",
      ),
    _ => tx('Gönderilemedi (${c.hata ?? c.durum})', "Couldn't be sent (${c.hata ?? c.durum})"),
  };
}
