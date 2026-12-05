import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'screens/auth_screens.dart';
import 'screens/home_screen.dart';
import 'screens/onboarding_screens.dart';
import 'services/location_service.dart';
import 'state/app_state.dart';
import 'theme.dart';
import 'widgets/common.dart';

class AilemNeredeApp extends StatelessWidget {
  const AilemNeredeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ailem Nerede?',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      locale: const Locale('tr', 'TR'),
      supportedLocales: const [Locale('tr', 'TR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Material'e henüz geçmemiş paketler (ör. flutter_map) için tema/yerelleştirme köprüsü
      // ignore: deprecated_member_use
      builder: (context, child) => MaterialUiCompatibilityBridge(child: child!),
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
      AppStatus.loading => const Scaffold(body: Center(child: Brand(size: 72))),
      AppStatus.signedOut => const WelcomeScreen(),
      AppStatus.needsCircle => const CircleSetupScreen(),
      AppStatus.ready => (!app.permissionIntroDone && LocationService.supported) ? const PermissionIntroScreen() : const HomeScreen(),
    };
  }
}
