// Uygulama içi abonelik (Pro ve Gold). Fiyatlar mağazadan okunur; satın alma sunucuda mağazaya sorularak
// doğrulanmadan paket açılmaz. Mağaza eklentisi MagazaKaynagi arkasında: testler sahte kaynak kullanır.
// Ürünler mağazada tek abonelik grubunda: App Store Pro ↔ Gold geçişini kendisi yönetir, Google Play'de
// eski abonelik ChangeSubscriptionParam ile değiştirilir (satinAlmaParametresi).

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../l10n/dil.dart';

class MagazaUrunu {
  final String id;
  final String fiyat; // mağazanın yerelleştirdiği metin (₺49,99 gibi)
  final bool yillik;

  /// pro | gold: sunucunun ürün listesinden (GET /features store.items), kimlikten tahmin edilmez
  final String tier;

  const MagazaUrunu({required this.id, required this.fiyat, required this.yillik, this.tier = 'pro'});
}

/// Paketlerin sırası (sunucudaki Plans::seviye ile aynı): ücretsiz 0, Pro 1, Gold 2
int paketSeviyesi(String tier) => switch (tier) {
      'gold' => 2,
      'pro' => 1,
      _ => 0,
    };

/// Paketin görünen adı
String paketAdi(String tier) => tier == 'gold' ? 'Gold' : 'Pro';

/// Google Play'de var olan abonelikten yenisine geçiş: yükseltme (ve aynı paketin aylık ↔ yıllık değişimi)
/// hemen olur, kalan süre hesaba katılır; düşürme (Gold → Pro) dönem sonunda olur, ödenen Gold sürer.
ReplacementMode degisimModu(String eskiTier, String yeniTier) =>
    paketSeviyesi(yeniTier) >= paketSeviyesi(eskiTier) ? ReplacementMode.withTimeProration : ReplacementMode.deferred;

/// Mağaza adımını başlatmadan durduran, kişiye gösterilecek durum
class MagazaHatasi implements Exception {
  const MagazaHatasi(this.mesaj);
  final String mesaj;

  @override
  String toString() => mesaj;
}

/// Google Play satın alma jetonunun SHA-256 özeti (sunucunun token_hash'iyle aynı)
String jetonOzeti(String jeton) => sha256.convert(utf8.encode(jeton)).toString();

/// Satın alma parametresi. Android'de yalnızca kişinin KENDİ aboneliği (sunucudaki kaydın jeton özeti
/// [kendiJetonOzeti] ile eşleşen Play satın alımı) yeni ürünle değiştirilir; cihazdaki Play hesabında başka bir
/// uygulama kullanıcısının aboneliği olsa da ona dokunulmaz. Kişinin Google Play aboneliği varsa ama bu Play
/// hesabında bulunamazsa satın alma [MagazaHatasi] ile durur (yoksa ikinci, ayrı bir abonelik açılır ve ikisi
/// de ücretlendirilir). iOS'ta aynı abonelik grubundaki geçişi App Store kendisi yapar.
PurchaseParam satinAlmaParametresi(ProductDetails urun,
    {required Map<String, String> tierler, List<GooglePlayPurchaseDetails> gecmis = const [], bool android = false, String? kendiJetonOzeti}) {
  if (!android) return PurchaseParam(productDetails: urun);
  if (kendiJetonOzeti == null) return GooglePlayPurchaseParam(productDetails: urun);
  final eski = gecmis.where((p) => tierler.containsKey(p.productID) && jetonOzeti(p.billingClientPurchase.purchaseToken) == kendiJetonOzeti).firstOrNull;
  if (eski == null) {
    throw MagazaHatasi(tx(
        'Aboneliğin bu cihazdaki Google Play hesabında görünmüyor. Aboneliği aldığın Google hesabıyla Play Store\'a giriş yapıp tekrar dene; yoksa ikinci bir abonelik açılır ve ikisi de ücretlendirilir.',
        "Your subscription isn't on the Google Play account on this device. Sign in to the Play Store with the Google account you subscribed with and try again; otherwise a second subscription would be opened and both would be charged."));
  }
  if (eski.productID == urun.id) return GooglePlayPurchaseParam(productDetails: urun);
  return GooglePlayPurchaseParam(
    productDetails: urun,
    changeSubscriptionParam: ChangeSubscriptionParam(
      oldPurchaseDetails: eski,
      replacementMode: degisimModu(tierler[eski.productID]!, tierler[urun.id] ?? 'pro'),
    ),
  );
}

