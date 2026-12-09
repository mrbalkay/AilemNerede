import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart' show AppLifecycleListener, AppLifecycleState;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

import '../l10n/dil.dart';

/// Uzaktan küçük güncelleme (OTA, Shorebird code push). Ayrıntılar: docs/OTA.md
///
/// Yalnızca Dart kodundaki küçük düzeltmeler mağaza incelemesi beklemeden gelir. Akış:
/// 1. Shorebird (ABD) yurt dışı aktarım sayıldığından yalnızca giriş yapmış ve "Küçük güncellemeleri
///    otomatik al" rızasını (ota_abroad, KVKK m.9; varsayılan kapalı) vermiş kişi için sorulur
///    ([rizaDurumu]; main AppState.otaSorulabilir'i iletir). Rıza gelince hemen, sonra öne her gelişte
///    (en çok 30 dakikada bir) yeni yama var mı diye bakılır. Rıza yoksa ya da geri alınınca Shorebird'e
///    hiç sorulmaz, bar gösterilmez (shorebird.yaml'da auto_update: false; motor kendiliğinden sormaz).
///    Uygulamayı hiçbir zaman bekletmez; her hata sessizdir, 5 dakika sonra yeniden denenir.
/// 2. Yama sessizce indirilir; yalnızca gerçekten indiğinde (sonraki yama çalışandan farklı)
///    "Minik bir güncelleme var" bildirimi görünür. Kapatılırsa 8 saat sonra öne gelişte yeniden çıkar.
/// 3. Yama uygulama yeniden başlayınca etkinleşir (Shorebird süreci yeniden başlatmadan yama
///    yükleyemez). Android'de "Şimdi uygula" uygulamayı yeniden açar. iOS'ta uygulama kendini
///    kapatmaz (Apple QA1561: exit çağrılmaz); yama, uygulama tamamen kapatılıp açılınca etkinleşir.
///    iOS'ta otomatik etkinleşme YOK: arka plan konumu süreci günlerce canlı tutabilir.
///
/// `shorebird release` ile alınmamış derlemelerde (flutter build/run, testler, web) hiçbir şey yapılmaz.
enum OtaDurumu {
  /// Son yama çalışıyor
  guncel,

  /// İndirilecek yeni yama var
  yeniVar,

  /// Yama indirildi (ya da geri çekildi); yeniden başlayınca etkinleşir
  yenidenBaslatGerekli,

  /// Güncelleyici bu derlemede yok
  yok,
}

/// Shorebird güncelleyicisinin uygulamaya açılan yüzü (testlerde sahtesi verilir)
abstract interface class OtaGuncelleyici {
  bool get kullanilabilir;

  /// Çalışan yamanın numarası; yama yoksa null
  Future<int?> mevcutYama();

  /// İndirilmiş en yeni yama (yoksa çalışan yama)
  Future<int?> sonrakiYama();

  Future<OtaDurumu> denetle();

  /// Yamayı indirir; bitince bir sonraki açılışta etkinleşmeye hazırdır
  Future<void> indir();
}

/// Güncelleyicinin olmadığı derlemeler
class YokGuncelleyici implements OtaGuncelleyici {
  const YokGuncelleyici();

  @override
  bool get kullanilabilir => false;

  @override
  Future<int?> mevcutYama() async => null;

  @override
  Future<int?> sonrakiYama() async => null;

  @override
  Future<OtaDurumu> denetle() async => OtaDurumu.yok;

  @override
  Future<void> indir() async {}
}

/// Gerçek Shorebird güncelleyicisi (yalnızca `shorebird release` derlemesinde çalışır)
class ShorebirdGuncelleyici implements OtaGuncelleyici {
  ShorebirdGuncelleyici() : _u = ShorebirdUpdater();

  final ShorebirdUpdater _u;

  @override
  bool get kullanilabilir => _u.isAvailable;

  @override
  Future<int?> mevcutYama() async => (await _u.readCurrentPatch())?.number;

  @override
  Future<int?> sonrakiYama() async => (await _u.readNextPatch())?.number;

  @override
  Future<OtaDurumu> denetle() async => switch (await _u.checkForUpdate()) {
        UpdateStatus.upToDate => OtaDurumu.guncel,
        UpdateStatus.outdated => OtaDurumu.yeniVar,
        UpdateStatus.restartRequired => OtaDurumu.yenidenBaslatGerekli,
        UpdateStatus.unavailable => OtaDurumu.yok,
      };

  @override
  Future<void> indir() => _u.update();
}

/// "Küçük güncellemeleri otomatik al" rızasının (ota_abroad) başlığı: kayıtta ve Ben > Hesap ayarları'nda
String otaRizaBasligi() => tx('Küçük güncellemeleri otomatik al', 'Get small updates automatically');

