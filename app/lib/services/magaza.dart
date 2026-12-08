// Uygulama içi abonelik (Pro). Fiyatlar mağazadan okunur; satın alma sunucuda mağazaya sorularak
// doğrulanmadan Pro açılmaz. Mağaza eklentisi MagazaKaynagi arkasında: testler sahte kaynak kullanır.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../api/api.dart';
import '../l10n/dil.dart';

class MagazaUrunu {
  final String id;
  final String fiyat; // mağazanın yerelleştirdiği metin (₺49,99 gibi)
  final bool yillik;

  const MagazaUrunu({required this.id, required this.fiyat, required this.yillik});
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
  Future<List<MagazaUrunu>> urunler(Set<String> kimlikler);
  Stream<List<SatinAlma>> get satinAlmalar;
  Future<void> satinAl(String urunId);
  Future<void> geriYukle();
  Future<void> tamamla(SatinAlma s);

  /// Açılışta onaylanmamış satın alımları yeniden iletir. iOS bunu kendisi yapar;
  /// Google Play yapmaz ve 3 gün içinde onaylanmayan satın alımı iade eder.
  Future<void> bekleyenleriSor();
}

class IapMagaza implements MagazaKaynagi {
  final Map<String, ProductDetails> _urunler = {};

  bool get _destekli => !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android);

  @override
  Future<bool> hazirMi() async => _destekli && await InAppPurchase.instance.isAvailable();

  @override
  Future<List<MagazaUrunu>> urunler(Set<String> kimlikler) async {
    if (!_destekli) return const [];
    final r = await InAppPurchase.instance.queryProductDetails(kimlikler);
    for (final p in r.productDetails) {
      _urunler[p.id] = p;
    }
    return r.productDetails
        .map((p) => MagazaUrunu(id: p.id, fiyat: p.price, yillik: p.id.contains('yillik') || p.id.contains('year')))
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
  Future<void> satinAl(String urunId) async {
    final p = _urunler[urunId];
    if (p == null) throw StateError('ürün yüklenmedi: $urunId');
    await InAppPurchase.instance.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: p));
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
  PaketSatinAlma({required this.kaynak, required this.api, required this.cemberId, required this.paketYenile});

  final MagazaKaynagi kaynak;
  final Api api;

  /// Satın alma ve geri yüklemenin bağlanacağı çember (seçili çember)
  int? Function() cemberId;
  final Future<void> Function() paketYenile;

  StreamSubscription<List<SatinAlma>>? _abone;
  bool hazir = false;
  bool yukleniyor = false;
  bool isleniyor = false;
  List<MagazaUrunu> urunler = const [];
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

  Future<void> urunleriYukle(List<String> kimlikler) async {
    if (kimlikler.isEmpty) return;
    yukleniyor = true;
    notifyListeners();
    try {
      hazir = await kaynak.hazirMi();
      if (hazir) {
        final l = await kaynak.urunler(kimlikler.toSet());
        // Aylık önce
        urunler = [...l]..sort((a, b) => (a.yillik ? 1 : 0) - (b.yillik ? 1 : 0));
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
    try {
      await kaynak.satinAl(urunId);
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
      if (durum != 'active' && durum != 'grace') {
        // Sunucu doğruladı ama mağaza aboneliği etkin saymıyor (süresi dolmuş, iade edilmiş)
        bilgi = null;
        hata = tx('Bu aboneliğin süresi dolmuş ya da iade edilmiş; Pro açılmadı. Yeniden abone olabilirsin.',
            'This subscription has expired or was refunded, so Pro is not active. You can subscribe again.');
        await paketYenile();
        return;
      }
      hata = null;
      bilgi = s.durum == SatinAlmaDurumu.geriYuklendi
          ? tx('Aboneliğin geri yüklendi.', 'Your subscription has been restored.')
          : tx('Pro etkin. Çemberindeki herkes yararlanıyor.', 'Pro is active. Everyone in your circle benefits.');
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
