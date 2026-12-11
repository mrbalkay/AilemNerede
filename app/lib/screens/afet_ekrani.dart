import 'dart:async';

import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../l10n/dil.dart';
import '../map/aile_haritasi.dart';
import '../services/sms_yedek.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/afet.dart';
import '../widgets/common.dart';
import 'afet_hazirligi_ekrani.dart';
import 'deprem_dudugu_ekrani.dart';

/// Afet ekranı: "İyi misin?" kontrolünün tek ekranı. Kimin ne yanıt verdiği, son konumu, buluşma
/// noktaları ve yakın toplanma alanları tek haritada; kendi durumunu bildirme (İyiyim / Yardım lazım),
/// SMS yedeği, 112 ve afet modunu bitirme.
///
/// Önbellekten anında açılır (son kontrol, buluşma noktaları, toplanma alanları, SMS kişileri),
/// ağ gelince yenilenir; ekran açıkken 30 saniyede bir yenilenir.
class AfetEkrani extends StatefulWidget {
  const AfetEkrani({super.key, required this.circleId});

  final int circleId;

  /// Ekran açıkken yenileme aralığı
  static const yenilemeAraligi = Duration(seconds: 30);

  @override
  State<AfetEkrani> createState() => _AfetEkraniState();
}

class _AfetEkraniState extends State<AfetEkrani> {
  AfetKontrol? _kontrol;
  List<BulusmaNoktasi> _noktalar = const [];
  List<ToplanmaAlani> _alanlar = const [];
  List<SmsKisisi> _kisiler = const [];

  /// İlk yükleme (önbellek + ağ) bitti
  bool _yuklendi = false;

  /// Son yenileme ağa ulaşamadı: önbellekteki bilgiler gösteriliyor
  bool _cevrimdisi = false;
  DateTime? _sonGuncelleme;
  Timer? _zamanlayici;

  final _not = TextEditingController();
  bool _gonderiliyor = false;

  /// Kişi yanıtını değiştirmek istedi (yanıtlamışken düğmeler yeniden görünür)
  bool _degistir = false;

  /// SMS paneli: yanıt sunucuya gidemedi ya da kişi "SMS ile de bildir"e bastı
  bool _smsPaneli = false;
  bool _smsAgHatasi = false;
  bool _smsIyi = true;
  SmsKonumu? _smsKonum;

  MapLibreMapController? _c;
  bool _haritaHazir = false;

  @override
  void initState() {
    super.initState();
    _baslat();
    _zamanlayici = Timer.periodic(AfetEkrani.yenilemeAraligi, (_) => _yenile());
  }

  @override
  void dispose() {
    _zamanlayici?.cancel();
    _not.dispose();
    super.dispose();
  }

  AppState get _app => context.read<AppState>();

  /// Ekranın çemberi seçili çember değilse üye adları bilinmez (bildirimden açılışta seçilir)
  CircleDetail? _detay(AppState app) => app.detail?.id == widget.circleId ? app.detail : null;

  Future<void> _baslat() async {
    final app = _app;
    final cid = widget.circleId;
    // Önbellek: ağ beklemeden
    final sonuclar = await Future.wait<Object?>([
      app.afetOnbellekten(cid),
      app.bulusmaOnbellekten(cid),
      app.toplanmaOnbellekten(),
      SmsKisileri.oku(),
    ]);
    if (!mounted) return;
    setState(() {
      _kontrol ??= sonuclar[0] as AfetKontrol?;
      _noktalar = sonuclar[1] as List<BulusmaNoktasi>;
      _alanlar = (sonuclar[2] as ToplanmaSonucu?)?.areas ?? const [];
      _kisiler = sonuclar[3] as List<SmsKisisi>;
    });
    await _yenile(ilk: true);
  }

