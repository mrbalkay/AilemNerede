import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/dil.dart';
import '../services/kaza_algilama.dart';
import '../services/kaza_dedektoru.dart' show KazaAdayi;
import '../services/kaza_yonlendirme.dart';
import '../services/sms_yedek.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'kaza_algilama_ekrani.dart' show kazaUyariMetni;

/// Tam ekran "İyi misin?" sayfası (uygulama öndeyken). [KazaYonlendirme.ekran]'ı izler; durum
/// kapanınca kendini kapatır. Geri sayımda büyük sayaç ve iki düğme; gönderildikten sonra kişinin
/// kendisinin basacağı "112'yi ara", SMS yedeği ve "Aslında iyiyim". Uygulama 112'yi kendiliğinden aramaz.
class KazaEkrani extends StatefulWidget {
  const KazaEkrani({super.key, this.adresAcici});

  /// Arama/SMS adresini açan işlev (testler sahtesini verir)
  final Future<bool> Function(Uri adres)? adresAcici;

  @override
  State<KazaEkrani> createState() => _KazaEkraniState();
}

class _KazaEkraniState extends State<KazaEkrani> {
  KazaEkranDurumu? _durum;
  Timer? _sayac;
  Duration _kalan = Duration.zero;
  bool _kapandi = false;
  bool _gonderiliyor = false;
  List<SmsKisisi> _smsKisileri = const [];
  late final AppLifecycleListener _yasamDongusu;

  @override
  void initState() {
    super.initState();
    _durum = KazaYonlendirme.ekran.value;
    KazaYonlendirme.ekran.addListener(_degisti);
    // Arka plandan dönünce sayaç gerçek saatle yeniden eşitlenir
    _yasamDongusu = AppLifecycleListener(onResume: _sayaciKur);
    _sayaciKur();
    SmsKisileri.oku().then((k) {
      if (mounted) setState(() => _smsKisileri = k);
    });
  }

  @override
  void dispose() {
    KazaYonlendirme.ekran.removeListener(_degisti);
    _yasamDongusu.dispose();
    _sayac?.cancel();
    super.dispose();
  }

  void _degisti() {
    final d = KazaYonlendirme.ekran.value;
    if (d == null) {
      _kapat();
      return;
    }
    setState(() => _durum = d);
    _sayaciKur();
  }

