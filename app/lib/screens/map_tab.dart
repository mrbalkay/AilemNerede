import 'dart:math';

import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/models.dart';
import '../l10n/dil.dart';
import '../map/aile_haritasi.dart';
import '../map/harita_turu.dart';
import '../map/harita_verisi.dart';
import '../services/location_service.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/afet.dart';
import '../widgets/common.dart';
import '../widgets/kisi_ekle_butonu.dart';
import 'deprem_dudugu_ekrani.dart';
import '../widgets/sos.dart';
import 'afet_ekrani.dart';
import 'circle_screen.dart';
import 'member_screen.dart';
import 'onboarding_screens.dart';

const _turkiye = LatLng(39.0, 35.0);

/// 3B görünümde eğim (derece)
const _egim = 55.0;

/// Haritada gösterilmesi istenen üye (ör. kaza bildirimine dokunuldu). Harita hazır olup üyenin
/// konumu gelince ona yakınlaşılır ve istek temizlenir.
final haritaOdakIstegi = ValueNotifier<int?>(null);

class MapTab extends StatefulWidget {
  const MapTab({super.key});

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> {
  MapLibreMapController? _c;
  bool _hazir = false;
  // Uydu ve hibritte 3B binalar yok: kayıtlı tür uyduysa düz açılır
  bool _ucb = ucbAcilir(HaritaTuruSecimi.secili.value);
  double _yon = 0;

  /// Kamera konumlar değiştikçe herkesi (ya da seçilen üyeyi) izler; kullanıcı haritayı elle
  /// oynatınca bırakır, "Herkesi göster" / "Beni göster" ya da üyeye dokunmak yeniden başlatır.
  final _takip = HaritaTakibi();
  int? _takipCemberi;

  /// Uygulama öne gelince harita, gelen ilk yeni veriyle yeniden sığdırılır
  late final AppLifecycleListener _yasamDongusu;

  // Haritaya en son verilen veriler: değişmediyse yeniden gönderilmez
  Object? _sonUyeler;
  Object? _sonYerler;
  Future<void> _sira = Future.value();

  /// Haritada şu an çizili üye konumları (kayan işaret buradan başlar)
  Map<int, LatLng> _gosterilen = {};
  int _kaydirma = 0;

  static Map<int, LatLng> _konumlar(List<Member> uyeler) => {
        for (final m in uyeler)
          if (m.location != null) m.id: LatLng(m.location!.lat, m.location!.lng),
      };

  @override
  void initState() {
    super.initState();
    // Hemen yeniden çizilmez: eldeki (eski) konumlarla bir sığdırma, ardından öne gelme turunun
    // getirdiği yeni konumlarla ikinci bir sığdırma olmasın. Sıradaki veri (AppState öne gelince
    // hemen yeniler) kamerayı bir kez ayarlar.
    _yasamDongusu = AppLifecycleListener(onResume: _takip.yenidenBasla);
    haritaOdakIstegi.addListener(_odakIstegi);
  }

  @override
  void dispose() {
    haritaOdakIstegi.removeListener(_odakIstegi);
    _yasamDongusu.dispose();
    _c?.onFeatureTapped.remove(_dokunuldu);
    _c?.removeListener(_kameraDinle);
    super.dispose();
  }

  void _haritaHazir(MapLibreMapController c) {
    _c = c;
    c.onFeatureTapped.add(_dokunuldu);
    c.addListener(_kameraDinle);
  }

  /// Kullanıcı haritayı parmağıyla kaydırdı/yakınlaştırdı: kendiliğinden izleme ona karışmaz
  void _kameraDinle() {
    if (_c?.cameraMoveReason == CameraMoveReason.gesture) _takip.elleOynatildi();
  }

  Future<void> _stilHazir() async {
    final c = _c;
    if (c == null) return;
    final app = context.read<AppState>();
    final uyeler = app.detail?.members ?? const <Member>[];
    _sonUyeler = app.detail?.members;
    _sonYerler = app.places;
    HaritaKatmani.stilYuklendi(c);
    await HaritaKatmani.yerleriEkle(c, app.places);
    await HaritaKatmani.uyeleriEkle(c, uyeler);
    _gosterilen = _konumlar(uyeler);
    if (!mounted) return;
    // İlk sığdırma build'deki izleme kararıyla yapılır
    setState(() => _hazir = true);
    if (await HaritaTuruSecimi.dogrula() && mounted) showInfo(context, tx('Uydu görüntüsü şu an kullanılamıyor', 'Satellite imagery is unavailable right now'));
  }

  /// Uygulama verisi yenilendikçe haritadaki işaretler güncellenir (istekler sırayla gider)
  void _senkronla(AppState app) {
    final c = _c;
    if (c == null || !_hazir) return;
    final uyeler = app.detail?.members;
    final yerler = app.places;
    if (identical(uyeler, _sonUyeler) && identical(yerler, _sonYerler)) return;
    final uyeDegisti = !identical(uyeler, _sonUyeler);
    final yerDegisti = !identical(yerler, _sonYerler);
    _sonUyeler = uyeler;
    _sonYerler = yerler;
    final no = uyeDegisti ? ++_kaydirma : _kaydirma;
    _sira = _sira.then((_) async {
      try {
        if (yerDegisti) await HaritaKatmani.yerleriGuncelle(c, yerler);
        if (uyeDegisti && no == _kaydirma) await _kaydir(c, uyeler ?? const [], no);
      } catch (e) {
        debugPrint('Harita güncellenemedi: $e');
      }
    });
  }

  /// İşaretler ~1 sn içinde eski yerden yenisine kayar. Bu sırada yeni veri gelirse kaydırma
  /// bırakılır; yenisi o an çizili ara konumdan başlar (işaret ışınlanmaz, geri dönmez).
  Future<void> _kaydir(MapLibreMapController c, List<Member> hedef, int no) async {
    final bas = Map.of(_gosterilen);
    final kayan = hedef.any((m) => m.location != null && kaydirilsinMi(bas[m.id], LatLng(m.location!.lat, m.location!.lng)));
    final kareler = kayan ? 12 : 1;
    for (var i = 1; i <= kareler; i++) {
      if (no != _kaydirma || !mounted) return;
      final ara = araKonumlar(bas, hedef, i / kareler);
      await HaritaKatmani.uyeleriGuncelle(c, ara);
      _gosterilen = _konumlar(ara);
      if (i < kareler) await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }

  void _dokunuldu(Point<double> nokta, LatLng konum, String id, String katman, Annotation? _) {
    if (katman != HaritaKatmani.uyeKatmani) return;
    final d = context.read<AppState>().detail;
    final m = d?.members.where((m) => '${m.id}' == id).firstOrNull;
    if (m != null) _openMember(context, m);
  }

  void _fitAll(CircleDetail d) {
    final c = _c;
    if (c == null || !_hazir) return;
    final pts = d.members.where((m) => m.location != null).map((m) => LatLng(m.location!.lat, m.location!.lng)).toList();
    noktalaraSigdir(c, pts, bosluk: _bosluk, tekNoktaYakinlik: 15.5);
  }

  /// Herkesi göster: izleme herkese döner
  void _herkesiGoster(CircleDetail d) {
    _takip.herkesiGoster(d.members);
    _fitAll(d);
  }

  /// Üyeye yakınlaşır (işaret alt panelin ve sağdaki düğmelerin dışındaki açık alanda kalır)
  /// ve o üye hareket ettikçe kamera onu izler
  void _focus(Member m) {
    final l = m.location;
    final c = _c;
    if (l == null || c == null) return;
    // Odaklanma hemen yapılıyor: aynı konumlar için ikinci bir kamera hareketi (yakınlaşmayı yarıda keser) olmasın
    _takip.uyeyiIzle(m.id, context.read<AppState>().detail?.members);
    noktalaraSigdir(c, [LatLng(l.lat, l.lng)], bosluk: _bosluk, tekNoktaYakinlik: 16.5);
  }

  /// Odak isteği: üye bu çemberde ve konumu varsa ona yakınlaşılır; yoksa veri gelince yeniden denenir
  void _odakIstegi() {
    final id = haritaOdakIstegi.value;
    if (id == null || !mounted || !_hazir) return;
    final m = context.read<AppState>().detail?.members.where((m) => m.id == id && m.location != null).firstOrNull;
    if (m == null) return;
    haritaOdakIstegi.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus(m);
    });
  }

