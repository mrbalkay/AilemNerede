import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'map_tab.dart';

/// Üye ayrıntısı ve günlük konum geçmişi
class MemberScreen extends StatefulWidget {
  const MemberScreen({super.key, required this.circleId, required this.memberId});

  final int circleId;
  final int memberId;

  @override
  State<MemberScreen> createState() => _MemberScreenState();
}

class _MemberScreenState extends State<MemberScreen> {
  final _map = MapController();
  DateTime _day = DateTime.now();
  List<HistoryPoint> _points = [];
  List<FeedEvent> _events = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String get _dayStr => DateFormat('yyyy-MM-dd').format(_day);

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await context.read<AppState>().api.get('/circles/${widget.circleId}/members/${widget.memberId}/history?date=$_dayStr');
      _points = (r['points'] as List).map((p) => HistoryPoint.fromJson(p as Map<String, dynamic>)).toList();
      _events = (r['events'] as List).map((e) => FeedEvent.fromJson(e as Map<String, dynamic>)).toList();
      WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
    } catch (e) {
      _error = e.toString();
      _points = [];
      _events = [];
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _fit() {
    if (_points.isEmpty) return;
    final pts = _points.map((p) => LatLng(p.lat, p.lng)).toList();
    if (pts.length == 1) {
      _map.move(pts.first, 15);
    } else {
      _map.fitCamera(CameraFit.coordinates(coordinates: pts, padding: const EdgeInsets.all(40), maxZoom: 16));
    }
  }

  Future<void> _ping(AppState app) async {
    try {
      await app.api.post('/circles/${widget.circleId}/members/${widget.memberId}/ping');
      if (mounted) showInfo(context, 'İstek gönderildi. Telefonu açıksa konumu birazdan güncellenir.');
      Future.delayed(const Duration(seconds: 20), app.refreshDetail);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _directions(Member m) {
    final l = m.location!;
    final ios = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    final url = ios
        ? 'https://maps.apple.com/?daddr=${l.lat},${l.lng}'
        : 'https://www.google.com/maps/dir/?api=1&destination=${l.lat},${l.lng}';
    launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final m = app.detail?.members.where((x) => x.id == widget.memberId).firstOrNull;
    if (m == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('Üye bulunamadı.')));
    }
    final days = List.generate(7, (i) => DateTime.now().subtract(Duration(days: i)));
    final canSee = m.isMe || m.sharingEnabled;

    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          MemberAvatar(name: m.name, color: m.avatarColor, size: 36),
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
                    label: const Text('Konumunu güncelle'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: m.location == null ? null : () => _directions(m),
                    icon: const Icon(Icons.directions_rounded),
                    label: const Text('Yol tarifi'),
                  ),
                ),
              ]),
            ),
          if (!canSee)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Bu üye konum paylaşımını kapattı. Konumunu ve geçmişini göremezsin.', style: TextStyle(fontSize: 16)),
            )
          else ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 24, 16, 8),
              child: Text('Günlük geçmiş', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Renk.deniz)),
            ),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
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
                    tooltip: 'Tarih seç',
                    icon: const Icon(Icons.calendar_month_rounded),
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _day,
                        firstDate: DateTime.now().subtract(const Duration(days: 30)),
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
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: SizedBox(
                  height: 300,
                  child: Stack(children: [
                    FlutterMap(
                      mapController: _map,
                      options: MapOptions(
                        initialCenter: m.location != null ? LatLng(m.location!.lat, m.location!.lng) : const LatLng(39, 35),
                        initialZoom: m.location != null ? 14 : 5,
                      ),
                      children: [
                        ...baseLayers(),
                        PolylineLayer(polylines: [
                          if (_points.length > 1)
                            Polyline(points: _points.map((p) => LatLng(p.lat, p.lng)).toList(), strokeWidth: 4, color: Renk.deniz),
                        ]),
                        MarkerLayer(markers: [
                          if (_points.isNotEmpty) _dot(_points.first, Renk.turkuaz),
                          if (_points.length > 1) _dot(_points.last, Renk.simit),
                        ]),
                        attribution(),
                      ],
                    ),
                    if (_loading) const Center(child: CircularProgressIndicator()),
                  ]),
                ),
              ),
            ),
            if (!_loading && _points.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_error ?? 'Bu gün için konum kaydı yok.', style: const TextStyle(color: Renk.gri)),
              ),
            if (_points.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Text(
                  '${DateFormat.Hm('tr').format(_points.first.recordedAt!)} – ${DateFormat.Hm('tr').format(_points.last.recordedAt!)} · ${_points.length} nokta',
                  style: const TextStyle(color: Renk.gri),
                ),
              ),
            for (final e in _events)
              ListTile(
                leading: Icon(eventIcon(e.type), color: e.type == 'sos' ? Renk.sos : Renk.turkuaz),
                title: Text(e.display),
                trailing: Text(e.createdAt == null ? '' : DateFormat.Hm('tr').format(e.createdAt!), style: const TextStyle(color: Renk.gri)),
              ),
          ],
        ],
      ),
    );
  }

  Marker _dot(HistoryPoint p, Color c) => Marker(
        point: LatLng(p.lat, p.lng),
        width: 18,
        height: 18,
        child: Container(decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3))),
      );

  String _dayLabel(DateTime d) {
    final now = DateTime.now();
    if (DateUtils.isSameDay(d, now)) return 'Bugün';
    if (DateUtils.isSameDay(d, now.subtract(const Duration(days: 1)))) return 'Dün';
    return DateFormat('d MMM E', 'tr').format(d);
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
      _ => Icons.notifications_rounded,
    };