  void _sayaciKur() {
    _sayac?.cancel();
    final bitis = _durum?.bitis;
    if (_durum?.asama != KazaAsama.geriSayim || bitis == null) return;
    setState(() => _kalan = bitis.difference(DateTime.now()));
    _sayac = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _kalan -= const Duration(seconds: 1));
    });
  }

  void _kapat() {
    if (_kapandi || !mounted) return;
    _kapandi = true;
    Navigator.of(context).pop();
  }

  int get _saniye {
    final ms = _kalan.inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  Future<bool> _ac(Uri adres) => (widget.adresAcici ?? adresAc)(adres);

  Future<void> _yanitla(KazaYaniti y) async {
    try {
      await KazaYonlendirme.yanitla(y);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _aslindaIyiyim(int kayitId) async {
    setState(() => _gonderiliyor = true);
    try {
      await context.read<AppState>().kazaYanlisAlarm(kayitId);
      await KazaYonlendirme.kapat();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _gonderiliyor = false);
    }
  }

  String _smsMetni(KazaAdayi? a) {
    final lat = a?.lat, lng = a?.lng;
    return smsMetni(
      iyi: false,
      not: tx('Kaza geçirmiş olabilirim.', 'I may have been in a crash.'),
      konum: lat == null || lng == null ? null : SmsKonumu(lat: lat, lng: lng, zaman: a!.darbeZamani),
    );
  }

  /// Geri sayımın süresi bu kadar önce doldu ama yeni durum gelmedi (algılamanın çalıştığı hizmet
  /// ya da motor kapandı): ekran takılı kalmasın, kapatılabilir. Bildirim kalır.
  static const _takilmaSiniri = Duration(seconds: 15);

  @override
  Widget build(BuildContext context) {
    final d = _durum;
    final takildi = d?.asama == KazaAsama.geriSayim && _kalan <= -_takilmaSiniri;
    final soruyor = (d?.asama == KazaAsama.geriSayim && !takildi) || d?.asama == KazaAsama.gonderiliyor;
    return PopScope(
      // Geri sayımda ve gönderirken seçim yapılmadan kapanmaz
      canPop: !soruyor,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop || _kapandi) return;
        _kapandi = true;
        // Yalnızca bu ekran kapanır; bildirim kalır, dokununca yeniden açılır
        KazaYonlendirme.ekran.value = null;
      },
      child: Scaffold(
        backgroundColor: d?.asama == KazaAsama.geriSayim ? Renk.sos : null,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: switch (d?.asama) {
              KazaAsama.geriSayim => _geriSayim(),
              KazaAsama.gonderiliyor => _sonuc(d!, gonderiliyor: true),
              KazaAsama.gonderildi || KazaAsama.gonderilemedi || KazaAsama.erisimYok => _sonuc(d!),
              _ => const SizedBox.shrink(),
            },
          ),
        ),
      ),
    );
  }

  Widget _geriSayim() {
    const beyaz = TextStyle(color: Colors.white);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Spacer(),
      const Icon(Icons.car_crash_rounded, color: Colors.white, size: 56),
      const SizedBox(height: 12),
      Text(tx('İyi misin?', 'Are you OK?'), textAlign: TextAlign.center, style: beyaz.copyWith(fontSize: 34, fontWeight: FontWeight.w900)),
      const SizedBox(height: 8),
      Text(tx('Kaza geçirmiş olabilirsin.', 'You may have been in a crash.'), textAlign: TextAlign.center, style: beyaz.copyWith(fontSize: 18)),
      const SizedBox(height: 24),
      Text('$_saniye', textAlign: TextAlign.center, style: beyaz.copyWith(fontSize: 96, fontWeight: FontWeight.w900, height: 1)),
      const SizedBox(height: 8),
      Text(
        tx('Yanıt vermezsen çemberine konumunla haber verilecek.', "If you don't respond, your circle will be alerted with your location."),
        textAlign: TextAlign.center,
        style: beyaz.copyWith(fontSize: 16),
      ),
      const Spacer(),
      SizedBox(
        height: 64,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Renk.deniz, textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          onPressed: () => _yanitla(KazaYaniti.iyiyim),
          icon: const Icon(Icons.check_circle_rounded),
          label: Text(tx('İyiyim', "I'm OK")),
        ),
      ),
      const SizedBox(height: 12),
      SizedBox(
        height: 64,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: Colors.white, width: 2),
            textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          onPressed: () => _yanitla(KazaYaniti.yardim),
          icon: const Icon(Icons.sos_rounded),
          label: Text(tx('Yardım çağır', 'Call for help')),
        ),
      ),
      const SizedBox(height: 16),
      Text(kazaUyariMetni, textAlign: TextAlign.center, style: beyaz.copyWith(fontSize: 13)),
    ]);
  }

  Widget _sonuc(KazaEkranDurumu d, {bool gonderiliyor = false}) {
    final gonderildi = d.asama == KazaAsama.gonderildi;
    final kayitId = d.kayitId;
    final baslik = gonderiliyor
        ? tx('Çemberine haber veriliyor…', 'Alerting your circle…')
        : gonderildi
            ? tx('Çemberine haber verildi', 'Your circle has been alerted')
            : tx('Çemberine haber verilemedi', 'Your circle could not be alerted');
    return ListView(children: [
      const SizedBox(height: 12),
      Icon(gonderildi ? Icons.mark_chat_read_rounded : Icons.car_crash_rounded, size: 48, color: gonderildi ? Renk.turkuaz : Renk.sos),
      const SizedBox(height: 12),
      Text(baslik, textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
      const SizedBox(height: 8),
      if (gonderiliyor)
        const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator()))
      else
        Text(
          switch (d.asama) {
            KazaAsama.gonderildi =>
              tx('Çemberlerindekiler konumunu görüyor. Acil durumdaysan 112\'yi ara.', 'Your circles can see your location. If this is an emergency, call 112.'),
            KazaAsama.erisimYok => tx(
                'Kaza algılama bu hesapta artık açık değil. Yakınlarına SMS gönder ya da 112\'yi ara.',
                'Crash detection is no longer on for this account. Send an SMS to your family or call 112.',
              ),
            _ => tx('İnternet yok olabilir. Yakınlarına SMS gönder ya da 112\'yi ara.', 'You may be offline. Send an SMS to your family or call 112.'),
          },
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, color: Renk.gri),
        ),
      const SizedBox(height: 20),
      SizedBox(
        height: 60,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Renk.sos, textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          onPressed: () => _ac(acilAramaAdresi),
          icon: const Icon(Icons.call_rounded),
          label: Text(tx("112'yi ara", 'Call 112')),
        ),
      ),
      if (!gonderiliyor) ...[
        const SizedBox(height: 20),
        Text(tx('SMS ile haber ver', 'Let them know by SMS'), style: const TextStyle(fontWeight: FontWeight.w800, color: Renk.deniz)),
        if (_smsKisileri.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              tx('SMS kişisi yok. Ben > Afet hazırlığı\'ndan ekleyebilirsin.', 'No SMS contacts. You can add them in Me > Emergency preparedness.'),
              style: const TextStyle(color: Renk.gri),
            ),
          )
        else
          for (final k in _smsKisileri)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.sms_rounded),
              title: Text(k.ad),
              subtitle: Text(k.telefon),
              onTap: () => _ac(smsAdresi(k.telefon, _smsMetni(d.aday))),
            ),
        const SizedBox(height: 16),
        if (gonderildi && kayitId != null)
          OutlinedButton.icon(
            onPressed: _gonderiliyor ? null : () => _aslindaIyiyim(kayitId),
            icon: const Icon(Icons.check_circle_outline_rounded),
            label: Text(tx('Aslında iyiyim', "I'm actually OK")),
          ),
        TextButton(onPressed: KazaYonlendirme.kapat, child: Text(tx('Kapat', 'Close'))),
      ],
    ]);
  }
}