  /// Kameranın sığdırma boşlukları: üst çubuk, sağ düğmeler ve alt panel
  static const _bosluk = EdgeInsets.fromLTRB(60, 140, 100, 320);
  /// Konumlar değişince izleme kararı uygulanır (bir sonraki karede)
  void _izle(CircleDetail d) {
    if (_takipCemberi != d.id) {
      _takipCemberi = d.id;
      _takip.herkesiGoster();
    }
    final h = _takip.konumlarGeldi(d.members);
    if (h == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final hedef = h.uyeKonumu;
      if (hedef == null) {
        _fitAll(d);
      } else {
        // Yakınlık, eğim ve yön korunur; yalnızca merkez üyeye kayar
        _c?.animateCamera(CameraUpdate.newLatLng(hedef));
      }
    });
  }

  void _ucbDegistir() {
    setState(() => _ucb = !_ucb);
    _c?.animateCamera(CameraUpdate.tiltTo(_ucb ? _egim : 0));
  }

  void _kuzey() => _c?.animateCamera(CameraUpdate.bearingTo(0));

  Future<void> _turSec() async {
    final secilen = await showModalBottomSheet<HaritaTuru>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
            child: Align(alignment: Alignment.centerLeft, child: Text(tx('Harita türü', 'Map type'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Renk.deniz))),
          ),
          for (final (tur, ad, simge) in [
            (HaritaTuru.harita, tx('Harita', 'Map'), Icons.map_rounded),
            (HaritaTuru.uydu, tx('Uydu', 'Satellite'), Icons.satellite_alt_rounded),
            (HaritaTuru.hibrit, tx('Hibrit', 'Hybrid'), Icons.layers_rounded),
          ])
            ListTile(
              leading: Icon(simge),
              title: Text(ad),
              trailing: HaritaTuruSecimi.secili.value == tur ? const Icon(Icons.check_rounded, color: Renk.turkuaz) : null,
              onTap: () => Navigator.of(context).pop(tur),
            ),
        ]),
      ),
    );
    if (secilen == null || !mounted) return;
    final oldu = await HaritaTuruSecimi.sec(secilen);
    if (!mounted) return;
    if (!oldu) {
      showInfo(context, tx('Uydu görüntüsü şu an kullanılamıyor', 'Satellite imagery is unavailable right now'));
      return;
    }
    // Uyduda 3B binalar yok: düz görünüme geçilir
    if (secilen != HaritaTuru.harita && _ucb) _ucbDegistir();
  }

  void _kameraDurdu() {
    final p = _c?.cameraPosition;
    if (p == null || !mounted) return;
    final ucb = p.tilt > 5;
    if ((p.bearing - _yon).abs() > 0.5 || ucb != _ucb) {
      setState(() {
        _yon = p.bearing;
        _ucb = ucb;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final d = app.detail;

    if (d != null && _hazir) _izle(d);
    _senkronla(app);
    if (haritaOdakIstegi.value != null) _odakIstegi();
    // Uydu bayrağı kapatıldıysa (ör. ücretli pakete taşındı) harita normal görünüme döner
    if (!app.feature('satellite_map') && HaritaTuruSecimi.secili.value != HaritaTuru.harita) {
      WidgetsBinding.instance.addPostFrameCallback((_) => HaritaTuruSecimi.secili.value = HaritaTuru.harita);
    }

    final sosMembers = d?.members.where((m) => m.sosId != null && !m.isMe).toList() ?? [];
    // Üye paneli kapalıyken yalnızca bir kişi görünür; düğmeler onun hemen üstünde durur
    final kapali = uyePaneliKapali(MediaQuery.textScalerOf(context));
    final dugmeAlti = kapali + 12;
    final mySos = d?.me?.sosId;
    final afet = app.afet;

    return Stack(children: [
      TemelHarita(
        baslangic: CameraPosition(target: _turkiye, zoom: 5.5, tilt: _ucb ? _egim : 0),
        onMapCreated: _haritaHazir,
        onStyleLoaded: _stilHazir,
        onCameraIdle: _kameraDurdu,
        // Sol kenarda, kapalı üye panelinin hemen üstünde
        atifAltBosluk: kapali + 4,
      ),

      // Üst çubuk: çember seçici + paylaşım durumu
      SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: HaritaUstu(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Expanded(child: _CirclePicker(app: app)),
                const SizedBox(width: 8),
                _SharingChip(app: app),
              ]),
              for (final m in sosMembers) ...[
                const SizedBox(height: 8),
                SosBanner(member: m, onShow: () => _focus(m)),
              ],
              if (mySos != null) ...[
                const SizedBox(height: 8),
                MySosBanner(sosId: mySos),
              ],
              // Afet modu: SOS bandının altında
              if (afet != null && d != null) ...[
                const SizedBox(height: 8),
                AfetBandi(
                  kontrol: afet,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AfetEkrani(circleId: d.id))),
                ),
              ],
            ]),
          ),
        ),
      ),

      // Sağ butonlar. Küçük ekranda sütun üst çubuğun altına sığmazsa orantılı küçülür
      // (üstteki düğme durum çubuğunun altına ya da ekran dışına taşmasın).
      Positioned(
        right: 12,
        bottom: dugmeAlti,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: sagSutunYuksekligi(MediaQuery.of(context), alt: dugmeAlti)),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.bottomRight,
            child: HaritaUstu(
              child: Column(children: [
                if (_hazir && app.feature('satellite_map') && HaritaTuruSecimi.uyduAyarli && _c != null && uyduKullanilabilir(_c!)) ...[
                  _RoundButton(icon: Icons.layers_rounded, tooltip: tx('Harita türü', 'Map type'), onTap: _turSec),
                  const SizedBox(height: 10),
                ],
                ValueListenableBuilder(
                  valueListenable: HaritaTuruSecimi.secili,
                  builder: (context, tur, _) => tur != HaritaTuru.harita && _c != null && uyduKullanilabilir(_c!)
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _RoundButton(icon: Icons.view_in_ar_rounded, tooltip: _ucb ? tx('Düz görünüm', 'Flat view') : tx('3B görünüm', '3D view'), secili: _ucb, onTap: _hazir ? _ucbDegistir : null),
                        ),
                ),
                if (_yon.abs() > 0.5) ...[
                  _RoundButton(
                    icon: Icons.navigation_rounded,
                    tooltip: tx('Kuzeye çevir', 'Face north'),
                    donme: -_yon,
                    onTap: _kuzey,
                  ),
                  const SizedBox(height: 10),
                ],
                _RoundButton(icon: Icons.groups_rounded, tooltip: tx('Herkesi göster', 'Show everyone'), onTap: d == null ? null : () => _herkesiGoster(d)),
                const SizedBox(height: 10),
                _RoundButton(
                  icon: Icons.my_location_rounded,
                  tooltip: tx('Beni göster', 'Show me'),
                  onTap: d?.me?.location == null ? null : () => _focus(d!.me!),
                ),
                const SizedBox(height: 14),
                const SosButton(),
                const SizedBox(height: 8),
                // SOS'un altında: çembere kişi ekle (davet kodu sayfası, çember yönetimine girmeden)
                KisiEkleButonu(onTap: d == null ? null : () => showInviteSheet(context, d)),
                const SizedBox(height: 8),
                // Kişi ekle'nin altında: internetsiz de çalışan deprem düdüğü
                const DepremDuduguButonu(),
              ]),
            ),
          ),
        ),
      ),

      // Üye listesi: kapalı akordiyon gibi altta durur (yalnızca bir kişi görünür), yukarı
      // çekilince açılır; bırakınca açık ya da kapalı konuma oturur.
      LayoutBuilder(
        builder: (context, alan) {
          final kapaliOran = (kapali / alan.maxHeight).clamp(0.05, 0.5);
          return DraggableScrollableSheet(
            // Yükseklik değişince (döndürme, klavye) panel yeniden kapalı başlar: kesir yüksekliğe
            // göre olduğundan eski konumu korunsa kapalı panel düğmelerin üstüne taşardı.
            key: ValueKey('uye-paneli-${alan.maxHeight.round()}'),
            initialChildSize: kapaliOran,
            minChildSize: kapaliOran,
            maxChildSize: max(0.75, kapaliOran),
            snap: true,
            builder: (context, scroll) => HaritaUstu(
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                  boxShadow: [BoxShadow(color: Color(0x22000000), blurRadius: 16)],
                ),
                // Material: kişi satırlarına dokununca dalga görünsün
                child: Material(
                  color: Colors.white,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                  clipBehavior: Clip.antiAlias,
                  child: ListView(
                    controller: scroll,
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      Center(
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 10),
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(color: Renk.cizgi, borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                      if (d == null)
                        const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
                      else ...[
                        for (final m in d.members)
                          ListTile(
                            leading: MemberAvatar(name: m.name, color: m.avatarColor, userId: m.id, photoVersion: m.photoVersion, stale: m.location == null || isStale(m.location!.recordedAt), sos: m.sosId != null),
                            // Tek satır: kapalı panel tam bir kişi satırı gösterir ([uyePaneliKapali])
                            title: Text(
                              m.isMe ? tx('${m.name} (sen)', '${m.name} (you)') : m.name,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(memberStatus(m), maxLines: 1, overflow: TextOverflow.ellipsis),
                            trailing: m.batteryLevel != null ? BatteryBadge(level: m.batteryLevel!, charging: m.batteryCharging) : null,
                            onTap: () {
                              _focus(m);
                              _openMember(context, m);
                            },
                          ),
                        if (d.members.length == 1)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                            child: OutlinedButton.icon(
                              onPressed: () => showInviteSheet(context, d),
                              icon: const Icon(Icons.person_add_alt_1_rounded),
                              label: Text(tx('Aileni davet et', 'Invite your family')),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ]);
  }

  /// Aynı dokunuş hem listeye hem alttaki işarete ulaşsa da üye sayfası bir kez açılır
  bool _uyeAciliyor = false;

  Future<void> _openMember(BuildContext context, Member m) async {
    final d = context.read<AppState>().detail;
    if (d == null || _uyeAciliyor) return;
    _uyeAciliyor = true;
    try {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => MemberScreen(circleId: d.id, memberId: m.id)));
    } finally {
      _uyeAciliyor = false;
    }
  }
}

/// Haritanın kendiliğinden izleme kararı (saf Dart: test edilir).
/// Konumlar değiştikçe kamera herkesi ya da seçilen üyeyi izler; kullanıcı haritayı elle
/// oynatınca bırakır ve yeniden başlatılana kadar kameraya dokunmaz.
class HaritaTakibi {
  /// Kullanıcı haritayı parmağıyla oynattı
  bool kullaniciOynatti = false;

  /// İzlenen üye; null ise herkes
  int? izlenen;

  String? _sonImza;

  void elleOynatildi() => kullaniciOynatti = true;

  /// [uyeler] verilirse kamera bu konumlara şimdi ayarlanıyor demektir; aynı konumlar için
  /// [konumlarGeldi] yeniden hareket istemez.
  void herkesiGoster([List<Member>? uyeler]) {
    kullaniciOynatti = false;
    izlenen = null;
    _sonImza = uyeler == null ? null : konumImzasi(uyeler);
  }

  void uyeyiIzle(int uyeId, [List<Member>? uyeler]) {
    kullaniciOynatti = false;
    izlenen = uyeId;
    _sonImza = uyeler == null ? null : konumImzasi(uyeler);
  }

  /// Uygulama öne geldi: elle oynatma unutulur, bir sonraki veriyle kamera yeniden ayarlanır
  void yenidenBasla() {
    kullaniciOynatti = false;
    _sonImza = null;
  }

  /// Üye listesi geldi. Konumlar değiştiyse yapılacak kamera hareketi; değişmediyse ya da
  /// kullanıcı haritayı oynattıysa null.
  TakipHareketi? konumlarGeldi(List<Member> uyeler) {
    final imza = konumImzasi(uyeler);
    if (imza == _sonImza) return null;
    _sonImza = imza;
    if (kullaniciOynatti) return null;
    final id = izlenen;
    if (id != null) {
      final l = uyeler.where((m) => m.id == id).firstOrNull?.location;
      if (l != null) return TakipHareketi(LatLng(l.lat, l.lng));
      // İzlenen üye artık görünmüyor: herkese dönülür
      izlenen = null;
    }
    if (!uyeler.any((m) => m.location != null)) return null;
    return const TakipHareketi(null);
  }

  /// Konumların özeti (~1 m hassasiyet): yalnızca biri yer değiştirince kamera oynar
  static String konumImzasi(List<Member> uyeler) => [
        for (final m in uyeler)
          if (m.location != null) '${m.id}:${m.location!.lat.toStringAsFixed(5)},${m.location!.lng.toStringAsFixed(5)}',
      ].join(';');
}

/// İzleme hareketi: [uyeKonumu] null ise herkese sığdır, değilse o konuma kay
class TakipHareketi {
  const TakipHareketi(this.uyeKonumu);

  final LatLng? uyeKonumu;
}

class _CirclePicker extends StatelessWidget {
  const _CirclePicker({required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 3,
      shadowColor: const Color(0x33000000),
      shape: const StadiumBorder(),
      child: PopupMenuButton<int>(
        tooltip: tx('Çember değiştir', 'Switch circle'),
        onSelected: (id) {
          if (id == -1) {
            Navigator.of(context).pushNamed('/cember-ekle');
          } else {
            app.selectCircle(id);
          }
        },
        itemBuilder: (_) => [
          for (final c in app.circles)
            PopupMenuItem(
              value: c.id,
              child: Row(children: [
                Icon(c.id == app.selectedCircleId ? Icons.radio_button_checked : Icons.radio_button_off, size: 18, color: Renk.deniz),
                const SizedBox(width: 10),
                Expanded(child: Text(c.name)),
              ]),
            ),
          const PopupMenuDivider(),
          PopupMenuItem(value: -1, child: Row(children: [const Icon(Icons.add, size: 18), const SizedBox(width: 10), Text(tx('Çember ekle veya katıl', 'Add or join a circle'))])),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(children: [
            Expanded(
              child: Text(
                app.selectedCircle?.name ?? tx('Çember', 'Circle'),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Renk.deniz),
              ),
            ),
            const Icon(Icons.expand_more_rounded, color: Renk.deniz),
          ]),
        ),
      ),
    );
  }
}

/// Paylaşım sunucuda açık olsa da telefonun konum izni/servisi yoksa konum gitmez
bool paylasimIzniYok(LocationAccess? a) => a == LocationAccess.denied || a == LocationAccess.serviceOff;

String paylasimDurakladiMetni(LocationAccess? a) => a == LocationAccess.serviceOff
    ? tx('Paylaşım duraklatıldı – konum kapalı', 'Sharing paused – location off')
    : tx('Paylaşım duraklatıldı – izin yok', 'Sharing paused – no permission');

/// Ben sekmesi ve harita çipi için ortak izin düzeltme akışı:
/// izin sorulabiliyorsa önce açıklama ekranı (mağaza kuralı; sistem penceresini o açar),
/// sorulamıyorsa uygulama ayarları, konum servisi kapalıysa konum ayarları.
Future<void> konumIzniniDuzelt(BuildContext context, AppState app) async {
  final adim = await LocationService.izinDuzeltmeAdimi();
  if (adim == IzinDuzeltme.yok) return;
  if (adim == IzinDuzeltme.sor) {
    if (!context.mounted) return;
    // Açıklama ekranı rota olarak açılır ve işi bitince kendini kapatır
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PermissionIntroScreen()));
  } else {
    await LocationService.ayarlariAc(adim);
  }
  await app.syncTracking();
}

