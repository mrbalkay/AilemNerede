import 'dart:async';

import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/models.dart';
import '../l10n/dil.dart';
import '../map/aile_haritasi.dart';
import '../services/afet_cantasi.dart';
import '../services/sms_yedek.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/afet.dart';
import '../widgets/common.dart';
import 'afet_ekrani.dart';
import 'bildirim_sesleri_ekrani.dart';
import 'deprem_dudugu_ekrani.dart';

/// e-Devlet "Acil Toplanma Alanı Sorgulama" (resmî açık veri olmayan bölgeler için)
final eDevletToplanmaAdresi = Uri.parse('https://www.turkiye.gov.tr/afet-ve-acil-durum-yonetimi-acil-toplanma-alani-sorgulama');

/// Afet hazırlığı: buluşma noktaları, en yakın toplanma alanı, SMS kişileri, afet çantası,
/// son depremler (AFAD), aileyi elle yoklama ("İyi misin?") ve bildirimlerin ulaştığını deneme.
class AfetHazirligiEkrani extends StatefulWidget {
  const AfetHazirligiEkrani({super.key});

  @override
  State<AfetHazirligiEkrani> createState() => _AfetHazirligiEkraniState();
}

class _AfetHazirligiEkraniState extends State<AfetHazirligiEkrani> {
  List<BulusmaNoktasi> _noktalar = const [];
  ToplanmaSonucu? _toplanma;
  bool _toplanmaYukleniyor = true;
  bool _konumYok = false;
  List<SmsKisisi> _kisiler = const [];
  List<CantaKalemi> _canta = const [];
  SonDepremler? _depremler;
  bool _depremHatasi = false;
  int? _cember;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    _cember = app.selectedCircleId;
    if (app.afetModu) _yukle(app);
  }

  Future<void> _yukle(AppState app) async {
    final cid = _cember;
    final yerel = await Future.wait<Object?>([
      SmsKisileri.oku(),
      AfetCantasi.oku(),
      if (cid != null) app.bulusmaOnbellekten(cid) else Future.value(const <BulusmaNoktasi>[]),
      app.depremlerOnbellekten(),
    ]);
    if (!mounted) return;
    setState(() {
      _kisiler = yerel[0] as List<SmsKisisi>;
      _canta = yerel[1] as List<CantaKalemi>;
      _noktalar = yerel[2] as List<BulusmaNoktasi>;
      _depremler = yerel[3] as SonDepremler?;
    });
    await Future.wait([_noktalariYenile(app), _toplanmayiYenile(app), _depremleriYenile(app)]);
  }

  Future<void> _noktalariYenile(AppState app) async {
    final cid = _cember;
    if (cid == null) return;
    try {
      final n = await app.bulusmaNoktalari(cid);
      if (mounted) setState(() => _noktalar = n);
    } catch (e) {
      debugPrint('Buluşma noktaları alınamadı: $e');
    }
  }

  Future<void> _toplanmayiYenile(AppState app) async {
    try {
      final ben = app.detail?.me?.location;
      double? lat = ben?.lat, lng = ben?.lng;
      if (lat == null || lng == null) {
        final k = await smsKonumu();
        lat = k?.lat;
        lng = k?.lng;
      }
      if (lat == null || lng == null) {
        if (mounted) setState(() => _konumYok = true);
        return;
      }
      final t = await app.toplanmaAlanlari(lat, lng);
      if (mounted) setState(() => _toplanma = t);
    } catch (e) {
      debugPrint('Toplanma alanları alınamadı: $e');
      final eski = await app.toplanmaOnbellekten();
      if (mounted) setState(() => _toplanma ??= eski);
    } finally {
      if (mounted) setState(() => _toplanmaYukleniyor = false);
    }
  }

  Future<void> _depremleriYenile(AppState app) async {
    try {
      final d = await app.sonDepremler();
      if (mounted) setState(() => _depremler = d);
    } catch (e) {
      debugPrint('Son depremler alınamadı: $e');
      if (mounted) setState(() => _depremHatasi = true);
    }
  }

  // ---------------- Buluşma noktaları ----------------

  Future<void> _noktaDuzenle([BulusmaNoktasi? n]) async {
    final cid = _cember;
    if (cid == null) return;
    final yeni = await Navigator.of(context).push<List<BulusmaNoktasi>>(
      MaterialPageRoute(builder: (_) => BulusmaNoktasiEkrani(cemberId: cid, nokta: n)),
    );
    if (yeni != null && mounted) setState(() => _noktalar = yeni);
  }

  Future<void> _noktaSil(BulusmaNoktasi n) async {
    final cid = _cember;
    if (cid == null) return;
    final ok = await _onayla(tx('"${n.name}" silinsin mi?', 'Delete "${n.name}"?'), tx('Buluşma noktası çemberdeki herkes için silinir.', 'The meeting point is deleted for everyone in the circle.'), tx('Sil', 'Delete'));
    if (ok != true || !mounted) return;
    try {
      final yeni = await context.read<AppState>().bulusmaSil(cid, n.id);
      if (mounted) setState(() => _noktalar = yeni);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  // ---------------- SMS kişileri ----------------

  Future<void> _kisiEkle() async {
    final k = await showDialog<SmsKisisi>(context: context, builder: (_) => const SmsKisiPenceresi());
    if (k == null || !mounted) return;
    final yeni = [..._kisiler, k].take(SmsKisisi.enFazla).toList();
    await SmsKisileri.kaydet(yeni);
    if (mounted) setState(() => _kisiler = yeni);
  }

  Future<void> _kisiSil(SmsKisisi k) async {
    final yeni = [..._kisiler]..remove(k);
    await SmsKisileri.kaydet(yeni);
    if (mounted) setState(() => _kisiler = yeni);
  }

  // ---------------- Afet çantası ----------------

  Future<void> _cantaKaydet(List<CantaKalemi> yeni) async {
    setState(() => _canta = yeni);
    await AfetCantasi.kaydet(yeni);
  }

  Future<void> _kalemDegisti(CantaKalemi eski, CantaKalemi yeni) async {
    await _cantaKaydet([for (final k in _canta) k.no == eski.no ? yeni : k]);
    if (eski.sonKullanma != yeni.sonKullanma) await AfetCantasi.hatirlatmalariKur(yeni);
  }

  Future<void> _tarihSec(CantaKalemi k) async {
    final simdi = DateTime.now();
    final t = await showDatePicker(
      context: context,
      initialDate: k.sonKullanma ?? DateTime(simdi.year + 1, simdi.month, simdi.day),
      firstDate: DateTime(simdi.year - 1),
      lastDate: DateTime(simdi.year + 15),
      helpText: tx('Son kullanma tarihi', 'Expiry date'),
    );
    if (t == null || !mounted) return;
    await _kalemDegisti(k, k.kopya(sonKullanma: t));
    if (mounted) showInfo(context, tx('Son kullanma tarihinden 30 ve 7 gün önce hatırlatılır.', 'You\'ll be reminded 30 and 7 days before it expires.'));
  }

  Future<void> _kalemEkle() async {
    final ad = await showDialog<String>(context: context, builder: (_) => const _KalemPenceresi());
    if (ad == null || ad.trim().isEmpty || !mounted) return;
    await _cantaKaydet([..._canta, CantaKalemi(no: AfetCantasi.yeniNo(_canta), ad: ad.trim(), ozel: true)]);
  }

  Future<void> _kalemSil(CantaKalemi k) async {
    await _cantaKaydet([..._canta]..removeWhere((x) => x.no == k.no));
    await AfetCantasi.hatirlatmalariKaldir(k.no);
  }

  // ---------------- Elle başlatma ----------------

  Future<void> _aileyiYokla() async {
    final cid = _cember;
    if (cid == null) return;
    final secim = await showDialog<_BaslatmaSecimi>(context: context, builder: (_) => const _BaslatmaPenceresi());
    if (secim == null || !mounted) return;
    try {
      await context.read<AppState>().afetBaslat(cid, deneme: secim.deneme);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AfetEkrani(circleId: cid)));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<bool?> _onayla(String baslik, String metin, String dugme) => showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(baslik),
          content: Text(metin),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tx('Vazgeç', 'Cancel'))),
            FilledButton(style: FilledButton.styleFrom(backgroundColor: Renk.sos, minimumSize: const Size(100, 48)), onPressed: () => Navigator.pop(c, true), child: Text(dugme)),
          ],
        ),
      );

  // ---------------- Görünüm ----------------

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (!app.afetModu) {
      return Scaffold(
        appBar: AppBar(title: Text(tx('Afet hazırlığı', 'Emergency preparedness'))),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(tx('Afet hazırlığı şu an kullanılamıyor.', 'Emergency preparedness isn\'t available right now.'), style: const TextStyle(color: Renk.gri, fontSize: 16)),
        ),
      );
    }
    final etkin = app.selectedCircleId == _cember ? app.afet : null;
    return Scaffold(
      appBar: AppBar(title: Text(tx('Afet hazırlığı', 'Emergency preparedness'))),
      body: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
        if (etkin != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: AfetBandi(
              kontrol: etkin,
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AfetEkrani(circleId: _cember!))),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: ListTile(
            key: const ValueKey('hazirlik-duduk'),
            leading: const Icon(Icons.campaign_rounded, color: AfetRenk.bant, size: 32),
            title: Text(tx('Deprem düdüğü', 'Earthquake whistle'), style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(tx('İnternetsiz çalışır: mahsur kalırsan yerini duyurmak için yüksek sesli düdük, ışık ve titreşim.',
                'Works without internet: a loud whistle, light and vibration to show where you are if you are trapped.')),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => depremDuduguAc(context),
          ),
        ),
        _Bolum(tx('Aile buluşma noktaları', 'Family meeting points')),
        _aciklama(tx('Telefonlar çalışmazsa ailenin buluşacağı yerler. En fazla ${BulusmaNoktasi.enFazla}.',
            'Where your family meets if phones don\'t work. Up to ${BulusmaNoktasi.enFazla}.')),
        for (final n in _noktalar)
          ListTile(
            leading: const Icon(Icons.flag_rounded, color: Renk.deniz),
            title: Text(n.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: n.note == null ? null : Text(n.note!),
            onTap: () => _noktaDuzenle(n),
            trailing: IconButton(tooltip: tx('${n.name} sil', 'Delete ${n.name}'), icon: const Icon(Icons.delete_outline_rounded), onPressed: () => _noktaSil(n)),
          ),
        if (_noktalar.length < BulusmaNoktasi.enFazla && _cember != null)
          ListTile(
            leading: const Icon(Icons.add_location_alt_rounded),
            title: Text(tx('Buluşma noktası ekle', 'Add a meeting point')),
            onTap: () => _noktaDuzenle(),
          ),
        _Bolum(tx('En yakın toplanma alanı', 'Nearest assembly area')),
        _toplanmaBolumu(),
        _Bolum(tx('SMS kişileri', 'SMS contacts')),
        _aciklama(tx('İnternete ulaşılamazsa durumunu bu kişilere SMS ile bildirebilirsin (şebeke gerekir). Yalnızca bu telefonda saklanır. En fazla ${SmsKisisi.enFazla}.',
            'If the internet can\'t be reached, you can text these people your status (needs a mobile network). Stored only on this phone. Up to ${SmsKisisi.enFazla}.')),
        for (final k in _kisiler)
          ListTile(
            leading: const Icon(Icons.person_rounded),
            title: Text(k.ad, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(k.telefon),
            trailing: IconButton(tooltip: tx('${k.ad} kişisini sil', 'Delete ${k.ad}'), icon: const Icon(Icons.delete_outline_rounded), onPressed: () => _kisiSil(k)),
          ),
        if (_kisiler.length < SmsKisisi.enFazla)
          ListTile(leading: const Icon(Icons.person_add_alt_1_rounded), title: Text(tx('SMS kişisi ekle', 'Add an SMS contact')), onTap: _kisiEkle),
        _Bolum(tx('Afet çantası', 'Emergency kit')),
        _aciklama(tx('Hazırladıklarını işaretle. Son kullanma tarihi girersen 30 ve 7 gün önce hatırlatılır. Liste yalnızca bu telefonda.',
            'Tick what you\'ve packed. Add an expiry date to be reminded 30 and 7 days before. The list stays on this phone.')),
        for (final k in _canta) _cantaSatiri(k),
        ListTile(leading: const Icon(Icons.add_rounded), title: Text(tx('Kalem ekle', 'Add an item')), onTap: _kalemEkle),
        _Bolum(tx('Son depremler', 'Recent earthquakes')),
        _depremBolumu(),
        _Bolum(tx('Ailene sor', 'Check on your family')),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AfetRenk.bant),
            onPressed: _cember == null ? null : _aileyiYokla,
            icon: const Icon(Icons.campaign_rounded),
            label: Text(tx("Ailene şimdi 'İyi misin?' sor", "Ask your family 'Are you OK?' now")),
          ),
        ),
        _Bolum(tx('Bildirimlerin ulaşıyor mu?', 'Are your notifications getting through?')),
        ListTile(
          leading: const Icon(Icons.music_note_rounded),
          title: Text(tx('Bildirim seslerini dinle', 'Listen to notification sounds')),
          subtitle: Text(tx('Acil bildirim (SOS) sesini dene', 'Try the urgent (SOS) alert sound')),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BildirimSesleriEkrani())),
        ),
        ListTile(
          leading: const Icon(Icons.settings_rounded),
          title: Text(tx('Telefonun bildirim ayarları', 'Phone notification settings')),
          trailing: const Icon(Icons.open_in_new_rounded),
          onTap: openAppSettings,
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: Renk.sos, side: const BorderSide(color: Renk.sos, width: 1.5)),
            onPressed: acilAra,
            icon: const Icon(Icons.phone_rounded),
            label: Text(tx("112'yi ara", 'Call 112')),
          ),
        ),
        const SizedBox(height: 12),
        const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: AfetUyarisi()),
      ]),
    );
  }

  Widget _aciklama(String metin) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: Text(metin, style: const TextStyle(color: Renk.gri)),
      );

  Widget _toplanmaBolumu() {
    if (_toplanmaYukleniyor && _toplanma == null) {
      return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
    }
    final t = _toplanma;
    if (t != null && t.kapsamVar) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final a in t.areas)
          ListTile(
            leading: const Icon(Icons.groups_2_rounded, color: Renk.turkuaz),
            title: Text(a.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text([
              if (a.distanceM != null) _mesafe(a.distanceM!),
              if (a.address != null) a.address!,
              if (a.district != null) a.district!,
            ].join(' · ')),
          ),
        for (final at in toplanmaAtiflari(t.areas)) _aciklama(at),
      ]);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          _konumYok && t == null
              ? tx('Konumun alınamadı. Toplanma alanını e-Devlet\'ten sorgulayabilirsin.', 'Your location is unavailable. You can look up your assembly area on e-Devlet.')
              : tx('Bu bölge için resmî açık veri yok.', 'There\'s no official open data for this area.'),
          style: const TextStyle(color: Renk.murekkep),
        ),
        TextButton.icon(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: EdgeInsets.zero),
          onPressed: () => launchUrl(eDevletToplanmaAdresi, mode: LaunchMode.externalApplication),
          icon: const Icon(Icons.open_in_new_rounded),
          label: Text(tx('e-Devlet: Acil Toplanma Alanı Sorgulama', 'e-Devlet: Emergency Assembly Area lookup')),
        ),
      ]),
    );
  }

  static String _mesafe(int m) => m < 1000 ? '$m m' : '${(m / 1000).toStringAsFixed(1)} km';

  Widget _cantaSatiri(CantaKalemi k) {
    final son = k.sonKullanma;
    final gecti = son != null && son.isBefore(DateTime.now());
    return CheckboxListTile(
      value: k.hazir,
      onChanged: (v) => _kalemDegisti(k, k.kopya(hazir: v ?? false)),
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(k.gorunenAd),
      subtitle: son == null
          ? null
          : Text(
              gecti ? tx('Son kullanma tarihi geçti: ${tarihMetni(son)}', 'Expired: ${tarihMetni(son)}') : tx('Son kullanma: ${tarihMetni(son)}', 'Expires: ${tarihMetni(son)}'),
              style: TextStyle(color: gecti ? Renk.sos : Renk.gri, fontWeight: gecti ? FontWeight.w700 : null),
            ),
      secondary: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: son == null ? tx('${k.gorunenAd}: son kullanma tarihi ekle', '${k.gorunenAd}: add expiry date') : tx('${k.gorunenAd}: son kullanma tarihini değiştir', '${k.gorunenAd}: change expiry date'),
          icon: Icon(son == null ? Icons.event_rounded : Icons.edit_calendar_rounded),
          onPressed: () => _tarihSec(k),
        ),
        if (son != null)
          IconButton(
            tooltip: tx('${k.gorunenAd}: tarihi kaldır', '${k.gorunenAd}: remove date'),
            icon: const Icon(Icons.event_busy_rounded),
            onPressed: () => _kalemDegisti(k, k.kopya(tarihiSil: true)),
          ),
        if (k.ozel)
          IconButton(tooltip: tx('${k.gorunenAd} sil', 'Delete ${k.gorunenAd}'), icon: const Icon(Icons.delete_outline_rounded), onPressed: () => _kalemSil(k)),
      ]),
    );
  }

  Widget _depremBolumu() {
    final d = _depremler;
    if (d == null) {
      return _depremHatasi
          ? _aciklama(tx('Son depremler şu an alınamadı.', 'Recent earthquakes couldn\'t be loaded right now.'))
          : const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _aciklama(tx('Son 7 gün, büyüklüğü 3 ve üzeri.', 'Last 7 days, magnitude 3 and above.')),
      if (d.earthquakes.isEmpty) _aciklama(tx('Kayıtlı deprem yok.', 'No earthquakes recorded.')),
      for (final e in d.earthquakes.take(20))
        ListTile(
          dense: true,
          leading: Container(
            width: 48,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: e.magnitude >= 4.5 ? AfetRenk.bant : Renk.turkuazAcik, borderRadius: BorderRadius.circular(8)),
            child: Text(e.buyuklukMetni, style: TextStyle(fontWeight: FontWeight.w900, color: e.magnitude >= 4.5 ? Colors.white : Renk.deniz)),
          ),
          title: Text(e.location, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: e.occurredAt == null ? null : Text(zamanMetni(e.occurredAt!)),
        ),
      _aciklama(afadKaynak(d.attribution)),
    ]);
  }
}