  Future<void> _yenile({bool ilk = false}) async {
    final app = _app;
    final cid = widget.circleId;
    try {
      final k = await app.afetYenile(cid);
      if (!mounted) return;
      setState(() {
        _kontrol = k;
        _cevrimdisi = false;
        _sonGuncelleme = DateTime.now();
      });
      if (ilk) {
        // Buluşma noktaları ve toplanma alanları sık değişmez: açılışta bir kez
        unawaited(_ekleriYenile(app));
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _cevrimdisi = e.isNetwork || _cevrimdisi);
    } catch (e) {
      debugPrint('Afet kontrolü yenilenemedi: $e');
    } finally {
      if (mounted && !_yuklendi) setState(() => _yuklendi = true);
    }
    _haritayiGuncelle();
  }

  Future<void> _ekleriYenile(AppState app) async {
    try {
      final n = await app.bulusmaNoktalari(widget.circleId);
      if (mounted) setState(() => _noktalar = n);
    } catch (e) {
      debugPrint('Buluşma noktaları alınamadı: $e');
    }
    final ben = _detay(app)?.me?.location;
    if (ben != null) {
      try {
        final t = await app.toplanmaAlanlari(ben.lat, ben.lng);
        if (mounted) setState(() => _alanlar = t.kapsamVar ? t.areas : const []);
      } catch (e) {
        debugPrint('Toplanma alanları alınamadı: $e');
      }
    }
    _haritayiGuncelle();
  }

  // ---------------- Yanıt ----------------

