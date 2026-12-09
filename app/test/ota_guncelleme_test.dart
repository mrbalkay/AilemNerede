// Uzaktan (OTA) küçük güncelleme: Shorebird yoksa hiçbir şey yapılmaz; varsa sessizce indirilir,
// "Minik bir güncelleme var" bildirimi bir kez çıkar; hata sessizdir ve sonra yeniden denenir.
import 'dart:async';

import 'package:ailemnerede/services/ota_guncelleme.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Shorebird'ün yerine geçen sahte güncelleyici
class SahteGuncelleyici implements OtaGuncelleyici {
  SahteGuncelleyici({this.kullanilabilir = true, this.mevcut, this.sonraki, this.durum = OtaDurumu.guncel, this.indirilecek});

  @override
  bool kullanilabilir;
  int? mevcut;
  int? sonraki;
  OtaDurumu durum;

  /// İndirilince sonraki yama bu olur
  int? indirilecek;
  Object? denetimHatasi;
  Object? indirmeHatasi;

  /// Motorun kendi güncelleyicisi indirmeyi sürdürüyor: update() hemen döner (IN_PROGRESS), yama inmemiştir
  bool indirmeSuruyor = false;
  Completer<void>? denetimBekle;
  int mevcutOkuma = 0;
  int denetimSayisi = 0;
  int indirmeSayisi = 0;

  @override
  Future<int?> mevcutYama() async {
    mevcutOkuma++;
    return mevcut;
  }

  @override
  Future<int?> sonrakiYama() async => sonraki;

  @override
  Future<OtaDurumu> denetle() async {
    denetimSayisi++;
    if (denetimBekle != null) await denetimBekle!.future;
    if (denetimHatasi != null) throw denetimHatasi!;
    return durum;
  }

  @override
  Future<void> indir() async {
    indirmeSayisi++;
    if (indirmeHatasi != null) throw indirmeHatasi!;
    if (indirmeSuruyor) return;
    sonraki = indirilecek;
    durum = OtaDurumu.yenidenBaslatGerekli;
  }
}

