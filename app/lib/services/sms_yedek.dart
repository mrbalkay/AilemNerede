import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/dil.dart';

/// İnternetsiz yedek: afet ekranındaki yanıt sunucuya gidemezse kişi durumunu önceden seçtiği
/// kişilere SMS ile bildirir. SMS'i uygulama göndermez: telefonun mesaj uygulaması hazır metinle
/// açılır, kişi "Gönder"e kendisi basar (SEND_SMS izni yok). SMS kişileri yalnızca bu cihazda
/// saklanır, sunucuya gitmez.

/// SMS gönderilecek kişi (ad + telefon)
class SmsKisisi {
  const SmsKisisi({required this.ad, required this.telefon});

  final String ad;
  final String telefon;

  /// En fazla kişi sayısı
  static const enFazla = 5;

  Map<String, dynamic> toJson() => {'ad': ad, 'telefon': telefon};

  static SmsKisisi? fromJson(Object? j) {
    if (j is! Map) return null;
    final ad = j['ad'], tel = j['telefon'];
    if (ad is! String || tel is! String || telefonTemizle(tel).isEmpty) return null;
    return SmsKisisi(ad: ad, telefon: tel);
  }

  @override
  bool operator ==(Object other) => other is SmsKisisi && other.ad == ad && other.telefon == telefon;

  @override
  int get hashCode => Object.hash(ad, telefon);
}

/// Telefon numarasından boşluk, tire, parantez atılır; baştaki + korunur
String telefonTemizle(String t) {
  final s = t.trim();
  final arti = s.startsWith('+');
  final rakam = s.replaceAll(RegExp(r'[^0-9]'), '');
  return rakam.isEmpty ? '' : '${arti ? '+' : ''}$rakam';
}

/// Telefon numarası makul mü (en az 7 rakam, en çok 15)
bool telefonGecerli(String t) {
  final r = telefonTemizle(t).replaceAll('+', '');
  return r.length >= 7 && r.length <= 15;
}

/// SMS'te kullanılacak konum (GPS'ten; internet gerekmez)
class SmsKonumu {
  const SmsKonumu({required this.lat, required this.lng, this.dogruluk, required this.zaman});

  final double lat;
  final double lng;
  final double? dogruluk;
  final DateTime zaman;
}

/// SMS metni: "Ailem Nerede: İyiyim." / "Ailem Nerede: Yardım lazım." + not + konum bağlantısı
/// (doğruluk ve saatle) + varsa buluşma noktası. Saf işlev: test edilir.
String smsMetni({required bool iyi, String? not, SmsKonumu? konum, String? bulusma}) {
  final satirlar = <String>[
    iyi ? tx('Ailem Nerede: İyiyim.', 'Ailem Nerede: I\'m safe.') : tx('Ailem Nerede: Yardım lazım.', 'Ailem Nerede: I need help.'),
  ];
  final n = not?.trim();
  if (n != null && n.isNotEmpty) satirlar.add(n);
  if (konum != null) {
    final adres = 'https://maps.google.com/?q=${konum.lat.toStringAsFixed(5)},${konum.lng.toStringAsFixed(5)}';
    final ek = [
      if (konum.dogruluk != null) '±${konum.dogruluk!.round()} m',
      _saat(konum.zaman),
    ].join(', ');
    satirlar.add(tx('Konumum: $adres ($ek)', 'My location: $adres ($ek)'));
  }
  final b = bulusma?.trim();
  if (b != null && b.isNotEmpty) satirlar.add(tx('Buluşma: $b', 'Meeting point: $b'));
  return satirlar.join('\n');
}

String _saat(DateTime t) {
  final y = t.toLocal();
  return '${y.hour.toString().padLeft(2, '0')}:${y.minute.toString().padLeft(2, '0')}';
}

/// Mesaj uygulamasını açan adres. iOS gövdeyi "&body=", Android "?body=" ile alır.
Uri smsAdresi(String telefon, String metin, {TargetPlatform? platform}) {
  final p = platform ?? defaultTargetPlatform;
  final ayrac = p == TargetPlatform.iOS || p == TargetPlatform.macOS ? '&' : '?';
  return Uri.parse('sms:${telefonTemizle(telefon)}${ayrac}body=${Uri.encodeComponent(metin)}');
}

/// 112 arama adresi
final acilAramaAdresi = Uri.parse('tel:112');

/// Kişiyi arama adresi (sade görünümdeki hızlı arama)
Uri aramaAdresi(String telefon) => Uri.parse('tel:${telefonTemizle(telefon)}');