class _Bolum extends StatelessWidget {
  const _Bolum(this.baslik);

  final String baslik;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 6),
        child: Semantics(header: true, child: Text(baslik, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Renk.deniz))),
      );
}

typedef _BaslatmaSecimi = ({bool deneme});

/// Elle başlatma onayı: yanlışlıkla gönderilmesin
class _BaslatmaPenceresi extends StatefulWidget {
  const _BaslatmaPenceresi();

  @override
  State<_BaslatmaPenceresi> createState() => _BaslatmaPenceresiState();
}

class _BaslatmaPenceresiState extends State<_BaslatmaPenceresi> {
  bool _deneme = false;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tx("Ailene 'İyi misin?' sorulsun mu?", "Ask your family 'Are you OK?'")),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tx('Çemberdeki herkese acil bildirim gider.', 'Everyone in the circle gets an urgent notification.'), style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _deneme,
            onChanged: (v) => setState(() => _deneme = v ?? false),
            title: Text(tx('Deneme olarak gönder', 'Send as a test')),
            subtitle: Text(tx('Bildirimler "Deneme" diye işaretlenir.', 'Notifications are marked as "Test".')),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tx('Vazgeç', 'Cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(120, 48), backgroundColor: _deneme ? Renk.deniz : AfetRenk.bant),
            onPressed: () => Navigator.pop<_BaslatmaSecimi>(context, (deneme: _deneme)),
            child: Text(_deneme ? tx('Deneme gönder', 'Send test') : tx('Gönder', 'Send')),
          ),
        ],
      );
}

