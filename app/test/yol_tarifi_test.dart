import 'package:ailemnerede/map/yol_tarifi.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("Android'de Google ve (yüklüyse) Yandex", () {
    expect(yolTarifleri(41.0123, 29.05, ios: false, yandexVar: false).map((y) => y.ad), ['Google Haritalar']);
    expect(yolTarifleri(41.0123, 29.05, ios: false, yandexVar: true).map((y) => y.ad), ['Google Haritalar', 'Yandex Navigasyon']);
  });

  test("iOS'ta Apple Haritalar da var", () {
    expect(yolTarifleri(41, 29, ios: true, yandexVar: true).map((y) => y.ad), ['Google Haritalar', 'Apple Haritalar', 'Yandex Navigasyon']);
  });

  test('adresler koordinatı taşır (ondalık nokta, virgül değil)', () {
    final y = yolTarifleri(41.0123, 29.05, ios: true, yandexVar: true);
    expect(y[0].adres.toString(), 'https://www.google.com/maps/dir/?api=1&destination=41.0123,29.05');
    expect(y[1].adres.toString(), 'https://maps.apple.com/?daddr=41.0123,29.05');
    expect(y[2].adres.toString(), 'yandexnavi://build_route_on_map?lat_to=41.0123&lon_to=29.05');
  });
}