/// Google Play bir aboneliğin her teklifi (temel plan, ücretsiz deneme...) için ayrı ürün döndürür. Ürün başına
/// temel plan (teklif kimliği olmayan) seçilir: fiyat yinelenen ücrettir, deneme teklifi ayrı düğme olmaz.
/// Ücretsiz deneme ödeme ekranında süresi ve sonraki ücretiyle gösterilmeden sunulmaz (Apple 3.1.2, Play politikası).
List<ProductDetails> temelPlanlar(List<ProductDetails> urunler) {
  final secilen = <String, ProductDetails>{};
  for (final p in urunler) {
    final onceki = secilen[p.id];
    if (onceki == null || (!_temelPlan(onceki) && _temelPlan(p))) secilen[p.id] = p;
  }
  return secilen.values.toList();
}

bool _temelPlan(ProductDetails p) {
  if (p is! GooglePlayProductDetails) return true;
  final i = p.subscriptionIndex;
  final teklifler = p.productDetails.subscriptionOfferDetails;
  return i == null || teklifler == null || teklifler[i].offerId == null;
}

enum SatinAlmaDurumu { bekliyor, tamam, geriYuklendi, hata, iptal }

class SatinAlma {
  final String urunId;
  final String platform; // apple | google
  final String? ref; // Apple: işlem kimliği; Google: satın alma jetonu
  final SatinAlmaDurumu durum;
  final bool tamamlanmali;
  final Object? ham;

  const SatinAlma({required this.urunId, required this.platform, required this.ref, required this.durum, this.tamamlanmali = false, this.ham});
}

/// Mağaza eklentisinin uygulamanın kullandığı kadarı
abstract class MagazaKaynagi {
  Future<bool> hazirMi();

  /// kimlikler: ürün kimliği => paket (pro | gold)
  Future<List<MagazaUrunu>> urunler(Map<String, String> kimlikler);
  Stream<List<SatinAlma>> get satinAlmalar;

  /// degisecekJetonOzeti: kişinin Google Play'deki kendi aboneliğinin jeton özeti (Pro → Gold geçişi);
  /// Google Play aboneliği yoksa null. Eşleşen satın alım bulunamazsa [MagazaHatasi] fırlatır.
  Future<void> satinAl(String urunId, {String? degisecekJetonOzeti});
  Future<void> geriYukle();
  Future<void> tamamla(SatinAlma s);

  /// Açılışta onaylanmamış satın alımları yeniden iletir. iOS bunu kendisi yapar;
  /// Google Play yapmaz ve 3 gün içinde onaylanmayan satın alımı iade eder.
  Future<void> bekleyenleriSor();
}

class IapMagaza implements MagazaKaynagi {
  final Map<String, ProductDetails> _urunler = {};
  Map<String, String> _tierler = const {};

