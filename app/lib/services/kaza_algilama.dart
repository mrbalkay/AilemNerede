import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hareket_algilama/kaza_sensoru.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api.dart';
import 'hareket.dart';
import 'kaza_dedektoru.dart';
import 'kaza_geri_sayim.dart';

/// Kaza algılama (Gold / beta): dedektörü, geri sayımı, gönderimi ve kişiye gösterimi birbirine
/// bağlar. Yalnızca özellik açık, rıza verilmiş ([KazaAyari]) ve kişi araç kullanırken sensör açılır.
///
/// Konum paylaşımının çalıştığı yerde yaşar: Android'de ön plan hizmetinin isolate'i, iOS'ta
/// uygulamanın kendi motoru. Bu sınıf platformdan bağımsızdır; sensör, gönderim, gösterim, saat
/// ve anlık konum dışarıdan verilir.
///
/// O motor kapanabilir (iOS'ta başsız motor arayüz motoruna devreder, Android'de hizmet yeniden
/// başlar): gösterilen durum her değişimde [KazaDevri]'ne yazılır, yeni motor [KazaAlgilama.surdur]
/// ile süren geri sayımı ya da sonucu kaldığı yerden sürdürür.
///
/// Uygunluk cihazdaki ayardan okunur; sürüş başında (en çok 6 saatte bir) sunucuya da sorulur ve
/// sunucu kaza bildirimini kabul etmezse (bayrak, paket, rıza) algılama kendini kapatır.

/// Yerel örnekleyici soyutlaması (testlerde sahtesi)
abstract class KazaSensorKaynagi {
  Stream<KazaPenceresi> get pencereler;
  Future<void> baslat();
  Future<void> durdur();
}

/// hareket_algilama eklentisinin kanalları (bkz. [KazaSensoru])
class KanalKazaSensoru implements KazaSensorKaynagi {
  const KanalKazaSensoru();

  @override
  Stream<KazaPenceresi> get pencereler => KazaSensoru.pencereler;

  @override
  Future<void> baslat() => KazaSensoru.baslat();

  @override
  Future<void> durdur() => KazaSensoru.durdur();
}

/// Sunucuya giden tetik türü
enum KazaTetik {
  /// 30 sn içinde yanıt gelmedi
  yanitYok('no_response'),

  /// Kişi "Yardım çağır" dedi
  yardim('user_help');

  const KazaTetik(this.api);

  final String api;

  static KazaTetik? apiden(Object? ad) {
    for (final t in values) {
      if (t.api == ad) return t;
    }
    return null;
  }
}

/// Kişinin geri sayımdaki yanıtı (bildirim eylemi ya da tam ekran düğmesi)
enum KazaYaniti {
  iyiyim,
  yardim;

  static KazaYaniti? adla(String? ad) {
    for (final y in values) {
      if (y.name == ad) return y;
    }
    return null;
  }
}

/// Kişiye gösterilen aşama
enum KazaAsama {
  /// "İyi misin?" (30 sn)
  geriSayim,

  /// Çembere haber veriliyor
  gonderiliyor,

  /// Çembere haber verildi: 112 düğmesi, SMS yedeği, "Aslında iyiyim"
  gonderildi,

  /// Haber verilemedi (internet yok): 112 düğmesi ve SMS yedeği
  gonderilemedi,

  /// Sunucu kabul etmedi: kaza algılama bu hesapta artık açık değil (bayrak, paket ya da rıza).
  /// Algılama kendini kapatır; 112 düğmesi ve SMS yedeği gösterilir.
  erisimYok,

  /// Gösterim kapanır
  kapandi,
}

/// Gösterilen durum. Android'de ön plan hizmetinden uygulamaya [toMap] ile taşınır.
class KazaEkranDurumu {
  const KazaEkranDurumu({required this.asama, this.aday, this.bitis, this.kayitId});

  final KazaAsama asama;
  final KazaAdayi? aday;

  /// Geri sayımın biteceği an
  final DateTime? bitis;

  /// Sunucudaki kaza kaydı (gönderildiyse)
  final int? kayitId;

