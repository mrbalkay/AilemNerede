import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

import '../l10n/dil.dart';
import '../services/deprem_dudugu.dart';
import '../theme.dart';
import '../widgets/afet.dart';
import '../widgets/kisi_ekle_butonu.dart';

/// Deprem düdüğünü açar (tam ekran). İnternet gerekmez.
Future<void> depremDuduguAc(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const DepremDuduguEkrani()),
);

/// Haritanın sağ sütunundaki "Düdük" düğmesi (SOS'un üstünde)
class DepremDuduguButonu extends StatelessWidget {
  const DepremDuduguButonu({super.key});

  @override
  Widget build(BuildContext context) => EtiketliYuvarlakDugme(
    etiket: tx('Düdük', 'Whistle'),
    anlam: tx('Deprem düdüğü', 'Earthquake whistle'),
    simge: Icons.campaign_rounded,
    renkler: const [Color(0xFFF0A04B), AfetRenk.bant],
    golge: const Color(0x55D9692B),
    onTap: () => depremDuduguAc(context),
  );
}

/// Deprem düdüğü ekranı: açılınca düdük çalar, ekran düdük deseninde (SOS) yanıp söner ve
/// telefon titreşir. Kapanınca (Durdur ya da geri) susar. Ses bildirim sistemiyle çalar
/// ([DepremDudugu]); çalamazsa nedeni ve çözümü yazılır, ışık ve titreşim yine çalışır.
class DepremDuduguEkrani extends StatefulWidget {
  const DepremDuduguEkrani({super.key, this.baslat = DepremDudugu.baslat, this.durdur = DepremDudugu.durdur, this.platform});

  final Future<DudukSonuc> Function() baslat;
  final Future<void> Function() durdur;

  /// Uyarı metni için platform (testte); yoksa [defaultTargetPlatform]
  final TargetPlatform? platform;

  @override
  State<DepremDuduguEkrani> createState() => _DepremDuduguEkraniState();
}

class _DepremDuduguEkraniState extends State<DepremDuduguEkrani> {
  /// Desen zamanı (ms): zamanlayıcı tıkları sayılır
  int _gecen = 0;
  static const _tikSuresi = 50;
  Timer? _zamanlayici;
  DudukSonuc? _sonuc;
  bool _otomatikOtu = false;

  /// Işık düdük deseninde yanıp söner; kapalıysa sabit beyaz (el feneri gibi)
  bool _yanipSonsun = true;
  bool _otuyor = false;

  @override
  void initState() {
    super.initState();
    _zamanlayici = Timer.periodic(const Duration(milliseconds: _tikSuresi), (_) => _tik());
    widget.baslat().then((s) {
      if (mounted) setState(() => _sonuc = s);
    });
  }

  void _tik() {
    _gecen += _tikSuresi;
    final simdi = DepremDudugu.caliyorMu(_gecen / 1000);
    if (simdi == _otuyor) return;
    // Her ötüşün başında titreşim (ses çalmasa da yer belli olsun)
    if (simdi) unawaited(DepremDudugu.titret());
    setState(() => _otuyor = simdi);
  }

  @override
  void dispose() {
    _zamanlayici?.cancel();
    if (!_otomatikOtu) unawaited(widget.durdur());
    super.dispose();
  }

  Future<void> _durdur() async {
    _otomatikOtu = true;
    _zamanlayici?.cancel();
    await widget.durdur();
    if (mounted) Navigator.of(context).maybePop();
  }

  bool get _ios => (widget.platform ?? defaultTargetPlatform) == TargetPlatform.iOS;

