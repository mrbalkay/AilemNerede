// Deprem düdüğü: üretilen WAV (iOS bildirim sesi kuralları), SOS deseni, titreşim deseni,
// iOS ses klasörü, ekranın başlatıp durdurması, uyarı metinleri, giriş düğmeleri ve OTA'ya
// uygun simgeler.
import 'dart:async';
import 'dart:io';

import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/screens/deprem_dudugu_ekrani.dart';
import 'package:ailemnerede/screens/map_tab.dart' show uyePaneliKapali;
import 'package:ailemnerede/services/deprem_dudugu.dart';
import 'package:ailemnerede/theme.dart';
import 'package:ailemnerede/widgets/common.dart';
import 'package:ailemnerede/widgets/kisi_ekle_butonu.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

String _ascii(Uint8List b, int bas, int uzunluk) => String.fromCharCodes(b.sublist(bas, bas + uzunluk));

void main() {
  setUp(() => Dil.testIcin('tr'));
  tearDown(() => Dil.testIcin('tr'));

  group('WAV', () {
    final wav = DepremDudugu.wavUret();
    final v = ByteData.sublistView(wav);

    test('geçerli 16 bit tek kanal PCM başlığı', () {
      expect(_ascii(wav, 0, 4), 'RIFF');
      expect(_ascii(wav, 8, 4), 'WAVE');
      expect(_ascii(wav, 12, 4), 'fmt ');
      expect(v.getUint16(20, Endian.little), 1, reason: 'PCM');
      expect(v.getUint16(22, Endian.little), 1, reason: 'tek kanal');
      expect(v.getUint32(24, Endian.little), DepremDudugu.ornekleme);
      expect(v.getUint16(34, Endian.little), 16);
      expect(_ascii(wav, 36, 4), 'data');
      expect(v.getUint32(4, Endian.little), wav.length - 8);
      expect(v.getUint32(40, Endian.little), wav.length - 44);
    });

    test('boyut önceden bilinir (yarım dosya yeniden üretilir)', () {
      expect(wav.length, DepremDudugu.wavBoyutu());
    });

    test('iOS bildirim sesi 30 saniyeden kısa', () {
      final saniye = (wav.length - 44) / 2 / DepremDudugu.ornekleme;
      expect(saniye, lessThan(30));
      expect(saniye, greaterThan(20));
      expect(DepremDudugu.sesSuresi.inMilliseconds, closeTo(saniye * 1000, 5));
    });

    test('ötüşte gür (neredeyse tam ölçek), aralarda sessiz', () {
      int ornek(double t) => v.getInt16(44 + (t * DepremDudugu.ornekleme).round() * 2, Endian.little);
      var enBuyuk = 0;
      for (var n = 0; n < DepremDudugu.ornekleme * 0.3; n++) {
        final o = v.getInt16(44 + n * 2, Endian.little).abs();
        if (o > enBuyuk) enBuyuk = o;
      }
      expect(enBuyuk, greaterThan(30000), reason: 'ilk kısa ötüş gür olmalı');
      // 0,3–0,5 arası sessizlik
      expect(ornek(0.4), 0);
      expect(ornek(DepremDudugu.desenSuresi - 0.5), 0, reason: 'desen sonu sessizliği');
    });

    test('ötüş başında tık sesi yok (yumuşak giriş)', () {
      final ilk = v.getInt16(44, Endian.little).abs();
      expect(ilk, lessThan(2000));
    });
  });

  test('desen: üç kısa, üç uzun, üç kısa; çakışmasız ve desen süresinin içinde', () {
    final d = DepremDudugu.desen;
    expect(d, hasLength(9));
    for (var i = 0; i < d.length; i++) {
      expect(d[i].$2, greaterThan(d[i].$1));
      if (i > 0) expect(d[i].$1, greaterThan(d[i - 1].$2));
    }
    expect(d.last.$2, lessThan(DepremDudugu.desenSuresi));
    final sureler = [for (final a in d) a.$2 - a.$1];
    for (final i in [0, 1, 2, 6, 7, 8]) {
      expect(sureler[i], lessThan(0.5), reason: 'kısa ötüş $i');
    }
    for (final i in [3, 4, 5]) {
      expect(sureler[i], greaterThan(0.7), reason: 'uzun ötüş $i');
    }
    expect(DepremDudugu.caliyorMu(0.1), isTrue);
    expect(DepremDudugu.caliyorMu(0.4), isFalse);
    expect(DepremDudugu.caliyorMu(DepremDudugu.desenSuresi + 0.1), isTrue, reason: 'desen yinelenir');
  });

  test('ışık en fazla saniyede 3 kez yanıp söner (ışığa duyarlılık)', () {
    final d = DepremDudugu.desen;
    for (var i = 1; i < d.length; i++) {
      expect(d[i].$1 - d[i - 1].$1, greaterThanOrEqualTo(1 / 3), reason: 'ötüş $i');
    }
  });

  test('titreşim deseni düdük desenine uyar', () {
    final t = DepremDudugu.titresimDeseni;
    expect(t.first, 0);
    expect(t.reduce((a, b) => a + b), (DepremDudugu.desenSuresi * 1000).round());
    expect(t[1], 300, reason: 'ilk kısa ötüş');
    expect(t.where((x) => x == 900), hasLength(3), reason: 'üç uzun ötüş');
  });

  test('iOS ses klasörü: kapsayıcının Library/Sounds klasörü', () {
    expect(DepremDudugu.iosSesKlasoru('/var/mobile/Containers/Data/Application/ABC/tmp/'), '/var/mobile/Containers/Data/Application/ABC/Library/Sounds');
    expect(DepremDudugu.iosSesKlasoru('/var/mobile/Containers/Data/Application/ABC/tmp'), '/var/mobile/Containers/Data/Application/ABC/Library/Sounds');
  });

  test('Android kanalı alarm ses düzeyinde, en yüksek önemde, kendi kimliğiyle', () {
    final k = DepremDudugu.kanal;
    expect(k.id, 'deprem_dudugu');
    expect(k.importance.value, 5);
    expect(k.audioAttributesUsage.value, 4, reason: 'USAGE_ALARM');
    expect(k.vibrationPattern, isNotNull);
  });

  group('ekran', () {
    late ValueNotifier<bool> caliyor;
    late int tazeleme;
    setUp(() {
      caliyor = ValueNotifier(false);
      tazeleme = 0;
    });

    Future<(List<String>, Widget)> kur(
      WidgetTester t, {
      DudukSonuc sonuc = DudukSonuc.calindi,
      TargetPlatform platform = TargetPlatform.iOS,
      DudukSonuc? tazeleSonuc,
      ValueListenable<bool>? kulaklikta,
    }) async {
      final olaylar = <String>[];
      final ekran = DepremDuduguEkrani(
        platform: platform,
        caliyor: caliyor,
        kulaklikta: kulaklikta ?? ValueNotifier(false),
        baslat: () async {
          olaylar.add('baslat');
          caliyor.value = true;
          return sonuc;
        },
        durdur: () async {
          olaylar.add('durdur');
          caliyor.value = false;
        },
        tazele: () async {
          tazeleme++;
          return tazeleSonuc;
        },
        ekran: (acik) async => olaylar.add(acik ? 'ekran-ac' : 'ekran-kapa'),
      );
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => ekran)),
                child: const Text('aç'),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.text('aç'));
      await t.pumpAndSettle(const Duration(milliseconds: 100));
      return (olaylar, ekran);
    }

    testWidgets("Durdur'a iki kez basmak alttaki ekranı kapatmaz", (t) async {
      final (olaylar, _) = await kur(t);
      await t.tap(find.byKey(const ValueKey('duduk-durdur')));
      await t.tap(find.byKey(const ValueKey('duduk-durdur')), warnIfMissed: false);
      await t.pumpAndSettle(const Duration(milliseconds: 100));
      expect(olaylar.where((o) => o == 'durdur'), hasLength(1));
      expect(find.text('aç'), findsOneWidget, reason: 'alttaki ekran yerinde kalmalı');
    });

    testWidgets('düdük başka yerden susturulunca (bildirime dokunma) ekran kapanır', (t) async {
      final (olaylar, _) = await kur(t);
      caliyor.value = false;
      await t.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(DepremDuduguEkrani), findsNothing);
      expect(find.text('aç'), findsOneWidget);
      expect(olaylar, ['ekran-ac', 'baslat', 'ekran-kapa'], reason: 'zaten sustu: yeniden durdurulmaz; ekran eski hâline döner');
    });

    testWidgets('üstünde başka ekran açıkken düdük susturulursa yalnızca düdük ekranı kapanır', (t) async {
      await kur(t);
      final nav = t.state<NavigatorState>(find.byType(Navigator));
      unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('afet ekranı')))));
      await t.pumpAndSettle(const Duration(milliseconds: 100));
      caliyor.value = false;
      await t.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('afet ekranı'), findsOneWidget, reason: 'üstteki ekran kapanmamalı');
      expect(find.byType(DepremDuduguEkrani, skipOffstage: false), findsNothing, reason: 'düdük ekranı kaldırılmalı');
      nav.pop();
      await t.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('aç'), findsOneWidget);
    });

    testWidgets('ses başlarken "başlatılıyor" yazar, çalıyor demez', (t) async {
      final bekle = Completer<DudukSonuc>();
      await t.pumpWidget(MaterialApp(
        home: DepremDuduguEkrani(baslat: () => bekle.future, durdur: () async {}, tazele: () async => null, ekran: (_) async {}, caliyor: caliyor),
      ));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('Düdük başlatılıyor…'), findsOneWidget);
      expect(find.textContaining('Düdük çalıyor'), findsNothing);
      bekle.complete(DudukSonuc.calindi);
      await t.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('Düdük çalıyor'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('ekran açıkken ses saniyede bir tazelenir', (t) async {
      await kur(t);
      final once = tazeleme;
      for (var i = 0; i < 60; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(tazeleme - once, inInclusiveRange(2, 4));
      await t.tap(find.byKey(const ValueKey('duduk-durdur')));
      await t.pumpAndSettle(const Duration(milliseconds: 100));
    });

    testWidgets('iOS: uygulamanın bildirim sesleri kapalıysa nedeni ve Ayarları aç; kilit bilgisi yazmaz', (t) async {
      await kur(t, sonuc: DudukSonuc.sesKapali);
      expect(find.textContaining('bildirim sesleri kapalı'), findsOneWidget);
      expect(find.text('Ayarları aç'), findsOneWidget);
      expect(find.textContaining('Telefon kilitlense de'), findsNothing);
      expect(find.textContaining('Düdük çalıyor'), findsNothing);
      await t.tap(find.byKey(const ValueKey('duduk-durdur')));
      await t.pumpAndSettle(const Duration(milliseconds: 100));
    });

    testWidgets('açılınca çalar, Durdur susturur ve kapatır', (t) async {
      final (olaylar, _) = await kur(t);
      expect(olaylar, ['ekran-ac', 'baslat'], reason: 'ekran açık ve parlak tutulur');
      expect(find.text('Deprem düdüğü'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('duduk-durdur')));
      await t.pumpAndSettle(const Duration(milliseconds: 100));
      expect(olaylar, ['ekran-ac', 'baslat', 'durdur', 'ekran-kapa'], reason: 'bir kez durdurulmalı, ekran eski hâline dönmeli');
      expect(find.byType(DepremDuduguEkrani), findsNothing);
    });

    testWidgets('geri ile kapanınca da susar', (t) async {
      final (olaylar, _) = await kur(t);
      final nav = t.state<NavigatorState>(find.byType(Navigator));
      nav.pop();
      await t.pumpAndSettle(const Duration(milliseconds: 100));
      expect(olaylar, ['ekran-ac', 'baslat', 'ekran-kapa', 'durdur']);
    });

    testWidgets('ekran düdük deseninde yanıp söner; kapatılınca sabit beyaz', (t) async {
      await kur(t);
      Color zemin() => t.widget<Scaffold>(find.descendant(of: find.byType(DepremDuduguEkrani), matching: find.byType(Scaffold))).backgroundColor!;
      final renkler = <Color>{};
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 50));
        renkler.add(zemin());
      }
      expect(renkler, hasLength(2), reason: 'beyaz ve kırmızı arasında yanıp sönmeli');
      await t.tap(find.byType(Switch));
      await t.pump();
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 50));
        expect(zemin(), Colors.white);
      }
      await t.tap(find.byKey(const ValueKey('duduk-durdur')));
      await t.pumpAndSettle(const Duration(milliseconds: 100));
    });

    testWidgets('yerel yüksek ses: sessiz modda da duyulur, 10 dakika, uyarı yok', (t) async {
      await kur(t, sonuc: DudukSonuc.yuksekSes);
      expect(find.textContaining('sessiz modda da duyulur'), findsOneWidget);
      expect(find.textContaining('10 dakika'), findsOneWidget);
      expect(find.textContaining('Düdük çalıyor'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
      await t.tap(find.byKey(const ValueKey('duduk-durdur')));
      await t.pumpAndSettle(const Duration(milliseconds: 100));
    });

    testWidgets('yerel düdük susup bildirim yoluna geçilince metin güncellenir', (t) async {
      await kur(t, sonuc: DudukSonuc.yuksekSes, tazeleSonuc: DudukSonuc.izinYok);
      await t.pump(const Duration(milliseconds: 1100));
      expect(find.textContaining('Bildirim izni kapalı'), findsOneWidget);
      expect(find.textContaining('sessiz modda da duyulur'), findsNothing);
      await t.tap(find.byKey(const ValueKey('duduk-durdur')));
      await t.pumpAndSettle(const Duration(milliseconds: 100));
    });

    testWidgets('ses kulaklıktan çıkıyorsa uyarı görünür', (t) async {
      final kulak = ValueNotifier(false);
      await kur(t, sonuc: DudukSonuc.yuksekSes, kulaklikta: kulak);
      expect(find.textContaining('kulaklıktan'), findsNothing);
      kulak.value = true;
      await t.pump();
      expect(find.textContaining('kulaklıktan'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('duduk-durdur')));
      await t.pumpAndSettle(const Duration(milliseconds: 100));
    });

    testWidgets('Android yerel yüksek ses: alarm ses düzeyi en yüksek', (t) async {
      await kur(t, sonuc: DudukSonuc.yuksekSes, platform: TargetPlatform.android);
      expect(find.textContaining('alarm ses düzeyi en yükseğe'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('duduk-durdur')));
      await t.pumpAndSettle(const Duration(milliseconds: 100));
    });

    testWidgets('iOS: sessiz mod uyarısı', (t) async {
      await kur(t);
      expect(find.textContaining('sessiz modu'), findsOneWidget);
      expect(find.textContaining('Düdük çalıyor'), findsOneWidget);
      expect(find.textContaining('Telefon kilitlense de'), findsOneWidget);
      expect(find.text('Ayarları aç'), findsNothing);
      await t.tap(find.byKey(const ValueKey('duduk-durdur')));
      await t.pumpAndSettle(const Duration(milliseconds: 100));
    });

    testWidgets('Android: alarm ses düzeyi bilgisi', (t) async {
      await kur(t, platform: TargetPlatform.android);
      expect(find.textContaining('alarm ses düzeyinde'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('duduk-durdur')));
      await t.pumpAndSettle(const Duration(milliseconds: 100));
    });

    testWidgets('izin yoksa nedeni ve Ayarları aç', (t) async {
      await kur(t, sonuc: DudukSonuc.izinYok);
      expect(find.textContaining('Bildirim izni kapalı'), findsOneWidget);
      expect(find.text('Ayarları aç'), findsOneWidget);
      expect(find.textContaining('yalnızca ekran açıkken yanar'), findsOneWidget);
      expect(find.textContaining('Düdük çalıyor'), findsNothing, reason: 'ses yokken çalıyor denmez');
      await t.tap(find.byKey(const ValueKey('duduk-durdur')));
      await t.pumpAndSettle(const Duration(milliseconds: 100));
    });

    testWidgets('küçük ekranda ve büyük yazıda taşmaz; İngilizce', (t) async {
      Dil.testIcin('en');
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(2)),
          child: DepremDuduguEkrani(baslat: () async => DudukSonuc.izinYok, durdur: () async {}, tazele: () async => null, ekran: (_) async {}, caliyor: ValueNotifier(false)),
        ),
      ));
      await t.pump(const Duration(milliseconds: 100));
      expect(t.takeException(), isNull);
      expect(find.text('Earthquake whistle'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });

  testWidgets('harita düğmesi: "Düdük" etiketi, erişilebilirlikte tam ad, dokununca ekran açılır', (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: DepremDuduguButonu()))));
    expect(find.text('Düdük'), findsOneWidget);
    expect(find.byIcon(Icons.campaign_rounded), findsOneWidget);
    expect(t.getSemantics(find.byType(EtiketliYuvarlakDugme)), matchesSemantics(label: 'Deprem düdüğü', isButton: true, hasEnabledState: true, isEnabled: true, hasTapAction: true));
    expect(t.getSize(find.byType(DepremDuduguButonu)).width, lessThanOrEqualTo(KisiEkleButonu.genislik));
    h.dispose();
    // Gerçek servis platform eklentisi ister: yalnızca ekranın açıldığına bakılır
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (c) async => c.method == 'checkPermissionStatus' ? 0 : <int, int>{},
    );
    await t.tap(find.text('Düdük'));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(DepremDuduguEkrani), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('duduk-durdur')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(DepremDuduguEkrani), findsNothing);
    expect(DepremDudugu.caliyor.value, isFalse);
  });

  test('iOS penceresi: çalmış olanlar ve yaklaşık 4 dakika ileri; 64 sınırının çok altında', () {
    final a = DepremDudugu.iosAraligi;
    expect(DepremDudugu.iosHedef(Duration.zero), DepremDudugu.iosIleri + 1);
    expect(a * DepremDudugu.iosIleri, greaterThan(const Duration(minutes: 3)));
    // Bir saat sonra da bekleyen (henüz çalmamış) sayısı aynı kalır
    final saat = const Duration(hours: 1);
    final calmis = saat.inMilliseconds ~/ a.inMilliseconds + 1;
    expect(DepremDudugu.iosHedef(saat) - calmis, DepremDudugu.iosIleri);
    expect(DepremDudugu.iosIleri, lessThan(16));
    expect(a, greaterThan(DepremDudugu.sesSuresi), reason: 'sesler üst üste binmez');
  });

  test('iOS: kilitliyken pencere tükendiyse boşluk anlaşılır (düdük baştan başlar)', () {
    final a = DepremDudugu.iosAraligi;
    final kurulan = DepremDudugu.iosHedef(const Duration(seconds: 30));
    expect(DepremDudugu.iosBosluk(kurulan, const Duration(seconds: 31)), isFalse, reason: 'pencere sürüyor');
    expect(DepremDudugu.iosBosluk(kurulan, a * kurulan), isTrue, reason: 'sıradaki an geldi: kurulmamış');
    expect(DepremDudugu.iosBosluk(kurulan, const Duration(minutes: 10)), isTrue);
  });

  test('harita: düdük Kişi ekle düğmesinin altında, sağ sütunda', () {
    final kod = File('lib/screens/map_tab.dart').readAsStringSync();
    final kisi = kod.indexOf('KisiEkleButonu(');
    final duduk = kod.indexOf('DepremDuduguButonu()');
    expect(kisi, greaterThan(0));
    expect(duduk, greaterThan(kisi), reason: 'düdük Kişi ekle düğmesinden sonra (altında)');
    expect(kod.indexOf('DepremDuduguButonu()', duduk + 1), -1, reason: 'haritada tek düdük düğmesi');
  });

  test('üye paneli kapalıyken bir kişi satırı kadar (büyük yazıda büyür)', () {
    expect(uyePaneliKapali(TextScaler.noScaling), 96);
    expect(uyePaneliKapali(const TextScaler.linear(2)), greaterThan(96));
  });

  for (final olcek in [1.0, 1.3, 2.0, 3.0]) {
    testWidgets('kapalı üye paneli kişi satırını kesmez (yazı x$olcek, uzun durum)', (t) async {
      final anahtar = GlobalKey();
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: MediaQuery(
          data: MediaQueryData(size: const Size(390, 844), textScaler: TextScaler.linear(olcek)),
          child: Scaffold(
            body: Column(children: [
              ListTile(
                key: anahtar,
                leading: const MemberAvatar(name: 'Ayşe', color: '#0A7A70', userId: 2),
                title: const Text('Ayşe Yılmaz Kara Deniz Uzun Ad (sen)', style: TextStyle(fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: const Text('Okul · 2 saattir orada · güncellendi 3 dakika önce · uzun yer adı', maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ]),
          ),
        ),
      ));
      final satir = t.getSize(find.byKey(anahtar)).height;
      expect(uyePaneliKapali(TextScaler.linear(olcek)), greaterThanOrEqualTo(24 + satir));
    });
  }

  group('yerel düdük', () {
    const kanal = MethodChannel('ailemnerede/duduk');
    final cagrilar = <MethodCall>[];
    setUp(() {
      cagrilar.clear();
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
    });
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(kanal, null);
    });

    test('Android: başlıksız PCM ve örnekleme hızı gönderilir, yüksek ses; durdur yerel düdüğü susturur', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(kanal, (c) async {
        cagrilar.add(c);
        return c.method == 'cal' ? true : null;
      });
      expect(await DepremDudugu.baslat(), DudukSonuc.yuksekSes);
      final cal = cagrilar.single;
      expect(cal.method, 'cal');
      final pcm = (cal.arguments as Map)['pcm'] as Uint8List;
      expect(pcm.length, DepremDudugu.wavBoyutu(tekrar: 1) - 44, reason: 'WAV başlığı olmadan bir desen');
      expect((cal.arguments as Map)['hiz'], DepremDudugu.ornekleme);
      await DepremDudugu.durdur();
      expect(cagrilar.last.method, 'durdur');
      expect(DepremDudugu.caliyor.value, isFalse);
    });

    test('yerel kanal çalamazsa bildirim yoluna geçilir', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(kanal, (c) async => false);
      // Bildirim izni reddedilmiş: bildirim yolu izinYok döner (yerel yol denenip bırakıldı)
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/permissions/methods'),
        (c) async => c.method == 'checkPermissionStatus' ? 4 : <int, int>{17: 4},
      );
      expect(await DepremDudugu.baslat(), DudukSonuc.izinYok);
      await DepremDudugu.durdur();
    });

    test('yerel düdük kendiliğinden sustuysa tazele yeniden başlatır', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      var uzat = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(kanal, (c) async {
        cagrilar.add(c);
        return switch (c.method) {
          'cal' => true,
          'uzat' => uzat,
          _ => null,
        };
      });
      expect(await DepremDudugu.baslat(), DudukSonuc.yuksekSes);
      DepremDudugu.uzatmaZamaniGeldi();
      expect(await DepremDudugu.tazele(), isNull);
      expect(cagrilar.map((c) => c.method), ['cal', 'uzat']);
      // 10 dakika doldu ya da ses sistemi kesti: uzat false
      uzat = false;
      DepremDudugu.uzatmaZamaniGeldi();
      expect(await DepremDudugu.tazele(), isNull, reason: 'yeniden çaldı, durum değişmedi');
      expect(cagrilar.map((c) => c.method), ['cal', 'uzat', 'uzat', 'cal']);
      await DepremDudugu.durdur();
      expect(cagrilar.last.method, 'durdur');
    });

    test('yerel düdük susup yeniden çalamazsa bildirim yoluna geçilir ve yeni sonuç döner', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      var cal = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(kanal, (c) async {
        cagrilar.add(c);
        return switch (c.method) {
          'cal' => cal,
          'uzat' => false,
          _ => null,
        };
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/permissions/methods'),
        (c) async => c.method == 'checkPermissionStatus' ? 4 : <int, int>{17: 4},
      );
      expect(await DepremDudugu.baslat(), DudukSonuc.yuksekSes);
      cal = false;
      DepremDudugu.uzatmaZamaniGeldi();
      expect(await DepremDudugu.tazele(), DudukSonuc.izinYok);
      // Artık yerel yol kullanılmıyor: durdur yerel kanala gitmez
      cagrilar.clear();
      await DepremDudugu.durdur();
      expect(cagrilar, isEmpty);
    });

    test('iOS: ses kulaklıktan çıkıyorsa kulaklikta true olur, durdurunca sıfırlanır', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(kanal, (c) async {
        cagrilar.add(c);
        return switch (c.method) {
          'cal' => true,
          'hoparlor' => false,
          _ => null,
        };
      });
      expect(await DepremDudugu.baslat(), DudukSonuc.yuksekSes);
      expect((cagrilar.first.arguments as Map)['wav'], isA<Uint8List>());
      expect(DepremDudugu.kulaklikta.value, isTrue);
      await DepremDudugu.durdur();
      expect(DepremDudugu.kulaklikta.value, isFalse);
    });
  });

  test('OTA: düdük dosyaları yalnızca mağaza sürümünde olan simgeleri kullanır', () {
    // 1.2.5 mağaza sürümünde (2b103cd) zaten kullanılan simgeler: yeni simge yazı tipini değiştirir
    const izinli = {'campaign_rounded', 'stop_circle_outlined', 'warning_amber_rounded', 'info_outline_rounded', 'settings_rounded', 'chevron_right_rounded'};
    for (final yol in ['lib/screens/deprem_dudugu_ekrani.dart', 'lib/services/deprem_dudugu.dart']) {
      final simgeler = RegExp(r'Icons\.([a-z_0-9]+)').allMatches(File(yol).readAsStringSync()).map((m) => m.group(1)!).toSet();
      expect(izinli.containsAll(simgeler), isTrue, reason: '$yol: ${simgeler.difference(izinli)}');
    }
  });
}
