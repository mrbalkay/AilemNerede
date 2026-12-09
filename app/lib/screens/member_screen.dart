import 'dart:async';

import 'package:intl/intl.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/models.dart';
import '../l10n/dil.dart';
import '../map/aile_haritasi.dart';
import '../map/gecmis.dart';
import '../map/yol_tarifi.dart';
import '../services/yasam_dongusu.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/geri.dart';
import 'paketler/paketler_ekrani.dart';
import 'paketler/surus_raporu_ekrani.dart';

/// Üye ayrıntısı ve günlük konum geçmişi
class MemberScreen extends StatefulWidget {
  const MemberScreen({super.key, required this.circleId, required this.memberId});

  final int circleId;
  final int memberId;

  @override
  State<MemberScreen> createState() => _MemberScreenState();
}

class _MemberScreenState extends State<MemberScreen> {
  MapLibreMapController? _c;
  bool _hazir = false;
  DateTime _day = DateTime.now();
  List<HistoryPoint> _points = [];
  List<FeedEvent> _events = [];
  List<Durak> _duraklar = [];

  /// Kaydırma çubuğunun gösterdiği an (null: gün sonu)
  DateTime? _an;
  bool _loading = true;
  String? _error;

  /// Sayfa açıkken bugünün rotası ve olayları kendiliğinden yenilenir
  static const yenilemeAraligi = Duration(seconds: 30);
  Timer? _yenileme;
  late final AppLifecycleListener _yasamDongusu;

  /// Haritadaki üye işaretinin en son gösterilen hali
  Member? _sonUye;
  bool _uyeKatmani = false;

  /// Kullanıcı haritayı elle oynattı: sessiz yenilemeler kamerayı oynatmaz
  bool _elleOynatildi = false;

  @override
  void initState() {
    super.initState();
    _load();
    _yenileme = Timer.periodic(yenilemeAraligi, (_) => _sessizYenile());
    _yasamDongusu = AppLifecycleListener(onResume: _sessizYenile);
  }

  @override
  void dispose() {
    _yenileme?.cancel();
    _yasamDongusu.dispose();
    _c?.removeListener(_kameraDinle);
    super.dispose();
  }

  bool get _bugun => DateUtils.isSameDay(_day, DateTime.now());

  /// Bugüne bakılıyorsa rota ve olaylar yeniden yüklenir (eski günler değişmez)
  void _sessizYenile() {
    if (!mounted || !_bugun || !YasamDongusu.onPlanda) return;
    _load(sessiz: true);
  }

  void _haritaOlustu(MapLibreMapController c) {
    _c = c;
    c.addListener(_kameraDinle);
  }

  void _kameraDinle() {
    if (_c?.cameraMoveReason == CameraMoveReason.gesture) _elleOynatildi = true;
  }

  String get _dayStr => DateFormat('yyyy-MM-dd').format(_day);

  // Gün hızlı değiştirilirse yalnızca son isteğin yanıtı gösterilir
  int _istek = 0;