  Future<void> _yanitla(bool iyi) async {
    final k = _kontrol;
    if (k == null || _gonderiliyor) return;
    setState(() => _gonderiliyor = true);
    // Konum GPS'ten (internet gerekmez), en çok konumBeklemesi kadar beklenir; GPS gecikirse son
    // bilinen konum. Konumsuz da gönderilir.
    final konum = await smsKonumu();
    if (!mounted) return;
    try {
      final yeni = await _app.afetYanitla(widget.circleId, k.id,
          iyi: iyi, not: _not.text, lat: konum?.lat, lng: konum?.lng, dogruluk: konum?.dogruluk);
      if (!mounted) return;
      setState(() {
        if (yeni != null) _kontrol = yeni;
        _degistir = false;
        _cevrimdisi = false;
        _smsPaneli = false;
      });
      showInfo(context, iyi ? tx('Ailene iyi olduğun bildirildi.', 'Your family was told you\'re safe.') : tx('Ailene yardım istediğin bildirildi.', 'Your family was told you need help.'));
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isNetwork) {
        // İnternet yok: SMS yedeği
        setState(() {
          _cevrimdisi = true;
          _smsPaneli = true;
          _smsAgHatasi = true;
          _smsIyi = iyi;
          _smsKonum = konum;
        });
        // Konumsuz açıldıysa arka planda yeniden denenir; gelince SMS metni güncellenir
        if (konum == null) unawaited(_smsKonumunuYenile());
      } else {
        showError(context, e);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _gonderiliyor = false);
    }
  }

  Future<void> _smsIleBildir() async {
    final ben = _detay(_app)?.me;
    final benim = ben == null ? null : _kontrol?.uye(ben.id);
    setState(() {
      _smsPaneli = true;
      _smsAgHatasi = false;
      _smsIyi = !(benim?.yardim ?? false);
    });
    await _smsKonumunuYenile();
  }

  /// SMS metnindeki konum; alınamazsa öncekisi kalır
  Future<void> _smsKonumunuYenile() async {
    final konum = await smsKonumu();
    if (mounted && konum != null) setState(() => _smsKonum = konum);
  }

  String get _smsMetni => smsMetni(
        iyi: _smsIyi,
        not: _not.text,
        konum: _smsKonum,
        bulusma: _noktalar.isEmpty ? null : _noktalar.first.name,
      );

  Future<void> _smsGonder(SmsKisisi k) async {
    final ok = await smsAc(k.telefon, _smsMetni);
    if (!ok && mounted) showInfo(context, tx('Mesaj uygulaması açılamadı.', 'Couldn\'t open the messaging app.'));
  }

  Future<void> _ara112() async {
    final ok = await acilAra();
    if (!ok && mounted) showInfo(context, tx('Arama açılamadı. 112\'yi telefonundan ara.', 'Couldn\'t start the call. Dial 112 from your phone.'));
  }

  Future<void> _bitir() async {
    final k = _kontrol;
    if (k == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tx('Afet modu bitirilsin mi?', 'End emergency mode?')),
        content: Text(tx('Afet modu çemberdeki herkes için kapanır. Yanıt vermeyenler artık sorulmaz.',
            'Emergency mode ends for everyone in the circle. People who haven\'t replied won\'t be asked anymore.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tx('Vazgeç', 'Cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(120, 48)),
            onPressed: () => Navigator.pop(c, true),
            child: Text(tx('Bitir', 'End')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _app.afetBitir(widget.circleId, k.id);
      if (!mounted) return;
      showInfo(context, tx('Afet modu bitirildi.', 'Emergency mode ended.'));
      Navigator.of(context).maybePop();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  // ---------------- Harita ----------------

  void _haritaOlustu(MapLibreMapController c) => _c = c;

  Future<void> _stilHazir() async {
    final c = _c;
    if (c == null) return;
    try {
      for (final k in ['afet-toplanma', 'afet-bulusma', 'afet-deprem', 'afet-uyeler']) {
        await c.addGeoJsonSource(k, _bosKoleksiyon);
      }
      await c.addCircleLayer('afet-deprem', 'afet-deprem', CircleLayerProperties(circleRadius: 10, circleColor: _hex(AfetRenk.bant), circleOpacity: 0.85, circleStrokeColor: '#ffffff', circleStrokeWidth: 2));
      await c.addCircleLayer('afet-toplanma', 'afet-toplanma', CircleLayerProperties(circleRadius: 7, circleColor: _hex(Renk.turkuaz), circleStrokeColor: '#ffffff', circleStrokeWidth: 2));
      await c.addCircleLayer('afet-bulusma', 'afet-bulusma', CircleLayerProperties(circleRadius: 8, circleColor: _hex(Renk.deniz), circleStrokeColor: _hex(Renk.simit), circleStrokeWidth: 3));
      await c.addCircleLayer('afet-uyeler', 'afet-uyeler',
          const CircleLayerProperties(circleRadius: 11, circleColor: ['get', 'renk'], circleStrokeColor: '#ffffff', circleStrokeWidth: 3));
      for (final k in ['afet-toplanma', 'afet-bulusma', 'afet-deprem', 'afet-uyeler']) {
        await c.addSymbolLayer(
          k,
          '$k-ad',
          SymbolLayerProperties(
            textField: const ['get', 'ad'],
            textFont: const ['Noto Sans Bold'],
            textSize: 12,
            textOffset: const [0, 1.4],
            textAnchor: 'top',
            textColor: _hex(Renk.murekkep),
            textHaloColor: '#ffffff',
            textHaloWidth: 1.6,
            textOptional: true,
          ),
          enableInteraction: false,
        );
      }
      _haritaHazir = true;
      await _haritayiGuncelle(sigdir: true);
    } catch (e) {
      debugPrint('Afet haritası kurulamadı: $e');
    }
  }

  Future<void> _haritayiGuncelle({bool sigdir = false}) async {
    final c = _c;
    if (c == null || !_haritaHazir || !mounted) return;
    final d = _detay(_app);
    final k = _kontrol;
    final veri = afetHaritaVerisi(uyeler: d?.members ?? const [], kontrol: k, noktalar: _noktalar, alanlar: _alanlar);
    try {
      for (final e in veri.entries) {
        await c.setGeoJsonSource(e.key, e.value);
      }
      if (sigdir) {
        final pts = [
          for (final f in veri.values.expand((v) => (v['features'] as List).cast<Map<String, dynamic>>()))
            LatLng((f['geometry']['coordinates'] as List)[1] as double, (f['geometry']['coordinates'] as List)[0] as double),
        ];
        await noktalaraSigdir(c, pts, bosluk: const EdgeInsets.all(48), tekNoktaYakinlik: 14);
      }
    } catch (e) {
      debugPrint('Afet haritası güncellenemedi: $e');
    }
  }

  // ---------------- Görünüm ----------------

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final d = _detay(app);
    final k = _kontrol;
    final ben = d?.me;
    final benim = ben == null ? null : k?.uye(ben.id);
    final soruBekliyor = k != null && ben != null && (benim == null || benim.bekliyor);
    final dugmeler = k != null && ben != null && (soruBekliyor || _degistir);

    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          Flexible(child: Text(tx('Afet modu', 'Emergency mode'), overflow: TextOverflow.ellipsis)),
          if (k?.isTest ?? false) ...[const SizedBox(width: 10), const DenemeEtiketi()],
        ]),
      ),
      body: RefreshIndicator(
        onRefresh: _yenile,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
          if (k?.isTest ?? false) ...[
            Row(children: [
              const DenemeEtiketi(buyuk: true),
              const SizedBox(width: 10),
              Expanded(child: Text(tx('Bu bir deneme. Gerçek bir afet bildirimi değil.', 'This is a test. Not a real emergency alert.'), style: const TextStyle(fontWeight: FontWeight.w700, color: AfetRenk.deneme))),
            ]),
            const SizedBox(height: 12),
          ],
          if (_cevrimdisi) ...[_CevrimdisiBandi(sonGuncelleme: _sonGuncelleme), const SizedBox(height: 12)],
          if (k == null)
            _bosDurum()
          else ...[
            _Kart(child: _baslik(k, d)),
            const SizedBox(height: 12),
            if (dugmeler) ...[
              _yanitKarti(soruBekliyor: soruBekliyor, sorulduMu: benim?.asked ?? true),
              const SizedBox(height: 12),
            ] else if (benim != null) ...[
              _kendiDurumum(benim),
              const SizedBox(height: 12),
            ],
          ],
          if (_smsPaneli) ...[_smsKarti(), const SizedBox(height: 12)],
          if (k != null) ...[
            _harita(),
            // Toplanma alanları açık veriden (CC BY 4.0): gösterildikleri yerde kaynak atfı
            for (final at in toplanmaAtiflari(_alanlar))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(at, style: const TextStyle(color: Renk.gri, fontSize: 12.5, fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 12),
            _sayilar(k),
            const SizedBox(height: 4),
            for (final u in _siraliUyeler(d, k)) _UyeSatiri(uye: u.$1, durum: u.$2),
            const SizedBox(height: 12),
          ],
          if (!_smsPaneli)
            OutlinedButton.icon(
              onPressed: _smsIleBildir,
              icon: const Icon(Icons.sms_outlined),
              label: Text(tx('SMS ile de bildir', 'Also tell by SMS')),
            ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const ValueKey('afet-duduk'),
            style: OutlinedButton.styleFrom(foregroundColor: DudukRenk.koyu, side: const BorderSide(color: DudukRenk.koyu, width: 1.5)),
            onPressed: () => depremDuduguAc(context),
            icon: const Icon(Icons.campaign_rounded),
            label: Text(tx('Deprem düdüğü çal', 'Sound the earthquake whistle')),
          ),
          const SizedBox(height: 10),
          Semantics(
            button: true,
            label: tx('112 acil çağrı merkezini ara', 'Call 112 emergency number'),
            excludeSemantics: true,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: Renk.sos, side: const BorderSide(color: Renk.sos, width: 1.5)),
              onPressed: _ara112,
              icon: const Icon(Icons.phone_rounded),
              label: Text(tx("112'yi ara", 'Call 112')),
            ),
          ),
          if (k != null) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48), foregroundColor: Renk.gri),
              onPressed: _bitir,
              icon: const Icon(Icons.stop_circle_outlined),
              label: Text(tx('Afet modunu bitir', 'End emergency mode')),
            ),
          ],
          const SizedBox(height: 12),
          const AfetUyarisi(),
        ]),
      ),
    );
  }

  Widget _bosDurum() => _Kart(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_yuklendi ? tx('Şu an etkin bir afet modu yok.', 'There is no active emergency mode right now.') : tx('Yükleniyor…', 'Loading…'),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Renk.deniz)),
          if (_yuklendi) ...[
            const SizedBox(height: 6),
            Text(tx('Bitirilmiş ya da 24 saati geçmiş olabilir. Afet hazırlığı ekranından aileni yeniden yoklayabilirsin.',
                'It may have ended or be older than 24 hours. You can check on your family again from the preparedness screen.'),
                style: const TextStyle(color: Renk.gri)),
          ],
        ]),
      );

  Widget _baslik(AfetKontrol k, CircleDetail? d) {
    final dep = k.earthquake;
    if (dep != null) return DepremOzeti(deprem: dep);
    final baslatan = d?.members.where((m) => m.id == k.startedBy).firstOrNull;
    final ad = baslatan == null ? tx('Bir aile üyesi', 'A family member') : (baslatan.isMe ? tx('Sen', 'You') : baslatan.name);
    return Row(children: [
      const Icon(Icons.campaign_rounded, color: AfetRenk.bant, size: 32),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tx('$ad başlattı', '$ad started it'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Renk.deniz)),
          if (k.createdAt != null) Text(zamanMetni(k.createdAt!), style: const TextStyle(color: Renk.gri)),
        ]),
      ),
    ]);
  }

  Widget _yanitKarti({required bool soruBekliyor, required bool sorulduMu}) => _Kart(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            soruBekliyor && sorulduMu ? tx('İyi misin?', 'Are you OK?') : tx('Durumunu bildir', 'Tell your family how you are'),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Renk.deniz),
          ),
          const SizedBox(height: 4),
          Text(tx('Yanıtın ailene gösterilir; konum paylaşımın açıksa o anki konumun da.', 'Your reply is shown to your family, and your current location too if you share it.'), style: const TextStyle(color: Renk.gri)),
          const SizedBox(height: 12),
          TextField(
            controller: _not,
            maxLength: 140,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: tx('Kısa not (isteğe bağlı)', 'Short note (optional)'),
              hintText: tx('Ör. Okuldayız, bahçedeyiz', 'e.g. We\'re in the school yard'),
            ),
          ),
          const SizedBox(height: 4),
          Row(children: [
            Expanded(
              child: _BuyukDugme(
                renk: AfetRenk.iyi,
                simge: Icons.check_circle_rounded,
                metin: tx('İyiyim', "I'm safe"),
                anlam: tx('İyiyim: ailene iyi olduğunu bildir', "I'm safe: tell your family you're OK"),
                onTap: _gonderiliyor ? null : () => _yanitla(true),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _BuyukDugme(
                renk: AfetRenk.yardim,
                simge: Icons.sos_rounded,
                metin: tx('Yardım lazım', 'I need help'),
                anlam: tx('Yardım lazım: ailene yardım istediğini bildir', 'I need help: tell your family you need help'),
                onTap: _gonderiliyor ? null : () => _yanitla(false),
              ),
            ),
          ]),
          if (_gonderiliyor) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
        ]),
      );

  Widget _kendiDurumum(AfetUye benim) => _Kart(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tx('Durumun', 'Your status'), style: const TextStyle(color: Renk.gri, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              AfetDurumRozeti(uye: benim),
              if (benim.note != null) Text(benim.note!, style: const TextStyle(color: Renk.murekkep)),
            ]),
          ),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => setState(() {
              _degistir = true;
              _not.text = benim.note ?? '';
            }),
            child: Text(tx('Değiştir', 'Change')),
          ),
        ]),
      );

  Widget _smsKarti() {
    final metin = _smsMetni;
    return _Kart(
      renk: const Color(0xFFFFF4E5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.sms_rounded, color: AfetRenk.bant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _smsAgHatasi ? tx('İnternet yok gibi görünüyor. Durumunu SMS ile bildir', 'You seem to be offline. Tell your status by SMS') : tx('Durumunu SMS ile bildir', 'Tell your status by SMS'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Renk.deniz),
            ),
          ),
          IconButton(
            tooltip: tx('Kapat', 'Close'),
            onPressed: () => setState(() => _smsPaneli = false),
            icon: const Icon(Icons.close_rounded),
          ),
        ]),
        const SizedBox(height: 8),
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: true, icon: const Icon(Icons.check_circle_rounded), label: Text(tx('İyiyim', "I'm safe"))),
            ButtonSegment(value: false, icon: const Icon(Icons.sos_rounded), label: Text(tx('Yardım lazım', 'I need help'))),
          ],
          selected: {_smsIyi},
          onSelectionChanged: (s) => setState(() => _smsIyi = s.first),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: Renk.cizgi)),
          child: SelectableText(metin, style: const TextStyle(color: Renk.murekkep)),
        ),
        if (_smsKonum == null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(tx('Konum alınamadı; mesaj konumsuz gider.', 'Location unavailable; the message will go without it.'), style: const TextStyle(color: Renk.gri, fontSize: 12.5)),
          ),
        const SizedBox(height: 10),
        if (_kisiler.isEmpty)
          Text(tx('SMS kişisi eklemedin. Afet hazırlığı ekranından en fazla 5 kişi ekleyebilirsin.', 'You haven\'t added SMS contacts. You can add up to 5 on the preparedness screen.'),
              style: const TextStyle(color: Renk.murekkep))
        else
          for (final p in _kisiler)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.person_rounded),
              title: Text(p.ad, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(p.telefon),
              trailing: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
                onPressed: () => _smsGonder(p),
                child: Semantics(label: tx('${p.ad} kişisine SMS gönder', 'Send SMS to ${p.ad}'), excludeSemantics: true, child: Text(tx('Gönder', 'Send'))),
              ),
            ),
        TextButton.icon(
          style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () async {
            await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AfetHazirligiEkrani()));
            final k = await SmsKisileri.oku();
            if (mounted) setState(() => _kisiler = k);
          },
          icon: const Icon(Icons.contacts_rounded),
          label: Text(tx('SMS kişilerini düzenle', 'Edit SMS contacts')),
        ),
        Text(tx('SMS ücreti ve şebeke gerekir; şebeke yoksa SMS de gitmeyebilir. Mesajı sen gönderirsin.',
            'SMS needs a mobile network and may cost money; without a network the SMS may not go either. You send the message yourself.'),
            style: const TextStyle(color: Renk.gri, fontSize: 12.5)),
      ]),
    );
  }

  Widget _harita() => Semantics(
        label: tx('Afet haritası: üyeler durum renkleriyle, buluşma noktaları ve toplanma alanları', 'Emergency map: members by status colour, meeting points and assembly areas'),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: 260,
            child: Stack(children: [
              TemelHarita(
                baslangic: const CameraPosition(target: LatLng(39.0, 35.0), zoom: 5),
                onMapCreated: _haritaOlustu,
                onStyleLoaded: _stilHazir,
                kaydirmaIcinde: true,
              ),
              Positioned(right: 8, top: 8, child: HaritaUstu(child: _HaritaAciklamasi(bulusma: _noktalar.isNotEmpty, toplanma: _alanlar.isNotEmpty))),
            ]),
          ),
        ),
      );

  Widget _sayilar(AfetKontrol k) => Wrap(spacing: 8, runSpacing: 6, children: [
        _Sayi(metin: tx('${k.yanitSayisi}/${k.askedCount} yanıt', '${k.yanitSayisi}/${k.askedCount} replied'), renk: Renk.deniz, simge: Icons.forum_rounded),
        _Sayi(metin: tx('${k.safeCount} iyi', '${k.safeCount} safe'), renk: AfetRenk.iyi, simge: Icons.check_circle_rounded),
        _Sayi(metin: tx('${k.helpCount} yardım', '${k.helpCount} need help'), renk: AfetRenk.yardim, simge: Icons.sos_rounded),
        _Sayi(metin: tx('${k.pendingCount} bekleniyor', '${k.pendingCount} waiting'), renk: AfetRenk.bekliyor, simge: Icons.schedule_rounded),
      ]);

  /// Yardım isteyenler önce, sonra yanıt beklenenler, iyiler ve sorulmayanlar
  List<(Member, AfetUye?)> _siraliUyeler(CircleDetail? d, AfetKontrol k) {
    final uyeler = d?.members ?? const <Member>[];
    int sira(AfetUye? u) => u == null ? 4 : (u.yardim ? 0 : (u.asked && u.bekliyor ? 1 : (u.iyi ? 2 : 3)));
    final liste = [for (final m in uyeler) (m, k.uye(m.id))];
    liste.sort((a, b) => sira(a.$2).compareTo(sira(b.$2)));
    return liste;
  }
}

