import 'dart:math';

import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/models.dart';
import '../map/aile_haritasi.dart';
import '../map/harita_turu.dart';
import '../map/harita_verisi.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/sos.dart';
import 'circle_screen.dart';
import 'member_screen.dart';

const _turkiye = LatLng(39.0, 35.0);

/// 3B görünümde eğim (derece)
const _egim = 55.0;

class MapTab extends StatefulWidget {
  const MapTab({super.key});

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> {
  MapLibreMapController? _c;
  bool _hazir = false;
  bool _didFit = false;
  int? _fittedCircle;
  // Uydu ve hibritte 3B binalar yok: kayıtlı tür uyduysa düz açılır
  bool _ucb = ucbAcilir(HaritaTuruSecimi.secili.value);
  double _yon = 0;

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
  void dispose() {
    _c?.onFeatureTapped.remove(_dokunuldu);
    super.dispose();
  }

  void _haritaHazir(MapLibreMapController c) {
    _c = c;
    c.onFeatureTapped.add(_dokunuldu);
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
    setState(() => _hazir = true);
    final d = app.detail;
    if (d != null) _fitAll(d);
    if (await HaritaTuruSecimi.dogrula() && mounted) showInfo(context, 'Uydu görüntüsü şu an kullanılamıyor');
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

  /// Üyeye yakınlaşır; işaret alt panelin ve sağdaki düğmelerin dışındaki açık alanda kalır
  void _focus(Member m) {
    final l = m.location;
    final c = _c;
    if (l == null || c == null) return;
    noktalaraSigdir(c, [LatLng(l.lat, l.lng)], bosluk: _bosluk, tekNoktaYakinlik: 16.5);
  }

  /// Kameranın sığdırma boşlukları: üst çubuk, sağ düğmeler ve alt panel
  static const _bosluk = EdgeInsets.fromLTRB(60, 140, 100, 320);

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
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, 6),
            child: Align(alignment: Alignment.centerLeft, child: Text('Harita türü', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Renk.deniz))),
          ),
          for (final (tur, ad, simge) in const [
            (HaritaTuru.harita, 'Harita', Icons.map_rounded),
            (HaritaTuru.uydu, 'Uydu', Icons.satellite_alt_rounded),
            (HaritaTuru.hibrit, 'Hibrit', Icons.layers_rounded),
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
      showInfo(context, 'Uydu görüntüsü şu an kullanılamıyor');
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

    if (d != null && _hazir && (!_didFit || _fittedCircle != d.id)) {
      _didFit = true;
      _fittedCircle = d.id;
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitAll(d));
    }
    _senkronla(app);
    // Uydu bayrağı kapatıldıysa (ör. ücretli pakete taşındı) harita normal görünüme döner
    if (!app.feature('satellite_map') && HaritaTuruSecimi.secili.value != HaritaTuru.harita) {
      WidgetsBinding.instance.addPostFrameCallback((_) => HaritaTuruSecimi.secili.value = HaritaTuru.harita);
    }

    final sosMembers = d?.members.where((m) => m.sosId != null && !m.isMe).toList() ?? [];
    final mySos = d?.me?.sosId;

    return Stack(children: [
      TemelHarita(
        baslangic: CameraPosition(target: _turkiye, zoom: 5.5, tilt: _ucb ? _egim : 0),
        onMapCreated: _haritaHazir,
        onStyleLoaded: _stilHazir,
        onCameraIdle: _kameraDurdu,
        // Sağdaki düğmelerle aynı yükseklikte, sol kenarda: alt panelin üstünde kalır
        atifAltBosluk: 250,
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
            ]),
          ),
        ),
      ),

      // Sağ butonlar
      Positioned(
        right: 12,
        bottom: 250,
        child: HaritaUstu(
          child: Column(children: [
            if (_hazir && app.feature('satellite_map') && HaritaTuruSecimi.uyduAyarli && _c != null && uyduKullanilabilir(_c!)) ...[
              _RoundButton(icon: Icons.layers_rounded, tooltip: 'Harita türü', onTap: _turSec),
              const SizedBox(height: 10),
            ],
            ValueListenableBuilder(
              valueListenable: HaritaTuruSecimi.secili,
              builder: (context, tur, _) => tur != HaritaTuru.harita && _c != null && uyduKullanilabilir(_c!)
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _RoundButton(icon: Icons.view_in_ar_rounded, tooltip: _ucb ? 'Düz görünüm' : '3B görünüm', secili: _ucb, onTap: _hazir ? _ucbDegistir : null),
                    ),
            ),
            if (_yon.abs() > 0.5) ...[
              _RoundButton(
                icon: Icons.navigation_rounded,
                tooltip: 'Kuzeye çevir',
                donme: -_yon,
                onTap: _kuzey,
              ),
              const SizedBox(height: 10),
            ],
            _RoundButton(icon: Icons.groups_rounded, tooltip: 'Herkesi göster', onTap: d == null ? null : () => _fitAll(d)),
            const SizedBox(height: 10),
            _RoundButton(
              icon: Icons.my_location_rounded,
              tooltip: 'Beni göster',
              onTap: d?.me?.location == null ? null : () => _focus(d!.me!),
            ),
            const SizedBox(height: 14),
            const SosButton(),
          ]),
        ),
      ),

      // Üye listesi
      DraggableScrollableSheet(
        initialChildSize: 0.28,
        minChildSize: 0.14,
        maxChildSize: 0.75,
        builder: (context, scroll) => HaritaUstu(
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              boxShadow: [BoxShadow(color: Color(0x22000000), blurRadius: 16)],
            ),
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
                      title: Text(m.isMe ? '${m.name} (sen)' : m.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(memberStatus(m)),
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
                        label: const Text('Aileni davet et'),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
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
        tooltip: 'Çember değiştir',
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
          const PopupMenuItem(value: -1, child: Row(children: [Icon(Icons.add, size: 18), SizedBox(width: 10), Text('Çember ekle veya katıl')])),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(children: [
            Expanded(
              child: Text(
                app.selectedCircle?.name ?? 'Çember',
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

/// Şeffaflık: kullanıcı paylaşım yapıp yapmadığını her an görür
class _SharingChip extends StatelessWidget {
  const _SharingChip({required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    final on = app.selectedCircle?.sharingEnabled ?? false;
    return Material(
      color: on ? Renk.deniz : Colors.white,
      elevation: 3,
      shadowColor: const Color(0x33000000),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => showSharingSheet(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(on ? Icons.location_on_rounded : Icons.location_off_rounded, size: 18, color: on ? Renk.simit : Renk.gri),
            const SizedBox(width: 6),
            Text(on ? 'Paylaşıyorsun' : 'Paylaşım kapalı',
                style: TextStyle(color: on ? Colors.white : Renk.gri, fontWeight: FontWeight.w700, fontSize: 13.5)),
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

/// Konum paylaşımı aç/kapat sayfası (çember bazında)
Future<void> showSharingSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (ctx) => Consumer<AppState>(
      builder: (ctx, app, _) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Konum paylaşımı', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Renk.deniz)),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Kapattığın çemberdekiler son konumunu ve geçmişini göremez. Paylaşımı kapattığını görürler.',
                style: TextStyle(color: Renk.gri)),
          ),
          for (final c in app.circles)
            SwitchListTile(
              title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(c.sharingEnabled ? 'Konumun paylaşılıyor' : 'Paylaşım kapalı'),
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
