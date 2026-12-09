import 'package:ailemnerede/services/kaza_dedektoru.dart';
import 'package:ailemnerede/services/kaza_geri_sayim.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 9, 10);
  final aday = KazaAdayi(darbeZamani: t0, tepeG: 9.5, hizKmsa: 52, lat: 41, lng: 29);
  late DateTime simdi;
  late KazaGeriSayim s;
  late List<KazaDurumu> gecisler;

  setUp(() {
    simdi = t0;
    s = KazaGeriSayim(saat: () => simdi);
    gecisler = [];
    s.degisti.listen(gecisler.add);
  });

  test('başta boş; 30 sn sayar', () {
    expect(s.durum, KazaDurumu.bos);
    expect(kazaGeriSayimSuresi, const Duration(seconds: 30));
    expect(s.baslat(aday), isTrue);
    expect(s.durum, KazaDurumu.sayiyor);
    expect(s.aday, same(aday));
    expect(s.bitis, t0.add(const Duration(seconds: 30)));
    simdi = t0.add(const Duration(seconds: 12));
    expect(s.kalan, const Duration(seconds: 18));
    expect(gecisler, [KazaDurumu.sayiyor]);
  });

  test('İyiyim: iptal, sonra bekleme', () {
    s.baslat(aday);
    expect(s.iyiyim(), isTrue);
    expect(s.durum, KazaDurumu.iptal);
    expect(s.kalan, Duration.zero);
    s.tamamla();
    expect(s.durum, KazaDurumu.bekleme);
    expect(gecisler, [KazaDurumu.sayiyor, KazaDurumu.iptal, KazaDurumu.bekleme]);
  });

  test('Yardım çağır: yardım', () {
    s.baslat(aday);
    expect(s.yardim(), isTrue);
    expect(s.durum, KazaDurumu.yardim);
    // Sonuçtan sonra gelen yanıtlar yok sayılır
    expect(s.iyiyim(), isFalse);
    expect(s.durum, KazaDurumu.yardim);
  });

  test('yanıt yoksa süre dolar', () {
    s.baslat(aday);
    simdi = t0.add(const Duration(seconds: 29));
    expect(s.denetle(), isFalse);
    expect(s.durum, KazaDurumu.sayiyor);
    simdi = t0.add(const Duration(seconds: 30));
    expect(s.denetle(), isTrue);
    expect(s.durum, KazaDurumu.sureDoldu);
    expect(s.yardim(), isFalse);
  });

  test('süre dolup henüz denetlenmeden gelen yanıt kişinin yanıtıdır', () {
    s.baslat(aday);
    simdi = t0.add(const Duration(seconds: 31));
    expect(s.iyiyim(), isTrue);
    expect(s.durum, KazaDurumu.iptal);
    expect(s.denetle(), isFalse);
  });

  test('sayarken ve beklemede yeni geri sayım başlamaz; 10 dk sonra başlar', () {
    s.baslat(aday);
    expect(s.baslat(aday), isFalse);
    s.yardim();
    expect(s.baslat(aday), isFalse);
    simdi = t0.add(const Duration(seconds: 5));
    s.tamamla();
    simdi = t0.add(const Duration(minutes: 10));
    expect(s.durum, KazaDurumu.bekleme);
    expect(s.baslat(aday), isFalse);
    simdi = t0.add(const Duration(minutes: 10, seconds: 6));
    expect(s.durum, KazaDurumu.bos);
    expect(s.baslat(aday), isTrue);
  });

  test('boşken yanıt ve tamamla bir şey yapmaz', () {
    expect(s.iyiyim(), isFalse);
    expect(s.yardim(), isFalse);
    expect(s.denetle(), isFalse);
    s.tamamla();
    expect(s.durum, KazaDurumu.bos);
    expect(gecisler, isEmpty);
  });

  test('sıfırla: her durumdan boşa', () {
    s.baslat(aday);
    s.sifirla();
    expect(s.durum, KazaDurumu.bos);
    expect(s.aday, isNull);
    expect(s.baslat(aday), isTrue);
  });
}
