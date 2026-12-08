import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hareket_algilama/hareket_algilama.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../services/location_service.dart';
import '../services/push.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

const _renkler = ['#0E7C7B', '#F2724B', '#6C5CE7', '#E84393', '#00A8E8', '#F5A623', '#27AE60', '#8E44AD'];

final _epostaBicimi = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Sunucunun kabul ettiği en büyük fotoğraf (çözülmüş bayt)
const fotoEnFazla = 700000;

/// Seçilen fotoğraf sunucuya gönderilemeyecek kadar büyükse kullanıcıya gösterilecek metin.
/// PNG'de (ekran görüntüsü) seçicinin kalite ayarı işlemez, bu yüzden boyut ayrıca denetlenir.
String? fotoBoyutHatasi(int bayt) =>
    bayt > fotoEnFazla ? 'Bu fotoğraf çok büyük. Kamerayla çekilmiş bir fotoğraf seç ya da daha küçük bir resim dene.' : null;

/// Hesap: profil (fotoğraf, ad, renk), e-posta, şifre, bildirim tercihleri, rızalar, verilerim.
class HesapEkrani extends StatefulWidget {
  const HesapEkrani({super.key});

  @override
  State<HesapEkrani> createState() => _HesapEkraniState();
}

class _HesapEkraniState extends State<HesapEkrani> {
  late final TextEditingController _ad;
  late String _renk;
  bool? _hareket;
  var _fotoSuruyor = false;
  var _kaydediliyor = false;

  @override
  void initState() {
    super.initState();
    final u = context.read<AppState>().user;
    _ad = TextEditingController(text: u?.name ?? '');
    _renk = u?.avatarColor ?? _renkler.first;
    _hareketOku();
  }

  @override
  void dispose() {
    _ad.dispose();
    super.dispose();
  }

  Future<void> _hareketOku() async {
    final h = await LocationService.hareketAcik();
    if (mounted) setState(() => _hareket = h);
  }

  Future<void> _hareketDegistir(bool acik) async {
    if (!acik) {
      await LocationService.hareketAyarla(false);
    } else if (!await HareketAlgilama.izinVar()) {
      final verildi = await LocationService.hareketIzniIste();
      if (!verildi && mounted) {
        showInfo(context, 'Hareket izni verilmedi. Telefonun ayarlarından "Fiziksel etkinlik" ya da "Hareket ve Fitness" iznini açabilirsin.');
        await openAppSettings();
      }
    } else {
      await LocationService.hareketAyarla(true);
    }
    await _hareketOku();
  }