const _bosKoleksiyon = {'type': 'FeatureCollection', 'features': <Map<String, dynamic>>[]};

String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

Map<String, dynamic> _nokta(double lat, double lng, Map<String, dynamic> ozellik) => {
      'type': 'Feature',
      'properties': ozellik,
      'geometry': {
        'type': 'Point',
        'coordinates': [lng, lat],
      },
    };

/// Üyenin afet ekranındaki konumu: yanıtla gönderilen konum son konumdan yeniyse (ya da son konum
/// yoksa) o, değilse son konum. Paylaşımı kapalı üyenin (kendisi değilse) konumu hiç gösterilmez.
({double lat, double lng, DateTime? zaman, bool yanittan})? afetUyeKonumu(Member m, AfetUye? d) {
  if (!(m.sharingEnabled || m.isMe)) return null;
  final son = m.location;
  final yanit = d?.location;
  final yanitZamani = d?.respondedAt;
  final sonZamani = son?.recordedAt;
  final yanitYeni = son == null || (yanitZamani != null && (sonZamani == null || yanitZamani.isAfter(sonZamani)));
  if (yanit != null && yanitYeni) return (lat: yanit.lat, lng: yanit.lng, zaman: yanitZamani, yanittan: true);
  if (son != null) return (lat: son.lat, lng: son.lng, zaman: sonZamani, yanittan: false);
  return null;
}