void main() {
  late DateTime simdi;
  late int yenidenBaslatma;
  late List<({Duration sure, void Function() is_})> zamanlayicilar;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    simdi = DateTime(2026, 12, 9, 10);
    yenidenBaslatma = 0;
    zamanlayicilar = [];
  });

  OtaGuncelleme kur(OtaGuncelleyici g, {bool android = true, bool izinli = true}) => OtaGuncelleme(
        guncelleyici: g,
        android: android,
        izinli: izinli,
        saat: () => simdi,
        yenidenBaslat: () async => yenidenBaslatma++,
        zamanlayici: (sure, is_) {
          zamanlayicilar.add((sure: sure, is_: is_));
          return Timer(const Duration(days: 365), () {});
        },
      );

  test('Shorebird yoksa (düz derleme, test, web) hiçbir şey yapılmaz', () async {
    final g = SahteGuncelleyici(kullanilabilir: false, durum: OtaDurumu.yeniVar, indirilecek: 1);
    final ota = kur(g);
    var bildirildi = 0;
    ota.addListener(() => bildirildi++);
    await ota.denetle();
    expect(g.denetimSayisi, 0);
    expect(g.indirmeSayisi, 0);
    expect(ota.bildirimVar, isFalse);
    expect(bildirildi, 0);
  });

  test('varsayılan güncelleyici testte (hata ayıklama derlemesi) kullanılamaz', () {
    expect(varsayilanGuncelleyici().kullanilabilir, isFalse);
  });

  test('yeni yama varsa sessizce indirilir, sonra bildirim bir kez çıkar', () async {
    final g = SahteGuncelleyici(mevcut: null, sonraki: null, durum: OtaDurumu.yeniVar)..indirilecek = 1;
    final ota = kur(g);
    var bildirildi = 0;
    ota.addListener(() => bildirildi++);
    await ota.denetle();
    expect(g.indirmeSayisi, 1);
    expect(ota.bildirimVar, isTrue);
    expect(bildirildi, 1);

    // Yeniden denetim (süre geçse de) indirmez, bildirimi yinelemez
    simdi = simdi.add(const Duration(hours: 2));
    await ota.denetle();
    expect(g.indirmeSayisi, 1);
    expect(bildirildi, 1);

    // Kullanıcı kapatınca bu oturumda yeniden çıkmaz
    ota.gizle();
    simdi = simdi.add(const Duration(hours: 2));
    await ota.denetle();
    expect(ota.bildirimVar, isFalse);
  });

  test('Shorebird yamayı kendisi (açılışta) indirdiyse yeniden indirilmeden bildirim çıkar', () async {
    final g = SahteGuncelleyici(mevcut: 1, sonraki: 2);
    final ota = kur(g);
    await ota.denetle();
    expect(g.indirmeSayisi, 0);
    expect(ota.bildirimVar, isTrue);
  });

  test('yeniden başlatma gerekiyorsa (indirilmiş ya da geri çekilmiş yama) bildirim çıkar', () async {
    // Geri çekilen yama: çalışan 2, bir sonraki açılışta mağaza sürümü (yama yok)
    final g = SahteGuncelleyici(mevcut: 2, sonraki: null, durum: OtaDurumu.yenidenBaslatGerekli);
    final ota = kur(g);
    await ota.denetle();
    expect(ota.bildirimVar, isTrue);
  });

  test('yeniden başlatma denense de sonraki yama çalışanla aynıysa bildirim çıkmaz', () async {
    final g = SahteGuncelleyici(mevcut: 2, sonraki: 2, durum: OtaDurumu.yenidenBaslatGerekli);
    final ota = kur(g);
    await ota.denetle();
    expect(ota.bildirimVar, isFalse);
  });

  test('motor yamayı kendisi indiriyorken (update hemen döner) bildirim çıkmaz; az sonra yeniden bakılır', () async {
    final g = SahteGuncelleyici(mevcut: null, sonraki: null, durum: OtaDurumu.yeniVar, indirilecek: 1)..indirmeSuruyor = true;
    final ota = kur(g);
    await ota.denetle();
    expect(g.indirmeSayisi, 1);
    expect(ota.bildirimVar, isFalse, reason: 'yama henüz inmedi: "Şimdi uygula" indirmeyi yarıda keserdi');
    expect(zamanlayicilar.map((z) => z.sure), [OtaGuncelleme.indirmeBekleme]);

    // İndirme bitti; zamanlayıcı yeniden denetler
    g
      ..sonraki = 1
      ..durum = OtaDurumu.yenidenBaslatGerekli;
    simdi = simdi.add(OtaGuncelleme.indirmeBekleme);
    zamanlayicilar.single.is_();
    await pumpEventQueue();
    expect(ota.bildirimVar, isTrue);
    expect(g.indirmeSayisi, 1, reason: 'indirme zaten bitti, yeniden indirilmez');
  });

  test('giriş yapılmadan (izin yok) Shorebird\'e hiç sorulmaz; izin gelince denetlenir', () async {
    final g = SahteGuncelleyici(mevcut: 1, sonraki: 2);
    final ota = kur(g, izinli: false);
    await ota.denetle();
    ota.yasamDurumuDegisti(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(g.mevcutOkuma, 0);
    expect(g.denetimSayisi, 0);
    expect(ota.bildirimVar, isFalse);

    ota.izinVer();
    await pumpEventQueue();
    expect(ota.bildirimVar, isTrue);
    // İkinci çağrı bir şey değiştirmez
    ota.izinVer();
    await pumpEventQueue();
    expect(g.mevcutOkuma, 1);
  });

  test('kapatılan bildirim uzun süre sonra öne gelişte yeniden çıkar (yama hâlâ bekliyor)', () async {
    final g = SahteGuncelleyici(mevcut: 1, sonraki: 2);
    final ota = kur(g, android: false);
    await ota.denetle();
    await ota.uygula(); // iOS "Tamam"
    expect(ota.bildirimVar, isFalse);

    simdi = simdi.add(OtaGuncelleme.hatirlatmaAraligi - const Duration(minutes: 1));
    ota.yasamDurumuDegisti(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(ota.bildirimVar, isFalse, reason: 'süre dolmadı');

    simdi = simdi.add(const Duration(minutes: 2));
    var bildirildi = 0;
    ota.addListener(() => bildirildi++);
    ota.yasamDurumuDegisti(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(ota.bildirimVar, isTrue);
    expect(bildirildi, greaterThan(0));
  });

  test('güncelse bildirim yok; 30 dakikadan sık denetlenmez', () async {
    final g = SahteGuncelleyici(mevcut: 1, sonraki: 1);
    final ota = kur(g);
    await ota.denetle();
    expect(g.denetimSayisi, 1);
    expect(ota.bildirimVar, isFalse);

    simdi = simdi.add(const Duration(minutes: 29));
    await ota.denetle();
    expect(g.denetimSayisi, 1, reason: '30 dakika dolmadı');

    simdi = simdi.add(const Duration(minutes: 2));
    await ota.denetle();
    expect(g.denetimSayisi, 2);
  });

  test('hata sessizdir; 5 dakika sonra yeniden denenir', () async {
    final g = SahteGuncelleyici(durum: OtaDurumu.yeniVar)
      ..indirilecek = 1
      ..indirmeHatasi = Exception('indirilemedi');
    final ota = kur(g);
    await ota.denetle();
    expect(ota.bildirimVar, isFalse);
    expect(g.indirmeSayisi, 1);

    simdi = simdi.add(const Duration(minutes: 4));
    await ota.denetle();
    expect(g.indirmeSayisi, 1, reason: 'hatadan sonra hemen yeniden denenmez');

    g.indirmeHatasi = null;
    simdi = simdi.add(const Duration(minutes: 2));
    await ota.denetle();
    expect(g.indirmeSayisi, 2);
    expect(ota.bildirimVar, isTrue);
  });

  test('denetim hatası da sessizdir', () async {
    final g = SahteGuncelleyici()..denetimHatasi = Exception('ağ yok');
    final ota = kur(g);
    await expectLater(ota.denetle(), completes);
    expect(ota.bildirimVar, isFalse);
  });

  test('aynı anda gelen iki denetim tek istek yapar', () async {
    final g = SahteGuncelleyici()..denetimBekle = Completer<void>();
    final ota = kur(g);
    final a = ota.denetle(), b = ota.denetle();
    g.denetimBekle!.complete();
    await Future.wait([a, b]);
    expect(g.denetimSayisi, 1);
  });

  test('Android: "Şimdi uygula" yeniden başlatır ve hangi yama için başlatıldığını saklar', () async {
    final g = SahteGuncelleyici(mevcut: 1, sonraki: 2);
    final ota = kur(g);
    await ota.denetle();
    expect(ota.hemenUygulanabilir, isTrue);
    await ota.uygula();
    expect(yenidenBaslatma, 1);
    expect(await SharedPreferencesAsync().getInt(OtaGuncelleme.kYenidenBaslatilanYama), 2);
  });

  test('iOS: uygulama kapatılmaz (exit yok); bildirim kapanır, yama sonraki açılışta etkinleşir', () async {
    final g = SahteGuncelleyici(mevcut: 1, sonraki: 2);
    final ota = kur(g, android: false);
    await ota.denetle();
    expect(ota.hemenUygulanabilir, isFalse);
    await ota.uygula();
    expect(yenidenBaslatma, 0);
    expect(ota.bildirimVar, isFalse);
  });

  test('Android: yeniden başlatılamazsa bildirim kapanır, hata dışarı taşmaz', () async {
    final g = SahteGuncelleyici(mevcut: 1, sonraki: 2);
    final ota = OtaGuncelleme(
        guncelleyici: g, android: true, izinli: true, saat: () => simdi, yenidenBaslat: () async => throw Exception('kanal yok'));
    await ota.denetle();
    await expectLater(ota.uygula(), completes);
    expect(ota.bildirimVar, isFalse);
  });

  test('aynı yama için yeniden başlatma bir kez: açılmadıysa bildirim yeniden çıkmaz (döngü yok)', () async {
    await SharedPreferencesAsync().setInt(OtaGuncelleme.kYenidenBaslatilanYama, 2);
    final g = SahteGuncelleyici(mevcut: 1, sonraki: 2);
    final ota = kur(g);
    await ota.denetle();
    expect(ota.bildirimVar, isFalse);
  });

  testWidgets('yeniden açılışta yama etkinse "uygulandı" kısa süre görünür', (t) async {
    await SharedPreferencesAsync().setInt(OtaGuncelleme.kSonYama, 1);
    final g = SahteGuncelleyici(mevcut: 2, sonraki: 2);
    final ota = kur(g);
    await ota.denetle();
    expect(ota.uygulandi, isTrue);
    expect(ota.bildirimVar, isFalse);
    expect(await SharedPreferencesAsync().getInt(OtaGuncelleme.kSonYama), 2);
    await t.pump(OtaGuncelleme.uygulandiSuresi + const Duration(milliseconds: 10));
    expect(ota.uygulandi, isFalse);
    ota.dispose();
  });

  test('ilk açılışta (kayıt yok) "uygulandı" gösterilmez', () async {
    final g = SahteGuncelleyici(mevcut: 1, sonraki: 1);
    final ota = kur(g);
    await ota.denetle();
    expect(ota.uygulandi, isFalse);
    expect(await SharedPreferencesAsync().getInt(OtaGuncelleme.kSonYama), 1);
  });

  test('öne gelişte denetlenir (süre sınırıyla)', () async {
    final g = SahteGuncelleyici(mevcut: 1, sonraki: 1);
    final ota = kur(g);
    ota.yasamDurumuDegisti(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(g.denetimSayisi, 1);
    ota.yasamDurumuDegisti(AppLifecycleState.paused);
    ota.yasamDurumuDegisti(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(g.denetimSayisi, 1);
    simdi = simdi.add(const Duration(minutes: 31));
    ota.yasamDurumuDegisti(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(g.denetimSayisi, 2);
  });
}
