import 'package:flutter/widgets.dart';

/// Uygulamanın ön planda olup olmadığı.
///
/// Yaşam döngüsü iletileri yalnızca ekrana bağlı (FlutterViewController) motordan gelir. iOS konum
/// olayıyla arka planda yeniden başlatınca çalışan başsız motorda ([arkaPlanMotoru]) hiç gelmez;
/// orada durumun null olması "ön planda" demek DEĞİLDİR.
class YasamDongusu {
  /// Bu Dart örneği iOS'un başsız arka plan motorunda (arkaPlanMain) çalışıyor: ekran yok
  static bool arkaPlanMotoru = false;

  /// Ön planda (ekranda ve etkin). Arayüz motorunda henüz ileti gelmediyse (null) normal açılış
  /// sayılır; başsız motorda hiçbir zaman ön planda değildir.
  static bool get onPlanda {
    if (arkaPlanMotoru) return false;
    final durum = WidgetsBinding.instance.lifecycleState;
    return durum == null || durum == AppLifecycleState.resumed;
  }

  /// Kesin olarak ön planda (izin penceresi gibi yalnızca etkin uygulamada görünen şeyler için)
  static bool get kesinOnPlanda => !arkaPlanMotoru && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
}