/// Afet haritasının katman verileri (kaynak kimliği → GeoJSON). Paylaşımı kapalı üyenin konumu
/// gösterilmez. Saf işlev: test edilir.
@visibleForTesting
Map<String, Map<String, dynamic>> afetHaritaVerisi({
  required List<Member> uyeler,
  required AfetKontrol? kontrol,
  required List<BulusmaNoktasi> noktalar,
  required List<ToplanmaAlani> alanlar,
}) {
  Map<String, dynamic> koleksiyon(List<Map<String, dynamic>> f) => {'type': 'FeatureCollection', 'features': f};
  final dep = kontrol?.earthquake;
  return {
    'afet-uyeler': koleksiyon([
      for (final m in uyeler)
        if (afetUyeKonumu(m, kontrol?.uye(m.id)) case final k?)
          _nokta(k.lat, k.lng, {
            'ad': '${m.name} · ${afetDurumu(kontrol?.uye(m.id)).metin}',
            'renk': _hex(afetDurumu(kontrol?.uye(m.id)).renk),
          }),
    ]),
    'afet-bulusma': koleksiyon([for (final n in noktalar) _nokta(n.lat, n.lng, {'ad': tx('Buluşma: ${n.name}', 'Meet: ${n.name}')})]),
    'afet-toplanma': koleksiyon([for (final a in alanlar) _nokta(a.lat, a.lng, {'ad': a.name})]),
    'afet-deprem': koleksiyon([
      if (dep?.lat != null && dep?.lng != null) _nokta(dep!.lat!, dep.lng!, {'ad': 'M${dep.buyuklukMetni}'}),
    ]),
  };
}

