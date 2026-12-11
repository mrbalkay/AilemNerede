import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// Ailem Nerede? renkleri ("Sıcak yuva", 1.2.6) — tanıtım sitesi (site.css) ve uygulama simgesiyle
/// (tool/simgeler.js) aynı palet. Beyaz yazı [deniz] ve [turkuaz] üstünde AA kontrastındadır.
class Renk {
  /// Ana koyu: başlıklar, dolu düğmeler (simgedeki konum işaretinin alt tonu)
  static const deniz = Color(0xFF073B37);

  /// Eylem rengi ve açılış ekranı zemini
  static const turkuaz = Color(0xFF0A7A70);

  /// Parlak turkuaz: yalnızca süs ve geçişler (üstünde beyaz yazı okunmaz)
  static const parlak = Color(0xFF1FBFA8);
  static const turkuazAcik = Color(0xFFD3F2EC);

  /// Sıcak ışık: vurgu, pencere ışığı, "vardı" anı
  static const simit = Color(0xFFF6B93B);
  static const kagit = Color(0xFFF4F8F7);
  static const murekkep = Color(0xFF12201F);
  static const gri = Color(0xFF51625F);
  static const cizgi = Color(0xFFCFDCDA);
  static const sos = Color(0xFFE5484D);

  static Color hex(String? value, [Color fallback = turkuaz]) {
    if (value == null || value.length != 7 || !value.startsWith('#')) return fallback;
    final v = int.tryParse(value.substring(1), radix: 16);
    return v == null ? fallback : Color(0xFF000000 | v);
  }
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Renk.turkuaz,
    primary: Renk.deniz,
    secondary: Renk.turkuaz,
    tertiary: Renk.simit,
    error: Renk.sos,
    surface: Colors.white,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: Renk.kagit,
    appBarTheme: const AppBarTheme(
      backgroundColor: Renk.kagit,
      foregroundColor: Renk.deniz,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(color: Renk.deniz, fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.3),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Renk.deniz,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(52),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Renk.deniz,
        minimumSize: const Size.fromHeight(52),
        shape: const StadiumBorder(),
        side: const BorderSide(color: Renk.deniz, width: 1.5),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Renk.cizgi)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Renk.cizgi)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Renk.turkuaz, width: 2)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: Renk.turkuazAcik,
      labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    ),
    listTileTheme: const ListTileThemeData(iconColor: Renk.deniz),
    // Her ekranda sol kenardan sağa çekerek geri dönülür: Android'de de iOS'taki geçiş kullanılır
    // (geri çekmeyi o sağlar). Kapanması engellenmiş (PopScope) ve tam ekran pencere rotalarında
    // çekme kendiliğinden kapalıdır.
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
    }),
    useMaterial3: true,
  );
}
