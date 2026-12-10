import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/dil.dart';
import '../services/kaza_yonlendirme.dart';
import '../services/ota_guncelleme.dart';
import '../services/yasam_dongusu.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/ota_bildirimi.dart';
import 'push_rizasi_sorusu.dart' show cemberdeSosVar;

/// "Küçük güncellemeleri otomatik al?" sorusu: kayıttan önce açılmış hesaplar küçük güncelleme
/// rızasını (ota_abroad) hiç görmedi. Ana ekranda (sekmeli görünüm), ilk sorular (yolculuk rızası,
/// bildirim izni) bittikten sonra bu cihazda bu hesaba bir kez sorulur ([OtaRizaSorusuKaydi]).
///
/// Sorulmaz: web'de, rıza zaten varsa, giriş yoksa ya da uygulama hazır değilse, sade görünümde
/// (bu bileşen yalnızca sekmeli ana ekranı sarar), uygulama ön planda değilken (öne gelince denenir),
/// ana ekranın üstünde başka bir sayfa/pencere varken (sonraki açılışta).
///
/// Acil durumdan hemen sonra rıza istenmez: bu oturumda kaza ekranı açıldıysa, ilk sorular
/// bittikten sonra bir [KesintisizAlan] açıldıysa (SOS geri sayımı ve gönderimi, rıza pencereleri,
/// izin akışı) ya da çemberde etkin bir SOS varsa bu oturumda vazgeçilir, sonraki açılışta sorulur. İlk sorulardaki pencere kapanırken
/// (kesintisiz alan azalırken) beklenir.
///
/// "Evet, al" rızayı verir; "Hayır", geri tuşu ya da dışına dokunmak hiçbir şey göndermez. Üçünde de
/// sorulmuş sayılır. Pencereyi uygulama kapatırsa (ör. bildirime dokunulunca ana ekran üstündekiler
/// kapanır) yanıt yoktur: sorulmuş sayılmaz, sonraki açılışta yeniden sorulur. Rıza kaydedilemezse
/// hata gösterilir, sorulmuş sayılmaz (sonraki açılışta yeniden sorulur).
class OtaRizasiSorusu extends StatefulWidget {
  const OtaRizasiSorusu({super.key, required this.etkin, required this.child});

  /// İlk sorular bitti: artık sorulabilir
  final bool etkin;
  final Widget child;

  /// Güncelleme denetimi yapılabilen platform mu (testler web'i taklit eder)
  @visibleForTesting
  static bool Function() platformVar = varsayilanPlatform;

  static bool varsayilanPlatform() => otaPlatformu;

  @override
  State<OtaRizasiSorusu> createState() => _OtaRizasiSorusuState();
}

class _OtaRizasiSorusuState extends State<OtaRizasiSorusu> {
  /// Bu oturumda soruldu ya da bu oturumda sorulmayacağı kesinleşti
  bool _bitti = false;
  bool _suruyor = false;
  final _engeller = Listenable.merge([KazaYonlendirme.ekran, KesintisizAlan.sayac]);
  late int _sonSayac;
  late final AppLifecycleListener _yasam;

  @override
  void initState() {
    super.initState();
    _sonSayac = KesintisizAlan.sayac.value;
    _engeller.addListener(_engelDegisti);
    _yasam = AppLifecycleListener(onResume: _dene);
    if (KazaYonlendirme.ekran.value != null) {
      _bitti = true;
    } else if (widget.etkin) {
      _dene();
    }
  }

  @override
  void didUpdateWidget(OtaRizasiSorusu eski) {
    super.didUpdateWidget(eski);
    if (widget.etkin && !eski.etkin) _dene();
  }

  @override
  void dispose() {
    _engeller.removeListener(_engelDegisti);
    _yasam.dispose();
    super.dispose();
  }

  /// Kaza geri sayımı ya da kesintisiz alan (SOS, rıza penceresi, izin akışı) sürüyor
  static bool get _engelVar => KazaYonlendirme.ekran.value != null || KesintisizAlan.sayac.value > 0;

  /// Kaza ekranı açıldıysa ya da ilk sorulardan sonra kesintisiz alan açıldıysa (SOS) bu oturumda
  /// vazgeçilir. Alan kapanıyorsa (ilk sorulardaki pencere) yeniden denenir.
  void _engelDegisti() {
    final sayac = KesintisizAlan.sayac.value;
    final acildi = sayac > _sonSayac;
    _sonSayac = sayac;
    if (KazaYonlendirme.ekran.value != null || (acildi && widget.etkin)) {
      _bitti = true;
      return;
    }
    _dene();
  }

