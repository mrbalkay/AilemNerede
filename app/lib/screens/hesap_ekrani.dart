import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hareket_algilama/hareket_algilama.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../services/location_service.dart';
import '../services/ota_guncelleme.dart';
import '../services/push.dart';
import '../services/push_testi.dart';
import '../l10n/dil.dart';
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
    bayt > fotoEnFazla ? tx('Bu fotoğraf çok büyük. Kamerayla çekilmiş bir fotoğraf seç ya da daha küçük bir resim dene.', 'This photo is too large. Pick a photo taken with the camera or try a smaller image.') : null;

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
  var _pushTestiSuruyor = false;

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
        showInfo(context, tx('Hareket izni verilmedi. Telefonun ayarlarından "Fiziksel etkinlik" ya da "Hareket ve Fitness" iznini açabilirsin.', 'Motion permission was not granted. You can turn on "Physical activity" or "Motion & Fitness" in your phone\'s settings.'));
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
      showInfo(context, tx('Adını yaz.', 'Enter your name.'));
      return;
    }
    setState(() => _kaydediliyor = true);
    try {
      await context.read<AppState>().profilKaydet(ad, _renk);
      if (mounted) showInfo(context, tx('Profilin kaydedildi.', 'Your profile has been saved.'));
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
          ListTile(leading: const Icon(Icons.photo_library_rounded), title: Text(tx('Galeriden seç', 'Choose from library')), onTap: () => Navigator.pop(context, 'galeri')),
          if (!kIsWeb)
            ListTile(leading: const Icon(Icons.photo_camera_rounded), title: Text(tx('Fotoğraf çek', 'Take photo')), onTap: () => Navigator.pop(context, 'kamera')),
          if (app.user?.photoVersion != null)
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: Renk.sos),
              title: Text(tx('Fotoğrafı kaldır', 'Remove photo'), style: const TextStyle(color: Renk.sos)),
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
      final dosya = tx('ailemnerede-verilerim.json', 'ailemnerede-my-data.json');
      final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(data));
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(Uint8List.fromList(bytes), name: dosya, mimeType: 'application/json')],
        fileNameOverrides: [dosya],
        subject: tx('Ailem Nerede? verilerim', 'My Ailem Nerede? data'),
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
        title: Text(tx('Hesabın silinsin mi?', 'Delete your account?')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tx('Hesabın, profil fotoğrafın, konum geçmişin, çember üyeliklerin ve tüm verilerin kalıcı olarak silinir. Bu işlem geri alınamaz.', "Your account, profile photo, location history, circle memberships and all your data will be permanently deleted. This can't be undone.")),
          const SizedBox(height: 12),
          TextField(controller: pw, obscureText: true, decoration: InputDecoration(labelText: tx('Şifren', 'Your password'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tx('Vazgeç', 'Cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tx('Kalıcı olarak sil', 'Delete permanently'), style: const TextStyle(color: Renk.sos))),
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
      appBar: AppBar(title: Text(tx('Hesap', 'Account'))),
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
            label: Text(tx('Fotoğrafı değiştir', 'Change photo')),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(tx('Fotoğrafın yalnızca çemberindekilere görünür ve haritada işaretinde yer alır.', 'Your photo is only visible to your circle and appears on your map marker.'),
              textAlign: TextAlign.center, style: const TextStyle(color: Renk.gri, fontSize: 13)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: TextField(
            controller: _ad,
            maxLength: 60,
            decoration: InputDecoration(labelText: tx('Adın', 'Your name')),
            onChanged: (_) => setState(() {}),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 10, runSpacing: 10, children: [
            for (final c in _renkler)
              Semantics(
                label: tx('Renk $c', 'Colour $c'),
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
            child: FilledButton(onPressed: _kaydediliyor ? null : _profilKaydet, child: Text(tx('Kaydet', 'Save'))),
          ),
        ),
        _Bolum(tx('Hesap', 'Account')),
        ListTile(
          leading: const Icon(Icons.alternate_email_rounded),
          title: Text(tx('E-posta', 'Email')),
          subtitle: Text(u.email),
          trailing: Text(tx('Değiştir', 'Change'), style: const TextStyle(color: Renk.turkuaz, fontWeight: FontWeight.w700)),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EpostaDegistirEkrani())),
        ),
        ListTile(
          leading: const Icon(Icons.lock_outline_rounded),
          title: Text(tx('Şifre', 'Password')),
          subtitle: const Text('••••••••'),
          trailing: Text(tx('Değiştir', 'Change'), style: const TextStyle(color: Renk.turkuaz, fontWeight: FontWeight.w700)),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SifreDegistirEkrani())),
        ),
        _Bolum(tx('Bildirimler', 'Notifications')),
        if (PushService.available)
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active_rounded),
            title: Text(tx('Uygulama kapalıyken de bildirim al', 'Get notifications when the app is closed too')),
            subtitle: Text(tx('Bildirim metinleri Google Firebase ve Apple üzerinden (yurt dışı) iletilir. Kapalıyken bildirimler güvenilir biçimde yalnızca uygulama açıkken gelir.', 'Notification text is delivered through Google Firebase and Apple (servers outside Türkiye). When this is off, notifications only arrive reliably while the app is open.')),
            value: app.pushAbroadConsent,
            onChanged: (v) => _dene(() => app.setPushConsent(v)),
          ),
        // Bildirimin gerçekten gelip gelmediğini kişi kendisi dener (uygulama açıkken: Firebase'in kabul
        // edip etmediği ve bu telefonun kaydı görünür)
        if (PushService.available && app.pushAbroadConsent)
          Padding(
            padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _pushTestiSuruyor ? null : _pushTesti,
                icon: const Icon(Icons.send_rounded),
                label: Text(tx('Test bildirimi gönder', 'Send a test notification')),
              ),
            ),
          ),
        SwitchListTile(
          secondary: const Icon(Icons.battery_alert_rounded),
          title: Text(tx('Düşük pil bildirimleri', 'Low battery alerts')),
          subtitle: Text(tx('Çemberindekilerin pili azaldığında', 'When someone in your circle is low on battery')),
          value: u.notifyBatteryLow,
          onChanged: (v) => _dene(() => app.bildirimTercihi(dusukPil: v)),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.route_rounded),
          title: Text(tx('Yolculuk özetleri', 'Trip summaries')),
          subtitle: Text(tx('Çemberindekiler bir yolculuğu bitirdiğinde', 'When someone in your circle finishes a trip')),
          value: u.notifyTrips,
          onChanged: (v) => _dene(() => app.bildirimTercihi(yolculuk: v)),
        ),
        _Bolum(tx('Gizlilik', 'Privacy')),
        if (LocationService.supported)
          SwitchListTile(
            secondary: const Icon(Icons.directions_walk_rounded),
            title: Text(tx('Hareket algılama', 'Motion detection')),
            subtitle: Text(tx('Araçta ya da yürürken olduğunu daha doğru algılar, dururken pili korur. Kapalıyken durumun hızından tahmin edilir.', "Detects more accurately whether you're driving or walking, and saves battery while you're still. When off, your status is estimated from your speed.")),
            value: _hareket ?? false,
            onChanged: _hareket == null ? null : _hareketDegistir,
          ),
        SwitchListTile(
          secondary: const Icon(Icons.directions_car_rounded),
          title: Text(tx('Hızımı ve yolculuk özetlerimi paylaş', 'Share my speed and trip summaries')),
          subtitle: Text(tx('Araçtayken anlık hızın ve gidiş yönün, vardığında yolculuk özetin (mesafe, süre, en yüksek hız) çemberine gösterilir. Kapatırsan bunlar paylaşılmaz, saklanan özetler silinir; "Araçta" durumun yine görünür.', 'While you\'re in a vehicle, your circle sees your live speed and heading, and when you arrive, your trip summary (distance, duration, top speed). If you turn this off, these aren\'t shared and stored summaries are deleted; your "Driving" status is still visible.')),
          value: app.tripSummaryConsent ?? false,
          onChanged: (v) => _dene(() => app.setTripSummaryConsent(v)),
        ),
        if (otaPlatformu)
          SwitchListTile(
            secondary: const Icon(Icons.system_update_rounded),
            title: Text(otaRizaBasligi()),
            subtitle: Text(otaRizaMetni()),
            value: app.otaAbroadConsent,
            onChanged: (v) => _dene(() => app.setOtaConsent(v)),
          ),
        _Bolum(tx('Verilerim', 'My data')),
        ListTile(
          leading: const Icon(Icons.download_rounded),
          title: Text(tx('Verilerimi indir', 'Download my data')),
          subtitle: Text(tx('Hesabın, rızaların, profil fotoğrafın ve konum geçmişin (JSON)', 'Your account, consents, profile photo and location history (JSON)')),
          onTap: _verileriIndir,
        ),
        ListTile(
          leading: const Icon(Icons.delete_forever_rounded, color: Renk.sos),
          title: Text(tx('Hesabımı sil', 'Delete my account'), style: const TextStyle(color: Renk.sos, fontWeight: FontWeight.w700)),
          subtitle: Text(tx('Hesabın ve tüm verilerin kalıcı olarak silinir', 'Your account and all your data are permanently deleted')),
          onTap: _hesabiSil,
        ),
        const Divider(),
        ListTile(leading: const Icon(Icons.logout_rounded), title: Text(tx('Çıkış yap', 'Log out')), onTap: _cikis),
      ]),
    );
  }

  /// Sunucu kişinin cihazlarına deneme bildirimi gönderir; sonuç cihaz başına anlaşılır metinle gösterilir
  Future<void> _pushTesti() async {
    setState(() => _pushTestiSuruyor = true);
    try {
      final sonuc = await context.read<AppState>().pushTesti();
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (_) => PushTestPenceresi(sonuc: sonuc));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _pushTestiSuruyor = false);
    }
  }

  Future<void> _dene(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }
}

