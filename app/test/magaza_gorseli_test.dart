// App Store inceleme ekran görüntüleri: abonelik başına bir tane (app/magaza/abonelik/pro.png, gold.png).
// Paketler ekranı sahte mağazayla (paketler_test.dart'taki SahteMagaza) iOS görünümünde çizilir.
// Apple bunları yalnızca incelemede kullanır; boyut uygulamanın ekran görüntüleriyle aynı (6.9" iPhone, 1320x2868).
//
// Varsayılan test çalıştırmasında atlanır (MAGAZA_GORSELI yoksa skip). Üretmek için (app klasöründe):
//   MAGAZA_GORSELI=1 flutter test test/magaza_gorseli_test.dart
// Paketler ekranı ya da fiyatlar değişince yeniden üretin; asc-abonelik iş akışı (kur) farklı görüntüyü
// kendiliğinden değiştirmez, durum çıktısında bildirir.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/screens/paketler/paketler_ekrani.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:ailemnerede/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'paketler_test.dart' show SahteMagaza;

const _genislik = 1320.0;
const _yukseklik = 2868.0;
const _olcek = 3.0;

/// Flutter SDK'sındaki Roboto ve Material simgeleri; testin varsayılan yazı tipi kutu çizer.
/// iOS tipografisinin aileleri de Roboto'ya bağlanır (SF yazı tipi Linux'ta yok).
Future<void> _yaziTipleriniYukle() async {
  final kok = Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path; // bin/cache/artifacts/engine/<platform>/flutter_tester
  final klasor = Directory('$kok/bin/cache/artifacts/material_fonts');
  if (!klasor.existsSync()) throw StateError('Yazı tipleri bulunamadı: ${klasor.path} (FLUTTER_ROOT ayarlayın)');
  Future<ByteData> oku(String ad) async => ByteData.sublistView(await File('${klasor.path}/$ad').readAsBytes());
  final roboto = ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf'];
  for (final aile in ['Roboto', 'CupertinoSystemText', 'CupertinoSystemDisplay', '.SF UI Text', '.SF UI Display', '.SF Pro Text']) {
    final y = FontLoader(aile);
    for (final d in roboto) {
      y.addFont(oku(d));
    }
    await y.load();
  }
  await (FontLoader('MaterialIcons')..addFont(oku('MaterialIcons-Regular.otf'))).load();
}

/// Uygulamanın teması; aile adı vermeyen stiller (başlık, düğmeler) testte kutu çizildiği için Roboto'ya bağlanır.
ThemeData _tema() {
  final t = buildTheme();
  TextStyle? aile(TextStyle? s) => s?.copyWith(fontFamily: 'Roboto');
  ButtonStyle? dugme(ButtonStyle? s) => s?.copyWith(textStyle: WidgetStatePropertyAll(aile(s.textStyle?.resolve({}))));
  return t.copyWith(
    appBarTheme: t.appBarTheme.copyWith(titleTextStyle: aile(t.appBarTheme.titleTextStyle)),
    filledButtonTheme: FilledButtonThemeData(style: dugme(t.filledButtonTheme.style)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: dugme(t.outlinedButtonTheme.style)),
  );
}

Future<void> _ciz(WidgetTester t, {required Map<String, bool> bayraklar, required Map<String, String> urunler, required String dosya, Finder? goster}) async {
  final app = AppState()
    ..features = bayraklar
    ..magazaUrunleri = urunler
    ..sigorta = const SigortaAyari()
    ..detail = CircleDetail(id: 7, name: 'Family', myRole: 'admin', mySharingEnabled: true, invite: null, members: const [], plan: Plan.ucretsiz);
  final sinir = GlobalKey();
  await t.pumpWidget(RepaintBoundary(
    key: sinir,
    child: ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: _tema(), home: const PaketlerEkrani()),
    ),
  ));
  await t.pumpAndSettle();
  if (goster != null) {
    await t.ensureVisible(goster);
    await t.pumpAndSettle();
  }
  final kutu = sinir.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bayt = await t.runAsync(() async {
    final resim = await kutu.toImage(pixelRatio: _olcek);
    final veri = await resim.toByteData(format: ui.ImageByteFormat.png);
    resim.dispose();
    return veri!.buffer.asUint8List();
  });
  final f = File('magaza/abonelik/$dosya')..createSync(recursive: true);
  f.writeAsBytesSync(bayt!);
  // ignore: avoid_print
  print('yazıldı: ${f.path} (${bayt.length} bayt)');
}

void main() {
  final uret = Platform.environment['MAGAZA_GORSELI'] == '1';

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('abonelik inceleme ekran görüntüleri (pro.png, gold.png)', (t) async {
    await t.runAsync(_yaziTipleriniYukle);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    t.view.physicalSize = const Size(_genislik, _yukseklik);
    t.view.devicePixelRatio = _olcek;
    final eskiKaynak = AppState.magazaKaynagi;
    AppState.magazaKaynagi = SahteMagaza.new;
    Dil.testIcin('en'); // inceleme ekibi için İngilizce
    try {
      const pro = {'ailemnerede_pro_aylik': 'pro', 'ailemnerede_pro_yillik': 'pro'};
      // Bayraklar canlıdaki gibi: Gold ön gösterimi varsayılan olarak açık (görüntü uygulamayla aynı olsun)
      await _ciz(t, bayraklar: {'premium': true, 'gold_preview': true}, urunler: pro, dosya: 'pro.png');
      expect(find.text('Pro'), findsWidgets);

      await _ciz(t,
          bayraklar: {'premium': true, 'gold_sale': true, 'crash_detection': true, 'gold_preview': true},
          urunler: {...pro, 'ailemnerede_gold_aylik': 'gold', 'ailemnerede_gold_yillik': 'gold'},
          dosya: 'gold.png',
          goster: find.text('Gold').first);
      expect(find.text('Gold'), findsWidgets);
    } finally {
      AppState.magazaKaynagi = eskiKaynak;
      Dil.testIcin('tr');
      debugDefaultTargetPlatformOverride = null;
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    }
  }, skip: !uret);
}