  /// [sessiz]: arka planda yenileme; yükleniyor göstergesi çıkmaz, hata olursa eldeki rota kalır.
  Future<void> _load({bool sessiz = false}) async {
    final no = ++_istek;
    if (!sessiz) {
      _elleOynatildi = false;
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    List<HistoryPoint> points = [];
    List<FeedEvent> events = [];
    String? error;
    try {
      final r = await context.read<AppState>().api.get('/circles/${widget.circleId}/members/${widget.memberId}/history?date=$_dayStr');
      points = (r['points'] as List).map((p) => HistoryPoint.fromJson(p as Map<String, dynamic>)).toList();
      events = (r['events'] as List).map((e) => FeedEvent.fromJson(e as Map<String, dynamic>)).toList();
    } catch (e) {
      error = e.toString();
    }
    if (!mounted || no != _istek) return;
    if (sessiz && error != null) return;
    final app = context.read<AppState>();
    // Duraklar yalnızca uygulamadaki kayıtlı yerlerle adlandırılır; adres için dış servis yok
    final yerler = app.detail?.id == widget.circleId ? app.places : const <Place>[];
    setState(() {
      _points = points;
      _events = events;
      _error = error;
      _loading = false;
      _duraklar = app.feature('history_timeline') ? duraklar(points, yerler) : const [];
      // Sessiz yenilemede kaydırma çubuğunun yeri korunur
      if (!sessiz) _an = null;
    });
    // Yüklenemediyse de haritada önceki günün rotası kalmaz
    _rotayiGoster(sigdir: !sessiz || !_elleOynatildi);
  }

  Future<void> _stilHazir() async {
    final c = _c;
    if (c == null) return;
    await HaritaKatmani.rotaEkle(c, _points);
    await HaritaKatmani.gecmisKatmanlariEkle(c);
    // Üyenin şu anki konumu (haritadaki ile aynı işaret)
    final m = _sonUye;
    await HaritaKatmani.uyeleriEkle(c, [?m]);
    _uyeKatmani = true;
    _hazir = true;
    // Stil yüklenirken gün değiştiyse son rota verilir
    await _rotayiGoster();
  }

  /// Yeni günün rotası haritaya verilir (harita hazır değilse hazır olunca verilir)
  Future<void> _rotayiGoster({bool sigdir = true}) async {
    final c = _c;
    if (c == null || !_hazir || !mounted) return;
    try {
      await HaritaKatmani.rotaGuncelle(c, _points);
      await HaritaKatmani.duraklariGoster(c, _duraklar);
      await HaritaKatmani.imleciGoster(c, null);
    } catch (e) {
      debugPrint('Rota gösterilemedi: $e');
    }
    if (sigdir) _fit();
  }

  /// Kaydırma çubuğu: o andaki konum haritada koyu noktayla gösterilir
  void _anDegisti(DateTime an) {
    setState(() => _an = an);
    final c = _c;
    if (c == null || !_hazir) return;
    HaritaKatmani.imleciGoster(c, andakiNokta(_points, an)).catchError((Object e) => debugPrint('İmleç gösterilemedi: $e'));
  }

  void _duragaGit(Durak d) => _c?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(d.lat, d.lng), 16));

  Widget _zamanCizelgesi() {
    final bas = _points.first.recordedAt!, son = _points.last.recordedAt!;
    final toplam = son.difference(bas).inMinutes.toDouble();
    final an = _an ?? son;
    final nokta = andakiNokta(_points, an);
    final durum = hareketAdi(nokta?.activity);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            '${DateFormat.Hm(Dil.kod).format(an)}${durum == null ? '' : ' · $durum'}',
            style: const TextStyle(fontWeight: FontWeight.w700, color: Renk.deniz),
          ),
        ),
        // Sol kenardaki geri çekme şeridine taşmaz: günün başından sürükleyince ekran kapanmasın
        if (toplam > 0)
          GeriKenarPayi(
            ustBosluk: 8,
            child: Slider(
              value: an.difference(bas).inMinutes.clamp(0, toplam).toDouble(),
              max: toplam,
              label: DateFormat.Hm(Dil.kod).format(an),
              onChanged: (v) => _anDegisti(bas.add(Duration(minutes: v.round()))),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Wrap(spacing: 14, runSpacing: 4, children: [
            for (final (tur, ad) in [('arac', tx('Araç', 'Vehicle')), ('yaya', tx('Yürüyüş', 'Walking')), ('bisiklet', tx('Bisiklet', 'Cycling'))])
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 14, height: 4, decoration: BoxDecoration(color: HaritaKatmani.rotaRenkleri[tur], borderRadius: BorderRadius.circular(2))),
                const SizedBox(width: 6),
                Text(ad, style: const TextStyle(fontSize: 12.5, color: Renk.gri)),
              ]),
          ]),
        ),
      ]),
    );
  }

  void _fit() {
    final c = _c;
    if (c == null) return;
    final l = _bugun ? _sonUye?.location : null;
    final pts = [..._points.map((p) => LatLng(p.lat, p.lng)), if (l != null) LatLng(l.lat, l.lng)];
    if (pts.isEmpty) return;
    noktalaraSigdir(c, pts, tekNoktaYakinlik: 15);
  }

  /// Üyenin konumu değişti: işaret taşınır, bugüne bakılıyorsa rota da yenilenir
  void _uyeDegisti(Member m) {
    final once = _sonUye;
    _sonUye = m;
    if (once == null) return;
    final eskiKonum = once.location;
    final yeniKonum = m.location;
    final konumDegisti = eskiKonum?.lat != yeniKonum?.lat || eskiKonum?.lng != yeniKonum?.lng || eskiKonum?.recordedAt != yeniKonum?.recordedAt;
    final c = _c;
    if (c != null && _uyeKatmani && (konumDegisti || once.sosId != m.sosId)) {
      HaritaKatmani.uyeleriGuncelle(c, [m]).catchError((Object e) => debugPrint('Üye işareti güncellenemedi: $e'));
    }
    if (konumDegisti && _bugun) _load(sessiz: true);
  }

  Future<void> _ping(AppState app) async {
    try {
      await app.api.post('/circles/${widget.circleId}/members/${widget.memberId}/ping');
      if (mounted) showInfo(context, tx('İstek gönderildi. Telefonu açıksa konumu birazdan güncellenir.', 'Request sent. If their phone is on, their location will update shortly.'));
      Future.delayed(const Duration(seconds: 20), () async {
        await app.refreshDetail();
        if (mounted) _load(sessiz: true);
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _directions(Member m) => yolTarifiAc(context, m.location!.lat, m.location!.lng);

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final m = app.detail?.members.where((x) => x.id == widget.memberId).firstOrNull;
    if (m == null) {
      return Scaffold(appBar: AppBar(), body: Center(child: Text(tx('Üye bulunamadı.', 'Member not found.'))));
    }
    if (!identical(m, _sonUye)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _uyeDegisti(m);
      });
      _sonUye ??= m;
    }
    final days = List.generate(7, (i) => DateTime.now().subtract(Duration(days: i)));
    final canSee = m.isMe || m.sharingEnabled;

    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          MemberAvatar(name: m.name, color: m.avatarColor, size: 36, userId: m.id, photoVersion: m.photoVersion),
          const SizedBox(width: 10),
          Expanded(child: Text(m.name, overflow: TextOverflow.ellipsis)),
        ]),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(children: [
              Expanded(child: Text(memberStatus(m), style: const TextStyle(color: Renk.gri, fontSize: 15))),
              if (m.batteryLevel != null) BatteryBadge(level: m.batteryLevel!, charging: m.batteryCharging),
            ]),
          ),
          if (!m.isMe && canSee)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _ping(app),
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(tx('Konumunu güncelle', 'Request location update')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: m.location == null ? null : () => _directions(m),
                    icon: const Icon(Icons.directions_rounded),
                    label: Text(tx('Yol tarifi', 'Directions')),
                  ),
                ),
              ]),
            ),
          if (!canSee)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                  tx('Bu üye konum paylaşımını kapattı. Konumunu ve geçmişini göremezsin.',
                      "This member has turned off location sharing. You can't see their location or history."),
                  style: const TextStyle(fontSize: 16)),
            )
          else ...[
            if (app.feature('driving') && (app.plan.drivingReport || app.feature('premium')))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.directions_car_rounded),
                  label: Text(app.plan.drivingReport ? tx('Sürüş raporu', 'Driving report') : tx('Sürüş raporu · Pro', 'Driving report · Pro')),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => app.plan.drivingReport ? SurusRaporuEkrani(circleId: widget.circleId, uye: m) : const PaketlerEkrani(),
                  )),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
              child: Text(tx('Günlük geçmiş', 'Daily history'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Renk.deniz)),
            ),
            SizedBox(
              height: 44,
              // Gün listesi sol kenardaki geri çekme şeridine kaymaz
              child: GeriKenarPayi(
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final d in days)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          label: Text(_dayLabel(d)),
                          selected: DateFormat('yyyy-MM-dd').format(d) == _dayStr,
                          onSelected: (_) {
                            setState(() => _day = d);
                            _load();
                          },
                        ),
                      ),
                    IconButton(
                      tooltip: tx('Tarih seç', 'Pick a date'),
                      icon: const Icon(Icons.calendar_month_rounded),
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _day,
                          // Pakete göre: ücretsiz 30, Pro 90 gün
                          firstDate: DateTime.now().subtract(Duration(days: app.plan.historyDays)),
                          lastDate: DateTime.now(),
                        );
                        if (picked != null) {
                          setState(() => _day = picked);
                          _load();
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: SizedBox(
                  height: 300,
                  child: Stack(children: [
                    TemelHarita(
                      baslangic: CameraPosition(
                        target: m.location != null ? LatLng(m.location!.lat, m.location!.lng) : const LatLng(39, 35),
                        zoom: m.location != null ? 14 : 5,
                      ),
                      onMapCreated: _haritaOlustu,
                      onStyleLoaded: _stilHazir,
                      kaydirmaIcinde: true,
                    ),
                    if (_loading) const Center(child: CircularProgressIndicator()),
                  ]),
                ),
              ),
            ),
            if (!_loading && _points.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_error ?? tx('Bu gün için konum kaydı yok.', 'No location records for this day.'), style: const TextStyle(color: Renk.gri)),
              ),
            if (_points.length > 1 && app.feature('history_timeline')) _zamanCizelgesi(),
            if (_duraklar.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text(tx('Duraklar', 'Stops'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Renk.deniz)),
              ),
              for (final d in _duraklar)
                ListTile(
                  dense: true,
                  leading: Icon(d.yerAdi != null ? Icons.place_rounded : Icons.pause_circle_outline_rounded, color: Renk.turkuaz),
                  title: Text(durakEtiketi(d)),
                  onTap: () => _duragaGit(d),
                ),
            ],
            if (_points.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Text(
                  '${DateFormat.Hm(Dil.kod).format(_points.first.recordedAt!)} – ${DateFormat.Hm(Dil.kod).format(_points.last.recordedAt!)} · ${tx('${_points.length} nokta', _points.length == 1 ? '1 point' : '${_points.length} points')}',
                  style: const TextStyle(color: Renk.gri),
                ),
              ),
            for (final e in _events)
              ListTile(
                leading: Icon(eventIcon(e.type), color: e.type == 'sos' ? Renk.sos : Renk.turkuaz),
                title: Text(e.display),
                trailing: Text(e.createdAt == null ? '' : DateFormat.Hm(Dil.kod).format(e.createdAt!), style: const TextStyle(color: Renk.gri)),
              ),
          ],
        ],
      ),
    );
  }

  String _dayLabel(DateTime d) {
    final now = DateTime.now();
    if (DateUtils.isSameDay(d, now)) return tx('Bugün', 'Today');
    if (DateUtils.isSameDay(d, now.subtract(const Duration(days: 1)))) return tx('Dün', 'Yesterday');
    return DateFormat(tx('d MMM E', 'E, MMM d'), Dil.kod).format(d);
  }
}

IconData eventIcon(String type) => switch (type) {
      'arrive' => Icons.login_rounded,
      'leave' => Icons.logout_rounded,
      'sos' || 'sos_resolved' || 'sos_cancelled' => Icons.sos_rounded,
      'battery_low' => Icons.battery_alert_rounded,
      'member_joined' => Icons.person_add_alt_1_rounded,
      'member_left' => Icons.person_remove_alt_1_rounded,
      'place_created' => Icons.add_location_alt_rounded,
      'sharing_paused' => Icons.location_off_rounded,
      'sharing_resumed' => Icons.location_on_rounded,
      'crash_detected' => Icons.car_crash_rounded,
      'crash_cancelled' => Icons.health_and_safety_rounded,
      'trip_completed' => Icons.directions_car_rounded,
      'checkin' => Icons.check_circle_rounded,
      _ => Icons.notifications_rounded,
    };