/// Rızanın açıklaması: ne gittiği, ne gitmediği, kime (aydınlatma metniyle uyumlu)
String otaRizaMetni() => tx(
      'Uygulama, hata düzeltmelerini mağazayı beklemeden almak için Shorebird (ABD) hizmetine yeni güncelleme olup olmadığını sorar. Yalnızca rastgele bir kurulum numarası, uygulama sürümü ve hata bilgisi gider; ad, hesap, konum gitmez. İstediğin an kapatabilirsin.',
      'To get bug fixes without waiting for the store, the app asks the Shorebird service (United States) whether a new update is available. Only a random install number, the app version and error information are sent; not your name, account or location. You can turn this off at any time.',
    );

/// Güncelleme denetimi yapılabilen platform (web'de Shorebird yok; rıza sorulmaz)
bool get otaPlatformu => !kIsWeb;

/// Rızanın bu cihazda bu hesaba sorulup sorulmadığı (SharedPreferences, hesap başına: rıza kişiye ait,
/// aynı telefonda giriş yapan başka birine de ayrıca sorulur). Kayıt ekranında soruldu sayılır; kayıttan
/// önce açılmış hesaplara ana ekranda bir kez sorulur (OtaRizasiSorusu).
abstract final class OtaRizaSorusuKaydi {
  static String anahtar(int kullanici) => 'an_ota_soruldu_$kullanici';

  static Future<bool> soruldu(int kullanici) async => await SharedPreferencesAsync().getBool(anahtar(kullanici)) == true;

  static Future<void> isaretle(int kullanici) => SharedPreferencesAsync().setBool(anahtar(kullanici), true);
}

/// Web'de ve sürüm (release) dışı derlemelerde (hata ayıklama, testler) Shorebird hiç kurulmaz;
/// kurulsa da kullanılamaz ve konsola uzun bir uyarı basar.
OtaGuncelleyici varsayilanGuncelleyici() => (kIsWeb || !kReleaseMode) ? const YokGuncelleyici() : ShorebirdGuncelleyici();

/// Android'de uygulamayı yeniden açar (MainActivity, "ailemnerede/ota" kanalı)
const _otaKanali = MethodChannel('ailemnerede/ota');
Future<void> _androidYenidenBaslat() => _otaKanali.invokeMethod<void>('yenidenBaslat');