/// Bildirim denemesinin sonucu: özet (önce bu telefon), kayıtsız cihaz sayısı ve cihaz başına (platform,
/// sürüm, bu telefon mu) durum
class PushTestPenceresi extends StatelessWidget {
  const PushTestPenceresi({super.key, required this.sonuc});

  final PushTestSonucu sonuc;

  @override
  Widget build(BuildContext context) => AlertDialog(
        icon: Icon(sonuc.basarili ? Icons.check_circle_rounded : Icons.info_outline_rounded),
        title: Text(tx('Test bildirimi', 'Test notification')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(pushTestOzeti(sonuc)),
            if (pushTestKayitsizNotu(sonuc) case final not?)
              Padding(padding: const EdgeInsets.only(top: 12), child: Text(not)),
            for (final c in sonuc.sonuclar)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(c.ok ? Icons.check_rounded : Icons.error_outline_rounded, size: 20, color: c.ok ? Renk.turkuaz : Renk.sos),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(pushTestCihazAdi(c), style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(pushTestCihazMetni(c)),
                    ]),
                  ),
                ]),
              ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tx('Tamam', 'OK')))],
      );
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
        appBar: AppBar(title: Text(tx('Şifre değiştir', 'Change password'))),
        body: SingleChildScrollView(
          child: SifreFormu(
            kaydet: context.read<AppState>().sifreDegistir,
            bitti: () {
              showInfo(context, tx('Şifren değişti. Diğer cihazlardaki oturumların kapatıldı.', 'Your password has been changed. You have been signed out on your other devices.'));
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
        ? tx('Mevcut şifreni yaz.', 'Enter your current password.')
        : _yeni.text.length < 8
            ? tx('Yeni şifre en az 8 karakter olmalı.', 'Your new password must be at least 8 characters.')
            : _yeni.text != _tekrar.text
                ? tx('Şifreler aynı değil.', "The passwords don't match.")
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
          TextField(controller: _mevcut, obscureText: true, autofillHints: const [AutofillHints.password], decoration: InputDecoration(labelText: tx('Mevcut şifre', 'Current password'))),
          const SizedBox(height: 12),
          TextField(controller: _yeni, obscureText: true, autofillHints: const [AutofillHints.newPassword], decoration: InputDecoration(labelText: tx('Yeni şifre', 'New password'))),
          const SizedBox(height: 12),
          TextField(controller: _tekrar, obscureText: true, autofillHints: const [AutofillHints.newPassword], decoration: InputDecoration(labelText: tx('Yeni şifre (tekrar)', 'New password (again)'))),
          if (_hata != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_hata!, style: const TextStyle(color: Renk.sos))),
          const SizedBox(height: 8),
          Text(tx('Şifren değişince diğer cihazlardaki oturumların kapanır; bu cihazda açık kalırsın.', "When your password changes, you're signed out on your other devices; you stay signed in on this one."), style: const TextStyle(color: Renk.gri, fontSize: 13)),
          const SizedBox(height: 16),
          FilledButton(onPressed: _suruyor ? null : _gonder, child: Text(tx('Şifreyi değiştir', 'Change password'))),
        ]),
      );
}

