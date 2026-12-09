import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../l10n/dil.dart';
import '../services/kaza_yonlendirme.dart';
import '../services/ota_guncelleme.dart';
import '../theme.dart';

/// Bu alan ekrandayken (SOS geri sayımı, rıza pencereleri, konum izni bilgilendirmesi)
/// "Minik bir güncelleme var" bildirimi gösterilmez: kişinin dikkati dağılmasın, yanlışlıkla
/// "Şimdi uygula"ya basıp akışı yarıda kesmesin.
class KesintisizAlan extends StatefulWidget {
  const KesintisizAlan({super.key, required this.child});

  final Widget child;

  /// Ekrandaki kesintisiz alan (ve süren kesintisiz iş) sayısı
  static final sayac = ValueNotifier<int>(0);

  /// Ekranda bir alan olmasa da [is] sürerken bildirim gösterilmez (ör. SOS geri sayımından SONRA
  /// konum alınıp gönderilirken: Android'de "Şimdi uygula" süreci kapatır, gönderim yarıda kalırdı).
  /// Olay işleyicilerden (dokunma, animasyon) çağrılır; build sırasında çağrılmaz.
  static Future<T> surerken<T>(Future<T> Function() is_) async {
    sayac.value++;
    try {
      return await is_();
    } finally {
      sayac.value--;
    }
  }

  @override
  State<KesintisizAlan> createState() => _KesintisizAlanState();
}

class _KesintisizAlanState extends State<KesintisizAlan> {
  // Sayaç kurma/kaldırma sırasında değil hemen sonra değişir: bildirim katmanı bu alanın ATASI;
  // build ya da dispose sırasında onu yeniden kurmaya işaretlemek Flutter'da hatadır.
  @override
  void initState() {
    super.initState();
    scheduleMicrotask(() => KesintisizAlan.sayac.value++);
  }

  @override
  void dispose() {
    scheduleMicrotask(() => KesintisizAlan.sayac.value--);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Açık açılır pencere (diyalog, alt sayfa, menü) sayısı. Bildirim barı Navigator'ın ÜSTÜNDE olduğu
/// için pencerenin engeli (ModalBarrier) barı örtmez: pencere açıkken bar dokunulamaz olur.
/// Sayı, rota işlemi bittikten hemen sonra değişir (rota işlemi build sırasında da olabilir).
class PencereGozlemcisi extends NavigatorObserver {
  final acik = ValueNotifier<int>(0);
  final _rotalar = <Route<dynamic>>{};

  void _degisti(void Function() is_) => scheduleMicrotask(() {
        is_();
        acik.value = _rotalar.length;
      });

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) _degisti(() => _rotalar.add(route));
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _degisti(() => _rotalar.remove(route));

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _degisti(() => _rotalar.remove(route));

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => _degisti(() {
        _rotalar.remove(oldRoute);
        if (newRoute is PopupRoute) _rotalar.add(newRoute);
      });
}

/// "Minik bir güncelleme var" barı: uzaktan küçük güncelleme indirildiğinde bütün ekranların
/// üstünde ince bir bar (mağaza "Güncelle" barıyla aynı yerleşim; içerik barın altına itilir).
/// [engelli]: açılış, giriş/kayıt (rıza) ya da konum izni akışı sürüyor veya mağaza barı görünüyor.
/// Kaza geri sayımı ([KazaYonlendirme.ekran]) ve [KesintisizAlan] açıkken de görünmez.
class OtaKatmani extends StatelessWidget {
  const OtaKatmani({super.key, required this.ota, required this.sade, required this.engelli, this.acikPencere, required this.child});

  /// Açık açılır pencere sayısı ([PencereGozlemcisi.acik]); açıkken bar yerinde kalır, dokunulamaz
  final ValueListenable<int>? acikPencere;

  /// Bar yeni çıktığında (içerik aşağı kayarken) bu süre dokunulamaz: içeriğe yönelik dokunuş
  /// yanlışlıkla "Şimdi uygula"ya gelmesin
  static const dokunmaGecikmesi = Duration(milliseconds: 800);

  /// Yazı ölçeği sınırı: bar ikincil bir bildirim, büyük yazıda ekranı kaplamasın. Sade görünümde
  /// yazılar zaten büyük (22/20 pt, sade ekranın en az ölçeğine denk), telefonun ölçeğiyle çarpılmaz.
  static const enCokOlcek = 1.3;
  static const sadeEnCokOlcek = 1.0;

  final OtaGuncelleme ota;

  /// Sade görünüm: büyük yazı, düz dil, iki büyük düğme
  final bool sade;
  final bool engelli;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pencere = acikPencere;
    return ListenableBuilder(
      listenable: Listenable.merge([ota, KazaYonlendirme.ekran, KesintisizAlan.sayac, ?pencere]),
      builder: (context, _) {
        final bastir = engelli || KazaYonlendirme.ekran.value != null || KesintisizAlan.sayac.value > 0;
        if (bastir || (!ota.bildirimVar && !ota.uygulandi)) return child;
        final bildirim = ota.bildirimVar;
        return _katman(context, bildirim ? _bildirim() : _uygulandi(), bildirim: bildirim, kilitli: (pencere?.value ?? 0) > 0);
      },
    );
  }