/// Arama ya da SMS adresini telefonun uygulamasıyla açar; açılamazsa false
Future<bool> adresAc(Uri adres) async {
  try {
    return await launchUrl(adres, mode: LaunchMode.externalApplication);
  } catch (e) {
    debugPrint('Adres açılamadı ($adres): $e');
    return false;
  }
}

/// Mesaj uygulamasını açar; açılamazsa false
Future<bool> smsAc(String telefon, String metin) => adresAc(smsAdresi(telefon, metin));

/// 112'yi arar (telefonun arama ekranı açılır)
Future<bool> acilAra() => adresAc(acilAramaAdresi);

/// Yanıt ve SMS için konumun en uzun beklenmesi. GPS bu sürede gelmezse son bilinen konum kullanılır.
const konumBeklemesi = Duration(seconds: 10);

/// GPS'in kendi beklemesi: [konumBeklemesi]'nden kısa olmalı ki GPS'ten sonra son bilinen konuma
/// düşmeye zaman kalsın (binada ya da depremden hemen sonra GPS yavaş olabilir)
const gpsBeklemesi = Duration(seconds: 8);

/// SMS konumunu bulan işlev (testler sahtesini verir)
@visibleForTesting
Future<SmsKonumu?> Function() smsKonumuBulucu = gpsKonumu;

/// Son bilinen konumu bulan işlev (testler sahtesini verir)
@visibleForTesting
Future<SmsKonumu?> Function() sonBilinenKonumBulucu = sonBilinenKonum;

/// SMS ve yanıt için konum: önce GPS (internet gerekmez), alınamazsa ya da [sure] içinde gelmezse
/// son bilinen konum. İzin yoksa null.
Future<SmsKonumu?> smsKonumu({Duration sure = konumBeklemesi}) async {
  try {
    final k = await smsKonumuBulucu().timeout(sure);
    if (k != null) return k;
  } catch (e) {
    debugPrint('Konum zamanında alınamadı: $e');
  }
  return sonBilinenKonumBulucu();
}

@visibleForTesting
Future<SmsKonumu?> gpsKonumu() async {
  if (kIsWeb) return null;
  try {
    final izin = await Geolocator.checkPermission();
    if (izin == LocationPermission.denied || izin == LocationPermission.deniedForever) return null;
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: gpsBeklemesi),
    );
    return SmsKonumu(lat: p.latitude, lng: p.longitude, dogruluk: p.accuracy, zaman: p.timestamp);
  } catch (e) {
    debugPrint('SMS için konum alınamadı: $e');
    return sonBilinenKonum();
  }
}

/// Telefonun son bilinen konumu (GPS beklenmez); izin ya da kayıt yoksa null
@visibleForTesting
Future<SmsKonumu?> sonBilinenKonum() async {
  if (kIsWeb) return null;
  try {
    final izin = await Geolocator.checkPermission();
    if (izin == LocationPermission.denied || izin == LocationPermission.deniedForever) return null;
    final p = await Geolocator.getLastKnownPosition();
    if (p != null) return SmsKonumu(lat: p.latitude, lng: p.longitude, dogruluk: p.accuracy, zaman: p.timestamp);
  } catch (e) {
    debugPrint('Son bilinen konum alınamadı: $e');
  }
  return null;
}

/// SMS kişileri: yalnızca bu cihazda (SharedPreferences)
class SmsKisileri {
  static const _anahtar = 'an_sms_kisileri';

  /// Liste kaydedilince artar: aynı listeyi gösteren ekranlar (sade ekran, afet ekranı altında
  /// kalırken afet hazırlığında değiştirilince) yeniden okur
  static final degisti = ValueNotifier<int>(0);

  static Future<List<SmsKisisi>> oku() async {
    try {
      final ham = await SharedPreferencesAsync().getString(_anahtar);
      if (ham == null) return const [];
      final liste = jsonDecode(ham);
      if (liste is! List) return const [];
      return liste.map(SmsKisisi.fromJson).whereType<SmsKisisi>().take(SmsKisisi.enFazla).toList();
    } catch (e) {
      debugPrint('SMS kişileri okunamadı: $e');
      return const [];
    }
  }

  static Future<void> kaydet(List<SmsKisisi> kisiler) async {
    await SharedPreferencesAsync().setString(_anahtar, jsonEncode(kisiler.take(SmsKisisi.enFazla).map((k) => k.toJson()).toList()));
    degisti.value++;
  }
}
