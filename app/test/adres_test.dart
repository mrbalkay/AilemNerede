import 'package:ailemnerede/config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mobil uygulama yeni alan adını kullanır', () {
    expect(AppConfig.varsayilanSite, 'https://ailemnerede.com.tr');
    expect(AppConfig.adres(web: false, origin: 'https://baska.example'), 'https://ailemnerede.com.tr');
  });

  test('web uygulaması hangi alan adından açıldıysa onun sunucusunu kullanır (eski adres de çalışsın)', () {
    expect(AppConfig.adres(web: true, origin: 'https://ailemnerede.balkay.net'), 'https://ailemnerede.balkay.net');
    expect(AppConfig.adres(web: true, origin: 'https://ailemnerede.com.tr'), 'https://ailemnerede.com.tr');
  });

  test('web, geliştirme sunucusundan (localhost) açılınca varsayılan sunucuya gider', () {
    expect(AppConfig.adres(web: true, origin: 'http://localhost:5000'), 'https://ailemnerede.com.tr');
  });
}
