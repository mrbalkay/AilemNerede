// Gold ön gösterimi: kişiye özel sigorta önerileri. Beş kısa sorunun yanıtları cihazda kalır,
// öneriler cihazda hesaplanır; sunucuya ve acenteye gitmez. Genel bilgidir, sigorta tavsiyesi değildir.

import '../../l10n/dil.dart';

enum EvDurumu { yok, kiraci, sahibi }

class SigortaYanitlari {
  final bool aracVar;
  final EvDurumu ev;
  final bool cocukVar;
  final bool yurtDisiSeyahat;
  final bool ozelSaglikVar;

  const SigortaYanitlari({
    this.aracVar = false,
    this.ev = EvDurumu.yok,
    this.cocukVar = false,
    this.yurtDisiSeyahat = false,
    this.ozelSaglikVar = false,
  });

  SigortaYanitlari kopya({bool? aracVar, EvDurumu? ev, bool? cocukVar, bool? yurtDisiSeyahat, bool? ozelSaglikVar}) => SigortaYanitlari(
        aracVar: aracVar ?? this.aracVar,
        ev: ev ?? this.ev,
        cocukVar: cocukVar ?? this.cocukVar,
        yurtDisiSeyahat: yurtDisiSeyahat ?? this.yurtDisiSeyahat,
        ozelSaglikVar: ozelSaglikVar ?? this.ozelSaglikVar,
      );
}

enum Oncelik { zorunlu, onerilir, dusunulebilir }

class SigortaOnerisi {
  final String tur; // sunucudaki tür kimliği (POST /insurance/requests type)
  final Oncelik oncelik;
  final List<String> nedenler;

  const SigortaOnerisi(this.tur, this.oncelik, this.nedenler);
}

/// Sigorta türünün görünen adı
String sigortaAdi(String tur) => switch (tur) {
      'trafik' => tx('Zorunlu trafik sigortası', 'Compulsory traffic insurance'),
      'kasko' => tx('Kasko', 'Comprehensive car insurance (kasko)'),
      'konut' => tx('Konut sigortası', 'Home insurance'),
      'dask' => tx('DASK (zorunlu deprem sigortası)', 'DASK (compulsory earthquake insurance)'),
      'saglik' => tx('Özel sağlık sigortası', 'Private health insurance'),
      'tamamlayici_saglik' => tx('Tamamlayıcı sağlık sigortası', 'Supplementary health insurance'),
      'seyahat' => tx('Seyahat sağlık sigortası', 'Travel health insurance'),
      'ferdi_kaza' => tx('Ferdi kaza sigortası', 'Personal accident insurance'),
      _ => tx('Diğer', 'Other'),
    };

String oncelikAdi(Oncelik o) => switch (o) {
      Oncelik.zorunlu => tx('Yasal zorunluluk', 'Required by law'),
      Oncelik.onerilir => tx('Önerilir', 'Recommended'),
      Oncelik.dusunulebilir => tx('Düşünülebilir', 'Worth considering'),
    };

/// Yanıtlara göre öneriler: önce yasal zorunluluklar, sonra önerilenler. Aynı tür bir kez, nedenleri birleşik.
List<SigortaOnerisi> sigortaOnerileri(SigortaYanitlari y) {
  final liste = <String, (Oncelik, List<String>)>{};
  void ekle(String tur, Oncelik o, String neden) {
    final eski = liste[tur];
    if (eski == null) {
      liste[tur] = (o, [neden]);
    } else {
      liste[tur] = (o.index < eski.$1.index ? o : eski.$1, [...eski.$2, neden]);
    }
  }

  if (y.aracVar) {
    ekle('trafik', Oncelik.zorunlu, tx('Trafiğe çıkan her araç için yasal zorunluluk; karşı tarafa verilen zararı karşılar.', "Required by law for every vehicle on the road; it covers damage you cause to others."));
    ekle('kasko', Oncelik.onerilir, tx('Kendi aracının kaza, hırsızlık ve doğal afet hasarlarını karşılar.', 'It covers your own car against accidents, theft and natural disasters.'));
  }
  switch (y.ev) {
    case EvDurumu.sahibi:
      ekle('dask', Oncelik.zorunlu, tx('Ev sahipleri için deprem sigortası yasal zorunluluk; tapu, elektrik ve su işlemlerinde istenir.', 'Earthquake insurance is required by law for homeowners and is asked for in title deed and utility transactions.'));
      ekle('konut', Oncelik.onerilir, tx('DASK yalnızca binayı ve depremi kapsar; yangın, su baskını, hırsızlık ve eşyalar için konut sigortası gerekir.', 'DASK only covers the building against earthquakes; home insurance covers fire, flooding, theft and your belongings.'));
    case EvDurumu.kiraci:
      ekle('konut', Oncelik.onerilir, tx('Kiracı olsan da eşyaların yangın, su baskını ve hırsızlığa karşı güvencede olur.', 'Even as a tenant, your belongings are protected against fire, flooding and theft.'));
    case EvDurumu.yok:
      break;
  }
  if (!y.ozelSaglikVar) {
    ekle('tamamlayici_saglik', Oncelik.onerilir, tx('SGK anlaşmalı özel hastanelerde fark ücretini karşılar; özel sağlık sigortasından daha uygun fiyatlıdır.', 'It covers the extra fees at private hospitals contracted with SGK and costs less than private health insurance.'));
    if (y.cocukVar) {
      ekle('saglik', Oncelik.dusunulebilir, tx('Çocuklar için anlaşmalı hastane ağı geniş bir sağlık güvencesi.', 'Broad health cover with a large network of hospitals for your children.'));
    }
  }
  if (y.cocukVar) {
    ekle('ferdi_kaza', Oncelik.dusunulebilir, tx('Okul, spor ve oyun sırasında olabilecek kazalara karşı düşük maliyetli güvence.', 'Low-cost cover against accidents at school, during sports or play.'));
  }
  if (y.yurtDisiSeyahat) {
    ekle('seyahat', Oncelik.onerilir, tx('Schengen ülkeleri dahil birçok vize başvurusunda istenir; yurt dışında hastalık ve kaza masraflarını karşılar.', 'Required for many visa applications, including Schengen; it covers medical costs abroad.'));
  }

  // Önceliğe göre, aynı öncelikte eklenme sırasıyla (List.sort kararlı değildir)
  final sirali = liste.entries.indexed.toList()
    ..sort((a, b) {
      final o = a.$2.value.$1.index - b.$2.value.$1.index;
      return o != 0 ? o : a.$1 - b.$1;
    });
  return [for (final (_, e) in sirali) SigortaOnerisi(e.key, e.value.$1, e.value.$2)];
}
