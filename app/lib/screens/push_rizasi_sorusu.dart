import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/dil.dart';
import '../services/bildirim_yonlendirme.dart';
import '../services/kaza_yonlendirme.dart';
import '../services/push.dart';
import '../services/yasam_dongusu.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/ota_bildirimi.dart';
import '../widgets/sade_olcek.dart';

/// "Uygulama kapalıyken de bildirim alınsın mı?" sorusu: push yalnızca yurt dışı aktarım rızasıyla
/// (push_abroad) çalışır; rıza varsayılan kapalıdır ve Firebase'siz eski sürümlerle açılmış hesaplara
/// hiç sorulmadı. Rıza yoksa SOS uygulama kapalıyken gelmez. Ana ekranda, ilk sorular (yolculuk rızası,
/// bildirim izni) bittikten sonra, küçük güncelleme sorusundan ([OtaRizasiSorusu]) önce, bu cihazda bu
/// hesaba bir kez sorulur ([PushRizaSorusuKaydi]). SOS için kritik olduğundan sade görünümde de sorulur.
///
/// Engeller küçük güncelleme sorusundakiyle aynıdır. Sorulmaz: push bu cihazda kurulamıyorsa
/// ([PushService.available] false: web, Firebase yapılandırılmamış), rıza zaten varsa, giriş yoksa ya da
/// uygulama hazır değilse, uygulama ön planda değilken (öne gelince denenir), ana ekranın üstünde başka
/// bir sayfa/pencere varken (sonraki açılışta).
///
/// Acil durumda ya da hemen sonrasında rıza istenmez (kişi stres altında karar vermesin): bu oturumda
/// kaza ekranı açıldıysa, ilk sorular bittikten sonra bir [KesintisizAlan] açıldıysa (SOS geri sayımı ve
/// gönderimi, rıza pencereleri, izin akışı), çemberde etkin bir SOS varsa ya da bir üyenin SOS/kaza
/// bildirimine dokunulduysa bu oturumda vazgeçilir, sonraki açılışta sorulur. İlk sorulardaki pencere
/// kapanırken (kesintisiz alan azalırken) ve seçili çemberin üyeleri yüklenirken beklenir.
///
/// Yalnızca hiç karar vermemiş hesaplara sorulur: kayıt ekranında rıza kutusu gösterildiyse, ya da kişi
/// Hesap > Bildirimler anahtarını açıp kapattıysa (geri aldıysa) bu cihazda sorulmuş sayılır
/// ([AppState.setPushConsent], [AppState.register]).
///
/// "Evet, aç" rızayı verir (bildirim izni de istenir, jeton kaydedilir; rıza bu metnin sürümüyle
/// kaydedilir); "Hayır", geri tuşu ya da dışına dokunmak hiçbir şey göndermez. Üçünde de sorulmuş sayılır. Pencereyi uygulama kapatırsa
/// (ör. bildirime dokunulunca ana ekran üstündekiler kapanır) yanıt yoktur: sorulmuş sayılmaz, sonraki
/// açılışta yeniden sorulur. Rıza kaydedilemezse hata gösterilir, sorulmuş sayılmaz.
///
/// [bitti]: soru bu oturumda tamamlandı (yanıtlandı ya da gerekmiyor); sıradaki soru (küçük
/// güncelleme) sorulabilir. Acil durum yüzünden vazgeçildiyse ya da pencereyi uygulama kapattıysa
/// çağrılmaz: o oturumda başka soru da sorulmaz.
class PushRizasiSorusu extends StatefulWidget {
  const PushRizasiSorusu({super.key, required this.etkin, required this.child, this.bitti});

  /// İlk sorular bitti: artık sorulabilir
  final bool etkin;
  final Widget child;
  final VoidCallback? bitti;

  /// Push bu cihazda kurulabilir mi (testler Firebase'i taklit eder)
  @visibleForTesting
  static bool Function() kullanilabilir = varsayilanKullanilabilir;

  static bool varsayilanKullanilabilir() => PushService.available;

  @override
  State<PushRizasiSorusu> createState() => _PushRizasiSorusuState();
}

class _PushRizasiSorusuState extends State<PushRizasiSorusu> {
  /// Bu oturumda soruldu (yanıt ne olursa olsun yeniden açılmaz)
  bool _soruldu = false;

  /// Acil durum (kaza ekranı, ilk sorulardan sonra açılan kesintisiz alan) görüldü: bu oturumda ne bu
  /// soru ne sıradaki sorulur
  bool _acil = false;

  /// Soru tamamlandı, [PushRizasiSorusu.bitti] çağrıldı
  bool _tamamlandi = false;
  bool _suruyor = false;

  /// Pencere açıkken, açılmadan önceki kesintisiz alan sayısı (pencerenin kendi alanı acil sayılmaz)
  int? _pencereTabani;
  final _engeller = Listenable.merge([KazaYonlendirme.ekran, KesintisizAlan.sayac]);
  late int _sonSayac;
  late final AppLifecycleListener _yasam;

