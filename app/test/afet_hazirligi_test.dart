// Afet hazırlığı ekranı: bayrak kapalı/açık, toplanma alanı kapsamı yoksa e-Devlet bağlantısı,
// SMS kişileri (en fazla 5, cihazda) ve elle başlatma onayı ("Deneme olarak gönder").
import 'dart:convert';

import 'package:ailemnerede/screens/afet_hazirligi_ekrani.dart';
import 'package:ailemnerede/services/sms_yedek.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'afet_ortak.dart';

void main() {
  late SahteSunucu sunucu;

  setUp(() async {
    await afetKurulum();
    sunucu = SahteSunucu();
    sunucu.yanitlar['GET /circles/1/meeting-points'] = (_) => {
          'meeting_points': [
            {'id': 4, 'circle_id': 1, 'name': 'Okul bahçesi', 'lat': 38.41, 'lng': 27.13, 'note': 'Kapının önü'},
          ],
        };
    sunucu.yanitlar['GET /assembly-areas'] = (_) => {'areas': [], 'coverage': false};
    sunucu.yanitlar['GET /earthquakes'] = (_) => {
          'earthquakes': [
            {'id': 1, 'source': 'afad', 'event_id': '7', 'magnitude': '4.8', 'mag_type': 'ML', 'location': 'Bornova (İzmir)', 'lat': 38.4, 'lng': 27.2, 'depth_km': 7, 'occurred_at': '2026-12-07T10:00:00Z'},
          ],
          'attribution': 'AFAD Deprem Dairesi Başkanlığı',
        };
  });
  tearDown(afetTemizle);

  testWidgets('bayrak kapalıysa içerik yok, sunucuya gidilmez', (t) async {
    final app = afetUygulamasi(sunucu, bayrak: false);
    await ekraniAc(t, app, const AfetHazirligiEkrani());
    await t.pumpAndSettle();
    expect(find.text('Afet hazırlığı şu an kullanılamıyor.'), findsOneWidget);
    expect(find.text('Aile buluşma noktaları'), findsNothing);
    expect(sunucu.istekler, isEmpty);
  });

  testWidgets('bayrak açık: bölümler, buluşma noktası, son depremler ve atıf', (t) async {
    final app = afetUygulamasi(sunucu);
    await ekraniAc(t, app, const AfetHazirligiEkrani());
    await t.pumpAndSettle();

    for (final b in ['Aile buluşma noktaları', 'En yakın toplanma alanı', 'SMS kişileri', 'Afet çantası', 'Son depremler', 'Ailene sor', 'Bildirimlerin ulaşıyor mu?']) {
      expect(find.text(b), findsOneWidget, reason: b);
    }
    expect(find.text('Okul bahçesi'), findsOneWidget);
    expect(find.text('Buluşma noktası ekle'), findsOneWidget, reason: '3ten az');
    expect(find.text('Bornova (İzmir)'), findsOneWidget);
    expect(find.text('4,8'), findsOneWidget);
    expect(find.text('Kaynak: AFAD Deprem Dairesi Başkanlığı'), findsWidgets);
    expect(find.textContaining('Bu bir erken uyarı sistemi değildir.'), findsOneWidget);
    expect(find.text('Bildirim seslerini dinle'), findsOneWidget);
    expect(find.textContaining('Su (kişi başı'), findsOneWidget);
    // Toplanma alanı sorgusu üyenin son konumuyla
    final q = sunucu.yol('GET', '/assembly-areas').single.url.queryParameters;
    expect(q['lat'], '38.42000');
    expect(q['limit'], '3');
  });

  testWidgets('kapsam yok: resmî veri yok yazısı ve e-Devlet bağlantısı', (t) async {
    final app = afetUygulamasi(sunucu);
    await ekraniAc(t, app, const AfetHazirligiEkrani());
    await t.pumpAndSettle();
    expect(find.text('Bu bölge için resmî açık veri yok.'), findsOneWidget);
    expect(find.text('e-Devlet: Acil Toplanma Alanı Sorgulama'), findsOneWidget);
    expect(eDevletToplanmaAdresi.toString(), 'https://www.turkiye.gov.tr/afet-ve-acil-durum-yonetimi-acil-toplanma-alani-sorgulama');
  });

  testWidgets('kapsam var: en yakın alanlar ve kaynağın atfı', (t) async {
    sunucu.yanitlar['GET /assembly-areas'] = (_) => {
          'areas': [
            {'id': 9, 'name': 'Kültürpark', 'address': 'Şair Eşref Blv.', 'district': 'Konak', 'province': 'İzmir', 'lat': 38.43, 'lng': 27.15, 'distance_m': 812, 'source': 'izmir', 'license': 'CC BY 4.0', 'attribution': 'Kaynak: İzmir Büyükşehir Belediyesi Açık Veri Portalı (CC BY 4.0)'},
          ],
          'coverage': true,
        };
    final app = afetUygulamasi(sunucu);
    await ekraniAc(t, app, const AfetHazirligiEkrani());
    await t.pumpAndSettle();
    expect(find.text('Kültürpark'), findsOneWidget);
    expect(find.text('812 m · Şair Eşref Blv. · Konak'), findsOneWidget);
    expect(find.text('Kaynak: İzmir Büyükşehir Belediyesi Açık Veri Portalı (CC BY 4.0)'), findsOneWidget);
    expect(find.text('e-Devlet: Acil Toplanma Alanı Sorgulama'), findsNothing);
  });

  testWidgets('konum yoksa da e-Devlet bağlantısı', (t) async {
    smsKonumuBulucu = () async => null;
    // Ayrıntı henüz yok (üyenin son konumu bilinmiyor), GPS de yok
    final app = afetUygulamasi(sunucu)..detail = null;
    await ekraniAc(t, app, const AfetHazirligiEkrani());
    await t.pumpAndSettle();
    expect(find.textContaining('Konumun alınamadı.'), findsOneWidget);
    expect(find.text('e-Devlet: Acil Toplanma Alanı Sorgulama'), findsOneWidget);
    expect(sunucu.yol('GET', '/assembly-areas'), isEmpty);
  });

  testWidgets('SMS kişisi eklenir ve yalnızca cihazda saklanır', (t) async {
    final app = afetUygulamasi(sunucu);
    await ekraniAc(t, app, const AfetHazirligiEkrani());
    await t.pumpAndSettle();
    await t.tap(find.text('SMS kişisi ekle'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Ad'), 'Anne');
    await t.enterText(find.widgetWithText(TextField, 'Telefon'), '123');
    await t.tap(find.widgetWithText(FilledButton, 'Ekle'));
    await t.pumpAndSettle();
    expect(find.text('Geçerli bir telefon numarası yaz.'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Telefon'), '0555 111 22 33');
    await t.tap(find.widgetWithText(FilledButton, 'Ekle'));
    await t.pumpAndSettle();
    expect(find.text('05551112233'), findsOneWidget);
    expect(await SmsKisileri.oku(), [const SmsKisisi(ad: 'Anne', telefon: '05551112233')]);
    expect(sunucu.istekler.where((r) => r.body.contains('0555')), isEmpty, reason: 'sunucuya gitmez');
  });

  testWidgets('elle başlatma: onay penceresi, Vazgeç göndermez, deneme seçeneği gönderilir', (t) async {
    sunucu.yanitlar['POST /circles/1/disaster'] = (_) => {'disaster': kontrolJson(trigger: 'manual', deneme: true)};
    sunucu.yanitlar['GET /circles/1/disaster'] = (_) => {'disaster': kontrolJson(trigger: 'manual', deneme: true)};
    final app = afetUygulamasi(sunucu);
    await ekraniAc(t, app, const AfetHazirligiEkrani());
    await t.pumpAndSettle();

    await t.tap(find.text("Ailene şimdi 'İyi misin?' sor"));
    await t.pumpAndSettle();
    expect(find.text('Çemberdeki herkese acil bildirim gider.'), findsOneWidget);
    await t.tap(find.text('Vazgeç'));
    await t.pumpAndSettle();
    expect(sunucu.yol('POST', '/circles/1/disaster'), isEmpty);

    await t.tap(find.text("Ailene şimdi 'İyi misin?' sor"));
    await t.pumpAndSettle();
    await t.tap(find.text('Deneme olarak gönder'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Deneme gönder'));
    await t.pumpAndSettle();
    final istek = sunucu.yol('POST', '/circles/1/disaster').single;
    expect(jsonDecode(istek.body), {'test': true});
    // Afet ekranı açıldı
    expect(find.text('Bu bir deneme. Gerçek bir afet bildirimi değil.'), findsOneWidget);
  });
}