  // Alttan üste dizilir: içerik (Navigator) önce, bar SONRA boyanır; sayfa rotalarının
  // BlockSemantics'i barı ekran okuyucudan gizlemesin (bkz. GuncellemeKatmani).
  Widget _katman(BuildContext context, Widget bar, {required bool bildirim, required bool kilitli}) =>
      Column(verticalDirection: VerticalDirection.up, children: [
        Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: child)),
        _DokunmaKorumasi(
          key: ValueKey(bildirim),
          kilitli: kilitli,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: sade ? sadeEnCokOlcek : enCokOlcek,
            // Oturum ortasında eklenir: ekran okuyucu duyursun
            child: Semantics(
              key: const ValueKey('ota-bar'),
              container: true,
              liveRegion: true,
              child: Material(
                color: Renk.deniz,
                child: SafeArea(bottom: false, child: bar),
              ),
            ),
          ),
        ),
      ]);

  static const _baslikTr = 'Minik bir güncelleme var';
  static const _baslikEn = 'A small update is ready';

  Widget _bildirim() {
    final android = ota.hemenUygulanabilir;
    final aciklama = android
        ? null
        : tx('Uygulamayı tamamen kapatıp (uygulama değiştiriciden yukarı kaydırıp) yeniden açınca etkin olur.',
            'It takes effect after you fully close the app (swipe it up in the app switcher) and open it again.');
    // Bu katman Navigator'ın Overlay'inin ÜSTÜNDE: Tooltip yok (bkz. GuncellemeKatmani)
    final uygula = TextButton(
      onPressed: () => unawaited(ota.uygula()),
      style: TextButton.styleFrom(
        foregroundColor: sade ? Renk.deniz : Renk.simit,
        backgroundColor: sade ? Renk.simit : null,
        minimumSize: sade ? const Size(0, 56) : null,
        textStyle: TextStyle(fontWeight: FontWeight.w800, fontSize: sade ? 20 : null),
      ),
      child: Text(android ? tx('Şimdi uygula', 'Apply now') : tx('Tamam', 'OK')),
    );
    if (sade) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.auto_awesome_rounded, color: Renk.simit, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Text(tx(_baslikTr, _baslikEn),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 22)),
            ),
          ]),
          if (aciklama != null) ...[
            const SizedBox(height: 6),
            Text(aciklama, style: const TextStyle(color: Colors.white, fontSize: 20)),
          ],
          const SizedBox(height: 10),
          Row(children: [
            if (android) ...[
              Expanded(
                child: TextButton(
                  onPressed: ota.gizle,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 56),
                    textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 20),
                  ),
                  child: Text(tx('Sonra', 'Later')),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(child: uygula),
          ]),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
      child: Row(children: [
        const Icon(Icons.auto_awesome_rounded, color: Renk.simit, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(tx(_baslikTr, _baslikEn), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            if (aciklama != null) Text(aciklama, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ]),
        ),
        uygula,
        if (android)
          IconButton(
            onPressed: ota.gizle,
            icon: Icon(Icons.close_rounded, color: Colors.white70, size: 20, semanticLabel: tx('Sonra', 'Later')),
          ),
      ]),
    );
  }

  Widget _uygulandi() => Padding(
        padding: EdgeInsets.fromLTRB(16, sade ? 12 : 8, 4, sade ? 12 : 8),
        child: Row(children: [
          Icon(Icons.check_circle_rounded, color: Renk.simit, size: sade ? 30 : 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(tx('Güncelleme uygulandı', 'Update applied'),
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: sade ? 22 : null)),
          ),
          IconButton(
            onPressed: ota.uygulandiyiKapat,
            icon: Icon(Icons.close_rounded, color: Colors.white70, size: sade ? 28 : 20, semanticLabel: tx('Kapat', 'Close')),
          ),
        ]),
      );
}

/// Bar yeni çıktığında [OtaKatmani.dokunmaGecikmesi] boyunca, [kilitli] iken (açılır pencere sürüyor)
/// her zaman dokunulamaz; kilitliyken ekran okuyucu da barın düğmelerine ulaşmaz.
class _DokunmaKorumasi extends StatefulWidget {
  const _DokunmaKorumasi({super.key, required this.kilitli, required this.child});

  final bool kilitli;
  final Widget child;

  @override
  State<_DokunmaKorumasi> createState() => _DokunmaKorumasiState();
}

class _DokunmaKorumasiState extends State<_DokunmaKorumasi> {
  bool _hazir = false;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer(OtaKatmani.dokunmaGecikmesi, () {
      if (mounted) setState(() => _hazir = true);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: !_hazir || widget.kilitli,
        child: ExcludeSemantics(excluding: widget.kilitli, child: widget.child),
      );
}
