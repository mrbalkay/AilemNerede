import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/models.dart';
import '../l10n/dil.dart';
import '../map/aile_haritasi.dart';
import '../map/harita_verisi.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/geri.dart';

class PlacesTab extends StatelessWidget {
  const PlacesTab({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: Text(tx('Yerler', 'Places'))),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Renk.deniz,
        foregroundColor: Colors.white,
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlaceEditScreen())),
        icon: const Icon(Icons.add_location_alt_rounded),
        label: Text(tx('Yer ekle', 'Add place')),
      ),
      body: RefreshIndicator(
        onRefresh: app.refreshPlaces,
        child: app.places.isEmpty
            ? ListView(padding: const EdgeInsets.all(28), children: [
                const SizedBox(height: 40),
                const Icon(Icons.location_city_rounded, size: 64, color: Renk.turkuaz),
                const SizedBox(height: 16),
                Text(tx('Ev, okul, kurs gibi yerleri ekle', 'Add places like home, school or practice'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Renk.deniz)),
                const SizedBox(height: 8),
                Text(tx('Çemberindeki biri bu yerlere vardığında veya ayrıldığında bildirim alırsın.', "You'll get a notification when someone in your circle arrives at or leaves these places."), textAlign: TextAlign.center, style: const TextStyle(color: Renk.gri, fontSize: 16)),
              ])
            : ListView(padding: const EdgeInsets.only(bottom: 100), children: [
                for (final p in app.places)
                  ListTile(
                    leading: CircleAvatar(backgroundColor: Renk.turkuazAcik, child: Icon(placeIcon(p.icon), color: Renk.deniz)),
                    title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(_alertText(p)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlaceEditScreen(place: p))),
                  ),
              ]),
      ),
    );
  }

  String _alertText(Place p) {
    if (p.notifyArrive && p.notifyLeave) return tx('Varış ve ayrılış bildirimi açık · ${p.radiusM} m', 'Arrival and departure alerts on · ${p.radiusM} m');
    if (p.notifyArrive) return tx('Yalnızca varış bildirimi · ${p.radiusM} m', 'Arrival alerts only · ${p.radiusM} m');
    if (p.notifyLeave) return tx('Yalnızca ayrılış bildirimi · ${p.radiusM} m', 'Departure alerts only · ${p.radiusM} m');
    return tx('Bildirimler kapalı · ${p.radiusM} m', 'Alerts off · ${p.radiusM} m');
  }
}

/// Yer ekle/düzenle: haritayı kaydır, merkezdeki iğne yerin konumu olur.
class PlaceEditScreen extends StatefulWidget {
  const PlaceEditScreen({super.key, this.place});

  final Place? place;

  @override
  State<PlaceEditScreen> createState() => _PlaceEditScreenState();
}

class _PlaceEditScreenState extends State<PlaceEditScreen> {
  MapLibreMapController? _c;
  bool _hazir = false;
  bool _cizimSuruyor = false;
  bool _cizimBekliyor = false;
  late final _name = TextEditingController(text: widget.place?.name ?? '');
  late String _icon = widget.place?.icon ?? 'home';
  late double _radius = (widget.place?.radiusM ?? 150).toDouble();
  late bool _arrive = widget.place?.notifyArrive ?? true;
  late bool _leave = widget.place?.notifyLeave ?? true;
  late LatLng _center;

  @override
  void initState() {
    super.initState();
    final p = widget.place;
    final me = context.read<AppState>().detail?.me?.location;
    _center = p != null ? LatLng(p.lat, p.lng) : (me != null ? LatLng(me.lat, me.lng) : const LatLng(41.0082, 28.9784));
  }

  /// Düzenlenen yerin alanı: iğnenin bulunduğu merkez ve seçili yarıçap
  Place get _taslak => Place(
        id: widget.place?.id ?? 0,
        circleId: 0,
        name: '',
        icon: _icon,
        lat: _center.latitude,
        lng: _center.longitude,
        radiusM: _radius.round(),
        notifyArrive: _arrive,
        notifyLeave: _leave,
      );

  Future<void> _stilHazir() async {
    final c = _c;
    if (c == null) return;
    HaritaKatmani.stilYuklendi(c);
    await HaritaKatmani.yerleriEkle(c, [_taslak], simgeler: false);
    _hazir = true;
    _alaniCiz(); // stil yüklenirken harita kaydırıldıysa
  }

