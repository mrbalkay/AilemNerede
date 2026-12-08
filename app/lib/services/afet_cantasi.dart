import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/dil.dart';
import 'notifications.dart';

/// Afet çantası kontrol listesi: hazır kalemler + kişinin eklediği kalemler, isteğe bağlı son
/// kullanma tarihi ve tarihten 30 ve 7 gün önce yerel bildirim. Yalnızca bu cihazda saklanır.
class CantaKalemi {
  const CantaKalemi({required this.no, required this.ad, this.hazir = false, this.sonKullanma, this.ozel = false});

  /// Kalıcı numara (bildirim kimlikleri bundan türetilir). Hazır kalemler 1-99, eklenenler 100+.
  final int no;

  /// Hazır kalemlerde anahtar (ör. 'su'), eklenenlerde kişinin yazdığı ad
  final String ad;
  final bool hazir;
  final DateTime? sonKullanma;

  /// Kişinin eklediği kalem (silinebilir)
  final bool ozel;

  CantaKalemi kopya({bool? hazir, DateTime? sonKullanma, bool tarihiSil = false}) => CantaKalemi(
        no: no,
        ad: ad,
        hazir: hazir ?? this.hazir,
        sonKullanma: tarihiSil ? null : (sonKullanma ?? this.sonKullanma),
        ozel: ozel,
      );

  /// Ekranda görünen ad (hazır kalemler geçerli dilde)
  String get gorunenAd => ozel ? ad : hazirKalemAdi(ad);

  Map<String, dynamic> toJson() => {
        'no': no,
        'ad': ad,
        'hazir': hazir,
        if (sonKullanma != null) 'son': _gun(sonKullanma!),
        'ozel': ozel,
      };

  static CantaKalemi? fromJson(Object? j) {
    if (j is! Map || j['no'] is! int || j['ad'] is! String) return null;
    return CantaKalemi(
      no: j['no'] as int,
      ad: j['ad'] as String,
      hazir: j['hazir'] == true,
      sonKullanma: j['son'] is String ? DateTime.tryParse(j['son'] as String) : null,
      ozel: j['ozel'] == true,
    );
  }

  static String _gun(DateTime t) => '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
}

/// Hazır kontrol listesi (anahtar sırası ekrandaki sıradır)
const hazirKalemler = [
  'su', 'konserve', 'ilk_yardim', 'el_feneri', 'pil', 'duduk', 'ilac', 'belge', 'nakit', 'powerbank', 'battaniye', 'radyo', 'hijyen', 'giysi',
];

String hazirKalemAdi(String anahtar) => switch (anahtar) {
      'su' => tx('Su (kişi başı günde 2 litre, 3 günlük)', 'Water (2 litres per person per day, for 3 days)'),
      'konserve' => tx('Konserve ve kuru gıda', 'Canned and dry food'),
      'ilk_yardim' => tx('İlk yardım çantası', 'First aid kit'),
      'el_feneri' => tx('El feneri', 'Flashlight'),
      'pil' => tx('Yedek pil', 'Spare batteries'),
      'duduk' => tx('Düdük', 'Whistle'),
      'ilac' => tx('Düzenli kullanılan ilaçlar', 'Regular medication'),
      'belge' => tx('Kimlik ve önemli belgelerin fotokopisi', 'Copies of ID and important documents'),
      'nakit' => tx('Bir miktar nakit', 'Some cash'),
      'powerbank' => tx('Dolu powerbank ve şarj kablosu', 'Charged power bank and cable'),
      'battaniye' => tx('Battaniye ya da uyku tulumu', 'Blanket or sleeping bag'),
      'radyo' => tx('Pilli radyo', 'Battery-powered radio'),
      'hijyen' => tx('Hijyen malzemesi (ıslak mendil, maske)', 'Hygiene items (wet wipes, masks)'),
      'giysi' => tx('Mevsime uygun yedek giysi', 'Spare clothes for the season'),
      _ => anahtar,
    };