  Map<String, Object?> toMap() => {
        'asama': asama.name,
        'aday': aday?.toJson(),
        'bitis': bitis?.millisecondsSinceEpoch,
        'kayit_id': kayitId,
      };

  static KazaEkranDurumu? fromMap(Object? m) {
    if (m is! Map) return null;
    final asama = KazaAsama.values.where((a) => a.name == m['asama']).firstOrNull;
    if (asama == null) return null;
    final bitis = m['bitis'];
    final id = m['kayit_id'];
    return KazaEkranDurumu(
      asama: asama,
      aday: KazaAdayi.fromJson(m['aday']),
      bitis: bitis is num ? DateTime.fromMillisecondsSinceEpoch(bitis.toInt(), isUtc: true) : null,
      kayitId: id is num ? id.toInt() : null,
    );
  }
}

/// Sunucuya gönderim
abstract class KazaGonderici {
  /// POST /crash-events; kaydın kimliğini döner
  Future<int> gonder(KazaAdayi aday, KazaTetik tetik);

  /// POST /crash-events/{id}/status ('false_alarm' | 'responded')
  Future<void> durumBildir(int id, String durum);
}

class ApiKazaGonderici implements KazaGonderici {
  ApiKazaGonderici(this.api);

  final Api api;

  @override
  Future<int> gonder(KazaAdayi aday, KazaTetik tetik) async {
    final r = await api.post('/crash-events', {...aday.toJson(), 'trigger': tetik.api});
    return (r['id'] as num).toInt();
  }

  @override
  Future<void> durumBildir(int id, String durum) => api.post('/crash-events/$id/status', {'status': durum});
}

/// Kişiye gösterim: bildirim ve (uygulama öndeyse) tam ekran. [yalnizcaEkran]: bildirim zaten
/// gösteriliyor (başka motordan devralındı), yeniden gösterilmez.
abstract class KazaUyarici {
  Future<void> goster(KazaEkranDurumu d, {bool yalnizcaEkran = false});
}

/// Algılamanın açık olup olmadığı: ana isolate (bayrak + rıza) yazar, konum paylaşımının çalıştığı
/// isolate okur. Okunamazsa kapalı sayılır.
abstract final class KazaAyari {
  static const _anahtar = 'an_kaza_etkin';