  /// Alan çizimi kamera hareketine yetişsin diye birleştirilir: aynı anda en çok bir istek gider,
  /// sürerken gelen değişiklikler bittiğinde son hâliyle bir kez daha çizilir.
  Future<void> _alaniCiz() async {
    final c = _c;
    if (c == null || !_hazir) return;
    if (_cizimSuruyor) {
      _cizimBekliyor = true;
      return;
    }
    _cizimSuruyor = true;
    try {
      do {
        _cizimBekliyor = false;
        await c.setGeoJsonSource('yer-alan', yerAlanlari([_taslak]));
      } while (_cizimBekliyor && mounted);
    } catch (e) {
      debugPrint('Yer alanı çizilemedi: $e');
    } finally {
      _cizimSuruyor = false;
    }
  }

  void _kameraOynadi(CameraPosition p) {
    setState(() => _center = p.target);
    _alaniCiz();
  }

  void _kameraDurdu() {
    final t = _c?.cameraPosition?.target;
    if (t != null && mounted) setState(() => _center = t);
    _alaniCiz();
  }

  Future<void> _save() async {
    final app = context.read<AppState>();
    final name = _name.text.trim().isEmpty ? (placeIconLabels[_icon] ?? tx('Yer', 'Place')) : _name.text.trim();
    final body = {'name': name, 'icon': _icon, 'lat': _center.latitude, 'lng': _center.longitude, 'radius_m': _radius.round()};
    int id;
    if (widget.place == null) {
      final r = await app.api.post('/circles/${app.selectedCircleId}/places', body);
      id = (r['place'] as Map<String, dynamic>)['id'] as int;
    } else {
      id = widget.place!.id;
      await app.api.patch('/places/$id', body);
    }
    await app.api.put('/places/$id/alerts', {'notify_arrive': _arrive, 'notify_leave': _leave});
    await app.refreshPlaces();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tx('Yer silinsin mi?', 'Delete this place?')),
        content: Text(tx('"${widget.place!.name}" çemberdeki herkes için silinir.', '"${widget.place!.name}" will be deleted for everyone in the circle.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tx('Vazgeç', 'Cancel'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: Renk.sos, minimumSize: const Size(100, 44)), onPressed: () => Navigator.pop(c, true), child: Text(tx('Sil', 'Delete'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final app = context.read<AppState>();
    try {
      await app.api.delete('/places/${widget.place!.id}');
      await app.refreshPlaces();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.place == null ? tx('Yer ekle', 'Add place') : tx('Yeri düzenle', 'Edit place')),
        actions: [if (widget.place != null) IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline_rounded), tooltip: tx('Sil', 'Delete'))],
      ),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        SizedBox(
          height: 320,
          child: Stack(alignment: Alignment.center, children: [
            TemelHarita(
              baslangic: CameraPosition(target: _center, zoom: 15),
              onMapCreated: (c) => _c = c,
              onStyleLoaded: _stilHazir,
              onCameraMove: _kameraOynadi,
              onCameraIdle: _kameraDurdu,
              egilebilir: false,
              kaydirmaIcinde: true,
            ),
            const IgnorePointer(child: Padding(padding: EdgeInsets.only(bottom: 36), child: Icon(Icons.location_on, size: 44, color: Renk.deniz))),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(tx('Haritayı kaydırarak iğneyi yerin üstüne getir.', 'Move the map to put the pin on the place.'), style: const TextStyle(color: Renk.gri)),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(controller: _name, maxLength: 60, decoration: InputDecoration(labelText: tx('Yerin adı', 'Place name'), hintText: tx('Ör. Ev, Okul, Anneannem', "E.g. Home, School, Grandma's"), counterText: '')),
        ),
        // Yatay liste ve kaydırıcı sol kenardaki geri çekme şeridine taşmaz (oradan sürükleyince ekran kapanırdı)
        SizedBox(
          height: 48,
          child: GeriKenarPayi(
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final e in placeIconLabels.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    avatar: Icon(placeIcon(e.key), size: 18),
                    label: Text(e.value),
                    selected: _icon == e.key,
                    onSelected: (_) => setState(() => _icon = e.key),
                  ),
                ),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text(tx('Yarıçap: ${_radius.round()} m', 'Radius: ${_radius.round()} m'), style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        GeriKenarPayi(
          child: Slider(
            value: _radius,
            min: 50,
            max: 1000,
            divisions: 19,
            label: '${_radius.round()} m',
            onChanged: (v) {
              setState(() => _radius = v);
              _alaniCiz();
            },
          ),
        ),
        SwitchListTile(title: Text(tx('Biri vardığında bana bildir', 'Notify me when someone arrives')), value: _arrive, onChanged: (v) => setState(() => _arrive = v)),
        SwitchListTile(title: Text(tx('Biri ayrıldığında bana bildir', 'Notify me when someone leaves')), value: _leave, onChanged: (v) => setState(() => _leave = v)),
        Padding(padding: const EdgeInsets.all(16), child: BusyButton(label: tx('Kaydet', 'Save'), onPressed: _save)),
      ]),
    );
  }
}
