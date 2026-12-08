// Afet çantası: son kullanma tarihinden 30 ve 7 gün önce hatırlatma; liste yalnızca cihazda.
import 'dart:convert';

import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/services/afet_cantasi.dart';
import 'package:ailemnerede/services/sms_yedek.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'a_sahteler.dart';
import 'afet_ortak.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    Dil.testIcin('tr');
    await ortakKurulum();
  });

  group('hatirlatmaZamanlari', () {
    test('30 ve 7 gün önce, saat 10:00', () {
      final z = hatirlatmaZamanlari(DateTime(2027, 3, 15), simdi: DateTime(2026, 12, 8, 12));
      expect(z, [
        (gun: 30, zaman: DateTime(2027, 2, 13, 10)),
        (gun: 7, zaman: DateTime(2027, 3, 8, 10)),
      ]);
    });

    test('ay ve yıl sınırı', () {
      final z = hatirlatmaZamanlari(DateTime(2027, 1, 5), simdi: DateTime(2026, 11, 1));
      expect(z.map((h) => h.zaman), [DateTime(2026, 12, 6, 10), DateTime(2026, 12, 29, 10)]);
    });

    test('geçmişte kalan hatırlatma kurulmaz', () {
      final z = hatirlatmaZamanlari(DateTime(2027, 3, 15), simdi: DateTime(2027, 3, 1));
      expect(z.map((h) => h.gun), [7]);
      expect(hatirlatmaZamanlari(DateTime(2027, 3, 15), simdi: DateTime(2027, 3, 8, 10)), isEmpty, reason: 'tam an da geçmiş sayılır');
      expect(hatirlatmaZamanlari(DateTime(2026, 1, 1), simdi: DateTime(2026, 12, 8)), isEmpty);
    });

    test('kimlikler kaleme özgü ve çakışmaz', () {
      final a = hatirlatmaKimlikleri(1), b = hatirlatmaKimlikleri(2), c = hatirlatmaKimlikleri(100);
      expect({...a, ...b, ...c}, hasLength(6));
      expect(a.every((id) => id <= 0x7fffffff), isTrue);
    });
  });

  group('depo', () {
    test('kayıt yoksa hazır liste; numaralar 1den başlar', () async {
      final l = await AfetCantasi.oku();
      expect(l.map((k) => k.ad), hazirKalemler);
      expect(l.first.no, 1);
      expect(l.first.gorunenAd, contains('Su'));
      expect(AfetCantasi.yeniNo(l), 100);
    });

    test('kaydet ve oku: işaret, tarih, özel kalem', () async {
      final l = await AfetCantasi.oku();
      final yeni = [
        l.first.kopya(hazir: true, sonKullanma: DateTime(2027, 6, 1)),
        const CantaKalemi(no: 100, ad: 'Gözlük', ozel: true),
      ];
      await AfetCantasi.kaydet(yeni);
      final o = await AfetCantasi.oku();
      expect(o, hasLength(2));
      expect(o.first.hazir, isTrue);
      expect(o.first.sonKullanma, DateTime(2027, 6, 1));
      expect(o.last.gorunenAd, 'Gözlük');
      expect(o.last.ozel, isTrue);
      expect(o.first.kopya(tarihiSil: true).sonKullanma, isNull);
      expect(AfetCantasi.yeniNo(o), 101);
    });
  });

  group('çıkış', () {
    tearDown(afetTemizle);

    test('çembere ait afet önbelleği silinir; afet çantası ve SMS kişileri cihazda kalır', () async {
      await afetKurulum();
      final p = SharedPreferencesAsync();
      final liste = await AfetCantasi.oku();
      await AfetCantasi.kaydet([liste.first.kopya(hazir: true, sonKullanma: DateTime(2027, 6, 1))]);
      await SmsKisileri.kaydet([const SmsKisisi(ad: 'Anne', telefon: '05551112233')]);
      await p.setString('an_afet_1', jsonEncode(kontrolJson()));
      await p.setString('an_afet_27', jsonEncode(kontrolJson()));
      await p.setString('an_bulusma_1', '[]');
      await p.setString('an_toplanma', '{}');

      final app = afetUygulamasi(SahteSunucu());
      await app.afetOnbelleginiSil();

      expect(await p.getString('an_afet_1'), isNull);
      expect(await p.getString('an_afet_27'), isNull);
      expect(await p.getString('an_bulusma_1'), isNull);
      expect(await p.getString('an_toplanma'), isNull);
      final canta = await AfetCantasi.oku();
      expect(canta, hasLength(1), reason: 'afet çantası listesi kişinin cihazına aittir');
      expect(canta.single.hazir, isTrue);
      expect(canta.single.sonKullanma, DateTime(2027, 6, 1));
      expect(await SmsKisileri.oku(), [const SmsKisisi(ad: 'Anne', telefon: '05551112233')]);
    });

    test('anahtar süzgeci: yalnızca çember önbellekleri', () {
      for (final k in ['an_afet_1', 'an_afet_123', 'an_bulusma_4', 'an_toplanma', 'an_afet_bildirilen']) {
        expect(AppState.afetOnbellekAnahtari(k), isTrue, reason: k);
      }
      for (final k in ['an_afet_cantasi', 'an_sms_kisileri', 'an_afet_', 'an_afet_1x', 'an_depremler', 'an_last_event_1']) {
        expect(AppState.afetOnbellekAnahtari(k), isFalse, reason: k);
      }
    });
  });
}