class OtaGuncelleme extends ChangeNotifier {
  OtaGuncelleme({
    OtaGuncelleyici? guncelleyici,
    bool? android,
    this._izinli = false,
    DateTime Function()? saat,
    Future<void> Function()? yenidenBaslat,
    Timer Function(Duration, void Function())? zamanlayici,
  })  : _g = guncelleyici ?? varsayilanGuncelleyici(),
        android = android ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.android),
        _saat = saat ?? DateTime.now,
        _yenidenBaslat = yenidenBaslat ?? _androidYenidenBaslat,
        _zamanlayici = zamanlayici ?? Timer.new;

  final OtaGuncelleyici _g;

  /// Android: "Şimdi uygula" uygulamayı yeniden açar. iOS'ta uygulama kendini kapatmaz.
  final bool android;
  final DateTime Function() _saat;
  final Future<void> Function() _yenidenBaslat;
  final Timer Function(Duration, void Function()) _zamanlayici;
  final _prefs = SharedPreferencesAsync();

  static const denetimAraligi = Duration(minutes: 30);
  static const hataSonrasiBekleme = Duration(minutes: 5);
  static const uygulandiSuresi = Duration(seconds: 6);

  /// update() motorun kendi indirmesi sürerken hemen döner (IN_PROGRESS): bu kadar sonra yeniden bakılır
  static const indirmeBekleme = Duration(seconds: 20);

  /// Kapatılan bildirim, yama hâlâ bekliyorsa bu kadar sonra öne gelişte yeniden çıkar
  static const hatirlatmaAraligi = Duration(hours: 8);

  /// Son açılışta çalışan yama (0: yamasız): bir sonraki açılışta yama değiştiyse "uygulandı" denir
  static const kSonYama = 'an_ota_son_yama';

  /// Hangi yama için yeniden başlatıldı: aynı yama için ikinci kez önerilmez (döngü olmasın)
  static const kYenidenBaslatilanYama = 'an_ota_yeniden_baslatilan';

  /// İndirilmiş yama yeniden başlamayı bekliyor
  bool hazir = false;

  /// Kullanıcı bildirimi kapattı (ya da iOS'ta "Tamam" dedi)
  bool gizli = false;

  /// Bu açılışta yeni bir yama etkinleşti (kısa süre "Güncelleme uygulandı")
  bool uygulandi = false;

  int? _bekleyenYama;
  DateTime? _sonrakiDenetim;
  Future<void>? _suruyor;
  bool _acilisDenetlendi = false;
  Timer? _uygulandiZamanlayici;
  AppLifecycleListener? _yasamDongusu;
  bool _kapandi = false;

  bool get bildirimVar => hazir && !gizli;

  /// Shorebird'e sorulabilir mi: kişi giriş yaptı ve küçük güncelleme rızası (ota_abroad) verdi
  bool _izinli;

  /// Rıza her verilip geri alındığında artar: süren denetim eski izne göre devam etmesin
  int _izinNesli = 0;
  DateTime? _gizlendi;
  Timer? _indirmeZamanlayici;

  /// Giriş durumu ve küçük güncelleme rızası (AppState.otaSorulabilir) her değiştiğinde main çağırır.
  /// Art arda aynı değerle çağrılması zararsızdır.
  void rizaDurumu(bool izinli) => izinli ? izinVer() : izniGeriAl();

  /// Rıza verildi (giriş yapılmış): bundan sonra denetlenir (ilk denetim hemen). Birden çok çağrı zararsızdır.
  void izinVer() {
    if (_izinli || _kapandi) return;
    _izinli = true;
    _izinNesli++;
    // Rıza geri alınırken başlamış bir denetim sürüyorsa geçersizdir: bitince yeniden denetlenir
    final suren = _suruyor;
    unawaited(suren == null ? denetle() : suren.whenComplete(denetle));
  }

  /// Rıza geri alındı ya da çıkış yapıldı: Shorebird'e artık sorulmaz (süren denetim indirmeye ya da
  /// bildirime geçmez), bar ve "uygulandı" hemen kalkar. İndirilmiş yama, uygulama yeniden başlayınca
  /// yerelde etkinleşebilir (bunun için Shorebird'e sorulmaz).
  void izniGeriAl() {
    if (!_izinli) return;
    _izinli = false;
    _izinNesli++;
    _indirmeZamanlayici?.cancel();
    _indirmeZamanlayici = null;
    _uygulandiZamanlayici?.cancel();
    // Rıza yeniden verilince süre sınırı beklenmeden denetlenir
    _sonrakiDenetim = null;
    final gorunuyordu = hazir || uygulandi;
    hazir = false;
    gizli = false;
    _gizlendi = null;
    _bekleyenYama = null;
    uygulandi = false;
    if (gorunuyordu && !_kapandi) notifyListeners();
  }

  /// Denetim başladıktan sonra kapandı ya da rıza değişti: sonucu kullanılmaz, Shorebird'e yeniden sorulmaz
  bool _gecersiz(int nesil) => _kapandi || !_izinli || nesil != _izinNesli;

  /// Android'de bildirim düğmesi uygulamayı hemen yeniden açar
  bool get hemenUygulanabilir => android;

  /// Ön plana her gelişte denetler (main çağırır)
  void izle() => _yasamDongusu ??= AppLifecycleListener(onStateChange: yasamDurumuDegisti);

  @visibleForTesting
  void yasamDurumuDegisti(AppLifecycleState durum) {
    if (durum != AppLifecycleState.resumed) return;
    _hatirlat();
    unawaited(denetle());
  }

  /// Kapatılmış bildirimi, yama hâlâ bekliyorsa uzun süre sonra yeniden gösterir (iOS'ta "Tamam",
  /// Android'de "Sonra"): süreç arka plan konumuyla günlerce yaşayabilir, yama unutulmasın.
  void _hatirlat() {
    final g = _gizlendi;
    if (_kapandi || !hazir || !gizli || g == null) return;
    if (_saat().difference(g) < hatirlatmaAraligi) return;
    gizli = false;
    _gizlendi = null;
    notifyListeners();
  }

  /// Açılışta ve öne gelişte çağrılır; beklenmesi gerekmez, hiçbir zaman hata fırlatmaz.
  Future<void> denetle() {
    if (_kapandi || !_izinli || !_g.kullanilabilir) return Future.value();
    return _suruyor ??= _denetle().whenComplete(() => _suruyor = null);
  }

  Future<void> _denetle() async {
    final nesil = _izinNesli;
    final simdi = _saat();
    final sinir = _sonrakiDenetim;
    if (sinir != null && simdi.isBefore(sinir)) return;
    try {
      final mevcut = await _g.mevcutYama();
      if (_gecersiz(nesil)) return;
      if (!_acilisDenetlendi) {
        _acilisDenetlendi = true;
        await _acilisiIsle(mevcut, nesil);
      }
      if (_gecersiz(nesil)) return;
      if (hazir) {
        _sonrakiDenetim = simdi.add(denetimAraligi);
        return;
      }
      var sonraki = await _g.sonrakiYama();
      if (_gecersiz(nesil)) return;
      var yenidenBaslat = _dahaYeni(sonraki, mevcut);
      var indiriliyor = false;
      if (!yenidenBaslat) {
        final durum = await _g.denetle();
        // Rıza denetim sürerken geri alındıysa indirme başlatılmaz, bildirim gösterilmez
        if (_gecersiz(nesil)) return;
        switch (durum) {
          case OtaDurumu.yeniVar:
            await _g.indir();
            if (_gecersiz(nesil)) return;
            sonraki = await _g.sonrakiYama();
            // update() motorun kendi indirmesi sürerken (IN_PROGRESS) beklemeden döner: yama henüz
            // inmediyse bildirim gösterilmez ("Şimdi uygula" indirmeyi yarıda keserdi), az sonra bakılır
            yenidenBaslat = sonraki != mevcut;
            indiriliyor = !yenidenBaslat;
          case OtaDurumu.yenidenBaslatGerekli:
            // İnmiş yeni yama ya da geri çekilmiş yama (sonraki < çalışan veya yok)
            sonraki = await _g.sonrakiYama();
            yenidenBaslat = sonraki != mevcut;
          case OtaDurumu.guncel:
          case OtaDurumu.yok:
            break;
        }
      }
      if (_gecersiz(nesil)) return;
      if (indiriliyor) {
        _sonrakiDenetim = simdi.add(indirmeBekleme);
        _indirmeZamanlayici?.cancel();
        _indirmeZamanlayici = _zamanlayici(indirmeBekleme, () => unawaited(denetle()));
        return;
      }
      _sonrakiDenetim = simdi.add(denetimAraligi);
      if (!yenidenBaslat) return;
      // Bu yama için zaten yeniden başlatıldı ama etkinleşmedi (ör. açılamadı, Shorebird geri aldı)
      final baslatilan = await _prefs.getInt(kYenidenBaslatilanYama);
      if (_gecersiz(nesil)) return;
      if (sonraki != null && baslatilan == sonraki && mevcut != sonraki) return;
      _bekleyenYama = sonraki;
      hazir = true;
      notifyListeners();
    } catch (e) {
      // Ağ yok, indirme yarıda kaldı, Shorebird hatası: kullanıcı görmez, az sonra yeniden denenir
      if (kDebugMode) debugPrint('OTA denetimi başarısız: $e');
      if (!_gecersiz(nesil)) _sonrakiDenetim = simdi.add(hataSonrasiBekleme);
    }
  }

  static bool _dahaYeni(int? sonraki, int? mevcut) => sonraki != null && sonraki > (mevcut ?? 0);

  /// Açılışta bir kez: önceki açılıştan bu yana yeni bir yama etkinleştiyse kısa süre "uygulandı"
  Future<void> _acilisiIsle(int? mevcut, int nesil) async {
    final simdiki = mevcut ?? 0;
    final onceki = await _prefs.getInt(kSonYama);
    if (onceki != simdiki) await _prefs.setInt(kSonYama, simdiki);
    if (onceki != null && simdiki > onceki && !_gecersiz(nesil)) {
      uygulandi = true;
      notifyListeners();
      _uygulandiZamanlayici = Timer(uygulandiSuresi, uygulandiyiKapat);
    }
  }

  void uygulandiyiKapat() {
    _uygulandiZamanlayici?.cancel();
    if (!uygulandi || _kapandi) return;
    uygulandi = false;
    notifyListeners();
  }

  /// Bildirimin düğmesi. Android: uygulama yeniden açılır, yama etkinleşir. iOS: bildirim kapanır,
  /// yama uygulama bir sonraki açılışında kendiliğinden etkinleşir.
  Future<void> uygula() async {
    if (!hazir) return;
    if (hemenUygulanabilir) {
      try {
        final yama = _bekleyenYama;
        if (yama != null) await _prefs.setInt(kYenidenBaslatilanYama, yama);
        await _yenidenBaslat();
        return;
      } catch (e) {
        if (kDebugMode) debugPrint('OTA yeniden başlatma başarısız: $e');
      }
    }
    gizle();
  }

  /// "Sonra" / iOS "Tamam": [hatirlatmaAraligi] boyunca yeniden gösterilmez; yama bir sonraki
  /// açılışta etkinleşir
  void gizle() {
    if (gizli) return;
    gizli = true;
    _gizlendi = _saat();
    notifyListeners();
  }

  @override
  void dispose() {
    _kapandi = true;
    _uygulandiZamanlayici?.cancel();
    _indirmeZamanlayici?.cancel();
    _yasamDongusu?.dispose();
    super.dispose();
  }
}
