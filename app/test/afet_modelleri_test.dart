// Afet modu: sunucu JSON'unun ayrıştırılması (null alanlar dahil), bildirim kanalları ve
// bildirime dokunma yönlendirmesi.
import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/l10n/dil.dart';
import 'package:ailemnerede/services/bildirim_yonlendirme.dart';
import 'package:ailemnerede/services/notifications.dart';
import 'package:ailemnerede/state/app_state.dart';
import 'package:ailemnerede/widgets/afet.dart';
import 'package:flutter_test/flutter_test.dart';

import 'afet_ortak.dart';

void main() {
  setUp(() => Dil.testIcin('tr'));

  group('AfetKontrol', () {
    test('tasarımdaki nesneyi okur', () {
      final k = AfetKontrol.fromJson(kontrolJson());
      expect(k.id, 12);
      expect(k.trigger, 'earthquake');
      expect(k.elle, isFalse);
      expect(k.isTest, isFalse);
      expect(k.etkin, isTrue);
      expect(k.startedBy, isNull);
      expect(k.createdAt!.isUtc, isFalse, reason: 'yerel saate çevrilir');
      expect(k.createdAt!.toUtc(), DateTime.utc(2026, 12, 8, 21, 0, 5));
      final d = k.earthquake!;
      expect(d.magnitude, 5.2);
      expect(d.buyuklukMetni, '5,2');
      expect(d.magType, 'ML');
      expect(d.location, 'Sındırgı (Balıkesir)');
      expect(d.eventId, '736590');
      expect(d.radiusKm, 80);
      expect(d.depthKm, 9.6);
      expect(d.attribution, 'AFAD Deprem Dairesi Başkanlığı');
      expect(d.occurredAt!.toUtc(), DateTime.utc(2026, 12, 8, 20, 59, 41));
      expect(k.members, hasLength(3));
      expect(k.uye(2)!.iyi, isTrue);
      expect(k.uye(2)!.note, 'Evdeyim');
      expect(k.uye(2)!.distanceKm, 35.0);
      expect(k.uye(3)!.asked, isFalse);
      expect(k.uye(3)!.distanceKm, isNull);
      expect(k.uye(3)!.respondedAt, isNull);
      expect(k.askedCount, 2);
      expect(k.safeCount, 1);
      expect(k.pendingCount, 1);
      expect(k.yanitSayisi, 1);
    });

    test('elle başlatma ve deneme: deprem null, başlatan dolu', () {
      final k = AfetKontrol.fromJson(kontrolJson(trigger: 'manual', deneme: true));
      expect(k.elle, isTrue);
      expect(k.isTest, isTrue);
      expect(k.earthquake, isNull);
      expect(k.startedBy, 2);
    });

    test('eksik ve null alanlar: sayılar üyelerden hesaplanır, durum bilinmiyorsa bekleniyor', () {
      final k = AfetKontrol.fromJson({
        'id': 5,
        'trigger': null,
        'created_at': null,
        'ended_at': null,
        'started_by': null,
        'earthquake': null,
        'members': [
          {'user_id': 1, 'asked': 1, 'status': 'help', 'note': '', 'responded_at': null, 'distance_km': null},
          {'user_id': 2, 'asked': true, 'status': null},
          {'user_id': 3, 'asked': false, 'status': 'tuhaf'},
        ],
        'counts': null,
      });
      expect(k.trigger, 'earthquake');
      expect(k.createdAt, isNull);
      expect(k.uye(1)!.yardim, isTrue);
      expect(k.uye(1)!.note, isNull, reason: 'boş not yok sayılır');
      expect(k.uye(2)!.bekliyor, isTrue);
      expect(k.uye(3)!.bekliyor, isTrue);
      expect(k.askedCount, 2);
      expect(k.helpCount, 1);
      expect(k.safeCount, 0);
      expect(k.pendingCount, 1);
    });

    test('metin olarak gelen sayılar (MySQL DECIMAL) okunur', () {
      final d = Deprem.fromJson({'id': '3', 'magnitude': '4.6', 'lat': '38.1', 'lng': '27.2', 'depth_km': null, 'location': 'Bornova (İzmir)', 'occurred_at': null});
      expect(d.id, 3);
      expect(d.magnitude, 4.6);
      expect(d.lat, 38.1);
      expect(d.depthKm, isNull);
      expect(d.occurredAt, isNull);
      expect(d.attribution, Deprem.afadAtfi);
      Dil.testIcin('en');
      expect(d.buyuklukMetni, '4.6');
    });

    test('yanıt sayısı yalnızca sorulanlardan: sorulmadan yanıt veren "3/2 yanıt" yaptırmaz', () {
      // Elif etki alanı dışındaydı (sorulmadı) ama yine de "İyiyim" dedi: sunucu onu safe sayısına katar
      final j = kontrolJson();
      final uyeler = (j['members'] as List).cast<Map<String, dynamic>>();
      uyeler[2] = {...uyeler[2], 'status': 'safe', 'responded_at': '2026-12-08T21:03:00Z'};
      j['counts'] = {'asked': 2, 'safe': 2, 'help': 0, 'pending': 1};
      final k = AfetKontrol.fromJson(j);
      expect(k.safeCount, 2);
      expect(k.yanitSayisi, 1, reason: 'sorulan 2 kişiden yalnızca Can yanıtladı');
      expect(afetBantMetni(k), 'Afet modu · 1/2 yanıt');

      // Sorulan herkes yanıtlayınca sorulmayanın yanıtı sayıyı aşırtmaz
      final j2 = kontrolJson(ben: 'help');
      final u2 = (j2['members'] as List).cast<Map<String, dynamic>>();
      u2[2] = {...u2[2], 'status': 'safe'};
      j2['counts'] = {'asked': 2, 'safe': 2, 'help': 1, 'pending': 0};
      expect(afetBantMetni(AfetKontrol.fromJson(j2)), 'Afet modu · 2/2 yanıt');

      // Sayılar gelmezse üye listesinden
      j.remove('counts');
      expect(AfetKontrol.fromJson(j).yanitSayisi, 1);
    });

    test('yanıt anındaki konum (members[].location) okunur; null ve eksik alan tolere edilir', () {
      final j = kontrolJson();
      final uyeler = (j['members'] as List).cast<Map<String, dynamic>>();
      uyeler[1] = {...uyeler[1], 'location': {'lat': 38.44, 'lng': '27.16', 'accuracy': null}};
      uyeler[0] = {...uyeler[0], 'location': {'lat': 38.4}};
      final k = AfetKontrol.fromJson(j);
      final can = k.uye(2)!.location!;
      expect(can.lat, 38.44);
      expect(can.lng, 27.16);
      expect(can.accuracy, isNull);
      expect(k.uye(1)!.location, isNull, reason: 'boylamı olmayan konum yok sayılır');
      expect(k.uye(3)!.location, isNull, reason: 'alan hiç yok');
      expect(AfetUye.fromJson({'user_id': 5, 'location': null}).location, isNull);
      expect(AfetUye.fromJson({'user_id': 5, 'location': 'x'}).location, isNull);
      expect(AfetUye.fromJson({'user_id': 5, 'location': {'lat': 41, 'lng': 29, 'accuracy': '15.5'}}).location!.accuracy, 15.5);
    });

    test('jsondan: null ya da nesne olmayan değer null', () {
      expect(AfetKontrol.jsondan(null), isNull);
      expect(AfetKontrol.jsondan('x'), isNull);
      expect(AfetKontrol.jsondan(const <String, dynamic>{}), isNull);
    });
  });

  group('CircleDetail.disaster', () {
    Map<String, dynamic> cember([Object? disaster, bool var_ = true]) => {
          'circle': {'id': 1, 'name': 'Ailem'},
          'members': uyelerJson(),
          if (var_) 'disaster': disaster,
        };

    test('etkin kontrol okunur', () {
      expect(CircleDetail.fromJson(cember(kontrolJson())).disaster!.id, 12);
    });

    test('null ya da hiç yoksa (eski sunucu) null', () {
      expect(CircleDetail.fromJson(cember(null)).disaster, isNull);
      expect(CircleDetail.fromJson(cember(null, false)).disaster, isNull);
    });

    test('afetle başka kontrol koyar, diğer alanlar korunur', () {
      final d = CircleDetail.fromJson(cember(kontrolJson()));
      final b = d.afetle(null);
      expect(b.disaster, isNull);
      expect(b.members, same(d.members));
      expect(b.id, 1);
    });
  });

  group('hazırlık modelleri', () {
    test('BulusmaNoktasi', () {
      final n = BulusmaNoktasi.fromJson({'id': 4, 'circle_id': 1, 'name': 'Okul bahçesi', 'lat': 38.4, 'lng': 27.1, 'note': null, 'created_by': 1});
      expect(n.name, 'Okul bahçesi');
      expect(n.note, isNull);
      expect(n.circleId, 1);
    });

    test('ToplanmaSonucu: kapsam ve alanlar', () {
      final t = ToplanmaSonucu.fromJson({
        'areas': [
          {'id': 9, 'name': 'Kültürpark', 'address': null, 'district': 'Konak', 'province': 'İzmir', 'lat': 38.43, 'lng': 27.15, 'distance_m': 812.4, 'source': 'izmir', 'license': 'CC BY 4.0', 'attribution': 'Kaynak: İzmir Büyükşehir Belediyesi Açık Veri Portalı (CC BY 4.0)'},
        ],
        'coverage': true,
      });
      expect(t.kapsamVar, isTrue);
      expect(t.areas.single.distanceM, 812);
      expect(t.areas.single.address, isNull);
      expect(t.areas.single.license, 'CC BY 4.0');
    });

    test('ToplanmaSonucu: bayrak kapalı ya da kapsam yok', () {
      expect(ToplanmaSonucu.fromJson({'areas': [], 'coverage': false}).kapsamVar, isFalse);
      expect(ToplanmaSonucu.fromJson(const {}).kapsamVar, isFalse);
    });

    test('SonDepremler atfı her depreme geçer', () {
      final s = SonDepremler.fromJson({
        'earthquakes': [
          {'id': 1, 'magnitude': 3.4, 'location': 'Akdeniz', 'occurred_at': '2026-12-07T10:00:00Z'},
        ],
        'attribution': 'AFAD Deprem Dairesi Başkanlığı',
      });
      expect(s.earthquakes.single.attribution, 'AFAD Deprem Dairesi Başkanlığı');
      expect(SonDepremler.fromJson(const {}).earthquakes, isEmpty);
    });
  });

  group('bildirimler', () {
    test('afet kanalları: soru, başlatma ve yardım acil; diğerleri çember bildirimi', () {
      for (final t in ['afet_soru', 'afet_basladi', 'afet_yardim']) {
        expect(LocalNotifications.kanal(t), 'acil', reason: t);
      }
      for (final t in ['afet_durum', 'afet_iyi', 'afet_duzeltme']) {
        expect(LocalNotifications.kanal(t), 'uyari', reason: t);
      }
      expect(LocalNotifications.kanal('sos'), 'acil');
    });

    test('kişiye hedeflenen soru ve durum özeti akıştan yerel bildirim olmaz', () {
      expect(AppState.bildirimTurleri, containsAll(['afet_basladi', 'afet_iyi', 'afet_yardim', 'afet_duzeltme']));
      expect(AppState.bildirimTurleri, isNot(contains('afet_soru')));
      expect(AppState.bildirimTurleri, isNot(contains('afet_durum')));
    });

    test('dokunma yönlendirmesi: afet türleri çemberin afet ekranına', () {
      expect(BildirimYonlendirme.veridenCember({'type': 'afet_soru', 'circle_id': '7', 'event_id': '1'}), 7);
      expect(BildirimYonlendirme.veridenCember({'type': 'afet_yardim', 'circle_id': 7}), 7);
      expect(BildirimYonlendirme.veridenCember({'type': 'sos', 'circle_id': '7'}), isNull);
      expect(BildirimYonlendirme.veridenCember({'type': 'afet_iyi'}), isNull);
      expect(BildirimYonlendirme.yuk('afet_durum', 7), 'afet:7');
      expect(BildirimYonlendirme.yuk('arrive', 7), isNull);
      expect(BildirimYonlendirme.yuktenCember('afet:7'), 7);
      expect(BildirimYonlendirme.yuktenCember(null), isNull);
      expect(BildirimYonlendirme.yuktenCember('x'), isNull);
    });

    test('dokunuş bekleyen olarak kalır, işlenince temizlenir', () {
      var uyandi = 0;
      void dinle() => uyandi++;
      BildirimYonlendirme.bekleyen.addListener(dinle);
      addTearDown(() {
        BildirimYonlendirme.bekleyen.removeListener(dinle);
        BildirimYonlendirme.islendi();
      });
      BildirimYonlendirme.yukDokunuldu('afet:3');
      expect(BildirimYonlendirme.bekleyen.value, 3);
      BildirimYonlendirme.yukDokunuldu('afet:3');
      expect(uyandi, greaterThanOrEqualTo(2), reason: 'aynı çember yeniden gelse de uyanır');
      BildirimYonlendirme.islendi();
      expect(BildirimYonlendirme.bekleyen.value, isNull);
      BildirimYonlendirme.veriDokunuldu({'type': 'arrive', 'circle_id': '3'});
      expect(BildirimYonlendirme.bekleyen.value, isNull);
    });
  });
}