class _Kart extends StatelessWidget {
  const _Kart({required this.child, this.renk = Colors.white});

  final Widget child;
  final Color renk;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: renk, borderRadius: BorderRadius.circular(16), border: Border.all(color: Renk.cizgi)),
        child: child,
      );
}

class _CevrimdisiBandi extends StatelessWidget {
  const _CevrimdisiBandi({required this.sonGuncelleme});

  final DateTime? sonGuncelleme;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: const Color(0xFFFFF4E5), borderRadius: BorderRadius.circular(12), border: Border.all(color: AfetRenk.bant)),
          child: Row(children: [
            const Icon(Icons.cloud_off_rounded, color: AfetRenk.bant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                sonGuncelleme == null
                    ? tx('Sunucuya ulaşılamıyor. Son kaydedilen bilgiler gösteriliyor.', 'Can\'t reach the server. Showing the last saved information.')
                    : tx('Sunucuya ulaşılamıyor. Son güncelleme: ${saatMetni(sonGuncelleme!)}', 'Can\'t reach the server. Last update: ${saatMetni(sonGuncelleme!)}'),
                style: const TextStyle(fontWeight: FontWeight.w700, color: Renk.murekkep),
              ),
            ),
          ]),
        ),
      );
}

class _BuyukDugme extends StatelessWidget {
  const _BuyukDugme({required this.renk, required this.simge, required this.metin, required this.anlam, required this.onTap});

