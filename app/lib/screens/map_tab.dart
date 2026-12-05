import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/models.dart';
import '../config.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/sos.dart';
import 'circle_screen.dart';
import 'member_screen.dart';

const _turkiye = LatLng(39.0, 35.0);

/// Ortak harita katmanı (tile + atıf). Başka ekranlar da kullanır.
List<Widget> baseLayers() => [
      TileLayer(
        urlTemplate: AppConfig.tileUrl,
        userAgentPackageName: 'net.balkay.ailemnerede',
        maxNativeZoom: 19,
      ),
    ];

/// Harita verisi atfı (OpenStreetMap lisansı gereği her haritada görünür)
Widget attribution() => Align(
      alignment: Alignment.bottomLeft,
      child: GestureDetector(
        onTap: () => launchUrl(Uri.parse('https://www.openstreetmap.org/copyright')),
        child: Container(
          margin: const EdgeInsets.all(4),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(4)),
          child: const Text('© ${AppConfig.tileAttribution}', style: TextStyle(fontSize: 10.5, color: Renk.gri)),
        ),
      ),
    );

class MapTab extends StatefulWidget {
  const MapTab({super.key});

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> {
  final _map = MapController();
  bool _didFit = false;
  int? _fittedCircle;

  void _fitAll(CircleDetail d) {
    final pts = d.members.where((m) => m.location != null).map((m) => LatLng(m.location!.lat, m.location!.lng)).toList();
    if (pts.isEmpty) return;
    if (pts.length == 1) {
      _map.move(pts.first, 15);
    } else {
      _map.fitCamera(CameraFit.coordinates(coordinates: pts, padding: const EdgeInsets.fromLTRB(60, 140, 60, 320), maxZoom: 16));
    }
  }

  void _focus(Member m) {
    final l = m.location;
    if (l != null) _map.move(LatLng(l.lat, l.lng), 16);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final d = app.detail;

    if (d != null && (!_didFit || _fittedCircle != d.id)) {
      _didFit = true;
      _fittedCircle = d.id;
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitAll(d));
    }

    final sosMembers = d?.members.where((m) => m.sosId != null && !m.isMe).toList() ?? [];
    final mySos = d?.me?.sosId;

    return Stack(children: [
      FlutterMap(
        mapController: _map,
        options: const MapOptions(initialCenter: _turkiye, initialZoom: 5.5, minZoom: 3, maxZoom: 19),
        children: [
          ...baseLayers(),
          CircleLayer(circles: [
            for (final p in app.places)
              CircleMarker(
                point: LatLng(p.lat, p.lng),
                radius: p.radiusM.toDouble(),
                useRadiusInMeter: true,
                color: Renk.turkuaz.withValues(alpha: 0.12),
                borderColor: Renk.turkuaz.withValues(alpha: 0.6),
                borderStrokeWidth: 1.5,
              ),
          ]),
          MarkerLayer(markers: [
            for (final p in app.places)
              Marker(
                point: LatLng(p.lat, p.lng),
                width: 30,
                height: 30,
                child: Container(
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  child: Icon(placeIcon(p.icon), size: 18, color: Renk.deniz),
                ),
              ),
            for (final m in d?.members ?? <Member>[])
              if (m.location != null)
                Marker(
                  point: LatLng(m.location!.lat, m.location!.lng),
                  width: 56,
                  height: 56,
                  child: GestureDetector(
                    onTap: () => _openMember(context, m),
                    child: MemberAvatar(name: m.name, color: m.avatarColor, size: 50, stale: isStale(m.location!.recordedAt), sos: m.sosId != null),
                  ),
                ),
          ]),
          attribution(),
        ],
      ),

      // Üst çubuk: çember seçici + paylaşım durumu
      SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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

      // Sağ butonlar
      Positioned(
        right: 12,
        bottom: 250,
        child: Column(children: [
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

      // Üye listesi
      DraggableScrollableSheet(
        initialChildSize: 0.28,
        minChildSize: 0.14,
        maxChildSize: 0.75,
        builder: (context, scroll) => Container(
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
                    leading: MemberAvatar(name: m.name, color: m.avatarColor, stale: m.location == null || isStale(m.location!.recordedAt), sos: m.sosId != null),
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
    ]);
  }

  void _openMember(BuildContext context, Member m) {
    final d = context.read<AppState>().detail;
    if (d == null) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => MemberScreen(circleId: d.id, memberId: m.id)));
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
  const _RoundButton({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 3,
      child: IconButton(icon: Icon(icon, color: Renk.deniz), tooltip: tooltip, onPressed: onTap),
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