  /// Sayaç değişimi ve build içinden değil, hemen sonra denenir (pencere açmak rota ekler)
  void _dene() {
    if (_bitti || _suruyor || !widget.etkin) return;
    scheduleMicrotask(() => unawaited(_sor()));
  }

  /// Hâlâ sorulabilir mi (giriş, rıza, sade görünüm); değilse bu oturumda bir daha denenmez
  bool _uygun(AppState app) =>
      app.user != null && app.status == AppStatus.ready && !app.otaAbroadConsent && !app.sadeGorunumEtkin;

  /// Bu an sorulabilir mi: ön planda, engel yok, ana ekran en üstte
  bool _musait() =>
      mounted && YasamDongusu.onPlanda && !_engelVar && (ModalRoute.of(context)?.isCurrent ?? true);

  Future<void> _sor() async {
    if (_bitti || _suruyor || !mounted || !widget.etkin) return;
    if (!OtaRizasiSorusu.platformVar()) {
      _bitti = true;
      return;
    }
    final app = context.read<AppState>();
    final uid = app.user?.id;
    if (uid == null || !_uygun(app)) return;
    // Çemberde etkin SOS varken rıza istenmez: bu oturumda vazgeçilir
    if (cemberdeSosVar(app)) {
      _bitti = true;
      return;
    }
    if (!_musait()) return;
    _suruyor = true;
    try {
      if (await OtaRizaSorusuKaydi.soruldu(uid)) {
        _bitti = true;
        return;
      }
      // Okuma sürerken durum değişmiş olabilir (acil durum başladıysa _bitti)
      if (_bitti || !mounted || !_musait() || app.user?.id != uid || !_uygun(app)) return;
      _bitti = true;
      final karar = await otaRizasiSor(context);
      // Pencereyi uygulama kapattı (bildirim yönlendirmesi): yanıt yok, sonraki açılışta yeniden
      if (karar == null) return;
      // Pencere açıkken çıkış yapıldıysa ya da hesap değiştiyse cevap işlenmez
      if (app.user?.id != uid) return;
      if (karar) {
        try {
          await app.setOtaConsent(true);
        } catch (e) {
          if (mounted) showError(context, e);
          // Sorulmuş sayılmaz: sonraki açılışta yeniden sorulur
          return;
        }
      }
      await OtaRizaSorusuKaydi.isaretle(uid);
    } catch (e) {
      debugPrint('Güncelleme rızası sorusu: $e');
    } finally {
      _suruyor = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Soru penceresi. Kayıttaki açık metin aynen gösterilir; "Evet, al" ve "Hayır" eşit ağırlıktadır
/// (karanlık desen yok). Açıkken "Minik bir güncelleme var" barı çıkmaz.
///
/// true: "Evet, al". false: "Hayır", ya da kişi geri tuşuyla / dışına dokunarak kapattı (bunlar
/// pencereyi doğrudan kapatmaz, false ile kapatır). null: pencereyi uygulama kapattı (ör.
/// `popUntil`), kişi yanıt vermedi.
Future<bool?> otaRizasiSor(BuildContext context) {
  return showDialog<bool>(
    context: context,
    builder: (context) => KesintisizAlan(
      child: PopScope<bool>(
        canPop: false,
        onPopInvokedWithResult: (kapandi, _) {
          if (!kapandi) Navigator.of(context).pop(false);
        },
        child: AlertDialog(
          icon: const Icon(Icons.system_update_rounded),
          title: Text(tx('Küçük güncellemeleri otomatik al?', 'Get small updates automatically?')),
          content: SingleChildScrollView(child: Text(otaRizaMetni())),
          actionsAlignment: MainAxisAlignment.spaceEvenly,
          actions: [
            FilledButton.tonal(onPressed: () => Navigator.of(context).pop(false), child: Text(tx('Hayır', 'No'))),
            FilledButton.tonal(onPressed: () => Navigator.of(context).pop(true), child: Text(tx('Evet, al', 'Yes, get them'))),
          ],
        ),
      ),
    ),
  );
}