/// Son kullanma tarihinden önceki hatırlatma günleri
const hatirlatmaGunleri = [30, 7];

/// Hatırlatmanın günün hangi saatinde gösterileceği
const hatirlatmaSaati = 10;

/// Son kullanma tarihinden 30 ve 7 gün önce, saat 10:00 (yerel). Geçmişte kalanlar atlanır.
/// Saf işlev: test edilir.
List<({int gun, DateTime zaman})> hatirlatmaZamanlari(DateTime sonKullanma, {DateTime? simdi}) {
  final s = simdi ?? DateTime.now();
  return [
    for (final g in hatirlatmaGunleri)
      // Takvim günüyle hesaplanır (yaz saati geçişinde de saat 10:00 kalır)
      if (DateTime(sonKullanma.year, sonKullanma.month, sonKullanma.day - g, hatirlatmaSaati) case final z when z.isAfter(s)) (gun: g, zaman: z),
  ];
}

/// Kalemin hatırlatma bildirimlerinin kimlikleri (30 gün, 7 gün)
List<int> hatirlatmaKimlikleri(int kalemNo) => [for (var i = 0; i < hatirlatmaGunleri.length; i++) 0x7f100000 + kalemNo * 4 + i];

/// Afet çantası listesi deposu
class AfetCantasi {
  static const _anahtar = 'an_afet_cantasi';

  /// Kayıt yoksa hazır liste
  static Future<List<CantaKalemi>> oku() async {
    try {
      final ham = await SharedPreferencesAsync().getString(_anahtar);
      if (ham != null) {
        final j = jsonDecode(ham);
        if (j is List) return j.map(CantaKalemi.fromJson).whereType<CantaKalemi>().toList();
      }
    } catch (e) {
      debugPrint('Afet çantası okunamadı: $e');
    }
    return [for (var i = 0; i < hazirKalemler.length; i++) CantaKalemi(no: i + 1, ad: hazirKalemler[i])];
  }

  static Future<void> kaydet(List<CantaKalemi> kalemler) =>
      SharedPreferencesAsync().setString(_anahtar, jsonEncode(kalemler.map((k) => k.toJson()).toList()));

  /// Yeni özel kalemin numarası
  static int yeniNo(List<CantaKalemi> kalemler) {
    final enBuyuk = kalemler.fold<int>(99, (m, k) => k.no > m ? k.no : m);
    return enBuyuk + 1;
  }

  /// Kalemin hatırlatmalarını (yeniden) kurar; tarih yoksa kaldırır
  static Future<void> hatirlatmalariKur(CantaKalemi k) async {
    final kimlikler = hatirlatmaKimlikleri(k.no);
    try {
      for (final id in kimlikler) {
        await LocalNotifications.iptal(id);
      }
      final son = k.sonKullanma;
      if (son == null) return;
      for (final h in hatirlatmaZamanlari(son)) {
        await LocalNotifications.zamanla(
          id: kimlikler[hatirlatmaGunleri.indexOf(h.gun)],
          zaman: h.zaman,
          title: tx('Afet çantası', 'Emergency kit'),
          body: tx('${k.gorunenAd}: son kullanma tarihine ${h.gun} gün kaldı.', '${k.gorunenAd}: expires in ${h.gun} days.'),
          channel: 'uyari',
        );
      }
    } catch (e) {
      debugPrint('Afet çantası hatırlatması kurulamadı: $e');
    }
  }

  /// Kalem silindi: hatırlatmaları kaldırılır
  static Future<void> hatirlatmalariKaldir(int kalemNo) async {
    try {
      for (final id in hatirlatmaKimlikleri(kalemNo)) {
        await LocalNotifications.iptal(id);
      }
    } catch (e) {
      debugPrint('Afet çantası hatırlatması kaldırılamadı: $e');
    }
  }
}
