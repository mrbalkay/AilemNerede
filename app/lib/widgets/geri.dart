import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/dil.dart';
import 'sade_olcek.dart';

/// Sol kenardan sağa çekerek geri dönme şeridinin genişliği (iOS tarzı geçişin kendi şeridiyle aynı)
const geriKaydirmaGenisligi = 20.0;

/// Ortak Geri düğmesi: AppBar'ı olmayan (kendi başlığını çizen) ekranların üstüne konur. Yalnızca
/// geri gidilebilecek bir ekran varsa görünür (kök ekranda, sekmelerde görünmez). 48dp dokunma alanı,
/// "Geri" ipucu (ekran okuyucu AppBar'ın Geri düğmesi gibi "Geri, düğme" okur); yazı ölçeğiyle
/// (sade görünümde en az 1,3, en çok 2) büyür.
/// Kapanması engellenmiş ekranlarda (PopScope) basınca kapanmaz.
class GeriButonu extends StatelessWidget {
  const GeriButonu({super.key});

  /// Bu ekrandan geri gidilebilir mi (AppBar'ın Geri düğmesini gösterme koşuluyla aynı)
  static bool gorunur(BuildContext context) => ModalRoute.of(context)?.impliesAppBarDismissal ?? false;

  @override
  Widget build(BuildContext context) {
    if (!gorunur(context)) return const SizedBox.shrink();
    final olcek = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, sadeEnCokOlcek);
    final ios = switch (Theme.of(context).platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => true,
      _ => false,
    };
    final boyut = kMinInteractiveDimension * olcek;
    return IconButton(
      tooltip: tx('Geri', 'Back'),
      iconSize: 24 * olcek,
      color: Theme.of(context).appBarTheme.foregroundColor,
      constraints: BoxConstraints(minWidth: boyut, minHeight: boyut),
      // Kapanması engellenmiş ekranlarda (PopScope) kapatmaz
      onPressed: () => Navigator.maybePop(context),
      icon: Icon(ios ? Icons.arrow_back_ios_new_rounded : Icons.arrow_back_rounded),
    );
  }
}

/// AppBar'ı olmayan ekranların en üstündeki Geri satırı (SafeArea içine, içerikten önce konur):
/// başa yaslı [GeriButonu]. Geri gidilemiyorsa hiç yer kaplamaz.
class GeriSatiri extends StatelessWidget {
  const GeriSatiri({super.key});

  @override
  Widget build(BuildContext context) {
    if (!GeriButonu.gorunur(context)) return const SizedBox.shrink();
    return const Padding(
      padding: EdgeInsetsDirectional.only(start: 4, top: 4),
      child: Align(alignment: AlignmentDirectional.centerStart, child: GeriButonu()),
    );
  }
}

/// Ekranın tamamına yayılan haritalar dokunuşu hemen kaptığı için sol kenardan sağa çekerek geri
/// dönme haritanın üstünde çalışmaz. Bu sarmalayıcı, ekran geri çekilebilir durumdayken haritanın
/// ekranın sol kenarındaki şeride ([geriKaydirmaGenisligi], çentikli yatay ekranda kenar boşluğu
/// kadar) düşen kısmını dokunuşa kapatır; o şeritten başlayan çekme geri dönüşe gider, haritanın
/// geri kalanı kaydırılabilir. Kök ekranda (geri gidilecek yer yokken) etkisizdir.
class GeriKaydirmaKorumasi extends SingleChildRenderObjectWidget {
  const GeriKaydirmaKorumasi({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _KenarKorumasi(_ayar(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) => (renderObject as _KenarKorumasi).ayar = _ayar(context);

  static _Ayar _ayar(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final bosluk = MediaQuery.paddingOf(context);
    final tema = Theme.of(context);
    // Kenardan çekme yalnızca iOS tarzı geçişte var (masaüstünde yok): orada harita hiç kısılmaz
    final cekmeVar = tema.pageTransitionsTheme.builders[tema.platform] is CupertinoPageTransitionsBuilder;
    return _Ayar(
      rota: cekmeVar ? ModalRoute.of(context) : null,
      rtl: rtl,
      genislik: math.max(geriKaydirmaGenisligi, rtl ? bosluk.right : bosluk.left),
      ekranGenisligi: MediaQuery.sizeOf(context).width,
    );
  }
}

class _Ayar {
  const _Ayar({required this.rota, required this.rtl, required this.genislik, required this.ekranGenisligi});

  final ModalRoute<Object?>? rota;
  final bool rtl;
  final double genislik;
  final double ekranGenisligi;
}

class _KenarKorumasi extends RenderProxyBox {
  _KenarKorumasi(this.ayar);

  _Ayar ayar;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (size.contains(position) && _seritte(position)) {
      // AbsorbPointer gibi: dokunuş haritaya (ve alttaki kardeşlere) gitmez, rotanın geri çekme
      // algılayıcısı (sayfanın üstünde) yalnız kalır
      return true;
    }
    return super.hitTest(result, position: position);
  }

  bool _seritte(Offset position) {
    final rota = ayar.rota;
    // Dokunuş anında (kareler arasında) okunur: PopScope ya da yeni bir rota hemen yansır
    if (rota == null || !rota.isCurrent || !rota.popGestureEnabled) return false;
    final x = localToGlobal(position).dx;
    return ayar.rtl ? x >= ayar.ekranGenisligi - ayar.genislik : x < ayar.genislik;
  }
}

/// Sağa çekerek geri dönme şeridi sayfanın en üstündedir ve o şeritten başlayan yatay sürüklemeyi
/// altındaki kaydırıcıya (Slider) ya da yatay listeye karşı her zaman kazanır: kaydırıcıyı en
/// solundan tutan kullanıcı değeri değiştiremez, ekran kapanır. Bu sarmalayıcı yatay sürüklenen
/// denetimleri iki yandan şeridin dışına alır (çentikli yatay ekranda kenar boşluğu kadar; sağdan
/// sola yazımda şerit sağdadır, iki yan da korunur). Yatay listeyi sarınca liste şeridin içine
/// kaymaz. [ustBosluk]: üst öğelerin her iki yanda zaten verdiği boşluk (düşülür).
class GeriKenarPayi extends StatelessWidget {
  const GeriKenarPayi({super.key, required this.child, this.ustBosluk = 0});

  final Widget child;
  final double ustBosluk;

  @override
  Widget build(BuildContext context) {
    final bosluk = MediaQuery.paddingOf(context);
    double pay(double kenar) => math.max(0, math.max(geriKaydirmaGenisligi, kenar) - ustBosluk);
    return Padding(padding: EdgeInsets.only(left: pay(bosluk.left), right: pay(bosluk.right)), child: child);
  }
}