/// Şeffaflık: kullanıcı paylaşım yapıp yapmadığını her an görür
class _SharingChip extends StatefulWidget {
  const _SharingChip({required this.app});

  final AppState app;

  @override
  State<_SharingChip> createState() => _SharingChipState();
}

class _SharingChipState extends State<_SharingChip> {
  LocationAccess? _access;

  /// Ayarlar'dan dönünce izin değişmiş olabilir
  late final AppLifecycleListener _yasamDongusu;

  @override
  void initState() {
    super.initState();
    _yasamDongusu = AppLifecycleListener(onResume: _izniOku);
    _izniOku();
  }

  @override
  void dispose() {
    _yasamDongusu.dispose();
    super.dispose();
  }

  Future<void> _izniOku() async {
    final a = await LocationService.access();
    if (mounted) setState(() => _access = a);
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final on = app.selectedCircle?.sharingEnabled ?? false;
    final durakladi = on && paylasimIzniYok(_access);
    final renk = durakladi ? Renk.sos : (on ? Renk.simit : Renk.gri);
    return Material(
      color: on && !durakladi ? Renk.deniz : Colors.white,
      elevation: 3,
      shadowColor: const Color(0x33000000),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: durakladi
            ? () async {
                try {
                  await konumIzniniDuzelt(context, app);
                } catch (e) {
                  if (context.mounted) showError(context, e);
                }
                await _izniOku();
              }
            : () => showSharingSheet(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(durakladi ? Icons.location_disabled_rounded : (on ? Icons.location_on_rounded : Icons.location_off_rounded), size: 18, color: renk),
            const SizedBox(width: 6),
            Text(durakladi ? paylasimDurakladiMetni(_access) : (on ? tx('Paylaşıyorsun', 'Sharing') : tx('Paylaşım kapalı', 'Sharing off')),
                style: TextStyle(color: durakladi ? Renk.sos : (on ? Colors.white : Renk.gri), fontWeight: FontWeight.w700, fontSize: 13.5)),
          ]),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.tooltip, required this.onTap, this.secili, this.donme = 0});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  /// Yalnızca açık/kapalı düğmelerde dolu: açıkken koyu zemin
  final bool? secili;

  /// Simgenin derece cinsinden dönüşü (pusula)
  final double donme;

  @override
  Widget build(BuildContext context) {
    final acik = secili ?? false;
    final simge = Icon(icon, color: acik ? Colors.white : Renk.deniz);
    return Material(
      color: acik ? Renk.deniz : Colors.white,
      shape: const CircleBorder(),
      elevation: 3,
      child: Semantics(
        toggled: secili,
        child: IconButton(
          icon: donme == 0 ? simge : Transform.rotate(angle: donme * pi / 180, child: simge),
          tooltip: tooltip,
          onPressed: onTap,
        ),
      ),
    );
  }
}