  bool get _bitti => _soruldu || _acil || _tamamlandi;

  @override
  void initState() {
    super.initState();
    _sonSayac = KesintisizAlan.sayac.value;
    _engeller.addListener(_engelDegisti);
    BildirimYonlendirme.bekleyenUye.addListener(_uyeBildirimi);
    _yasam = AppLifecycleListener(onResume: _dene);
    // Uygulama bir üyenin SOS/kaza bildirimine dokunularak açıldı (ana ekran bunu ilk karede işler)
    if (KazaYonlendirme.ekran.value != null || BildirimYonlendirme.bekleyenUye.value != null) {
      _acil = true;
    } else if (widget.etkin) {
      _dene();
    }
  }

  /// Bir üyenin SOS/kaza bildirimine dokunuldu: kişi acil durumla ilgileniyor, bu oturumda sorulmaz
  void _uyeBildirimi() {
    if (BildirimYonlendirme.bekleyenUye.value != null) _acil = true;
  }

  @override
  void didUpdateWidget(PushRizasiSorusu eski) {
    super.didUpdateWidget(eski);
    if (widget.etkin && !eski.etkin) _dene();
  }

  @override
  void dispose() {
    _engeller.removeListener(_engelDegisti);
    BildirimYonlendirme.bekleyenUye.removeListener(_uyeBildirimi);
    _yasam.dispose();
    super.dispose();
  }

  /// Soru bu oturumda tamamlandı: sıradaki soruya geçilir
  void _tamam() {
    if (_acil || _tamamlandi) return;
    _tamamlandi = true;
    widget.bitti?.call();
  }

  /// Kaza geri sayımı ya da kesintisiz alan (SOS, rıza penceresi, izin akışı) sürüyor
  static bool get _engelVar => KazaYonlendirme.ekran.value != null || KesintisizAlan.sayac.value > 0;

  /// Kaza ekranı açıldıysa ya da ilk sorulardan sonra kesintisiz alan açıldıysa (SOS) bu oturumda
  /// vazgeçilir (pencere açıkken de: yanıt kaydedilir ama sıradaki soru sorulmaz). Alan kapanıyorsa
  /// (ilk sorulardaki pencere) yeniden denenir.
  void _engelDegisti() {
    final sayac = KesintisizAlan.sayac.value;
    final acildi = sayac > _sonSayac;
    _sonSayac = sayac;
    final taban = _pencereTabani;
    final acilAlan = taban == null ? acildi && widget.etkin : acildi && sayac > taban + 1;
    if (KazaYonlendirme.ekran.value != null || acilAlan) {
      _acil = true;
      return;
    }
    _dene();
  }

  /// Sayaç değişimi ve build içinden değil, hemen sonra denenir (pencere açmak rota ekler)
  void _dene() {
    if (_bitti || _suruyor || !widget.etkin) return;
    scheduleMicrotask(() => unawaited(_sor()));
  }

