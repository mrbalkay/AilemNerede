import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'l10n/dil.dart';
import 'screens/auth_screens.dart';
import 'screens/home_screen.dart';
import 'screens/onboarding_screens.dart';
import 'services/location_service.dart';
import 'services/ota_guncelleme.dart';
import 'state/app_state.dart';
import 'theme.dart';
import 'widgets/baglanti_yok.dart';
import 'widgets/common.dart';
import 'widgets/guncelleme_bari.dart';
import 'widgets/ota_bildirimi.dart';

class AilemNeredeApp extends StatefulWidget {
  const AilemNeredeApp({super.key, this.ota});

  /// Uzaktan küçük güncelleme (Shorebird); null: bildirim gösterilmez
  final OtaGuncelleme? ota;

  @override
  State<AilemNeredeApp> createState() => _AilemNeredeAppState();
}

class _AilemNeredeAppState extends State<AilemNeredeApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Telefonun dili değişti: kullanıcı bir dil sabitlememişse uygulama da onu izler.
  @override
  void didChangeLocales(List<Locale>? locales) => Dil.sistemDegisti();

  @override
  Widget build(BuildContext context) {
    // Metinler build sırasında seçildiği için dil değişince bütün ağaç yeniden kurulur
    return ValueListenableBuilder<String>(
      valueListenable: Dil.degisim,
      builder: (context, dil, _) => KeyedSubtree(key: ValueKey(dil), child: _uygulama(dil)),
    );
  }

  /// Açık açılır pencereleri sayar (OTA barı pencere sürerken dokunulamaz). Dil değişince
  /// Navigator yeniden kurulur, eski pencereler kapanma bildirmeden gider: sayaç da yenilenir.
  PencereGozlemcisi? _pencereler;
  String? _pencerelerDili;

  Widget _uygulama(String dil) {
    if (_pencerelerDili != dil) {
      _pencerelerDili = dil;
      _pencereler = PencereGozlemcisi();
    }
    final pencereler = _pencereler!;
    return MaterialApp(
      title: 'Ailem Nerede?',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      locale: Dil.yerel,
      supportedLocales: const [Locale('tr', 'TR'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Material'e henüz geçmemiş paketler için tema/yerelleştirme köprüsü
      // ignore: deprecated_member_use
      builder: (context, child) => MaterialUiCompatibilityBridge(
        child: _GuncellemeBari(
          child: widget.ota == null ? child! : _OtaBari(ota: widget.ota!, pencereler: pencereler.acik, child: child!),
        ),
      ),
      navigatorObservers: [pencereler],
      routes: {
        '/cember-ekle': (_) => const CircleSetupScreen(standalone: true),
      },
      home: const _Root(),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return switch (app.status) {
      AppStatus.loading => const SplashView(),
      AppStatus.signedOut => const WelcomeScreen(),
      AppStatus.offline => BaglantiYokEkrani(onTekrarDene: app.retryBootstrap, onCikis: app.logout, mesaj: app.offlineMessage),
      AppStatus.needsCircle => const CircleSetupScreen(),
      AppStatus.ready => (!app.permissionIntroDone && LocationService.supported) ? const PermissionIntroScreen() : const HomeScreen(),
    };
  }
}

/// Mağazada yeni sürüm varsa bütün ekranların üstünde "Güncelle" barı
class _GuncellemeBari extends StatelessWidget {
  const _GuncellemeBari({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final bilgi = app.guncellemeGizli ? null : app.guncelleme;
    return GuncellemeKatmani(
      bilgi: bilgi,
      onGuncelle: () {
        // Mağaza açılamazsa (tarayıcı yok, geçersiz adres) yakalanmamış hata bırakma
        if (bilgi != null) unawaited(launchUrl(Uri.parse(bilgi.adres), mode: LaunchMode.externalApplication).catchError((Object _) => false));
      },
      onKapat: app.guncellemeyiGizle,
      child: child,
    );
  }
}

/// Uzaktan küçük güncelleme indirildiyse "Minik bir güncelleme var" barı. Açılış, giriş/kayıt
/// (rıza) ve konum izni akışı sürerken ya da mağaza "Güncelle" barı görünürken çıkmaz.
class _OtaBari extends StatelessWidget {
  const _OtaBari({required this.ota, required this.pencereler, required this.child});

  final OtaGuncelleme ota;
  final ValueListenable<int> pencereler;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final engelli = app.status != AppStatus.ready ||
        (!app.permissionIntroDone && LocationService.supported) ||
        (app.guncelleme != null && !app.guncellemeGizli);
    return OtaKatmani(ota: ota, sade: app.sadeGorunumEtkin, engelli: engelli, acikPencere: pencereler, child: child);
  }
}