/// SMS kişisi ekleme penceresi (ad + telefon); afet hazırlığı ve sade görünüm kullanır
class SmsKisiPenceresi extends StatefulWidget {
  const SmsKisiPenceresi({super.key, this.sade = false});

  /// Sade görünüm: kişi arama için de eklenir ("Yakın ekle"), düğmeler en az 64 dp
  final bool sade;

  @override
  State<SmsKisiPenceresi> createState() => _SmsKisiPenceresiState();
}

class _SmsKisiPenceresiState extends State<SmsKisiPenceresi> {
  final _ad = TextEditingController();
  final _tel = TextEditingController();
  String? _hata;

  @override
  void dispose() {
    _ad.dispose();
    _tel.dispose();
    super.dispose();
  }

  void _kaydet() {
    final ad = _ad.text.trim();
    if (ad.isEmpty) return setState(() => _hata = tx('Ad yaz.', 'Enter a name.'));
    if (!telefonGecerli(_tel.text)) return setState(() => _hata = tx('Geçerli bir telefon numarası yaz.', 'Enter a valid phone number.'));
    Navigator.pop(context, SmsKisisi(ad: ad, telefon: telefonTemizle(_tel.text)));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.sade ? tx('Yakın ekle', 'Add a contact') : tx('SMS kişisi', 'SMS contact')),
        // Klavye açıkken (büyük yazıda) alanlar ve hata iletisi kesilmesin
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: _ad, maxLength: 40, decoration: InputDecoration(labelText: tx('Ad', 'Name')), textInputAction: TextInputAction.next),
          TextField(
            controller: _tel,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(labelText: tx('Telefon', 'Phone'), hintText: '+90 5xx xxx xx xx', errorText: _hata),
            onSubmitted: (_) => _kaydet(),
          ),
        ]),
        actions: [
          TextButton(
            style: widget.sade ? TextButton.styleFrom(minimumSize: const Size(64, 64)) : null,
            onPressed: () => Navigator.pop(context),
            child: Text(tx('Vazgeç', 'Cancel')),
          ),
          FilledButton(style: FilledButton.styleFrom(minimumSize: Size(100, widget.sade ? 64 : 48)), onPressed: _kaydet, child: Text(tx('Ekle', 'Add'))),
        ],
      );
}