  final Color renk;
  final IconData simge;
  final String metin;
  final String anlam;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: onTap != null,
        label: anlam,
        excludeSemantics: true,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: renk,
            minimumSize: const Size.fromHeight(72),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          ),
          onPressed: onTap,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(simge, size: 28),
            const SizedBox(height: 4),
            Text(metin, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
          ]),
        ),
      );
}

class _Sayi extends StatelessWidget {
  const _Sayi({required this.metin, required this.renk, required this.simge});

  final String metin;
  final Color renk;
  final IconData simge;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: renk.withValues(alpha: 0.5))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(simge, size: 16, color: renk),
          const SizedBox(width: 4),
          Text(metin, style: TextStyle(color: renk, fontWeight: FontWeight.w800)),
        ]),
      );
}

class _HaritaAciklamasi extends StatelessWidget {
  const _HaritaAciklamasi({required this.bulusma, required this.toplanma});

  final bool bulusma;
  final bool toplanma;

  @override
  Widget build(BuildContext context) {
    Widget satir(Color renk, String metin) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: renk, shape: BoxShape.circle)),
          const SizedBox(width: 4),
          Text(metin, style: const TextStyle(fontSize: 11, color: Renk.murekkep)),
        ]);
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        satir(AfetRenk.iyi, tx('İyi', 'Safe')),
        satir(AfetRenk.yardim, tx('Yardım lazım', 'Needs help')),
        satir(AfetRenk.bekliyor, tx('Bekleniyor', 'Waiting')),
        if (bulusma) satir(Renk.deniz, tx('Buluşma noktası', 'Meeting point')),
        if (toplanma) satir(Renk.turkuaz, tx('Toplanma alanı', 'Assembly area')),
      ]),
    );
  }
}