  bool get _destekli => !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android);

  @override
  Future<bool> hazirMi() async => _destekli && await InAppPurchase.instance.isAvailable();

  @override
  Future<List<MagazaUrunu>> urunler(Map<String, String> kimlikler) async {
    if (!_destekli) return const [];
    _tierler = Map.of(kimlikler);
    final r = await InAppPurchase.instance.queryProductDetails(kimlikler.keys.toSet());
    final urunler = temelPlanlar(r.productDetails);
    for (final p in urunler) {
      _urunler[p.id] = p;
    }
    return urunler
        .map((p) => MagazaUrunu(id: p.id, fiyat: p.price, yillik: p.id.contains('yillik') || p.id.contains('year'), tier: kimlikler[p.id] ?? 'pro'))
        .toList();
  }

  @override
  Stream<List<SatinAlma>> get satinAlmalar => !_destekli
      ? const Stream.empty()
      : InAppPurchase.instance.purchaseStream.map((liste) => liste.map(_cevir).toList());

  SatinAlma _cevir(PurchaseDetails p) => SatinAlma(
        urunId: p.productID,
        platform: p.verificationData.source == 'google_play' || defaultTargetPlatform == TargetPlatform.android ? 'google' : 'apple',
        ref: defaultTargetPlatform == TargetPlatform.android ? p.verificationData.serverVerificationData : p.purchaseID,
        durum: switch (p.status) {
          PurchaseStatus.pending => SatinAlmaDurumu.bekliyor,
          PurchaseStatus.purchased => SatinAlmaDurumu.tamam,
          PurchaseStatus.restored => SatinAlmaDurumu.geriYuklendi,
          PurchaseStatus.error => SatinAlmaDurumu.hata,
          PurchaseStatus.canceled => SatinAlmaDurumu.iptal,
        },
        tamamlanmali: p.pendingCompletePurchase,
        ham: p,
      );

  @override
  Future<void> satinAl(String urunId, {String? degisecekJetonOzeti}) async {
    final p = _urunler[urunId];
    if (p == null) throw StateError('ürün yüklenmedi: $urunId');
    final android = defaultTargetPlatform == TargetPlatform.android;
    var gecmis = const <GooglePlayPurchaseDetails>[];
    if (android && degisecekJetonOzeti != null) {
      // Play'deki kendi aboneliği (Pro'dan Gold'a geçerken değiştirilecek olan)
      final r = await InAppPurchase.instance.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>().queryPastPurchases();
      if (r.error != null) {
        // Sorgu hatası boş liste gibi sayılmaz: yükseltme yerine ikinci abonelik açılırdı
        throw MagazaHatasi(tx('Google Play aboneliklerin okunamadı. Biraz sonra tekrar dene.',
            "Your Google Play subscriptions couldn't be read. Please try again shortly."));
      }
      gecmis = r.pastPurchases;
    }
    await InAppPurchase.instance.buyNonConsumable(
      purchaseParam: satinAlmaParametresi(p, tierler: _tierler, gecmis: gecmis, android: android, kendiJetonOzeti: degisecekJetonOzeti),
    );
  }

  @override
  Future<void> geriYukle() => InAppPurchase.instance.restorePurchases();

  @override
  Future<void> bekleyenleriSor() async {
    if (_destekli && defaultTargetPlatform == TargetPlatform.android && await InAppPurchase.instance.isAvailable()) {
      await InAppPurchase.instance.restorePurchases();
    }
  }

  @override
  Future<void> tamamla(SatinAlma s) async {
    final ham = s.ham;
    if (ham is PurchaseDetails && ham.pendingCompletePurchase) {
      await InAppPurchase.instance.completePurchase(ham);
    }
  }
}

/// Satın alma akışı: mağazadan gelen satın alımı sunucuya doğrulatır, sonra mağazada tamamlar.
/// Sunucuya ulaşılamazsa tamamlanmaz; bir sonraki açılışta yeniden doğrulanır (iOS kendisi iletir,
/// Android'de açılışta onaylanmamış satın alımlar sorulur).
class PaketSatinAlma extends ChangeNotifier {
  PaketSatinAlma({required this.kaynak, required this.api, required this.cemberId, required this.paketYenile, KendiAbonelik? Function()? kendiAbonelik})
      : kendiAbonelik = kendiAbonelik ?? (() => null);

  final MagazaKaynagi kaynak;
  final Api api;

  /// Satın alma ve geri yüklemenin bağlanacağı çember (seçili çember)
  int? Function() cemberId;
  final Future<void> Function() paketYenile;