class _KalemPenceresi extends StatefulWidget {
  const _KalemPenceresi();

  @override
  State<_KalemPenceresi> createState() => _KalemPenceresiState();
}

class _KalemPenceresiState extends State<_KalemPenceresi> {
  final _ad = TextEditingController();

  @override
  void dispose() {
    _ad.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tx('Kalem ekle', 'Add an item')),
        content: TextField(
          controller: _ad,
          autofocus: true,
          maxLength: 60,
          decoration: InputDecoration(labelText: tx('Kalem', 'Item'), hintText: tx('Ör. Gözlük', 'e.g. Glasses')),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tx('Vazgeç', 'Cancel'))),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(100, 48)), onPressed: () => Navigator.pop(context, _ad.text), child: Text(tx('Ekle', 'Add'))),
        ],
      );
}

/// Buluşma noktası ekle/düzenle: haritayı kaydır, merkezdeki iğne noktanın konumu olur;
/// "Bulunduğum yer" mevcut konuma gider. Kaydedince güncel listeyi döndürür.
class BulusmaNoktasiEkrani extends StatefulWidget {
  const BulusmaNoktasiEkrani({super.key, required this.cemberId, this.nokta});

  final int cemberId;
  final BulusmaNoktasi? nokta;

  @override
  State<BulusmaNoktasiEkrani> createState() => _BulusmaNoktasiEkraniState();
}