  /// Bu an sorulabilir mi: ön planda, engel yok, ana ekran en üstte, seçili çemberin üyeleri yüklendi
  /// (etkin SOS görülebilsin)
  bool _musait() =>
      mounted &&
      YasamDongusu.onPlanda &&
      !_engelVar &&
      !uyelerYukleniyor(context.read<AppState>()) &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  Future<void> _sor() async {
    if (_bitti || _suruyor || !mounted || !widget.etkin) return;
    final app = context.read<AppState>();
    if (!PushRizasiSorusu.kullanilabilir() || app.pushAbroadConsent) {
      // Sorulacak bir şey yok: sıradaki soru sorulabilir
      _tamam();
      return;
    }
    final uid = app.user?.id;
    if (uid == null || app.status != AppStatus.ready) return;
    if (cemberdeSosVar(app)) {
      _acil = true;
      return;
    }
    if (!_musait()) return;
    _suruyor = true;
    try {
      if (await PushRizaSorusuKaydi.soruldu(uid)) {
        _tamam();
        return;
      }
      // Okuma sürerken durum değişmiş olabilir (acil durum başladıysa vazgeçildi)
      if (_bitti || !mounted || !_musait() || app.user?.id != uid || app.status != AppStatus.ready) return;
      if (cemberdeSosVar(app)) {
        _acil = true;
        return;
      }
      if (app.pushAbroadConsent) {
        _tamam();
        return;
      }
      _soruldu = true;
      _pencereTabani = KesintisizAlan.sayac.value;
      final bool? karar;
      try {
        karar = await pushRizasiSor(context, sade: app.sadeGorunumEtkin);
      } finally {
        _pencereTabani = null;
      }
      // Pencereyi uygulama kapattı (bildirim yönlendirmesi): yanıt yok, sonraki açılışta yeniden
      if (karar == null) return;
      // Pencere açıkken çıkış yapıldıysa ya da hesap değiştiyse cevap işlenmez
      if (app.user?.id != uid) return;
      if (karar) {
        try {
          // Bildirim izni de istenir, jeton sunucuya kaydedilir
          await app.setPushConsent(true, metinSurumu: PushRizaSorusuKaydi.metinSurumu);
        } catch (e) {
          if (mounted) showError(context, e);
          // Sorulmuş sayılmaz: sonraki açılışta yeniden sorulur
          return;
        }
      }
      await PushRizaSorusuKaydi.isaretle(uid);
      _tamam();
    } catch (e) {
      debugPrint('Bildirim rızası sorusu: $e');
    } finally {
      _suruyor = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Çemberde SOS başladıysa (pencere açıkken de) bu oturumda vazgeçilir: yanıt kaydedilir ama sıradaki
    // soru sorulmaz. Üyeler yüklenince yeniden denenir.
    final sos = context.select<AppState, bool>(cemberdeSosVar);
    final yukleniyor = context.select<AppState, bool>(uyelerYukleniyor);
    if (sos) {
      _acil = true;
    } else if (!yukleniyor) {
      _dene();
    }
    return widget.child;
  }
}

/// Seçili çemberde etkin bir SOS var (kişinin kendisininki dahil)
bool cemberdeSosVar(AppState a) => a.detail?.members.any((m) => m.sosId != null) ?? false;

/// Çember var ama seçili çemberin üyeleri henüz yüklenmedi (etkin SOS bilinmiyor)
bool uyelerYukleniyor(AppState a) => a.circles.isNotEmpty && a.detail == null;

/// Sorunun açıklaması: neden gerekli, ne nereye gider, nereden değiştirilir. Sade görünümde "Ben" sekmesi
/// yoktur: önce normal görünüme geçmek gerekir.
String pushRizaSorusuMetni({bool sade = false}) {
  final ilk = tx(
    'SOS çağrılarının ve uyarıların (varış, kaza, düşük pil) uygulama kapalıyken de telefonuna gelmesi için gerekir. Bunun için bildirim metinleri Google Firebase ve Apple bildirim hizmetleri üzerinden (yurt dışı) iletilir. Açmazsan bildirimler güvenilir biçimde yalnızca uygulama açıkken gelir.',
    "This is needed so that SOS calls and alerts (arrivals, crashes, low battery) reach your phone even when the app is closed. To do this, notification texts are delivered through the Google Firebase and Apple notification services (outside Türkiye). If you don't turn it on, notifications only arrive reliably while the app is open.",
  );
  final yol = sade
      ? tx(
          "Sonradan normal görünüme geçip Ben > Hesap ayarları > Bildirimler'den değiştirebilirsin.",
          'You can change this later by switching to normal view and going to Me > Account settings > Notifications.',
        )
      : tx("Sonradan Ben > Hesap ayarları > Bildirimler'den değiştirebilirsin.", 'You can change this later in Me > Account settings > Notifications.');
  return '$ilk $yol';
}

/// Soru penceresi. "Evet, aç" ve "Hayır" eşit ağırlıktadır (karanlık desen yok). Sade görünümde yazılar
/// sade ölçekte büyür, düğmeler sade görünümdeki gibi yüksektir (64).
///
/// true: "Evet, aç". false: "Hayır", ya da kişi geri tuşuyla / dışına dokunarak kapattı (bunlar
/// pencereyi doğrudan kapatmaz, false ile kapatır). null: pencereyi uygulama kapattı (ör.
/// `popUntil`), kişi yanıt vermedi.
Future<bool?> pushRizasiSor(BuildContext context, {bool sade = false}) {
  return showDialog<bool>(
    context: context,
    builder: (context) {
      // İki düğme aynı biçimde; sade görünümde büyük dokunma alanı
      final dugme = sade ? FilledButton.styleFrom(minimumSize: const Size(120, 64)) : null;
      final pencere = KesintisizAlan(
        child: PopScope<bool>(
          canPop: false,
          onPopInvokedWithResult: (kapandi, _) {
            if (!kapandi) Navigator.of(context).pop(false);
          },
          child: AlertDialog(
            icon: const Icon(Icons.notifications_active_rounded),
            title: Text(tx('Uygulama kapalıyken de bildirim alınsın mı?', 'Get notifications when the app is closed too?')),
            content: SingleChildScrollView(child: Text(pushRizaSorusuMetni(sade: sade))),
            actionsAlignment: MainAxisAlignment.spaceEvenly,
            actions: [
              FilledButton.tonal(style: dugme, onPressed: () => Navigator.of(context).pop(false), child: Text(tx('Hayır', 'No'))),
              FilledButton.tonal(style: dugme, onPressed: () => Navigator.of(context).pop(true), child: Text(tx('Evet, aç', 'Yes, turn on'))),
            ],
          ),
        ),
      );
      return sade ? SadeOlcek(child: pencere) : pencere;
    },
  );
}
