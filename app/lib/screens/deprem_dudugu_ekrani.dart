import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

import '../l10n/dil.dart';
import '../services/deprem_dudugu.dart';
import '../theme.dart';
import '../widgets/kisi_ekle_butonu.dart';

/// Düdük renkleri. [koyu] beyaz üstünde yazı olarak da okunur (AA, 4,5:1 üstü).
abstract final class DudukRenk {
  static const koyu = Color(0xFFA9500F);
}

/// Deprem düdüğünü açar (tam ekran). İnternet gerekmez.
Future<void> depremDuduguAc(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => DepremDuduguEkrani()),
);

/// Haritanın sağ sütunundaki "Düdük" düğmesi (SOS'un üstünde)
class DepremDuduguButonu extends StatelessWidget {
  const DepremDuduguButonu({super.key});

  @override
  Widget build(BuildContext context) => EtiketliYuvarlakDugme(
    etiket: tx('Düdük', 'Whistle'),
    anlam: tx('Deprem düdüğü', 'Earthquake whistle'),
    simge: Icons.campaign_rounded,
    renkler: const [Color(0xFFF0A04B), DudukRenk.koyu],
    golge: const Color(0x55D9692B),
    onTap: () => depremDuduguAc(context),
  );
}

/// Deprem düdüğü ekranı: açılınca düdük çalar, ekran düdük deseninde (SOS) yanıp söner ve
/// telefon titreşir. Kapanınca (Durdur ya da geri) susar. Ses bildirim sistemiyle çalar
/// ([DepremDudugu]); çalamazsa nedeni ve çözümü yazılır, ışık ve titreşim yine çalışır.
class DepremDuduguEkrani extends StatefulWidget {
  DepremDuduguEkrani({
    super.key,
    this.baslat = DepremDudugu.baslat,
    this.durdur = DepremDudugu.durdur,
    this.tazele = DepremDudugu.tazele,
    this.ekran = DepremDudugu.ekran,
    ValueListenable<bool>? caliyor,
    ValueListenable<bool>? kulaklikta,
    this.platform,
  }) : caliyor = caliyor ?? DepremDudugu.caliyor,
       kulaklikta = kulaklikta ?? DepremDudugu.kulaklikta;

  final Future<DudukSonuc> Function() baslat;
  final Future<void> Function() durdur;

  /// Ekran açıkken saniyede bir: sesin sürmesini sağlar ([DepremDudugu.tazele]). Sesin durumu
  /// değiştiyse (yerel düdük sustu, bildirim yoluna geçildi) yeni sonucu döndürür.
  final Future<DudukSonuc?> Function() tazele;

  /// Ekran açıkken kararmasın ve en parlak olsun (true), kapanınca eski hâli (false)
  final Future<void> Function(bool acik) ekran;

  /// Düdük başka yerden susturulursa (bildirime dokunma) ekran kapanır
  final ValueListenable<bool> caliyor;

  /// Ses kulaklık ya da bağlı hoparlörden çıkıyor: uyarı gösterilir
  final ValueListenable<bool> kulaklikta;

  /// Uyarı metni için platform (testte); yoksa [defaultTargetPlatform]
  final TargetPlatform? platform;

  @override
  State<DepremDuduguEkrani> createState() => _DepremDuduguEkraniState();
}

class _DepremDuduguEkraniState extends State<DepremDuduguEkrani> {
  /// Desen zamanı (ms): zamanlayıcı tıkları sayılır
  int _gecen = 0;
  static const _tikSuresi = 50;

  /// [DepremDuduguEkrani.tazele] kaç tıkta bir çağrılır (1 saniye)
  static const _tazelemeTiki = 20;
  Timer? _zamanlayici;
  DudukSonuc? _sonuc;

  /// Ekran kapanıyor (Durdur'a basıldı ya da düdük başka yerden susturuldu): bir kez kapanır
  bool _kapaniyor = false;