  Future<void> _profilKaydet() async {
    final ad = _ad.text.trim();
    if (ad.isEmpty) {
      showInfo(context, 'Adını yaz.');
      return;
    }
    setState(() => _kaydediliyor = true);
    try {
      await context.read<AppState>().profilKaydet(ad, _renk);
      if (mounted) showInfo(context, 'Profilin kaydedildi.');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _kaydediliyor = false);
    }
  }

  Future<void> _fotoDegistir() async {
    final app = context.read<AppState>();
    final secim = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_library_rounded), title: const Text('Galeriden seç'), onTap: () => Navigator.pop(context, 'galeri')),
          if (!kIsWeb)
            ListTile(leading: const Icon(Icons.photo_camera_rounded), title: const Text('Fotoğraf çek'), onTap: () => Navigator.pop(context, 'kamera')),
          if (app.user?.photoVersion != null)
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: Renk.sos),
              title: const Text('Fotoğrafı kaldır', style: TextStyle(color: Renk.sos)),
              onTap: () => Navigator.pop(context, 'kaldir'),
            ),
        ]),
      ),
    );
    if (secim == null || !mounted) return;
    setState(() => _fotoSuruyor = true);
    try {
      if (secim == 'kaldir') {
        await app.fotoSil();
      } else {
        // Sunucu ortadan kare kırpar, 512 px JPEG'e çevirir ve konum üst verisini atar
        final dosya = await ImagePicker().pickImage(
          source: secim == 'kamera' ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 85,
          preferredCameraDevice: CameraDevice.front,
        );
        if (dosya == null) return;
        final bayt = await dosya.readAsBytes();
        final hata = fotoBoyutHatasi(bayt.length);
        if (hata != null) {
          if (mounted) showInfo(context, hata);
          return;
        }
        await app.fotoYukle(bayt);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _fotoSuruyor = false);
    }
  }

  Future<void> _verileriIndir() async {
    final app = context.read<AppState>();
    try {
      final data = await app.api.get('/me/export');
      final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(data));
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(Uint8List.fromList(bytes), name: 'ailemnerede-verilerim.json', mimeType: 'application/json')],
        fileNameOverrides: const ['ailemnerede-verilerim.json'],
        subject: 'Ailem Nerede? verilerim',
      ));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _hesabiSil() async {
    final pw = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hesabın silinsin mi?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Hesabın, profil fotoğrafın, konum geçmişin, çember üyeliklerin ve tüm verilerin kalıcı olarak silinir. Bu işlem geri alınamaz.'),
          const SizedBox(height: 12),
          TextField(controller: pw, obscureText: true, decoration: const InputDecoration(labelText: 'Şifren')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Kalıcı olarak sil', style: TextStyle(color: Renk.sos))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final nav = Navigator.of(context);
    try {
      await context.read<AppState>().deleteAccount(pw.text);
      nav.popUntil((r) => r.isFirst); // giriş ekranı kökte açılır
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _cikis() async {
    final nav = Navigator.of(context);
    await context.read<AppState>().logout();
    nav.popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final u = app.user;
    if (u == null) {
      // Oturum başka yerden kapandı (şifre başka cihazda değişti, askı): giriş ekranı kökte
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
      });
      return const Scaffold(body: SizedBox.shrink());
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Hesap')),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        const SizedBox(height: 20),
        Center(
          child: Stack(alignment: Alignment.center, children: [
            MemberAvatar(name: _ad.text.isEmpty ? u.name : _ad.text, color: _renk, size: 104, userId: u.id, photoVersion: u.photoVersion),
            if (_fotoSuruyor) const CircularProgressIndicator(),
          ]),
        ),
        Center(
          child: TextButton.icon(
            onPressed: _fotoSuruyor ? null : _fotoDegistir,
            icon: const Icon(Icons.photo_camera_rounded),
            label: const Text('Fotoğrafı değiştir'),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 24),
          child: Text('Fotoğrafın yalnızca çemberindekilere görünür ve haritada işaretinde yer alır.',
              textAlign: TextAlign.center, style: TextStyle(color: Renk.gri, fontSize: 13)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: TextField(
            controller: _ad,
            maxLength: 60,
            decoration: const InputDecoration(labelText: 'Adın'),
            onChanged: (_) => setState(() {}),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 10, runSpacing: 10, children: [
            for (final c in _renkler)
              Semantics(
                label: 'Renk $c',
                selected: _renk == c,
                child: GestureDetector(
                  onTap: () => setState(() => _renk = c),
                  child: CircleAvatar(
                    radius: 18,
                    backgroundColor: Renk.hex(c),
                    child: _renk == c ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
                  ),
                ),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Align(
            alignment: Alignment.centerRight,
            child: FilledButton(onPressed: _kaydediliyor ? null : _profilKaydet, child: const Text('Kaydet')),
          ),
        ),
        const _Bolum('Hesap'),
        ListTile(
          leading: const Icon(Icons.alternate_email_rounded),
          title: const Text('E-posta'),
          subtitle: Text(u.email),
          trailing: const Text('Değiştir', style: TextStyle(color: Renk.turkuaz, fontWeight: FontWeight.w700)),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EpostaDegistirEkrani())),
        ),
        ListTile(
          leading: const Icon(Icons.lock_outline_rounded),
          title: const Text('Şifre'),
          subtitle: const Text('••••••••'),
          trailing: const Text('Değiştir', style: TextStyle(color: Renk.turkuaz, fontWeight: FontWeight.w700)),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SifreDegistirEkrani())),
        ),
        const _Bolum('Bildirimler'),
        if (PushService.available)
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active_rounded),
            title: const Text('Uygulama kapalıyken de bildirim al'),
            subtitle: const Text('Bildirim metinleri Google Firebase ve Apple üzerinden (yurt dışı) iletilir. Kapalıyken bildirimleri yalnızca uygulama açıkken görürsün.'),
            value: app.pushAbroadConsent,
            onChanged: (v) => _dene(() => app.setPushConsent(v)),
          ),
        SwitchListTile(
          secondary: const Icon(Icons.battery_alert_rounded),
          title: const Text('Düşük pil bildirimleri'),
          subtitle: const Text('Çemberindekilerin pili azaldığında'),
          value: u.notifyBatteryLow,
          onChanged: (v) => _dene(() => app.bildirimTercihi(dusukPil: v)),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.route_rounded),
          title: const Text('Yolculuk özetleri'),
          subtitle: const Text('Çemberindekiler bir yolculuğu bitirdiğinde'),
          value: u.notifyTrips,
          onChanged: (v) => _dene(() => app.bildirimTercihi(yolculuk: v)),
        ),
        const _Bolum('Gizlilik'),
        if (LocationService.supported)
          SwitchListTile(
            secondary: const Icon(Icons.directions_walk_rounded),
            title: const Text('Hareket algılama'),
            subtitle: const Text('Araçta ya da yürürken olduğunu daha doğru algılar, dururken pili korur. Kapalıyken durumun hızından tahmin edilir.'),
            value: _hareket ?? false,
            onChanged: _hareket == null ? null : _hareketDegistir,
          ),
        SwitchListTile(
          secondary: const Icon(Icons.directions_car_rounded),
          title: const Text('Hızımı ve yolculuk özetlerimi paylaş'),
          subtitle: const Text('Araçtayken anlık hızın ve gidiş yönün, vardığında yolculuk özetin (mesafe, süre, en yüksek hız) çemberine gösterilir. Kapatırsan bunlar paylaşılmaz, saklanan özetler silinir; "Araçta" durumun yine görünür.'),
          value: app.tripSummaryConsent ?? false,
          onChanged: (v) => _dene(() => app.setTripSummaryConsent(v)),
        ),
        const _Bolum('Verilerim'),
        ListTile(
          leading: const Icon(Icons.download_rounded),
          title: const Text('Verilerimi indir'),
          subtitle: const Text('Hesabın, rızaların, profil fotoğrafın ve konum geçmişin (JSON)'),
          onTap: _verileriIndir,
        ),
        ListTile(
          leading: const Icon(Icons.delete_forever_rounded, color: Renk.sos),
          title: const Text('Hesabımı sil', style: TextStyle(color: Renk.sos, fontWeight: FontWeight.w700)),
          subtitle: const Text('Hesabın ve tüm verilerin kalıcı olarak silinir'),
          onTap: _hesabiSil,
        ),
        const Divider(),
        ListTile(leading: const Icon(Icons.logout_rounded), title: const Text('Çıkış yap'), onTap: _cikis),
      ]),
    );
  }

  Future<void> _dene(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }
}