class _BulusmaNoktasiEkraniState extends State<BulusmaNoktasiEkrani> {
  MapLibreMapController? _c;
  late final _ad = TextEditingController(text: widget.nokta?.name ?? '');
  late final _not = TextEditingController(text: widget.nokta?.note ?? '');
  late LatLng _merkez;

  @override
  void initState() {
    super.initState();
    final n = widget.nokta;
    final ben = context.read<AppState>().detail?.me?.location;
    _merkez = n != null ? LatLng(n.lat, n.lng) : (ben != null ? LatLng(ben.lat, ben.lng) : const LatLng(41.0082, 28.9784));
  }

  @override
  void dispose() {
    _ad.dispose();
    _not.dispose();
    super.dispose();
  }

  Future<void> _konumuma() async {
    final k = await smsKonumu();
    if (!mounted) return;
    if (k == null) {
      showInfo(context, tx('Konumun alınamadı.', 'Couldn\'t get your location.'));
      return;
    }
    setState(() => _merkez = LatLng(k.lat, k.lng));
    await _c?.animateCamera(CameraUpdate.newLatLngZoom(_merkez, 16));
  }

  Future<void> _kaydet() async {
    final app = context.read<AppState>();
    final ad = _ad.text.trim().isEmpty ? tx('Buluşma noktası', 'Meeting point') : _ad.text.trim();
    final n = widget.nokta;
    final liste = n == null
        ? await app.bulusmaEkle(widget.cemberId, ad: ad, lat: _merkez.latitude, lng: _merkez.longitude, not: _not.text)
        : await app.bulusmaGuncelle(widget.cemberId, n.id, ad: ad, lat: _merkez.latitude, lng: _merkez.longitude, not: _not.text);
    if (mounted) Navigator.of(context).pop(liste);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.nokta == null ? tx('Buluşma noktası ekle', 'Add a meeting point') : tx('Buluşma noktası', 'Meeting point'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              height: 280,
              child: Stack(alignment: Alignment.center, children: [
                TemelHarita(
                  baslangic: CameraPosition(target: _merkez, zoom: 15.5),
                  onMapCreated: (c) => _c = c,
                  onStyleLoaded: () {},
                  onCameraIdle: () {
                    final t = _c?.cameraPosition?.target;
                    if (t != null && mounted) setState(() => _merkez = t);
                  },
                  egilebilir: false,
                  kaydirmaIcinde: true,
                ),
                const IgnorePointer(child: Padding(padding: EdgeInsets.only(bottom: 36), child: Icon(Icons.flag_rounded, size: 40, color: Renk.deniz))),
              ]),
            ),
          ),
          const SizedBox(height: 6),
          Text(tx('Haritayı kaydır: bayrak buluşma noktasını gösterir.', 'Move the map: the flag marks the meeting point.'), style: const TextStyle(color: Renk.gri)),
          TextButton.icon(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: _konumuma,
            icon: const Icon(Icons.my_location_rounded),
            label: Text(tx('Bulunduğum yeri kullan', 'Use my current location')),
          ),
          const SizedBox(height: 8),
          TextField(controller: _ad, maxLength: 60, decoration: InputDecoration(labelText: tx('Ad', 'Name'), hintText: tx('Ör. Okulun bahçesi', 'e.g. School yard'))),
          TextField(controller: _not, maxLength: 200, maxLines: 2, decoration: InputDecoration(labelText: tx('Not (isteğe bağlı)', 'Note (optional)'))),
          const SizedBox(height: 12),
          BusyButton(label: tx('Kaydet', 'Save'), onPressed: _kaydet),
        ]),
      );
}