  /// Işık düdük deseninde yanıp söner; kapalıysa sabit beyaz (el feneri gibi)
  bool _yanipSonsun = true;
  bool _otuyor = false;
  late bool _sonCaliyor = widget.caliyor.value;

  @override
  void initState() {
    super.initState();
    widget.caliyor.addListener(_caliyorDegisti);
    unawaited(widget.ekran(true));
    _zamanlayici = Timer.periodic(const Duration(milliseconds: _tikSuresi), (_) => _tik());
    widget.baslat().then((s) {
      if (mounted) setState(() => _sonuc = s);
    });
  }

  /// Düdük bildirimine dokunularak susturuldu: ekran da kapanır
  void _caliyorDegisti() {
    final simdi = widget.caliyor.value;
    final sustu = _sonCaliyor && !simdi;
    _sonCaliyor = simdi;
    if (!sustu || _kapaniyor || !mounted) return;
    _kapaniyor = true;
    _zamanlayici?.cancel();
    _kendiniKapat();
  }

  /// Yalnızca bu ekranın rotası kapanır: üstünde başka bir ekran açık olsa da (ör. afet ekranı)
  /// o kapanmaz. Rota zaten kapanıyorsa bir şey yapmaz.
  void _kendiniKapat() {
    final rota = ModalRoute.of(context);
    if (rota == null || !rota.isActive) return;
    final nav = Navigator.of(context);
    if (rota.isCurrent) {
      nav.pop();
    } else {
      nav.removeRoute(rota);
    }
  }

  void _tik() {
    _gecen += _tikSuresi;
    if (_gecen % (_tikSuresi * _tazelemeTiki) == 0) {
      unawaited(
        widget.tazele().then((s) {
          if (s != null && mounted && !_kapaniyor) setState(() => _sonuc = s);
        }),
      );
    }
    final simdi = DepremDudugu.caliyorMu(_gecen / 1000);
    if (simdi == _otuyor) return;
    // Her ötüşün başında titreşim (ses çalmasa da yer belli olsun)
    if (simdi) unawaited(DepremDudugu.titret());
    setState(() => _otuyor = simdi);
  }

  @override
  void dispose() {
    widget.caliyor.removeListener(_caliyorDegisti);
    _zamanlayici?.cancel();
    unawaited(widget.ekran(false));
    // Geri ile kapandıysa da susar ([_durdur] zaten susturduysa yeniden değil)
    if (!_kapaniyor) unawaited(widget.durdur());
    super.dispose();
  }

  Future<void> _durdur() async {
    if (_kapaniyor) return;
    _kapaniyor = true;
    _zamanlayici?.cancel();
    await widget.durdur();
    if (mounted) _kendiniKapat();
  }

  bool get _ios => (widget.platform ?? defaultTargetPlatform) == TargetPlatform.iOS;

  /// Ses çalıyor mu: başlık ve kilit bilgisi buna göre yazılır (sonuç gelene kadar başlatılıyor)
  bool get _sesVar => _sonuc == DudukSonuc.calindi || _sonuc == DudukSonuc.yuksekSes;

  String get _baslikMetni => switch (_sonuc) {
    null => tx('Düdük başlatılıyor…', 'Starting the whistle…'),
    DudukSonuc.calindi || DudukSonuc.yuksekSes =>
      tx('Düdük çalıyor: üç kısa, üç uzun, üç kısa (SOS).', 'The whistle is sounding: three short, three long, three short (SOS).'),
    _ => tx('Ekran SOS deseninde yanıp sönerek yerini belli ediyor.', 'The screen flashes in an SOS pattern to show where you are.'),
  };

  static String get _isikEkranAcikken => tx('Işık yalnızca ekran açıkken yanar.', 'The light only works while the screen is on.');