  /// Sesin durumu: (uyarı mı, metin, ayarlara yönlendirilsin mi)
  (bool, String, bool) get _sesDurumu => switch (_sonuc) {
    null => (false, tx('Düdük hazırlanıyor…', 'Getting the whistle ready…'), false),
    DudukSonuc.calindi when _ios => (
      true,
      tx(
        'Telefonun sessiz modu açıksa ya da zil sesi kısıksa düdük duyulmaz. Sessiz modu kapat, zil sesini sonuna kadar aç.',
        "If your phone is on silent or the ringer volume is low, the whistle won't be heard. Turn off silent mode and turn the ringer all the way up.",
      ),
      false,
    ),
    DudukSonuc.calindi => (
      false,
      tx(
        'Düdük alarm ses düzeyinde çalıyor. Duyulmuyorsa alarm sesini sonuna kadar aç.',
        "The whistle plays at alarm volume. If you can't hear it, turn the alarm volume all the way up.",
      ),
      false,
    ),
    DudukSonuc.izinYok => (
      true,
      tx(
        'Bildirim izni kapalı olduğu için ses çalamıyor. Ayarlardan bildirimlere izin ver. Işık ve titreşim çalışıyor.',
        "Notifications are off, so no sound can play. Allow notifications in Settings. The light and vibration are working.",
      ),
      true,
    ),
    DudukSonuc.kanalKapali => (
      true,
      tx(
        'Deprem düdüğü bildirimleri telefonun ayarlarında kapalı. Açınca ses çalar. Işık ve titreşim çalışıyor.',
        'Earthquake whistle notifications are turned off in your phone settings. Turn them on to hear it. The light and vibration are working.',
      ),
      true,
    ),
    DudukSonuc.desteklenmiyor || DudukSonuc.hata => (
      true,
      tx('Ses çalınamadı. Işık ve titreşim çalışıyor.', "The sound couldn't play. The light and vibration are working."),
      false,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final parlak = !_yanipSonsun || _otuyor;
    final (uyari, sesMetni, ayarlar) = _sesDurumu;
    return Scaffold(
      backgroundColor: parlak ? Colors.white : Renk.sos,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              // Material: içindeki anahtarın dokunma dalgası görünsün
              child: Material(
                color: const Color(0xF212201F),
                borderRadius: BorderRadius.circular(24),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                    Row(children: [
                      const Icon(Icons.campaign_rounded, color: Color(0xFFF0A04B), size: 36),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            tx('Deprem düdüğü', 'Earthquake whistle'),
                            style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900),
                          ),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    Text(
                      tx('Düdük çalıyor: üç kısa, üç uzun, üç kısa (SOS).', 'The whistle is sounding: three short, three long, three short (SOS).'),
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600, height: 1.35),
                    ),
                    const SizedBox(height: 14),
                    _SesKutusu(uyari: uyari, metin: sesMetni, ayarlar: ayarlar),
                    const SizedBox(height: 14),
                    Text(
                      tx(
                        'Telefonu kilitlesen de düdük birkaç dakika çalmaya devam eder. Enkaz altındaysan: sakin kal, ağzını ve burnunu koru. Bağırmak yerine düdüğü ve ışığı kullan, gücünü korur.',
                        'The whistle keeps sounding for a few minutes even if you lock the phone. If you are trapped: stay calm and cover your mouth and nose. Use the whistle and light instead of shouting to save your strength.',
                      ),
                      style: const TextStyle(color: Color(0xFFD6E2E0), fontSize: 14.5, height: 1.4),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _yanipSonsun,
                      onChanged: (v) => setState(() => _yanipSonsun = v),
                      activeThumbColor: const Color(0xFFF0A04B),
                      title: Text(tx('Ekran yanıp sönsün', 'Flash the screen'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      subtitle: Text(
                        tx('Kapalıyken ekran sabit beyaz yanar (fener gibi).', 'When off, the screen stays white (like a flashlight).'),
                        style: const TextStyle(color: Color(0xFFB8C7C4)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const ValueKey('duduk-durdur'),
                      style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Renk.murekkep, minimumSize: const Size.fromHeight(60)),
                      onPressed: _durdur,
                      icon: const Icon(Icons.stop_circle_outlined, size: 28),
                      label: Text(tx('Durdur', 'Stop'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SesKutusu extends StatelessWidget {
  const _SesKutusu({required this.uyari, required this.metin, required this.ayarlar});

  final bool uyari;
  final String metin;
  final bool ayarlar;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: uyari ? const Color(0x33F6C445) : const Color(0x2217A398),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: uyari ? Renk.simit : Renk.turkuaz),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(uyari ? Icons.warning_amber_rounded : Icons.info_outline_rounded, color: uyari ? Renk.simit : Renk.turkuazAcik),
        const SizedBox(width: 10),
        Expanded(child: Text(metin, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600, height: 1.35))),
      ]),
      if (ayarlar) ...[
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Renk.simit),
            onPressed: () => openAppSettings(),
            icon: const Icon(Icons.settings_rounded),
            label: Text(tx('Ayarları aç', 'Open settings')),
          ),
        ),
      ],
    ]),
  );
}