  static Future<bool> oku() async {
    try {
      return await SharedPreferencesAsync().getBool(_anahtar) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> yaz(bool etkin) async {
    try {
      await SharedPreferencesAsync().setBool(_anahtar, etkin);
    } catch (e) {
      debugPrint('Kaza algılama ayarı yazılamadı: $e');
    }
  }
}

/// Telefonda kalan aday kayıtları (beta ayarı için; sunucuya gitmez). En fazla [enFazla].
abstract final class KazaKayitlari {
  static const _anahtar = 'an_kaza_kayitlari';
  static const enFazla = 20;

  static Future<List<({KazaAdayi aday, String sonuc})>> oku() async {
    try {
      final ham = await SharedPreferencesAsync().getString(_anahtar);
      final liste = ham == null ? null : jsonDecode(ham);
      if (liste is! List) return const [];
      return [
        for (final e in liste)
          if (e is Map && KazaAdayi.fromJson(e['aday']) != null) (aday: KazaAdayi.fromJson(e['aday'])!, sonuc: '${e['sonuc']}'),
      ];
    } catch (e) {
      debugPrint('Kaza kayıtları okunamadı: $e');
      return const [];
    }
  }

  static Future<void> ekle(KazaAdayi aday, KazaDurumu sonuc) async {
    final liste = [for (final k in await oku()) {'aday': k.aday.toJson(), 'sonuc': k.sonuc}, {'aday': aday.toJson(), 'sonuc': sonuc.name}];
    await SharedPreferencesAsync().setString(_anahtar, jsonEncode(liste.sublist((liste.length - enFazla).clamp(0, liste.length))));
  }

  static Future<void> sil() => SharedPreferencesAsync().remove(_anahtar);
}

/// Süren geri sayımın ya da sonucun cihazdaki kopyası. Konum paylaşımının çalıştığı motor kapanırsa
/// (iOS'ta başsız motor arayüz motoruna devreder, Android'de hizmet yeniden başlar) sonraki motor
/// buradan sürdürür (bkz. [KazaAlgilama.surdur]). Yalnızca ekran durumu ve tetik; ham sensör yok.
abstract final class KazaDevri {
  static const _anahtar = 'an_kaza_devir';

  static Future<Map<String, Object?>?> oku() async {
    try {
      final ham = await SharedPreferencesAsync().getString(_anahtar);
      final v = ham == null ? null : jsonDecode(ham);
      return v is Map ? v.cast<String, Object?>() : null;
    } catch (e) {
      debugPrint('Kaza devir kaydı okunamadı: $e');
      return null;
    }
  }

  /// null siler
  static Future<void> yaz(Map<String, Object?>? veri) async {
    if (veri == null) {
      await sil();
    } else {
      await SharedPreferencesAsync().setString(_anahtar, jsonEncode(veri));
    }
  }

  static Future<void> sil() => SharedPreferencesAsync().remove(_anahtar);
}

/// Sunucudaki uygunluk (GET /features > crash_detection.active: bayrak + Gold/beta + güncel rıza).
/// Okunamazsa null: cihazdaki ayar geçerli kalır.
Future<bool?> kazaSunucudaEtkinMi(Api api) async {
  try {
    final r = await api.get('/features');
    final k = r['crash_detection'];
    return k is Map && k['active'] == true;
  } catch (e) {
    debugPrint('Kaza algılama uygunluğu okunamadı: $e');
    return null;
  }
}

/// GPS konumunu dedektörün konumuna çevirir (hız bilinmiyorsa eksi gelir: null). Zaman, konumun
/// alındığı an (cihaz saati): darbe zamanı da cihaz saatinden gelir. Android'de konumun kendi zamanı
/// GNSS'ten gelir; cihaz saati kaymışsa doğrulama pencereleri kayardı.
KazaKonumu kazaKonumu(Position p, {DateTime? alindi}) => KazaKonumu(
      zaman: alindi ?? DateTime.now(),
      lat: p.latitude,
      lng: p.longitude,
      dogruluk: p.accuracy,
      hizMs: p.speed >= 0 ? p.speed : null,
    );

/// Doğrulama sırasında anlık konum (araç durunca mesafe süzgeci yeni nokta göndermez)
Future<KazaKonumu?> anlikKazaKonumu() async {
  try {
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 8)),
    );
    return kazaKonumu(p);
  } catch (e) {
    debugPrint('Kaza doğrulaması için konum alınamadı: $e');
    return null;
  }
}

class KazaAlgilama {
  KazaAlgilama({
    required this._sensor,
    required this._etkinMi,
    required this._gonderici,
    required this._uyarici,
    this._anlikKonum,
    this._kaydet,
    this._etkinYaz,
    this._sunucudaEtkinMi,
    this._devirOku,
    this._devirYaz,
    DateTime Function()? saat,
    this._zamanlayiciKur = true,
    this.yenidenDenemeAraligi = const Duration(seconds: 10),
  })  : _saat = saat ?? DateTime.now,
        dedektor = KazaDedektoru(saat: saat),
        geriSayim = KazaGeriSayim(saat: saat);

  /// Etkinlik (bayrak + rıza) en fazla bu kadar önbellekte kalır
  static const etkinlikTazeleme = Duration(minutes: 1);

  /// Doğrulama sırasında anlık konum isteme aralığı
  static const konumAraligi = Duration(seconds: 4);

  /// Gönderim deneme sayısı
  static const denemeSayisi = 3;

  /// Sunucudaki uygunluk sürüş başında en çok bu aralıkla denetlenir
  static const sunucuDenetimAraligi = Duration(hours: 6);

  /// Devralınan geri sayım ya da gönderim, geri sayımın bitişinden en çok bu kadar sonra sürdürülür
  static const devirSuresi = Duration(minutes: 10);

  /// Devralınan sonuç ekranı (kayıt kimliği, "Aslında iyiyim") en çok bu kadar tutulur
  static const sonucOmru = Duration(hours: 24);

  final KazaSensorKaynagi _sensor;
  final Future<bool> Function() _etkinMi;
  final KazaGonderici _gonderici;
  final KazaUyarici _uyarici;
  final Future<KazaKonumu?> Function()? _anlikKonum;
  final Future<void> Function(KazaAdayi, KazaDurumu)? _kaydet;