class _Bolum extends StatelessWidget {
  const _Bolum(this.baslik);

  final String baslik;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 6),
        child: Text(baslik, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Renk.deniz)),
      );
}

class SifreDegistirEkrani extends StatelessWidget {
  const SifreDegistirEkrani({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Şifre değiştir')),
        body: SingleChildScrollView(
          child: SifreFormu(
            kaydet: context.read<AppState>().sifreDegistir,
            bitti: () {
              showInfo(context, 'Şifren değişti. Diğer cihazlardaki oturumların kapatıldı.');
              Navigator.of(context).pop();
            },
          ),
        ),
      );
}

/// Mevcut + yeni (en az 8) + tekrar. Yerel denetimden geçmezse [kaydet] çağrılmaz.
class SifreFormu extends StatefulWidget {
  const SifreFormu({super.key, required this.kaydet, required this.bitti});

  final Future<void> Function(String mevcut, String yeni) kaydet;
  final VoidCallback bitti;

  @override
  State<SifreFormu> createState() => _SifreFormuState();
}

class _SifreFormuState extends State<SifreFormu> {
  final _mevcut = TextEditingController();
  final _yeni = TextEditingController();
  final _tekrar = TextEditingController();
  String? _hata;
  var _suruyor = false;

  @override
  void dispose() {
    _mevcut.dispose();
    _yeni.dispose();
    _tekrar.dispose();
    super.dispose();
  }

  Future<void> _gonder() async {
    final hata = _mevcut.text.isEmpty
        ? 'Mevcut şifreni yaz.'
        : _yeni.text.length < 8
            ? 'Yeni şifre en az 8 karakter olmalı.'
            : _yeni.text != _tekrar.text
                ? 'Şifreler aynı değil.'
                : null;
    setState(() => _hata = hata);
    if (hata != null) return;
    setState(() => _suruyor = true);
    try {
      await widget.kaydet(_mevcut.text, _yeni.text);
      if (mounted) widget.bitti();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _suruyor = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: _mevcut, obscureText: true, autofillHints: const [AutofillHints.password], decoration: const InputDecoration(labelText: 'Mevcut şifre')),
          const SizedBox(height: 12),
          TextField(controller: _yeni, obscureText: true, autofillHints: const [AutofillHints.newPassword], decoration: const InputDecoration(labelText: 'Yeni şifre')),
          const SizedBox(height: 12),
          TextField(controller: _tekrar, obscureText: true, autofillHints: const [AutofillHints.newPassword], decoration: const InputDecoration(labelText: 'Yeni şifre (tekrar)')),
          if (_hata != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_hata!, style: const TextStyle(color: Renk.sos))),
          const SizedBox(height: 8),
          const Text('Şifren değişince diğer cihazlardaki oturumların kapanır; bu cihazda açık kalırsın.', style: TextStyle(color: Renk.gri, fontSize: 13)),
          const SizedBox(height: 16),
          FilledButton(onPressed: _suruyor ? null : _gonder, child: const Text('Şifreyi değiştir')),
        ]),
      );
}