class _UyeSatiri extends StatelessWidget {
  const _UyeSatiri({required this.uye, required this.durum});

  final Member uye;
  final AfetUye? durum;

  @override
  Widget build(BuildContext context) {
    final m = uye;
    final d = durum;
    final paylasiyor = m.sharingEnabled || m.isMe;
    final konum = afetUyeKonumu(m, d);
    final satirlar = <String>[
      if (d?.note != null) '“${d!.note}”',
      if (d?.respondedAt case final t?) tx('Yanıt: ${zamanMetni(t)}', 'Replied: ${zamanMetni(t)}'),
      if (!paylasiyor)
        tx('Konum paylaşımı kapalı', 'Location sharing off')
      else if (konum == null)
        tx('Henüz konum yok', 'No location yet')
      else if (konum.yanittan)
        tx('Yanıttaki konum: ${timeAgo(konum.zaman)}', 'Location at reply: ${timeAgo(konum.zaman)}')
      else
        tx('Son konum: ${timeAgo(konum.zaman)}', 'Last location: ${timeAgo(konum.zaman)}'),
      if (d?.distanceKm case final km? when paylasiyor) tx('Depreme ${km.toStringAsFixed(0)} km', '${km.toStringAsFixed(0)} km from the earthquake'),
    ];
    return MergeSemantics(
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        minVerticalPadding: 8,
        leading: MemberAvatar(name: m.name, color: m.avatarColor, userId: m.id, photoVersion: m.photoVersion, stale: konum == null || isStale(konum.zaman), sos: d?.yardim ?? false),
        title: Text(m.isMe ? tx('${m.name} (sen)', '${m.name} (you)') : m.name, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AfetDurumRozeti(uye: d),
          for (final s in satirlar) Text(s),
        ]),
      ),
    );
  }
}