  /// Cihazdaki ayarı yazar (sunucu algılamayı kabul etmeyince kapatılır)
  final Future<void> Function(bool etkin)? _etkinYaz;

  /// Sunucudaki uygunluk; okunamazsa null
  final Future<bool?> Function()? _sunucudaEtkinMi;

  /// Motorlar arası devir kaydı (bkz. [KazaDevri])
  final Future<Map<String, Object?>?> Function()? _devirOku;
  final Future<void> Function(Map<String, Object?>? veri)? _devirYaz;
  final DateTime Function() _saat;
  final bool _zamanlayiciKur;
  final Duration yenidenDenemeAraligi;

  final KazaDedektoru dedektor;
  final KazaGeriSayim geriSayim;

  StreamSubscription<KazaPenceresi>? _abonelik;
  bool _sensorAcik = false;
  bool? _etkin;
  DateTime? _etkinOkundu;
  DateTime? _sonKonumIstegi;
  bool _konumIsteniyor = false;
  bool _gonderiliyor = false;
  Timer? _zamanlayici;
  KazaEkranDurumu? _ekran;
  KazaTetik? _tetik;
  bool _kapandi = false;
  DateTime? _sunucuDenetlendi;
  bool _sunucuDenetleniyor = false;
  Future<void>? _surdurme;

  bool get sensorAcik => _sensorAcik;

  /// Şu an gösterilen durum (uygulama sonradan açılınca yeniden gönderilir); yoksa null
  KazaEkranDurumu? get ekranDurumu => _ekran;

  /// Konum akışındaki her nokta ve o anki hareket durumu. Hata fırlatmaz: kaza algılama konum
  /// paylaşımını asla durdurmaz.
  Future<void> nokta(KazaKonumu k, Hareket h) async {
    if (_kapandi) return;
    try {
      await surdur();
      final surus = h == Hareket.driving;
      if (surus && !_sensorAcik) {
        if (await _etkinOku()) {
          await _sensorAc();
          unawaited(_sunucuyuDenetle());
        } else if (geriSayim.durum == KazaDurumu.sayiyor) {
          await _devreDisi();
        }
      } else if (_sensorAcik) {
        if (!await _etkinOku()) {
          await _devreDisi();
        } else if (!surus) {
          await _sensorKapat(sifirla: false);
        }
      }
      if (_sensorAcik || dedektor.bekliyor) await _konumIsle(k);
    } catch (e) {
      debugPrint('Kaza algılama (nokta): $e');
    }
  }

  /// Hareket durumu konum noktası gelmeden değişti (park edince akış susar, sürüş zaman aşımıyla
  /// biter): sürüş değilse sensör kapanır. Bekleyen doğrulama sürer.
  Future<void> hareketDegisti(Hareket h) async {
    if (_kapandi || h == Hareket.driving || !_sensorAcik) return;
    try {
      await _sensorKapat(sifirla: false);
    } catch (e) {
      debugPrint('Kaza algılama (hareket): $e');
    }
  }

  /// Rıza ya da bayrak değişti: önbellek beklenmeden yeniden okunur. Kapandıysa sensör kapanır,
  /// süren geri sayım iptal edilir ve bildirim kalkar.
  Future<void> etkinlikDegisti() async {
    if (_kapandi) return;
    _etkinOkundu = null;
    if (!await _etkinOku()) await _devreDisi();
  }

  /// Önceki motordan kalan geri sayımı ya da sonucu sürdürür (bkz. [KazaDevri]). Bir kez çalışır;
  /// yanıt, durum isteği ve konum noktası önce bunu bekler. Bu motorun kendi durumu varsa ona
  /// dokunulmaz.
  Future<void> surdur() => _surdurme ??= _devral();

