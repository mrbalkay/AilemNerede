import 'package:material_ui/material_ui.dart';

import '../l10n/dil.dart';
import '../theme.dart';
import 'common.dart';

/// Açılışta sunucuya ulaşılamadı (ağ yok, zaman aşımı, sunucu hatası).
/// Oturum korunur; kullanıcı karşılama ekranına atılmaz, "Tekrar dene" ile yeniden denenir.
class BaglantiYokEkrani extends StatelessWidget {
  const BaglantiYokEkrani({super.key, required this.onTekrarDene, required this.onCikis, this.mesaj});

  final Future<void> Function() onTekrarDene;

  /// Sunucuya hiç ulaşılamayan kullanıcı uygulamada mahsur kalmasın
  final Future<void> Function() onCikis;

  /// Sunucu ağ dışı bir hata döndürdüyse (ör. bakım) onun mesajı; null ise genel bağlantı metni
  final String? mesaj;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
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
                mesaj ??
                    tx('Sunucuya ulaşılamadı. İnternet bağlantını kontrol edip tekrar dene.',
                        "Couldn't reach the server. Check your internet connection and try again."),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Renk.gri, height: 1.4),
              ),
              const SizedBox(height: 24),
              BusyButton(label: tx('Tekrar dene', 'Try again'), onPressed: onTekrarDene),
              const SizedBox(height: 8),
              TextButton(onPressed: onCikis, child: Text(tx('Çıkış yap', 'Log out'))),
            ]),
          ),
        ),
      ),
    );
  }
}