  /// Kişinin kendi geçerli aboneliği (GET /features premium.own): Google Play'de değiştirilecek abonelik
  final KendiAbonelik? Function() kendiAbonelik;

  StreamSubscription<List<SatinAlma>>? _abone;
  bool hazir = false;
  bool yukleniyor = false;
  bool isleniyor = false;
  List<MagazaUrunu> urunler = const [];

  /// Pro kartındaki ürünler
  List<MagazaUrunu> get proUrunleri => urunler.where((u) => u.tier == 'pro').toList();

  /// Gold kartındaki ürünler (sunucu yalnızca Gold satışı açıkken bildirir)
  List<MagazaUrunu> get goldUrunleri => urunler.where((u) => u.tier == 'gold').toList();
  String? hata;
  String? bilgi;

  /// Kullanıcı satın al ya da geri yükle dedi mi: o zaman abonelik seçili çembere taşınır
  bool _kullaniciIstedi = false;

  void baslat() {
    _abone ??= kaynak.satinAlmalar.listen(_isle, onError: (Object e) {
      hata = tx('Mağazayla bağlantı kesildi. Tekrar dene.', 'The connection to the store was lost. Please try again.');
      isleniyor = false;
      notifyListeners();
    });
    // Hata olursa sessiz geçilir: kişi "Satın alımları geri yükle"ye dokunabilir
    kaynak.bekleyenleriSor().catchError((Object _) {});
  }

  /// kimlikler: ürün kimliği => paket (GET /features store.items)
  Future<void> urunleriYukle(Map<String, String> kimlikler) async {
    if (kimlikler.isEmpty) return;
    yukleniyor = true;
    notifyListeners();
    try {
      hazir = await kaynak.hazirMi();
      if (hazir) {
        final l = await kaynak.urunler(kimlikler);
        // Pro önce, her pakette aylık önce
        urunler = [...l]
          ..sort((a, b) {
            final p = paketSeviyesi(a.tier) - paketSeviyesi(b.tier);
            return p != 0 ? p : (a.yillik ? 1 : 0) - (b.yillik ? 1 : 0);
          });
      }
    } catch (_) {
      hazir = false;
    } finally {
      yukleniyor = false;
      notifyListeners();
    }
  }

  Future<void> satinAl(String urunId) async {
    hata = null;
    bilgi = null;
    isleniyor = true;
    _kullaniciIstedi = true;
    notifyListeners();
    final k = kendiAbonelik();
    try {
      // Google Play aboneliği varsa özeti verilir; eski sunucu özet vermediyse hiçbir şeyle eşleşmeyen '' (satın alma durur)
      await kaynak.satinAl(urunId, degisecekJetonOzeti: k != null && k.platform == 'google' ? (k.jetonOzeti ?? '') : null);
    } on MagazaHatasi catch (e) {
      isleniyor = false;
      _kullaniciIstedi = false;
      hata = e.mesaj;
      notifyListeners();
    } catch (_) {
      isleniyor = false;
      _kullaniciIstedi = false;
      hata = tx('Satın alma başlatılamadı. Tekrar dene.', "The purchase couldn't be started. Please try again.");
      notifyListeners();
    }
  }

  Future<void> geriYukle() async {
    hata = null;
    bilgi = null;
    isleniyor = true;
    _kullaniciIstedi = true;
    notifyListeners();
    try {
      await kaynak.geriYukle();
      // Geri yüklenecek bir şey yoksa mağaza hiçbir şey iletmez
      Timer(const Duration(seconds: 8), () {
        _kullaniciIstedi = false;
        if (isleniyor) {
          isleniyor = false;
          bilgi ??= tx('Bu mağaza hesabında geri yüklenecek abonelik bulunamadı.', 'No subscription to restore was found for this store account.');
          notifyListeners();
        }
      });
    } catch (_) {
      isleniyor = false;
      _kullaniciIstedi = false;
      hata = tx('Satın alımlar geri yüklenemedi. Tekrar dene.', "Purchases couldn't be restored. Please try again.");
      notifyListeners();
    }
  }