  Future<void> _devral() async {
    final oku = _devirOku;
    if (oku == null) return;
    Map<String, Object?>? v;
    try {
      v = await oku();
    } catch (e) {
      debugPrint('Kaza devir kaydı okunamadı: $e');
      return;
    }
    if (v == null || _kapandi || _ekran != null || geriSayim.durum != KazaDurumu.bos) return;
    final d = KazaEkranDurumu.fromMap(v['ekran']);
    final a = d?.aday;
    if (d == null || a == null || d.asama == KazaAsama.kapandi) {
      await _devirKaydet(null);
      return;
    }
    final bitis = d.bitis ?? a.darbeZamani.add(geriSayim.sure);
    final sonuc = d.asama == KazaAsama.gonderildi || d.asama == KazaAsama.gonderilemedi || d.asama == KazaAsama.erisimYok;
    if (_saat().isAfter(bitis.add(sonuc ? sonucOmru : devirSuresi))) {
      // Eski kayıt: süren bir geri sayımın bildirimi kaldırılır
      if (sonuc) {
        await _devirKaydet(null);
      } else {
        await _kapandiGoster(d);
      }
      return;
    }
    if (!sonuc && !await _etkinOku()) {
      await _kapandiGoster(d);
      return;
    }
    switch (d.asama) {
      case KazaAsama.geriSayim:
        geriSayim.devral(a, bitis: bitis);
        await _goster(d, yalnizcaEkran: true);
        _zamanlayiciyiAyarla();
      case KazaAsama.gonderiliyor:
        final tetik = KazaTetik.apiden(v['tetik']) ?? KazaTetik.yanitYok;
        geriSayim.devral(a, bitis: bitis, yeni: tetik == KazaTetik.yardim ? KazaDurumu.yardim : KazaDurumu.sureDoldu);
        _ekran = d;
        // Sunucu 30 dk içindeki ikinci isteği aynı kayda yazar: yeniden göndermek güvenli
        unawaited(_gonder(tetik));
      case KazaAsama.gonderildi || KazaAsama.gonderilemedi || KazaAsama.erisimYok:
        geriSayim.devral(a, bitis: bitis, yeni: KazaDurumu.bekleme);
        _tetik = KazaTetik.apiden(v['tetik']);
        await _goster(d, yalnizcaEkran: true);
      case KazaAsama.kapandi:
        break;
    }
  }

  /// Kişinin yanıtı (bildirim eylemi ya da tam ekran). Geri sayım yoksa bir şey yapmaz.
  Future<void> yanit(KazaYaniti y) async {
    await surdur();
    switch (y) {
      case KazaYaniti.iyiyim:
        if (!geriSayim.iyiyim()) return;
        final a = geriSayim.aday!;
        geriSayim.tamamla();
        _zamanlayiciyiAyarla();
        await _goster(KazaEkranDurumu(asama: KazaAsama.kapandi, aday: a));
        _ekran = null;
        await _kayit(a, KazaDurumu.iptal);
      case KazaYaniti.yardim:
        if (geriSayim.yardim()) await _gonder(KazaTetik.yardim);
    }
  }

  /// Gönderildikten sonra "Aslında iyiyim": çembere crash_cancelled gider (sunucu yayar)
  Future<void> aslindaIyiyim(int kayitId) async {
    await surdur();
    await _gonderici.durumBildir(kayitId, 'false_alarm');
    await _goster(KazaEkranDurumu(asama: KazaAsama.kapandi, aday: _ekran?.aday, kayitId: kayitId));
    _ekran = null;
  }

  /// Kişi sonuç ekranını kapattı: bildirim kalkar. Geri sayım ya da gönderim sürerken kapanmaz.
  Future<void> ekraniKapat() async {
    await surdur();
    final d = _ekran;
    if (d == null || d.asama == KazaAsama.geriSayim || d.asama == KazaAsama.gonderiliyor) return;
    await _goster(KazaEkranDurumu(asama: KazaAsama.kapandi, aday: d.aday, kayitId: d.kayitId));
    _ekran = null;
  }

  /// Zamanlayıcı adımı (saniyede bir; testler doğrudan çağırır): süresi dolan doğrulama, anlık
  /// konum isteği ve geri sayımın sonu
  Future<void> tik() async {
    if (_kapandi) return;
    dedektor.zaman();
    if (dedektor.bekliyor) await _konumIste();
    if (geriSayim.denetle()) await _gonder(KazaTetik.yanitYok);
    _zamanlayiciyiAyarla();
  }

