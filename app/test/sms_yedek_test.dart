// İnternetsiz yedek: SMS metni ve mesaj uygulaması adresi (iOS '&body=', Android '?body=').
import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/services/sms_yedek.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

import 'a_sahteler.dart';

/// GPS hiç yanıt vermez (timeLimit'i kendisi uygular, eklentinin yaptığı gibi); son bilinen konum var
class _YavasGps extends GeolocatorPlatform {
  LocationSettings? ayar;
  int sonBilinenSorgusu = 0;

  @override
  Future<LocationPermission> checkPermission() async => LocationPermission.whileInUse;

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) {
    ayar = locationSettings;
    final f = Completer<Position>().future;
    final sinir = locationSettings?.timeLimit;
    return sinir == null ? f : f.timeout(sinir);
  }

  @override
  Future<Position?> getLastKnownPosition({bool forceLocationManager = false}) async {
    sonBilinenSorgusu++;
    return konum(DateTime(2026, 12, 8, 23, 40), lat: 38.4);
  }
}

void main() {
  setUp(() => Dil.testIcin('tr'));
  tearDown(() => Dil.testIcin('tr'));

  final konum = SmsKonumu(lat: 38.419876, lng: 27.128432, dogruluk: 12.4, zaman: DateTime(2026, 12, 8, 23, 59));

  group('smsMetni', () {
    test('iyiyim, not, konum ve buluşma', () {
      expect(
        smsMetni(iyi: true, not: ' Okuldayız ', konum: konum, bulusma: 'Okul bahçesi'),
        'Ailem Nerede: İyiyim.\n'
        'Okuldayız\n'
        'Konumum: https://maps.google.com/?q=38.41988,27.12843 (±12 m, 23:59)\n'
        'Buluşma: Okul bahçesi',
      );
    });

    test('yardım lazım, konumsuz ve notsuz', () {
      expect(smsMetni(iyi: false, not: '   '), 'Ailem Nerede: Yardım lazım.');
    });

    test('doğruluk bilinmiyorsa yalnızca saat', () {
      final m = smsMetni(iyi: true, konum: SmsKonumu(lat: 41, lng: 29, zaman: DateTime(2026, 12, 8, 7, 5)));
      expect(m, contains('(07:05)'));
      expect(m, isNot(contains('±')));
    });

    test('İngilizce', () {
      Dil.testIcin('en');
      final m = smsMetni(iyi: false, konum: konum, bulusma: 'Park');
      expect(m, startsWith('Ailem Nerede: I need help.'));
      expect(m, contains('My location: https://maps.google.com/?q='));
      expect(m, contains('Meeting point: Park'));
    });

    test('kullanıcıya iddia içermez', () {
      final m = smsMetni(iyi: true, konum: konum).toLowerCase();
      for (final yasak in ['erken uyarı', 'internetsiz', '112 yerine']) {
        expect(m, isNot(contains(yasak)));
      }
    });
  });

  group('smsAdresi', () {
    const metin = 'Ailem Nerede: İyiyim.\nKonumum: https://maps.google.com/?q=38.4,27.1 (±12 m, 23:59)';

    test('iOS gövdeyi &body= ile alır', () {
      final u = smsAdresi('+90 (555) 111-22 33', metin, platform: TargetPlatform.iOS);
      expect(u.toString(), startsWith('sms:+905551112233&body='));
      expect(Uri.decodeComponent(u.toString().split('&body=').last), metin);
    });

    test('Android gövdeyi ?body= ile alır', () {
      final u = smsAdresi('0555 111 22 33', metin, platform: TargetPlatform.android);
      expect(u.toString(), startsWith('sms:05551112233?body='));
      expect(Uri.decodeComponent(u.toString().split('?body=').last), metin);
    });

    testWidgets('platform verilmezse cihazın platformu: iOS', (t) async {
      expect(smsAdresi('05551112233', 'x').toString(), 'sms:05551112233&body=x');
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('platform verilmezse cihazın platformu: Android', (t) async {
      expect(smsAdresi('05551112233', 'x').toString(), 'sms:05551112233?body=x');
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    test('112 adresi', () => expect(acilAramaAdresi.toString(), 'tel:112'));
  });

  group('telefon', () {
    test('temizleme', () {
      expect(telefonTemizle(' +90 555 111 22 33 '), '+905551112233');
      expect(telefonTemizle('(0555) 111-2233'), '05551112233');
      expect(telefonTemizle('abc'), '');
    });

    test('geçerlilik', () {
      expect(telefonGecerli('0555 111 22 33'), isTrue);
      expect(telefonGecerli('+90 555 111 22 33'), isTrue);
      expect(telefonGecerli('123'), isFalse);
      expect(telefonGecerli('1234567890123456'), isFalse);
    });

    test('kişi JSON: bozuk kayıt atlanır', () {
      expect(SmsKisisi.fromJson({'ad': 'Anne', 'telefon': '05551112233'}), const SmsKisisi(ad: 'Anne', telefon: '05551112233'));
      expect(SmsKisisi.fromJson({'ad': 'Anne'}), isNull);
      expect(SmsKisisi.fromJson({'ad': 'Anne', 'telefon': 'yok'}), isNull);
      expect(SmsKisisi.fromJson('x'), isNull);
    });
  });

  group('konum', () {
    late GeolocatorPlatform onceki;
    setUp(() => onceki = GeolocatorPlatform.instance);
    tearDown(() {
      GeolocatorPlatform.instance = onceki;
      smsKonumuBulucu = gpsKonumu;
      sonBilinenKonumBulucu = sonBilinenKonum;
    });

    testWidgets('GPS beklemesi yanıtın konum beklemesinden kısa: son bilinen konuma düşülür', (t) async {
      final gps = _YavasGps();
      GeolocatorPlatform.instance = gps;
      SmsKonumu? sonuc;
      var bitti = false;
      unawaited(smsKonumu().then((k) {
        sonuc = k;
        bitti = true;
      }));
      await t.pump(konumBeklemesi);
      await t.pump();
      expect(bitti, isTrue, reason: 'konum en geç konumBeklemesi içinde döner');
      expect(gps.ayar!.timeLimit, lessThan(konumBeklemesi));
      expect(gps.sonBilinenSorgusu, 1, reason: 'GPS kendi süresinde düşer, son bilinen konum sorulur');
      expect(sonuc!.lat, 38.4);
    });

    testWidgets('konum bulucu hiç dönmese de beklemeden sonra son bilinen konum', (t) async {
      smsKonumuBulucu = () => Completer<SmsKonumu?>().future;
      sonBilinenKonumBulucu = () async => SmsKonumu(lat: 41, lng: 29, zaman: DateTime(2026, 12, 8));
      SmsKonumu? sonuc;
      unawaited(smsKonumu().then((k) => sonuc = k));
      await t.pump(konumBeklemesi - const Duration(seconds: 1));
      expect(sonuc, isNull);
      await t.pump(const Duration(seconds: 2));
      expect(sonuc!.lat, 41);
    });

    test('bulucu null dönerse (GPS yok) son bilinen konum', () async {
      smsKonumuBulucu = () async => null;
      sonBilinenKonumBulucu = () async => SmsKonumu(lat: 40, lng: 30, zaman: DateTime(2026, 12, 8));
      expect((await smsKonumu())!.lat, 40);
    });
  });
}