  Future<void> _isle(List<SatinAlma> liste) async {
    for (final s in liste) {
      switch (s.durum) {
        case SatinAlmaDurumu.bekliyor:
          isleniyor = true;
          bilgi = tx('Ödeme onayı bekleniyor…', 'Waiting for payment approval…');
        case SatinAlmaDurumu.iptal:
          isleniyor = false;
          _kullaniciIstedi = false;
          if (s.tamamlanmali) await kaynak.tamamla(s);
        case SatinAlmaDurumu.hata:
          isleniyor = false;
          _kullaniciIstedi = false;
          hata = tx('Satın alma tamamlanamadı.', "The purchase couldn't be completed.");
          if (s.tamamlanmali) await kaynak.tamamla(s);
        case SatinAlmaDurumu.tamam || SatinAlmaDurumu.geriYuklendi:
          // Açılış sorgusunda gelen, zaten onaylanmış eski abonelik: sunucuya her açılışta sorulmaz
          if (s.durum == SatinAlmaDurumu.geriYuklendi && !s.tamamlanmali && !_kullaniciIstedi) continue;
          await _dogrula(s);
      }
      notifyListeners();
    }
  }

  Future<void> _dogrula(SatinAlma s) async {
    final cid = cemberId();
    if (cid == null || s.ref == null) {
      // Tamamlanmaz: çember seçilince ya da bir sonraki açılışta yeniden doğrulanır
      isleniyor = false;
      _kullaniciIstedi = false;
      hata = tx('Satın alım doğrulanamadı: önce bir çember seç, sonra "Satın alımları geri yükle"ye dokun.',
          'The purchase couldn\'t be verified: choose a circle first, then tap "Restore purchases".');
      return;
    }
    isleniyor = true;
    notifyListeners();
    try {
      final r = await api.post('/subscriptions/verify', {
        'circle_id': cid,
        'platform': s.platform,
        if (s.platform == 'apple') 'transaction_id': s.ref else 'purchase_token': s.ref,
        'move': _kullaniciIstedi,
      });
      await kaynak.tamamla(s);
      final durum = (r['subscription'] as Map?)?['status'];
      final ad = paketAdi((r['subscription'] as Map?)?['tier'] as String? ?? 'pro');
      if (durum != 'active' && durum != 'grace') {
        // Sunucu doğruladı ama mağaza aboneliği etkin saymıyor (süresi dolmuş, iade edilmiş)
        bilgi = null;
        hata = tx('Bu aboneliğin süresi dolmuş ya da iade edilmiş; $ad açılmadı. Yeniden abone olabilirsin.',
            'This subscription has expired or was refunded, so $ad is not active. You can subscribe again.');
        await paketYenile();
        return;
      }
      hata = null;
      bilgi = s.durum == SatinAlmaDurumu.geriYuklendi
          ? tx('Aboneliğin geri yüklendi.', 'Your subscription has been restored.')
          : tx('$ad etkin. Çemberindeki herkes yararlanıyor.', '$ad is active. Everyone in your circle benefits.');
      await paketYenile();
    } on ApiException catch (e) {
      // Makbuz geçersiz ya da başka hesaba bağlı: mağazada tamamlanır, yoksa her açılışta yeniden gelir
      if (e.status == 400 || e.status == 409) await kaynak.tamamla(s);
      hata = e.message;
    } catch (_) {
      hata = tx('Satın alım doğrulanamadı. Bağlantını kontrol edip "Satın alımları geri yükle"ye dokun.',
          'The purchase couldn\'t be verified. Check your connection and tap "Restore purchases".');
    } finally {
      isleniyor = false;
      _kullaniciIstedi = false;
    }
  }

  @override
  void dispose() {
    _abone?.cancel();
    super.dispose();
  }
}
