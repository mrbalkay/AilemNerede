import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/dil.dart';
import '../screens/deprem_dudugu_ekrani.dart';
import '../services/yasam_dongusu.dart';
import '../theme.dart';
import 'afet.dart';
import 'common.dart';

/// Açılışta sunucuya ulaşılamadı (ağ yok, zaman aşımı, sunucu hatası).
/// Oturum korunur; kullanıcı karşılama ekranına atılmaz, "Tekrar dene" ile yeniden denenir.
/// Ekran açıkken kendiliğinden de yeniden dener: [otomatikAralik] arayla ve uygulama öne her geldiğinde.
class BaglantiYokEkrani extends StatefulWidget {
  const BaglantiYokEkrani({
    super.key,
    required this.onTekrarDene,
    required this.onCikis,
    this.mesaj,
    this.otomatikAralik = const Duration(seconds: 20),
  });

  final Future<void> Function() onTekrarDene;

  /// Sunucuya hiç ulaşılamayan kullanıcı uygulamada mahsur kalmasın
  final Future<void> Function() onCikis;

  /// Sunucu ağ dışı bir hata döndürdüyse (ör. bakım) onun mesajı; null ise genel bağlantı metni
  final String? mesaj;

  /// Kendiliğinden yeniden deneme aralığı
  final Duration otomatikAralik;

  @override
  State<BaglantiYokEkrani> createState() => _BaglantiYokEkraniState();
}

class _BaglantiYokEkraniState extends State<BaglantiYokEkrani> {
  Timer? _zamanlayici;
  late final AppLifecycleListener _yasamDongusu;
  bool _deneniyor = false;

  @override
  void initState() {
    super.initState();
    _zamanlayici = Timer.periodic(widget.otomatikAralik, (_) {
      // Arka planda boşuna istek atılmaz; öne gelince zaten denenir
      if (YasamDongusu.onPlanda) _dene();
    });
    _yasamDongusu = AppLifecycleListener(onResume: _dene);
  }

  @override
  void dispose() {
    _zamanlayici?.cancel();
    _yasamDongusu.dispose();
    super.dispose();
  }

  /// Sessiz deneme: hata gösterilmez, ekran yerinde kalır (başarılı olursa durum değişir)
  Future<void> _dene() async {
    if (_deneniyor) return;
    _deneniyor = true;
    try {
      await widget.onTekrarDene();
    } catch (e) {
      debugPrint('Otomatik yeniden deneme başarısız: $e');
    } finally {
      _deneniyor = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          // Küçük ekranda ve büyük yazıda kaydırılabilir
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.wifi_off_rounded, size: 56, color: Renk.gri),
              const SizedBox(height: 16),
              Text(
                tx('Bağlantı yok', 'No connection'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Renk.deniz),
              ),
              const SizedBox(height: 8),
              Text(
                widget.mesaj ??
                    tx('Sunucuya ulaşılamadı. İnternet bağlantını kontrol edip tekrar dene.',
                        "Couldn't reach the server. Check your internet connection and try again."),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Renk.gri, height: 1.4),
              ),
              const SizedBox(height: 24),
              BusyButton(label: tx('Tekrar dene', 'Try again'), onPressed: widget.onTekrarDene),
              const SizedBox(height: 12),
              // İnternet yokken de çalışır (deprem sonrası şebeke çökmüş olabilir)
              OutlinedButton.icon(
                key: const ValueKey('baglanti-duduk'),
                style: OutlinedButton.styleFrom(foregroundColor: AfetRenk.bant, side: const BorderSide(color: AfetRenk.bant, width: 1.5)),
                onPressed: () => depremDuduguAc(context),
                icon: const Icon(Icons.campaign_rounded),
                label: Text(tx('Deprem düdüğü', 'Earthquake whistle')),
              ),
              const SizedBox(height: 8),
              TextButton(onPressed: widget.onCikis, child: Text(tx('Çıkış yap', 'Log out'))),
            ]),
          ),
        ),
      ),
    );
  }
}