class EpostaDegistirEkrani extends StatelessWidget {
  const EpostaDegistirEkrani({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(title: Text(tx('E-posta değiştir', 'Change email'))),
      body: SingleChildScrollView(
        child: EpostaDegistirAkisi(
          kodIste: app.epostaKoduIste,
          dogrula: app.epostaDogrula,
          bitti: () {
            showInfo(context, tx('E-posta adresin değişti.', 'Your email address has been changed.'));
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
        ? tx('Geçerli bir e-posta adresi yaz.', 'Enter a valid email address.')
        : _sifre.text.isEmpty
            ? tx('Mevcut şifreni yaz.', 'Enter your current password.')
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
    final hata = RegExp(r'^\d{6}$').hasMatch(kod) ? null : tx('Kod 6 haneli olmalı.', 'The code must be 6 digits.');
    setState(() => _hata = hata);
    if (hata != null) return;
    await _calistir(() async {
      await widget.dogrula(kod);
      if (mounted) widget.bitti();
    });
  }

  Future<void> _yenidenGonder() => _calistir(() async {
        await widget.kodIste(_eposta.text.trim(), _sifre.text);
        if (mounted) showInfo(context, tx('Yeni kod gönderildi.', 'A new code has been sent.'));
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
                  decoration: InputDecoration(labelText: tx('Yeni e-posta adresi', 'New email address')),
                ),
                const SizedBox(height: 12),
                TextField(controller: _sifre, obscureText: true, autofillHints: const [AutofillHints.password], decoration: InputDecoration(labelText: tx('Mevcut şifre', 'Current password'))),
                ?hata,
                const SizedBox(height: 16),
                FilledButton(onPressed: _suruyor ? null : _kodGonder, child: Text(tx('Kod gönder', 'Send code'))),
              ]
            : [
                Text(tx('${_eposta.text.trim()} adresine 6 haneli bir kod gönderdik. Kod 15 dakika geçerli.', 'We sent a 6-digit code to ${_eposta.text.trim()}. The code is valid for 15 minutes.')),
                const SizedBox(height: 12),
                TextField(
                  controller: _kod,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  decoration: InputDecoration(labelText: tx('Doğrulama kodu', 'Verification code')),
                ),
                ?hata,
                const SizedBox(height: 16),
                FilledButton(onPressed: _suruyor ? null : _dogrula, child: Text(tx('Doğrula', 'Verify'))),
                TextButton(onPressed: _suruyor ? null : _yenidenGonder, child: Text(tx('Kodu yeniden gönder', 'Resend code'))),
              ],
      ),
    );
  }
}