  Future<void> kapat() async {
    _kapandi = true;
    _zamanlayici?.cancel();
    _zamanlayici = null;
    if (_sensorAcik) await _sensorKapat(sifirla: true);
    await dedektor.kapat();
    await geriSayim.kapat();
  }

  Future<bool> _etkinOku() async {
    final okundu = _etkinOkundu;
    if (_etkin != null && okundu != null && _saat().difference(okundu) < etkinlikTazeleme) return _etkin!;
    try {
      _etkin = await _etkinMi();
    } catch (e) {
      debugPrint('Kaza algılama ayarı okunamadı: $e');
      _etkin = false;
    }
    _etkinOkundu = _saat();
    return _etkin!;
  }

  /// Algılama kapandı (rıza geri alındı, bayrak ya da paket kalktı): sensör kapanır, süren geri
  /// sayım iptal edilir ve bildirimi kalkar. Süren gönderime (sunucu kabul etmez) ve sonuç ekranına
  /// (112, SMS yedeği; kişi kapatır) dokunulmaz.
  Future<void> _devreDisi() async {
    if (_sensorAcik) {
      await _sensorKapat(sifirla: true);
    } else {
      dedektor.sifirla();
    }
    if (geriSayim.durum == KazaDurumu.sayiyor) {
      geriSayim.sifirla();
      final d = _ekran;
      if (d != null) await _kapandiGoster(d);
    }
    _zamanlayiciyiAyarla();
  }

  /// Bildirim ve ekran kapanır, devir kaydı silinir
  Future<void> _kapandiGoster(KazaEkranDurumu d) async {
    await _goster(KazaEkranDurumu(asama: KazaAsama.kapandi, aday: d.aday, kayitId: d.kayitId));
    _ekran = null;
  }

  /// Sunucudaki uygunluk (sürüş başında, en çok [sunucuDenetimAraligi]'nda bir). Uygun değilse
  /// cihazdaki ayar kapatılır: uygulama uzun süre öne gelmese de algılama durur.
  Future<void> _sunucuyuDenetle() async {
    final denetle = _sunucudaEtkinMi;
    final son = _sunucuDenetlendi;
    if (denetle == null || _sunucuDenetleniyor || (son != null && _saat().difference(son) < sunucuDenetimAraligi)) return;
    _sunucuDenetleniyor = true;
    _sunucuDenetlendi = _saat();
    try {
      final etkin = await denetle();
      if (etkin == false && !_kapandi) {
        await _erisimKapandi();
        await _devreDisi();
      }
    } catch (e) {
      debugPrint('Kaza algılama uygunluğu denetlenemedi: $e');
    } finally {
      _sunucuDenetleniyor = false;
    }
  }

  /// Sunucu algılamayı artık kabul etmiyor: cihazdaki ayar kapatılır, sensör kapanır
  Future<void> _erisimKapandi() async {
    _etkin = false;
    _etkinOkundu = _saat();
    try {
      await _etkinYaz?.call(false);
    } catch (e) {
      debugPrint('Kaza algılama ayarı yazılamadı: $e');
    }
    if (_sensorAcik) await _sensorKapat(sifirla: true);
  }

  /// Bayrak kapalı (403 feature_disabled), paket yok (402) ya da rıza yok (403 consent_required)
  static bool _erisimReddi(ApiException e) =>
      e.status == 402 || (e.status == 403 && (e.code == 'feature_disabled' || e.code == 'consent_required'));

  Future<void> _sensorAc() async {
    _sensorAcik = true;
    _abonelik = _sensor.pencereler.listen(
      (p) => unawaited(_pencere(p)),
      onError: (Object e) => debugPrint('Kaza sensörü: $e'),
    );
    await _sensor.baslat();
  }

  Future<void> _sensorKapat({required bool sifirla}) async {
    _sensorAcik = false;
    await _abonelik?.cancel();
    _abonelik = null;
    await _sensor.durdur();
    if (sifirla) dedektor.sifirla();
  }

  Future<void> _pencere(KazaPenceresi p) async {
    if (_kapandi) return;
    try {
      final a = dedektor.pencere(p);
      if (a != null) await _adayGeldi(a);
      _zamanlayiciyiAyarla();
    } catch (e) {
      debugPrint('Kaza algılama (pencere): $e');
    }
  }

