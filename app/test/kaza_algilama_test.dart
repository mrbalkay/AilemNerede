// Kaza algılamanın yapıştırıcısı: ağ geçidi (bayrak/rıza/sürüş), geri sayım, gönderim ve tetik türü.
import 'dart:async';
import 'dart:convert';

import 'package:ailemnerede/api/api.dart';
import 'package:ailemnerede/services/hareket.dart';
import 'package:ailemnerede/services/kaza_algilama.dart';
import 'package:ailemnerede/services/kaza_dedektoru.dart';
import 'package:ailemnerede/services/kaza_geri_sayim.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hareket_algilama/kaza_penceresi.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

final _t0 = DateTime.utc(2026, 12, 9, 10);
DateTime _sn(num s) => _t0.add(Duration(milliseconds: (s * 1000).round()));

class SahteSensor implements KazaSensorKaynagi {
  final _akis = StreamController<KazaPenceresi>.broadcast(sync: true);
  int baslatma = 0, durdurma = 0;
  bool acik = false;

  @override
  Stream<KazaPenceresi> get pencereler => _akis.stream;

  @override
  Future<void> baslat() async {
    baslatma++;
    acik = true;
  }

  @override
  Future<void> durdur() async {
    durdurma++;
    acik = false;
  }

  void gonder(KazaPenceresi p) => _akis.add(p);
}

class SahteGonderici implements KazaGonderici {
  final gonderilen = <(KazaAdayi, KazaTetik)>[];
  final durumlar = <(int, String)>[];
  int hata = 0;

  /// Verilirse her gönderim bu hatayı fırlatır (sunucunun kalıcı reddi)
  ApiException? ret;

  @override
  Future<int> gonder(KazaAdayi aday, KazaTetik tetik) async {
    gonderilen.add((aday, tetik));
    final r = ret;
    if (r != null) throw r;
    if (hata > 0) {
      hata--;
      throw ApiException(0, 'network', 'Bağlantı yok');
    }
    return 41;
  }

  @override
  Future<void> durumBildir(int id, String durum) async => durumlar.add((id, durum));
}

class SahteUyarici implements KazaUyarici {
  final durumlar = <KazaEkranDurumu>[];

  /// Bildirim gösterilmeden yalnızca ekrana giden durumlar (devralma)
  final yalnizcaEkrana = <KazaEkranDurumu>[];

  @override
  Future<void> goster(KazaEkranDurumu d, {bool yalnizcaEkran = false}) async => (yalnizcaEkran ? yalnizcaEkrana : durumlar).add(d);

  List<KazaAsama> get asamalar => durumlar.map((d) => d.asama).toList();
}

/// 50 km/sa'de giden aracın t=0'da 12 g'lik darbesi (100 Hz, yerçekimi telefonun z ekseninde)
KazaPenceresi _darbe({double t = 0}) => KazaPenceresi(
      tetik: _sn(t),
      ornekler: [
        for (var i = -200; i <= 200; i++)
          IvmeOrnegi(_sn(t + i / 100), 0.1 * (i % 3), 0.05 * (i % 5), 9.80665 + (i == 0 ? 12 * 9.80665 : 0)),
      ],
    );

KazaKonumu _konum(num t, {double m = 0, double kmsa = 50, double dogruluk = 8}) =>
    KazaKonumu(zaman: _sn(t), lat: 41 + m / 111320, lng: 29, dogruluk: dogruluk, hizMs: kmsa / 3.6);