class EpostaDegistirEkrani extends StatelessWidget {
  const EpostaDegistirEkrani({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('E-posta değiştir')),
      body: SingleChildScrollView(
        child: EpostaDegistirAkisi(
          kodIste: app.epostaKoduIste,
          dogrula: app.epostaDogrula,
          bitti: () {
            showInfo(context, 'E-posta adresin değişti.');
            Navigator.of(context).pop();
          },
        ),
      ),
    );
  }
}

/// 1. adım: yeni adres + mevcut şifre → kod. 2. adım: 6 haneli kod → doğrula.
class EpostaDegistirAkisi extends StatefulWidget {
  const EpostaDegistirAkisi({super.key, required this.kodIste, required this.dogrula, required this.bitti});

  final Future<void> Function(String eposta, String sifre) kodIste;
  final Future<void> Function(String kod) dogrula;
  final VoidCallback bitti;

  @override
  State<EpostaDegistirAkisi> createState() => _EpostaDegistirAkisiState();
}

class _EpostaDegistirAkisiState extends State<EpostaDegistirAkisi> {
  final _eposta = TextEditingController();
  final _sifre = TextEditingController();
  final _kod = TextEditingController();
  var _kodAdimi = false;
  var _suruyor = false;
  String? _hata;

  @override
  void dispose() {
    _eposta.dispose();
    _sifre.dispose();
    _kod.dispose();
    super.dispose();
  }

  Future<void> _calistir(Future<void> Function() f) async {
    setState(() => _suruyor = true);
    try {
      await f();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _suruyor = false);
    }
  }

  Future<void> _kodGonder() async {
    final eposta = _eposta.text.trim();
    final hata = !_epostaBicimi.hasMatch(eposta)
        ? 'Geçerli bir e-posta adresi yaz.'
        : _sifre.text.isEmpty
            ? 'Mevcut şifreni yaz.'
            : null;
    setState(() => _hata = hata);
    if (hata != null) return;
    await _calistir(() async {
      await widget.kodIste(eposta, _sifre.text);
      if (mounted) setState(() => _kodAdimi = true);
    });
  }

  Future<void> _dogrula() async {
    final kod = _kod.text.trim();
    final hata = RegExp(r'^\d{6}$').hasMatch(kod) ? null : 'Kod 6 haneli olmalı.';
    setState(() => _hata = hata);
    if (hata != null) return;
    await _calistir(() async {
      await widget.dogrula(kod);
      if (mounted) widget.bitti();
    });
  }

  Future<void> _yenidenGonder() => _calistir(() async {
        await widget.kodIste(_eposta.text.trim(), _sifre.text);
        if (mounted) showInfo(context, 'Yeni kod gönderildi.');
      });

  @override
  Widget build(BuildContext context) {
    final hata = _hata == null ? null : Padding(padding: const EdgeInsets.only(top: 12), child: Text(_hata!, style: const TextStyle(color: Renk.sos)));
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: !_kodAdimi
            ? [
                TextField(
                  controller: _eposta,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(labelText: 'Yeni e-posta adresi'),
                ),
                const SizedBox(height: 12),
                TextField(controller: _sifre, obscureText: true, autofillHints: const [AutofillHints.password], decoration: const InputDecoration(labelText: 'Mevcut şifre')),
                ?hata,
                const SizedBox(height: 16),
                FilledButton(onPressed: _suruyor ? null : _kodGonder, child: const Text('Kod gönder')),
              ]
            : [
                Text('${_eposta.text.trim()} adresine 6 haneli bir kod gönderdik. Kod 15 dakika geçerli.'),
                const SizedBox(height: 12),
                TextField(
                  controller: _kod,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  decoration: const InputDecoration(labelText: 'Doğrulama kodu'),
                ),
                ?hata,
                const SizedBox(height: 16),
                FilledButton(onPressed: _suruyor ? null : _dogrula, child: const Text('Doğrula')),
                TextButton(onPressed: _suruyor ? null : _yenidenGonder, child: const Text('Kodu yeniden gönder')),
              ],
      ),
    );
  }
}