  Future<void> _konumIsle(KazaKonumu k) async {
    final a = dedektor.konum(k);
    if (a != null) await _adayGeldi(a);
  }

  Future<void> _konumIste() async {
    final istek = _anlikKonum;
    final son = _sonKonumIstegi;
    if (istek == null || _konumIsteniyor || (son != null && _saat().difference(son) < konumAraligi)) return;
    _konumIsteniyor = true;
    _sonKonumIstegi = _saat();
    try {
      final k = await istek();
      if (k != null) await _konumIsle(k);
    } finally {
      _konumIsteniyor = false;
    }
  }

  Future<void> _adayGeldi(KazaAdayi a) async {
    if (!geriSayim.baslat(a)) return;
    _zamanlayiciyiAyarla();
    await _goster(KazaEkranDurumu(asama: KazaAsama.geriSayim, aday: a, bitis: geriSayim.bitis));
  }

  Future<void> _gonder(KazaTetik tetik) async {
    if (_gonderiliyor) return;
    final a = geriSayim.aday;
    if (a == null) return;
    _gonderiliyor = true;
    _tetik = tetik;
    final sonuc = geriSayim.durum;
    var erisimYok = false;
    try {
      await _goster(KazaEkranDurumu(asama: KazaAsama.gonderiliyor, aday: a));
      for (var i = 0; i < denemeSayisi; i++) {
        if (i > 0) await Future<void>.delayed(yenidenDenemeAraligi);
        try {
          final id = await _gonderici.gonder(a, tetik);
          await _goster(KazaEkranDurumu(asama: KazaAsama.gonderildi, aday: a, kayitId: id));
          return;
        } on ApiException catch (e) {
          debugPrint('Kaza bildirimi gönderilemedi: $e');
          if (_erisimReddi(e)) {
            erisimYok = true;
            break;
          }
          // Kalıcı yanıtlarda yeniden denenmez
          if (!e.isNetwork && e.status < 500 && e.status != 429) break;
        } catch (e) {
          debugPrint('Kaza bildirimi gönderilemedi: $e');
        }
      }
      if (erisimYok) await _erisimKapandi();
      await _goster(KazaEkranDurumu(asama: erisimYok ? KazaAsama.erisimYok : KazaAsama.gonderilemedi, aday: a));
    } finally {
      _gonderiliyor = false;
      geriSayim.tamamla();
      _zamanlayiciyiAyarla();
      await _kayit(a, sonuc);
    }
  }

  Future<void> _goster(KazaEkranDurumu d, {bool yalnizcaEkran = false}) async {
    _ekran = d;
    try {
      await _uyarici.goster(d, yalnizcaEkran: yalnizcaEkran);
    } catch (e) {
      debugPrint('Kaza uyarısı gösterilemedi: $e');
    }
    await _devirKaydet(d.asama == KazaAsama.kapandi ? null : {'ekran': d.toMap(), 'tetik': _tetik?.api});
  }

  Future<void> _devirKaydet(Map<String, Object?>? v) async {
    try {
      await _devirYaz?.call(v);
    } catch (e) {
      debugPrint('Kaza devir kaydı yazılamadı: $e');
    }
  }

  Future<void> _kayit(KazaAdayi a, KazaDurumu sonuc) async {
    try {
      await _kaydet?.call(a, sonuc);
    } catch (e) {
      debugPrint('Kaza kaydı yazılamadı: $e');
    }
  }

  /// Doğrulama ya da geri sayım sürerken saniyede bir [tik]; yoksa zamanlayıcı kapanır
  void _zamanlayiciyiAyarla() {
    if (!_zamanlayiciKur || _kapandi) return;
    final gerekli = dedektor.bekliyor || geriSayim.durum == KazaDurumu.sayiyor;
    if (gerekli && _zamanlayici == null) {
      _zamanlayici = Timer.periodic(const Duration(seconds: 1), (_) => unawaited(tik()));
    } else if (!gerekli) {
      _zamanlayici?.cancel();
      _zamanlayici = null;
    }
  }
}