void main() {
  late DateTime simdi;
  late SahteSensor sensor;
  late SahteGonderici gonderici;
  late SahteUyarici uyarici;
  late bool etkin;
  late int anlikKonumSayisi;
  late KazaKonumu? anlikKonum;
  late List<(KazaAdayi, KazaDurumu)> kayitlar;
  late List<bool> yazilanEtkin;
  late bool? sunucudaEtkin;
  late int sunucuDenetimi;
  late Map<String, Object?>? devir;
  late KazaAlgilama k;

  /// Aynı cihaz (ayar, devir kaydı) üzerinde bir algılama; [kurulum] ikinci kez çağrılınca yeni motor
  KazaAlgilama kurulum({SahteGonderici? g, SahteUyarici? u, SahteSensor? s}) => KazaAlgilama(
        sensor: s ?? sensor,
        etkinMi: () async => etkin,
        etkinYaz: (v) async {
          yazilanEtkin.add(v);
          etkin = v;
        },
        sunucudaEtkinMi: () async {
          sunucuDenetimi++;
          return sunucudaEtkin;
        },
        gonderici: g ?? gonderici,
        uyarici: u ?? uyarici,
        anlikKonum: () async {
          anlikKonumSayisi++;
          return anlikKonum;
        },
        kaydet: (a, d) async => kayitlar.add((a, d)),
        devirOku: () async => devir == null ? null : jsonDecode(jsonEncode(devir)) as Map<String, Object?>,
        devirYaz: (v) async => devir = v,
        saat: () => simdi,
        zamanlayiciKur: false,
        yenidenDenemeAraligi: Duration.zero,
      );

  setUp(() {
    simdi = _sn(-20);
    sensor = SahteSensor();
    gonderici = SahteGonderici();
    uyarici = SahteUyarici();
    etkin = true;
    anlikKonumSayisi = 0;
    anlikKonum = null;
    kayitlar = [];
    yazilanEtkin = [];
    sunucudaEtkin = true;
    sunucuDenetimi = 0;
    devir = null;
    k = kurulum();
  });

  tearDown(() => k.kapat());

  /// t=-15…-1 arası 50 km/sa sürüş
  Future<void> surus() async {
    for (var t = -15; t <= -1; t++) {
      simdi = _sn(t);
      await k.nokta(_konum(t, m: (t + 15) * 13.9), Hareket.driving);
    }
  }

  /// Darbe ve ardından araç durur: geri sayım başlar
  Future<void> kaza() async {
    await surus();
    simdi = _sn(2);
    sensor.gonder(_darbe());
    await pumpEventQueue();
    simdi = _sn(5);
    await k.nokta(_konum(5, m: 210, kmsa: 0), Hareket.driving);
    await pumpEventQueue();
  }

  group('ağ geçidi', () {
    test('sürüş yokken sensör açılmaz', () async {
      await k.nokta(_konum(0, kmsa: 3), Hareket.walking);
      await k.nokta(_konum(1, kmsa: 0), Hareket.still);
      expect(sensor.baslatma, 0);
      expect(k.sensorAcik, isFalse);
    });

    test('sürüşte ve etkinse sensör bir kez açılır; sürüş bitince kapanır', () async {
      await surus();
      expect(sensor.baslatma, 1);
      expect(k.sensorAcik, isTrue);
      simdi = _sn(30);
      await k.nokta(_konum(30, kmsa: 0), Hareket.still);
      expect(sensor.durdurma, 1);
      expect(k.sensorAcik, isFalse);
    });

    test('bayrak ya da rıza yoksa (etkin değil) sürüşte de açılmaz', () async {
      etkin = false;
      await surus();
      expect(sensor.baslatma, 0);
    });

    test('rıza sürüş sırasında geri alınırsa en geç bir dakikada kapanır ve dedektör sıfırlanır', () async {
      await surus();
      etkin = false;
      simdi = _sn(30);
      await k.nokta(_konum(30, m: 600), Hareket.driving);
      expect(sensor.durdurma, 0, reason: 'etkinlik her noktada okunmaz');
      simdi = _sn(-15 + 61);
      await k.nokta(_konum(46, m: 800), Hareket.driving);
      expect(sensor.durdurma, 1);
      expect(k.sensorAcik, isFalse);
    });

    test('etkinlikDegisti: önbellek beklenmeden yeniden okunur', () async {
      await surus();
      etkin = false;
      await k.etkinlikDegisti();
      expect(sensor.durdurma, 1);
    });

    test('etkinlik okunamazsa kapalı sayılır', () async {
      final k2 = KazaAlgilama(
        sensor: sensor,
        etkinMi: () async => throw StateError('tercih okunamadı'),
        gonderici: gonderici,
        uyarici: uyarici,
        saat: () => simdi,
        zamanlayiciKur: false,
      );
      await k2.nokta(_konum(0), Hareket.driving);
      expect(sensor.baslatma, 0);
      await k2.kapat();
    });
  });

  group('geri sayım ve gönderim', () {
    test('darbe + durma: 30 sn\'lik geri sayım gösterilir', () async {
      await kaza();
      expect(k.geriSayim.durum, KazaDurumu.sayiyor);
      expect(uyarici.asamalar, [KazaAsama.geriSayim]);
      final d = uyarici.durumlar.single;
      expect(d.bitis, _sn(35));
      expect(d.aday!.tepeG, closeTo(12, 0.5));
      expect(gonderici.gonderilen, isEmpty);
    });

    test('yanıt yoksa süre dolunca no_response ile gönderilir', () async {
      await kaza();
      simdi = _sn(34);
      await k.tik();
      expect(gonderici.gonderilen, isEmpty);
      simdi = _sn(35);
      await k.tik();
      expect(gonderici.gonderilen.single.$2, KazaTetik.yanitYok);
      expect(KazaTetik.yanitYok.api, 'no_response');
      expect(uyarici.asamalar, [KazaAsama.geriSayim, KazaAsama.gonderiliyor, KazaAsama.gonderildi]);
      expect(uyarici.durumlar.last.kayitId, 41);
      expect(k.geriSayim.durum, KazaDurumu.bekleme);
      expect(kayitlar.single.$2, KazaDurumu.sureDoldu);
    });

    test('Yardım çağır: hemen user_help ile gönderilir', () async {
      await kaza();
      await k.yanit(KazaYaniti.yardim);
      expect(gonderici.gonderilen.single.$2, KazaTetik.yardim);
      expect(KazaTetik.yardim.api, 'user_help');
      expect(uyarici.durumlar.last.asama, KazaAsama.gonderildi);
      // Süre dolsa da ikinci kez gönderilmez
      simdi = _sn(40);
      await k.tik();
      expect(gonderici.gonderilen, hasLength(1));
    });

    test('İyiyim: sunucuya hiçbir şey gitmez, aday yalnızca telefonda kaydedilir', () async {
      await kaza();
      await k.yanit(KazaYaniti.iyiyim);
      simdi = _sn(40);
      await k.tik();
      expect(gonderici.gonderilen, isEmpty);
      expect(uyarici.asamalar, [KazaAsama.geriSayim, KazaAsama.kapandi]);
      expect(kayitlar.single.$2, KazaDurumu.iptal);
      expect(k.geriSayim.durum, KazaDurumu.bekleme);
    });

    test('gönderilemezse iki kez daha dener, olmazsa "gönderilemedi" (SMS yedeği)', () async {
      gonderici.hata = 5;
      await kaza();
      await k.yanit(KazaYaniti.yardim);
      expect(gonderici.gonderilen, hasLength(3));
      expect(uyarici.durumlar.last.asama, KazaAsama.gonderilemedi);
      expect(k.geriSayim.durum, KazaDurumu.bekleme);
    });

    test('ikinci denemede gönderilir', () async {
      gonderici.hata = 1;
      await kaza();
      await k.yanit(KazaYaniti.yardim);
      expect(gonderici.gonderilen, hasLength(2));
      expect(uyarici.durumlar.last.asama, KazaAsama.gonderildi);
    });

    test('Aslında iyiyim: false_alarm bildirilir ve ekran kapanır', () async {
      await kaza();
      await k.yanit(KazaYaniti.yardim);
      await k.aslindaIyiyim(41);
      expect(gonderici.durumlar, [(41, 'false_alarm')]);
      expect(uyarici.durumlar.last.asama, KazaAsama.kapandi);
    });

    test('ekranı kapat: gönderildikten sonra bildirim kalkar; geri sayımda kapanmaz', () async {
      await kaza();
      await k.ekraniKapat();
      expect(uyarici.asamalar, [KazaAsama.geriSayim]);
      await k.yanit(KazaYaniti.yardim);
      await k.ekraniKapat();
      expect(uyarici.asamalar.last, KazaAsama.kapandi);
      expect(k.ekranDurumu, isNull);
    });

    test('geri sayım yokken gelen yanıt bir şey yapmaz', () async {
      await k.yanit(KazaYaniti.yardim);
      await k.yanit(KazaYaniti.iyiyim);
      expect(gonderici.gonderilen, isEmpty);
      expect(uyarici.durumlar, isEmpty);
    });

    test('geçerli durum yeniden istenebilir (uygulama sonradan açıldı)', () async {
      expect(k.ekranDurumu, isNull);
      await kaza();
      expect(k.ekranDurumu!.asama, KazaAsama.geriSayim);
      await k.yanit(KazaYaniti.yardim);
      expect(k.ekranDurumu!.asama, KazaAsama.gonderildi);
    });
  });

  group('doğrulama', () {
    test('darbeden sonra konum gelmezse anlık konum istenir (araç durunca akış susar)', () async {
      await surus();
      simdi = _sn(2);
      sensor.gonder(_darbe());
      await pumpEventQueue();
      expect(k.dedektor.bekliyor, isTrue);
      anlikKonum = _konum(4, m: 210, kmsa: 0);
      simdi = _sn(4);
      await k.tik();
      expect(anlikKonumSayisi, 1);
      expect(k.geriSayim.durum, KazaDurumu.sayiyor);
    });

    test('anlık konum aralıkla istenir, üst üste binmez', () async {
      await surus();
      simdi = _sn(2);
      sensor.gonder(_darbe());
      await pumpEventQueue();
      // Hız düştü ama araç durmadı: doğrulama sürer
      anlikKonum = _konum(3, m: 400, kmsa: 30);
      for (var t = 3; t <= 12; t++) {
        simdi = _sn(t);
        await k.tik();
      }
      expect(anlikKonumSayisi, inInclusiveRange(2, 3));
      expect(k.geriSayim.durum, KazaDurumu.bos);
    });

    test('tünel: konum gelmezse 20 sn sonra bırakılır, geri sayım yok', () async {
      await surus();
      simdi = _sn(2);
      sensor.gonder(_darbe());
      await pumpEventQueue();
      for (var t = 3; t <= 25; t++) {
        simdi = _sn(t);
        await k.tik();
      }
      expect(k.dedektor.bekliyor, isFalse);
      expect(uyarici.durumlar, isEmpty);
    });

    test('bekleyen doğrulama varken sürüş bitse de sensör kapanır ama doğrulama sürer', () async {
      await surus();
      simdi = _sn(2);
      sensor.gonder(_darbe());
      await pumpEventQueue();
      await k.nokta(_konum(5, m: 210, kmsa: 0), Hareket.still);
      expect(k.geriSayim.durum, KazaDurumu.sayiyor);
    });
  });

  group('sürüş bitişi', () {
    test('sürüş zaman aşımıyla bitince (yeni konum gelmese de) sensör kapanır', () async {
      await surus();
      expect(k.sensorAcik, isTrue);
      await k.hareketDegisti(Hareket.still);
      expect(sensor.durdurma, 1);
      expect(k.sensorAcik, isFalse);
      await k.hareketDegisti(Hareket.driving);
      expect(sensor.baslatma, 1, reason: 'sensör yalnızca sürüş noktasıyla açılır');
    });

    test('bekleyen doğrulama sürüş bitince düşmez', () async {
      await surus();
      simdi = _sn(2);
      sensor.gonder(_darbe());
      await pumpEventQueue();
      await k.hareketDegisti(Hareket.still);
      expect(k.dedektor.bekliyor, isTrue);
      anlikKonum = _konum(4, m: 210, kmsa: 0);
      simdi = _sn(4);
      await k.tik();
      expect(k.geriSayim.durum, KazaDurumu.sayiyor);
    });
  });

  group('rıza ve uygunluk', () {
    test('rıza geri alınınca süren geri sayım iptal edilir, bildirim kalkar, hiçbir şey gitmez', () async {
      await kaza();
      etkin = false;
      await k.etkinlikDegisti();
      expect(k.geriSayim.durum, KazaDurumu.bos);
      expect(uyarici.asamalar.last, KazaAsama.kapandi);
      expect(k.ekranDurumu, isNull);
      expect(devir, isNull);
      simdi = _sn(40);
      await k.tik();
      expect(gonderici.gonderilen, isEmpty);
    });

    test('etkinlik önbellekten okunurken kapandığı görülürse de geri sayım iptal edilir', () async {
      await kaza();
      etkin = false;
      simdi = _sn(50);
      await k.nokta(_konum(50, m: 210, kmsa: 0), Hareket.driving);
      expect(k.geriSayim.durum, KazaDurumu.bos);
      expect(gonderici.gonderilen, isEmpty);
    });

    for (final (durum, kod) in [(403, 'feature_disabled'), (402, 'plan_required'), (403, 'consent_required')]) {
      test('sunucu reddederse ($durum $kod) yeniden denenmez, algılama kendini kapatır', () async {
        gonderici.ret = ApiException(durum, kod, 'kapalı');
        await kaza();
        await k.yanit(KazaYaniti.yardim);
        expect(gonderici.gonderilen, hasLength(1));
        expect(uyarici.asamalar.last, KazaAsama.erisimYok, reason: '"İnternet yok" denmez');
        expect(yazilanEtkin, [false]);
        expect(k.sensorAcik, isFalse);
        // Sonraki sürüşte sensör açılmaz
        for (var t = 700; t <= 760; t += 5) {
          simdi = _sn(t);
          await k.nokta(_konum(t, m: t * 14.0), Hareket.driving);
        }
        expect(sensor.baslatma, 1);
      });
    }

    test('algılama kapalıyken sonuç ekranı (erişim yok: 112, SMS) kendiliğinden kapanmaz', () async {
      gonderici.ret = ApiException(403, 'consent_required', 'rıza yok');
      await kaza();
      await k.yanit(KazaYaniti.yardim);
      await k.etkinlikDegisti();
      simdi = _sn(700);
      await k.nokta(_konum(700, m: 9000), Hareket.driving);
      expect(uyarici.asamalar.last, KazaAsama.erisimYok);
      expect(k.ekranDurumu!.asama, KazaAsama.erisimYok);
    });

    test('sunucudaki uygunluk sürüş başında denetlenir; uygun değilse algılama kapanır', () async {
      sunucudaEtkin = false;
      await surus();
      await pumpEventQueue();
      expect(sunucuDenetimi, 1);
      expect(yazilanEtkin, [false]);
      expect(k.sensorAcik, isFalse);
    });

    test('sunucu denetimi en çok 6 saatte bir; ağ hatasında (null) önbellek geçerli kalır', () async {
      sunucudaEtkin = null;
      await surus();
      await pumpEventQueue();
      expect(k.sensorAcik, isTrue);
      expect(yazilanEtkin, isEmpty);
      simdi = _sn(60);
      await k.nokta(_konum(60, kmsa: 0), Hareket.still);
      simdi = _sn(120);
      await k.nokta(_konum(120, m: 900), Hareket.driving);
      await pumpEventQueue();
      expect(sunucuDenetimi, 1, reason: '6 saat geçmedi');
      simdi = _sn(7 * 3600);
      await k.nokta(_konum(7 * 3600, kmsa: 0), Hareket.still);
      simdi = _sn(7 * 3600 + 60);
      await k.nokta(_konum(7 * 3600 + 60, m: 9000), Hareket.driving);
      await pumpEventQueue();
      expect(sunucuDenetimi, 2);
    });
  });

  group('motor değişimi (iOS başsız motor, Android hizmetin yeniden başlaması)', () {
    test('süren geri sayım yeni motorda sürer; yanıt yoksa süre dolunca no_response gider', () async {
      await kaza();
      expect(devir, isNotNull);
      await k.kapat();
      final g2 = SahteGonderici(), u2 = SahteUyarici();
      final k2 = kurulum(g: g2, u: u2, s: SahteSensor());
      simdi = _sn(10);
      await k2.surdur();
      expect(k2.geriSayim.durum, KazaDurumu.sayiyor);
      expect(k2.ekranDurumu!.asama, KazaAsama.geriSayim);
      expect(k2.ekranDurumu!.bitis, _sn(35));
      expect(u2.yalnizcaEkrana.single.asama, KazaAsama.geriSayim, reason: 'bildirim zaten ekranda; yeniden çalınmaz');
      simdi = _sn(35);
      await k2.tik();
      expect(g2.gonderilen.single.$2, KazaTetik.yanitYok);
      expect(gonderici.gonderilen, isEmpty);
      await k2.kapat();
    });

    test('yeni motora gelen "Yardım çağır" devralınan geri sayıma uygulanır', () async {
      await kaza();
      await k.kapat();
      final g2 = SahteGonderici();
      final k2 = kurulum(g: g2, u: SahteUyarici(), s: SahteSensor());
      simdi = _sn(8);
      await k2.yanit(KazaYaniti.yardim);
      expect(g2.gonderilen.single.$2, KazaTetik.yardim);
      expect(k2.ekranDurumu!.asama, KazaAsama.gonderildi);
      await k2.kapat();
    });

    test('gönderilirken kapandıysa yeni motor aynı tetikle yeniden gönderir', () async {
      final aday = KazaAdayi(darbeZamani: _sn(0), tepeG: 9, lat: 41, lng: 29);
      devir = {
        'ekran': KazaEkranDurumu(asama: KazaAsama.gonderiliyor, aday: aday).toMap(),
        'tetik': KazaTetik.yardim.api,
      };
      final g2 = SahteGonderici();
      final k2 = kurulum(g: g2, u: SahteUyarici(), s: SahteSensor());
      simdi = _sn(40);
      await k2.surdur();
      await pumpEventQueue();
      expect(g2.gonderilen.single.$2, KazaTetik.yardim);
      expect(k2.ekranDurumu!.asama, KazaAsama.gonderildi);
      await k2.kapat();
    });

    test('gönderildikten sonra kayıt kimliği yeni motorda durur ("Aslında iyiyim", kapat)', () async {
      await kaza();
      await k.yanit(KazaYaniti.yardim);
      await k.kapat();
      final u2 = SahteUyarici();
      final k2 = kurulum(g: SahteGonderici(), u: u2, s: SahteSensor());
      simdi = _sn(120);
      await k2.surdur();
      expect(k2.ekranDurumu!.kayitId, 41);
      await k2.ekraniKapat();
      expect(u2.durumlar.last.asama, KazaAsama.kapandi);
      expect(devir, isNull);
      await k2.kapat();
    });

    test('çok eski geri sayım sürdürülmez, bildirimi kaldırılır', () async {
      await kaza();
      await k.kapat();
      final g2 = SahteGonderici(), u2 = SahteUyarici();
      final k2 = kurulum(g: g2, u: u2, s: SahteSensor());
      simdi = _sn(35 + 11 * 60);
      await k2.surdur();
      expect(k2.geriSayim.durum, KazaDurumu.bos);
      expect(u2.durumlar.single.asama, KazaAsama.kapandi);
      expect(devir, isNull);
      expect(g2.gonderilen, isEmpty);
      await k2.kapat();
    });

    test('rıza geri alındıysa devralınan geri sayım iptal edilir', () async {
      await kaza();
      await k.kapat();
      etkin = false;
      final g2 = SahteGonderici(), u2 = SahteUyarici();
      final k2 = kurulum(g: g2, u: u2, s: SahteSensor());
      simdi = _sn(10);
      await k2.surdur();
      expect(k2.geriSayim.durum, KazaDurumu.bos);
      expect(u2.durumlar.single.asama, KazaAsama.kapandi);
      expect(devir, isNull);
      await k2.kapat();
    });

    test('İyiyim sonrası devir kaydı silinir', () async {
      await kaza();
      await k.yanit(KazaYaniti.iyiyim);
      expect(devir, isNull);
    });
  });

  group('kazaKonumu', () {
    test('konumun zamanı cihaz saatinden (alındığı an); GNSS zamanı kullanılmaz', () {
      final p = Position(
        latitude: 41,
        longitude: 29,
        timestamp: _sn(-15),
        accuracy: 8,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 13.9,
        speedAccuracy: 0,
      );
      final k = kazaKonumu(p, alindi: _sn(0));
      expect(k.zaman, _sn(0));
      expect(k.hizMs, 13.9);
      expect(kazaKonumu(Position(
        latitude: 41,
        longitude: 29,
        timestamp: _sn(0),
        accuracy: 8,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: -1,
        speedAccuracy: 0,
      )).hizMs, isNull);
    });
  });

  group('ApiKazaGonderici', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('POST /crash-events: yalnızca zaman, konum, tepe g, hız ve tetik gider', () async {
      late http.Request istek;
      final g = ApiKazaGonderici(Api(client: MockClient((r) async {
        istek = r;
        return http.Response('{"id": 77}', 201);
      })));
      final aday = KazaAdayi(darbeZamani: _t0, tepeG: 9.46, hizKmsa: 51.27, lat: 41.0123456, lng: 29.1);
      expect(await g.gonder(aday, KazaTetik.yanitYok), 77);
      expect(istek.method, 'POST');
      expect(istek.url.path, endsWith('/crash-events'));
      expect(jsonDecode(istek.body), {
        'lat': 41.012346,
        'lng': 29.1,
        'g_force': 9.5,
        'speed_kmh': 51.3,
        'detected_at': '2026-12-09T10:00:00.000Z',
        'trigger': 'no_response',
      });
    });

    test('konumsuz aday: konum alanları gönderilmez', () async {
      late Map<String, dynamic> govde;
      final g = ApiKazaGonderici(Api(client: MockClient((r) async {
        govde = jsonDecode(r.body) as Map<String, dynamic>;
        return http.Response('{"id": 3}', 201);
      })));
      await g.gonder(KazaAdayi(darbeZamani: _t0, tepeG: 5), KazaTetik.yardim);
      expect(govde.keys, unorderedEquals(['g_force', 'detected_at', 'trigger']));
      expect(govde['trigger'], 'user_help');
    });

    test('durum: POST /crash-events/{id}/status', () async {
      late http.Request istek;
      final g = ApiKazaGonderici(Api(client: MockClient((r) async {
        istek = r;
        return http.Response('{"ok": true}', 200);
      })));
      await g.durumBildir(77, 'false_alarm');
      expect(istek.url.path, endsWith('/crash-events/77/status'));
      expect(jsonDecode(istek.body), {'status': 'false_alarm'});
    });
  });

  group('cihazdaki ayar ve kayıtlar', () {
    setUp(() async {
      SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    });

    test('etkinlik tercihi (iki isolate da okur); yoksa kapalı', () async {
      expect(await KazaAyari.oku(), isFalse);
      await KazaAyari.yaz(true);
      expect(await KazaAyari.oku(), isTrue);
      await KazaAyari.yaz(false);
      expect(await KazaAyari.oku(), isFalse);
    });

    test('devir kaydı yazılır, okunur, silinir', () async {
      expect(await KazaDevri.oku(), isNull);
      await KazaDevri.yaz({'ekran': {'asama': 'geriSayim'}, 'tetik': null});
      expect((await KazaDevri.oku())!['ekran'], {'asama': 'geriSayim'});
      await KazaDevri.yaz(null);
      expect(await KazaDevri.oku(), isNull);
      await KazaDevri.yaz({'a': 1});
      await KazaDevri.sil();
      expect(await SharedPreferencesAsync().getString('an_kaza_devir'), isNull);
    });

    test('kayıtlar en fazla 20; silinebilir', () async {
      for (var i = 0; i < 25; i++) {
        await KazaKayitlari.ekle(KazaAdayi(darbeZamani: _sn(i), tepeG: 5.0 + i), KazaDurumu.iptal);
      }
      final liste = await KazaKayitlari.oku();
      expect(liste, hasLength(20));
      expect(liste.last.aday.tepeG, 29);
      expect(liste.last.sonuc, 'iptal');
      await KazaKayitlari.sil();
      expect(await KazaKayitlari.oku(), isEmpty);
      expect(await SharedPreferencesAsync().getString('an_kaza_kayitlari'), isNull);
    });
  });

  group('ekran durumu taşıma (isolate arası)', () {
    test('toMap/fromMap', () {
      final d = KazaEkranDurumu(
        asama: KazaAsama.gonderildi,
        aday: KazaAdayi(darbeZamani: _t0, tepeG: 8.1, lat: 41, lng: 29),
        bitis: _sn(30),
        kayitId: 9,
      );
      final geri = KazaEkranDurumu.fromMap(jsonDecode(jsonEncode(d.toMap())))!;
      expect(geri.asama, KazaAsama.gonderildi);
      expect(geri.kayitId, 9);
      expect(geri.bitis, _sn(30));
      expect(geri.aday!.tepeG, 8.1);
      expect(KazaEkranDurumu.fromMap('x'), isNull);
      expect(KazaEkranDurumu.fromMap({'asama': 'yok'}), isNull);
    });

    test('yanıt adları', () {
      expect(KazaYaniti.adla('iyiyim'), KazaYaniti.iyiyim);
      expect(KazaYaniti.adla('yardim'), KazaYaniti.yardim);
      expect(KazaYaniti.adla('x'), isNull);
    });
  });
}
