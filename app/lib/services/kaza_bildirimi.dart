import '../api/api.dart';
import '../l10n/dil.dart';
import 'kaza_algilama.dart';
import 'notifications.dart';

/// Kaza durumunu kişiye gösterir: acil kanalında (iOS'ta zamana duyarlı) tek bir bildirim, aşama
/// değiştikçe güncellenir; aynı durum [ekran]'a da gider (uygulama öndeyse tam ekran "İyi misin?").
class BildirimliKazaUyarici implements KazaUyarici {
  BildirimliKazaUyarici({required this.ekran});

  /// Tam ekranın beslendiği yer: iOS'ta doğrudan KazaYonlendirme, Android'de ön plan hizmetinden
  /// arayüze veri kanalı
  final void Function(KazaEkranDurumu d) ekran;

  @override
  Future<void> goster(KazaEkranDurumu d, {bool yalnizcaEkran = false}) async {
    ekran(d);
    if (yalnizcaEkran) return;
    switch (d.asama) {
      case KazaAsama.geriSayim:
        await LocalNotifications.kazaGoster(
          title: tx('İyi misin?', 'Are you OK?'),
          body: tx(
            'Kaza geçirmiş olabilirsin. 30 saniye içinde yanıt vermezsen çemberine haber verilecek.',
            "You may have been in a crash. If you don't respond within 30 seconds, your circle will be alerted.",
          ),
          bitis: d.bitis,
        );
      case KazaAsama.gonderiliyor:
        // Geri sayım ve eylemler kalkar: süre doldu, "İyiyim" artık bir şey yapmaz
        await LocalNotifications.kazaGoster(
          title: tx('Çemberine haber veriliyor…', 'Alerting your circle…'),
          body: tx("Acil durumdaysan 112'yi ara.", 'If this is an emergency, call 112.'),
        );
      case KazaAsama.gonderildi:
        await LocalNotifications.kazaGoster(
          title: tx('Çemberine haber verildi', 'Your circle has been alerted'),
          body: tx(
            "Acil durumdaysan 112'yi ara. İyiysen dokun ve \"Aslında iyiyim\" de.",
            'If this is an emergency, call 112. If you are fine, tap and choose "I\'m actually OK".',
          ),
        );
      case KazaAsama.gonderilemedi:
        await LocalNotifications.kazaGoster(
          title: tx('Çemberine haber verilemedi', 'Your circle could not be alerted'),
          body: tx("İnternet yok olabilir. Dokun: SMS gönder ya da 112'yi ara.", 'You may be offline. Tap to send an SMS or call 112.'),
        );
      case KazaAsama.erisimYok:
        await LocalNotifications.kazaGoster(
          title: tx('Çemberine haber verilemedi', 'Your circle could not be alerted'),
          body: tx(
            "Kaza algılama bu hesapta artık açık değil. Dokun: SMS gönder ya da 112'yi ara.",
            'Crash detection is no longer on for this account. Tap to send an SMS or call 112.',
          ),
        );
      case KazaAsama.kapandi:
        await LocalNotifications.iptal(LocalNotifications.kazaBildirimNo);
    }
  }
}

/// Konum paylaşımının çalıştığı yerde kurulan algılama: eklenti sensörü, sunucu (gönderim ve
/// uygunluk denetimi), bildirimler, cihazdaki ayar, kayıtlar ve motorlar arası devir
KazaAlgilama kazaAlgilamaKur({required void Function(KazaEkranDurumu d) ekran, Api? api}) {
  final a = api ?? Api();
  return KazaAlgilama(
    sensor: const KanalKazaSensoru(),
    etkinMi: KazaAyari.oku,
    etkinYaz: KazaAyari.yaz,
    sunucudaEtkinMi: () => kazaSunucudaEtkinMi(a),
    gonderici: ApiKazaGonderici(a),
    uyarici: BildirimliKazaUyarici(ekran: ekran),
    anlikKonum: anlikKazaKonumu,
    kaydet: KazaKayitlari.ekle,
    devirOku: KazaDevri.oku,
    devirYaz: KazaDevri.yaz,
  );
}
