import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/models.dart';
import '../l10n/dil.dart';
import '../map/yol_tarifi.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'member_screen.dart';

/// Kaza bildiriminin (crash_detected) yeri. Sunucu kazanın konumunu, kişinin konum paylaşımı
/// kapalı olsa da ekler; yoksa ya da başka bir olaysa null.
({double lat, double lng})? kazaYeri(FeedEvent e) {
  if (e.type != 'crash_detected') return null;
  double? sayi(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  final lat = sayi(e.data['lat']), lng = sayi(e.data['lng']);
  return lat == null || lng == null ? null : (lat: lat, lng: lng);
}

/// Çember akışı: kim nereye vardı, kim ayrıldı, SOS, düşük pil...
class FeedTab extends StatefulWidget {
  const FeedTab({super.key});

  @override
  State<FeedTab> createState() => _FeedTabState();
}

class _FeedTabState extends State<FeedTab> {
  List<FeedEvent> _events = [];
  bool _loading = true;
  bool _hasMore = true;
  int? _circleId;
  int _version = -1;

  /// [sessiz]: yeni olay ya da öne gelme üzerine kendiliğinden yenileme; hata gösterilmez,
  /// eldeki liste kalır (bağlantı yokken her yoklamada hata çıkmasın).
  Future<void> _load({bool more = false, bool sessiz = false}) async {
    final app = context.read<AppState>();
    final id = app.selectedCircleId;
    if (id == null) return;
    final before = more && _events.isNotEmpty ? '&before_id=${_events.last.id}' : '';
    try {
      final r = await app.api.get('/circles/$id/events?limit=50$before');
      final list = (r['events'] as List).map((e) => FeedEvent.fromJson(e as Map<String, dynamic>)).toList();
      if (!mounted) return;
      setState(() {
        _events = more ? [..._events, ...list] : list;
        _hasMore = list.length == 50;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        if (!sessiz) showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (_circleId != app.selectedCircleId || _version != app.feedVersion) {
      final ilk = _version == -1 || _circleId != app.selectedCircleId;
      _circleId = app.selectedCircleId;
      _version = app.feedVersion;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load(sessiz: !ilk));
    }
    return Scaffold(
      appBar: AppBar(title: Text(tx('Akış', 'Activity'))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _events.isEmpty
                ? ListView(padding: const EdgeInsets.all(32), children: [
                    const SizedBox(height: 40),
                    const Icon(Icons.notifications_none_rounded, size: 64, color: Renk.turkuaz),
                    const SizedBox(height: 12),
                    Text(tx('Henüz bir şey olmadı', 'Nothing has happened yet'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Renk.deniz)),
                    const SizedBox(height: 6),
                    Text(tx('Yer ekleyince varış ve ayrılışlar burada görünür.', 'Once you add a place, arrivals and departures show up here.'), textAlign: TextAlign.center, style: const TextStyle(color: Renk.gri)),
                  ])
                : ListView.separated(
                    itemCount: _events.length + (_hasMore ? 1 : 0),
                    separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
                    itemBuilder: (context, i) {
                      if (i == _events.length) {
                        return TextButton(onPressed: () => _load(more: true), child: Text(tx('Daha eski olaylar', 'Older events')));
                      }
                      final e = _events[i];
                      final sos = e.type == 'sos' || e.type == 'crash_detected';
                      final yer = kazaYeri(e);
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: sos ? Renk.sos : Renk.turkuazAcik,
                          child: Icon(eventIcon(e.type), color: sos ? Colors.white : Renk.deniz),
                        ),
                        title: Text(e.display, style: TextStyle(fontWeight: sos ? FontWeight.w800 : FontWeight.w600)),
                        subtitle: Text(yer == null ? _when(e.createdAt) : '${_when(e.createdAt)}\n${tx('Kaza yeri: dokun, haritada aç', 'Crash location: tap to open in maps')}'),
                        isThreeLine: yer != null,
                        // Kazanın yeri (kişinin şu anki konumu değil); paylaşım kapalıyken de görünür
                        trailing: yer == null
                            ? null
                            : IconButton(
                                tooltip: tx('Kaza yerine yol tarifi', 'Directions to the crash location'),
                                icon: const Icon(Icons.directions_rounded, color: Renk.sos),
                                onPressed: () => yolTarifiAc(context, yer.lat, yer.lng),
                              ),
                        onTap: yer == null ? null : () => yolTarifiAc(context, yer.lat, yer.lng),
                      );
                    },
                  ),
      ),
    );
  }

  String _when(DateTime? t) {
    if (t == null) return '';
    final now = DateTime.now();
    if (DateUtils.isSameDay(t, now)) return '${tx('Bugün', 'Today')} ${DateFormat.Hm(Dil.kod).format(t)} · ${timeAgo(t)}';
    if (DateUtils.isSameDay(t, now.subtract(const Duration(days: 1)))) return '${tx('Dün', 'Yesterday')} ${DateFormat.Hm(Dil.kod).format(t)}';
    return DateFormat(tx('d MMMM EEEE HH:mm', 'EEEE, MMMM d, HH:mm'), Dil.kod).format(t);
  }
}