/// Üye paneli kapalıyken yüksekliği: tutamaç (24) ve bir kişi satırı (iki satırlı liste öğesi,
/// en az 72). Başlık ve alt başlık tek satırdır; satır yükseklikleri Material 3 metin
/// stillerinden (bodyLarge 16 x 1.5, bodyMedium 14 x 1.43), büyük yazıda büyür.
@visibleForTesting
double uyePaneliKapali(TextScaler yazi) => 24 + max(72.0, 16 + 1.5 * yazi.scale(16) + 1.43 * yazi.scale(14)).ceilToDouble();

/// Haritanın sağındaki düğme sütununa ayrılan en büyük yükseklik: sütun alttan [alt]'ta başlar
/// (kapalı üye panelinin üstü), üstte durum çubuğu ve üst çubuk (çember seçici, yaklaşık 72)
/// kalır. Alt gezinme çubuğu (80) ve alt güvenli alan gövdeye dahil değildir. Sütun sığmazsa
/// orantılı küçülür; çok küçük ekranda bile en az 160 bırakılır.
@visibleForTesting
double sagSutunYuksekligi(MediaQueryData mq, {double alt = 108}) =>
    max(160, mq.size.height - mq.padding.bottom - 80 - alt - (mq.padding.top + 72));

/// Konum paylaşımı aç/kapat sayfası (çember bazında)
Future<void> showSharingSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (ctx) => Consumer<AppState>(
      builder: (ctx, app, _) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(tx('Konum paylaşımı', 'Location sharing'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Renk.deniz)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
                tx('Kapattığın çemberdekiler son konumunu ve geçmişini göremez. Paylaşımı kapattığını görürler.',
                    "People in a circle you turn off can't see your last location or history. They can see that you turned sharing off."),
                style: const TextStyle(color: Renk.gri)),
          ),
          for (final c in app.circles)
            SwitchListTile(
              title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(c.sharingEnabled ? tx('Konumun paylaşılıyor', 'Your location is being shared') : tx('Paylaşım kapalı', 'Sharing off')),
              value: c.sharingEnabled,
              onChanged: (v) async {
                try {
                  await app.setSharing(c.id, v);
                } catch (e) {
                  if (ctx.mounted) showError(ctx, e);
                }
              },
            ),
          const SizedBox(height: 12),
        ]),
      ),
    ),
  );
}