  /// Sesin durumu: (uyarı mı, metin, ayarlara yönlendirilsin mi)
  (bool, String, bool) get _sesDurumu => switch (_sonuc) {
    null => (false, tx('Düdük hazırlanıyor…', 'Getting the whistle ready…'), false),
    DudukSonuc.yuksekSes when _ios => (
      false,
      tx(
        'Düdük sessiz modda da duyulur. Daha yüksek ses için telefonun yanındaki ses tuşuyla sesi sonuna kadar aç.',
        'The whistle can be heard even in silent mode. For more volume, turn the volume all the way up with the side buttons.',
      ),
      false,
    ),
    DudukSonuc.yuksekSes => (
      false,
      tx(
        'Düdük, alarm ses düzeyi en yükseğe çıkarılarak çalıyor; sessiz modda da duyulur. Durdurunca ses düzeyi eski hâline döner.',
        'The whistle plays with the alarm volume turned all the way up, even in silent mode. The volume goes back when you stop it.',
      ),
      false,
    ),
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
        'Bildirim izni kapalı olduğu için ses çalamıyor. Ayarlardan bildirimlere izin ver. $_isikEkranAcikken',
        "Notifications are off, so no sound can play. Allow notifications in Settings. $_isikEkranAcikken",
      ),
      true,
    ),
    DudukSonuc.kanalKapali => (
      true,
      tx(
        'Deprem düdüğü bildirimleri telefonun ayarlarında kapalı ya da sessizde. Sesli olarak açınca düdük duyulur. $_isikEkranAcikken',
        'Earthquake whistle notifications are off or silenced in your phone settings. Turn them on with sound to hear it. $_isikEkranAcikken',
      ),
      true,
    ),
    DudukSonuc.sesKapali => (
      true,
      tx(
        "Bu uygulamanın bildirim sesleri kapalı, düdük duyulmaz. Ayarlar'da Bildirimler bölümünden Sesler'i aç. $_isikEkranAcikken",
        "Notification sounds are off for this app, so the whistle can't be heard. Turn on Sounds under Notifications in Settings. $_isikEkranAcikken",
      ),
      true,
    ),
    DudukSonuc.desteklenmiyor || DudukSonuc.hata => (
      true,
      tx("Ses çalınamadı. $_isikEkranAcikken", "The sound couldn't play. $_isikEkranAcikken"),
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
                      _baslikMetni,
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600, height: 1.35),
                    ),
                    const SizedBox(height: 14),
                    _SesKutusu(uyari: uyari, metin: sesMetni, ayarlar: ayarlar),
                    ValueListenableBuilder<bool>(
                      valueListenable: widget.kulaklikta,
                      builder: (context, kulaklikta, _) => !kulaklikta || !_sesVar
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: _SesKutusu(
                                uyari: true,
                                metin: tx(
                                  "Ses kulaklıktan ya da bağlı bir hoparlörden çıkıyor, çevredekiler duymaz. Kulaklığı çıkar ya da Bluetooth'u kapat.",
                                  "The sound is going to headphones or a connected speaker, so people nearby can't hear it. Unplug the headphones or turn off Bluetooth.",
                                ),
                                ayarlar: false,
                              ),
                            ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      [
                        if (_sonuc == DudukSonuc.yuksekSes)
                          tx(
                            'Ekran açık ve en parlak tutulur. Telefon kilitlense de düdük 10 dakika çalmaya devam eder.',
                            'The screen stays on at full brightness. The whistle keeps sounding for 10 minutes even if the phone locks.',
                          )
                        else if (_sesVar)
                          tx(
                            'Telefon kilitlense de düdük birkaç dakika çalmaya devam eder; ışık ise ekran açıkken yanar.',
                            'The whistle keeps sounding for a few minutes even if the phone locks; the light only works while the screen is on.',
                          ),
                        tx(
                          'Enkaz altındaysan: sakin kal, ağzını ve burnunu koru. Bağırmak yerine düdüğü ve ışığı kullan, gücünü korur.',
                          'If you are trapped: stay calm and cover your mouth and nose. Use the whistle and light instead of shouting to save your strength.',
                        ),
                      ].join(' '),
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
      color: uyari ? const Color(0x33F6B93B) : const Color(0x221FBFA8),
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
