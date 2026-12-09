import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/models.dart';
import '../config.dart';
import '../l10n/dil.dart';
import '../services/foto_onbellegi.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/geri.dart';
import 'harita_stili.dart';
import 'harita_turu.dart';
import 'gecmis.dart';
import 'harita_verisi.dart';
import 'resim_kaydi.dart';

/// Haritanın stilini veren işlev (testler sahtesini verir)
@visibleForTesting
Future<String> Function() haritaStiliYukleyici = varsayilanStilYukleyici;

@visibleForTesting
Future<String> varsayilanStilYukleyici() => HaritaStili.yukle();

/// Uygulamadaki tüm haritaların ortak temeli: MapLibre vektör haritası (eğilebilir, 3B binalı).
class TemelHarita extends StatefulWidget {
  const TemelHarita({
    super.key,
    required this.baslangic,
    required this.onMapCreated,
    required this.onStyleLoaded,
    this.onCameraMove,
    this.onCameraIdle,
    this.egilebilir = true,
    this.kaydirmaIcinde = false,
    this.atifAltBosluk = 0,
  });

  final CameraPosition baslangic;
  final MapCreatedCallback onMapCreated;
  final VoidCallback onStyleLoaded;
  final OnCameraMoveCallback? onCameraMove;
  final VoidCallback? onCameraIdle;

  /// Eğme ve döndürme hareketleri (yer düzenlerken kapalı: iğne tam merkezde kalsın)
  final bool egilebilir;

  /// Harita kaydırılan bir listenin içindeyse dokunuşlar önce haritaya gider
  final bool kaydirmaIcinde;

  /// Atıf yazısının alttan uzaklığı (alt panel varsa üstünde kalsın)
  final double atifAltBosluk;

  @override
  State<TemelHarita> createState() => _TemelHaritaState();
}

/// Denetleyiciden haritanın ekrandaki boyutuna ulaşmak için (kamerayı sığdırırken gerekir)
final _haritalar = Expando<_TemelHaritaState>();

Size? _haritaBoyutu(MapLibreMapController c) {
  final h = _haritalar[c];
  return h != null && h.mounted ? h.context.size : null;
}

/// Haritanın stili uydu katmanını içeriyor mu (harita türü düğmesi buna göre gösterilir)
bool uyduKullanilabilir(MapLibreMapController c) {
  final h = _haritalar[c];
  return h != null && h.mounted && h._stilMetni != null && uyduVar(h._stilMetni!);
}

class _TemelHaritaState extends State<TemelHarita> {
  // Stil bir kez alınır: yeniden çizimde stil değişirse harita baştan yüklenir, katmanlar ve resimler düşer
  late final Future<String> _stil = haritaStiliYukleyici();
  String? _stilMetni;
  MapLibreMapController? _c;
  bool _stilYuklu = false;

  @override
  void initState() {
    super.initState();
    HaritaTuruSecimi.secili.addListener(_turDegisti);
  }

  @override
  void dispose() {
    HaritaTuruSecimi.secili.removeListener(_turDegisti);
    super.dispose();
  }

  /// Stil uydu katmanını içermiyorsa (anahtar yok, stil indirilemedi) her zaman normal harita
  HaritaTuru get _tur => _stilMetni != null && uyduVar(_stilMetni!) ? HaritaTuruSecimi.secili.value : HaritaTuru.harita;

  void _turDegisti() {
    if (!mounted) return;
    setState(() {});
    _turUygula();
  }

  Future<void> _turUygula() async {
    final c = _c, stil = _stilMetni;
    if (c == null || stil == null || !_stilYuklu) return;
    try {
      for (final e in turGorunurlukleri(stil, _tur).entries) {
        await c.setLayerVisibility(e.key, e.value);
      }
    } catch (e) {
      debugPrint('Harita türü uygulanamadı: $e');
    }
  }

  void _olustu(MapLibreMapController c) {
    _haritalar[c] = this;
    _c = c;
    widget.onMapCreated(c);
  }

  void _stilYuklendi() {
    _stilYuklu = true;
    widget.onStyleLoaded();
    if (_tur != HaritaTuru.harita) _turUygula();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: _stil,
      builder: (context, stil) => Stack(children: [
        // Açılan (geri dönülebilen) ekranlarda sol kenar şeridi haritaya değil, sağa çekerek geri dönmeye ayrılır
        GeriKaydirmaKorumasi(
          child: !stil.hasData
              ? const ColoredBox(color: Renk.kagit, child: SizedBox.expand())
              : MapLibreMap(
                  styleString: _stilMetni = stil.data!,
                  initialCameraPosition: widget.baslangic,
                  onMapCreated: _olustu,
                  onStyleLoadedCallback: _stilYuklendi,
                  trackCameraPosition: true,
                  onCameraMove: widget.onCameraMove,
                  onCameraIdle: widget.onCameraIdle,
                  minMaxZoomPreference: const MinMaxZoomPreference(3, 19),
                  compassEnabled: false,
                  logoEnabled: false,
                  // Atıf aşağıda uygulamanın kendi yazısıyla, her platformda aynı yerde görünür
                  attributionEnabled: false,
                  tiltGesturesEnabled: widget.egilebilir,
                  rotateGesturesEnabled: widget.egilebilir,
                  gestureRecognizers: widget.kaydirmaIcinde ? {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)} : null,
                ),
        ),
        Positioned(left: 0, bottom: widget.atifAltBosluk, child: HaritaUstu(child: HaritaAtfi(tur: _tur))),
      ]),
    );
  }
}

/// Haritanın üstündeki öğeler. Web'de harita bir HTML öğesidir ve Flutter'ın üstteki
/// öğelerine gelen dokunuşları da alır (panel sürüklenirken harita kayar, düğmeye basınca
/// alttaki işaret de açılır); bu sarmalayıcı o dokunuşları haritadan keser. Diğer platformlarda etkisizdir.
class HaritaUstu extends StatelessWidget {
  const HaritaUstu({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => kIsWeb ? PointerInterceptor(child: child) : child;
}

/// Harita verisi atfı: küçük ⓘ düğmesi. OpenStreetMap atıf kuralları gereği harita açılınca
/// "© OpenStreetMap katkıcıları" 5 sn görünür, sonra ⓘ içine katlanır. Uydu ve hibritte Esri
/// koşulları gereği "Powered by Esri" sürekli görünür.
class HaritaAtfi extends StatefulWidget {
  const HaritaAtfi({super.key, required this.tur});

  final HaritaTuru tur;

  @override
  State<HaritaAtfi> createState() => _HaritaAtfiState();
}

class _HaritaAtfiState extends State<HaritaAtfi> {
  var _acik = true;
  Timer? _zaman;

  HaritaTuru get tur => widget.tur;

  @override
  void initState() {
    super.initState();
    _zaman = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _acik = false);
    });
  }

  @override
  void dispose() {
    _zaman?.cancel();
    super.dispose();
  }

  void _kaynaklar(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        builder: (context) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tx('Harita kaynakları', 'Map sources'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Renk.deniz)),
              const SizedBox(height: 12),
              Text('© ${AppConfig.mapAttributionText}'),
              if (tur != HaritaTuru.harita) ...[
                const SizedBox(height: 6),
                Text(tx('Uydu görüntüsü: © ${AppConfig.esriAttribution}', 'Satellite imagery: © ${AppConfig.esriAttribution}')),
              ],
              const SizedBox(height: 8),
              TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => launchUrl(Uri.parse('https://www.openstreetmap.org/copyright'), mode: LaunchMode.externalApplication),
                child: Text(tx('OpenStreetMap telif bilgisi', 'OpenStreetMap copyright')),
              ),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Tooltip(
            message: tx('Harita kaynakları', 'Map sources'),
            child: Material(
              color: Colors.white.withValues(alpha: 0.85),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => _kaynaklar(context),
                child: const SizedBox(width: 28, height: 28, child: Icon(Icons.info_outline_rounded, size: 18, color: Renk.gri)),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            child: _acik
                ? Container(
                    margin: const EdgeInsets.only(left: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(4)),
                    child: Text(tx('© OpenStreetMap katkıcıları', '© OpenStreetMap contributors'), style: const TextStyle(fontSize: 10.5, color: Renk.murekkep)),
                  )
                : const SizedBox.shrink(),
          ),
          if (tur != HaritaTuru.harita)
            Container(
              margin: const EdgeInsets.only(left: 4),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(4)),
              child: const Text('Powered by Esri', style: TextStyle(fontSize: 10.5, color: Renk.murekkep)),
            ),
        ]),
      );
}

/// Haritaya konan resimler. Uygulamanın kendi çizimleri: ağdan resim indirilmez.
abstract final class HaritaResmi {
  static const _oran = 3.0;

  static Future<Uint8List> _ciz(double boyut, void Function(Canvas c) ciz) async {
    final kayit = ui.PictureRecorder();
    final c = Canvas(kayit)..scale(_oran);
    ciz(c);
    final px = (boyut * _oran).ceil();
    final resim = await kayit.endRecording().toImage(px, px);
    final veri = await resim.toByteData(format: ui.ImageByteFormat.png);
    resim.dispose();
    return veri!.buffer.asUint8List();
  }

  static void _yazi(Canvas c, String metin, TextStyle stil, Offset merkez) {
    final tp = TextPainter(text: TextSpan(text: metin, style: stil), textDirection: TextDirection.ltr)..layout();
    tp.paint(c, merkez - Offset(tp.width / 2, tp.height / 2));
  }

  /// Üye işareti: MemberAvatar ile aynı görünüm (renkli daire, baş harf, eskiyse soluk, SOS'ta kırmızı halka)
  /// [foto] varsa baş harf yerine profil fotoğrafı dairenin içine kırpılır.
  static Future<Uint8List> uye(Member m, {ui.Image? foto}) => _ciz(56, (c) {
        const o = Offset(28, 27);
        c.drawCircle(o + const Offset(0, 2), 25, Paint()..color = const Color(0x40000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
        c.drawCircle(o, 25, Paint()..color = m.sosId != null ? Renk.sos : Colors.white);
        final renk = Renk.hex(m.avatarColor);
        final eski = m.location == null || isStale(m.location!.recordedAt);
        final yaricap = m.sosId != null ? 21.0 : 22.0;
        if (foto != null) {
          final alan = Rect.fromCircle(center: o, radius: yaricap);
          c.save();
          c.clipPath(Path()..addOval(alan));
          paintImage(canvas: c, rect: alan, image: foto, fit: BoxFit.cover, filterQuality: FilterQuality.medium);
          if (eski) c.drawRect(alan, Paint()..color = Colors.grey.withValues(alpha: 0.55));
          c.restore();
        } else {
          c.drawCircle(o, yaricap, Paint()..color = eski ? Color.lerp(renk, Colors.grey, 0.55)! : renk);
          _yazi(c, m.initial, const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 20), o);
        }
        // Hareket rozeti: sağ altta beyaz daire içinde araç/yürüyüş/koşu/bisiklet simgesi
        final h = hareketRozeti(m);
        if (h != null) {
          const r = Offset(45, 44);
          c.drawCircle(r + const Offset(0, 1), 11, Paint()..color = const Color(0x33000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5));
          c.drawCircle(r, 11, Paint()..color = Colors.white);
          final i = hareketSimgesi(h);
          _yazi(c, String.fromCharCode(i.codePoint), TextStyle(fontFamily: i.fontFamily, package: i.fontPackage, fontSize: 15, color: Renk.deniz), r);
        }
      });

  /// Gidiş yönü oku: üye işaretiyle aynı merkezli saydam tuvalde üst kenarda üçgen. Harita
  /// katmanı resmi yön kadar döndürür; ok işaretin çevresinde gidilen yöne bakar.
  static Future<Uint8List> yonOku() => _ciz(84, (c) {
        // Uç merkezden 41, taban 28 birim uzakta: işaretin (25) ve hareket rozetinin dışında kalır
        final yol = Path()
          ..moveTo(42, 1)
          ..lineTo(51.5, 14)
          ..lineTo(32.5, 14)
          ..close();
        c.drawPath(yol.shift(const Offset(0, 1)), Paint()..color = const Color(0x40000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5));
        c.drawPath(yol, Paint()..color = Renk.deniz);
        c.drawPath(yol, Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round);
      });

  /// Yer simgesi: beyaz daire içinde yer türünün simgesi
  static Future<Uint8List> yer(String ikon) => _ciz(32, (c) {
        const o = Offset(16, 15.5);
        c.drawCircle(o + const Offset(0, 1), 14, Paint()..color = const Color(0x40000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
        c.drawCircle(o, 14, Paint()..color = Colors.white);
        final i = placeIcon(ikon);
        _yazi(c, String.fromCharCode(i.codePoint), TextStyle(fontFamily: i.fontFamily, package: i.fontPackage, fontSize: 18, color: Renk.deniz), o);
      });
}

/// Ortak katmanlar. Kimlikler sabittir; veriler setGeoJsonSource ile yenilenir.
abstract final class HaritaKatmani {
  static const _binalar = 'building-3d';
  static const _kalinYazi = ['Noto Sans Bold'];

  /// Yer alanları binaların altında kalır (3B görünümde binalar üstte)
  static Future<void> yerleriEkle(MapLibreMapController c, List<Place> yerler, {bool simgeler = true}) async {
    await c.addGeoJsonSource('yer-alan', yerAlanlari(yerler));
    await c.addFillLayer('yer-alan', 'yer-alan-dolgu', FillLayerProperties(fillColor: _hex(Renk.turkuaz), fillOpacity: 0.14), belowLayerId: _binalar, enableInteraction: false);
    await c.addLineLayer('yer-alan', 'yer-alan-cizgi', LineLayerProperties(lineColor: _hex(Renk.turkuaz), lineOpacity: 0.7, lineWidth: 1.5), belowLayerId: _binalar, enableInteraction: false);
    if (!simgeler) return;
    await _yerResimleri(c, yerler);
    await c.addGeoJsonSource('yer-simge', yerNoktalari(yerler));
    await c.addSymbolLayer(
      'yer-simge',
      'yer-simge',
      const SymbolLayerProperties(iconImage: ['get', 'ikon'], iconAllowOverlap: true, iconIgnorePlacement: true, iconPitchAlignment: 'viewport'),
      enableInteraction: false,
    );
  }

  static Future<void> yerleriGuncelle(MapLibreMapController c, List<Place> yerler) async {
    await _yerResimleri(c, yerler);
    await c.setGeoJsonSource('yer-alan', yerAlanlari(yerler));
    await c.setGeoJsonSource('yer-simge', yerNoktalari(yerler));
  }

  static final _kayitlar = Expando<ResimKaydi>();

  static ResimKaydi _resimler(MapLibreMapController c) => _kayitlar[c] ??= ResimKaydi();

  /// Stil (yeniden) yüklendi: önceki resimler haritadan düştü. Katmanlar eklenmeden önce çağrılır.
  static void stilYuklendi(MapLibreMapController c) => _resimler(c).sifirla();

  static Future<void> _yerResimleri(MapLibreMapController c, List<Place> yerler) async {
    for (final ikon in yerler.map((y) => y.icon).toSet()) {
      await _resimler(c).ekle('yer-$ikon', () async => c.addImage('yer-$ikon', await HaritaResmi.yer(ikon), false, 3));
    }
  }

  /// Üye işaretleri; adları işaretin altında yazar. Dokunulabilir (katman kimliği: uyeler).
  static const uyeKatmani = 'uyeler';

  static Future<void> uyeleriEkle(MapLibreMapController c, List<Member> uyeler) async {
    await _uyeResimleri(c, uyeler);
    // Doğruluk halkası işaretin altında çizilir
    await c.addGeoJsonSource('uye-dogruluk', dogrulukHalkalari(uyeler));
    await c.addFillLayer('uye-dogruluk', 'uye-dogruluk-dolgu', FillLayerProperties(fillColor: _hex(Renk.turkuaz), fillOpacity: 0.12), enableInteraction: false);
    await c.addLineLayer('uye-dogruluk', 'uye-dogruluk-cizgi', LineLayerProperties(lineColor: _hex(Renk.turkuaz), lineOpacity: 0.4, lineWidth: 1), enableInteraction: false);
    await c.addGeoJsonSource(uyeKatmani, uyeNoktalari(uyeler));
    await c.addSymbolLayer(
      uyeKatmani,
      uyeKatmani,
      SymbolLayerProperties(
        iconImage: const ['get', 'ikon'],
        iconAllowOverlap: true,
        iconIgnorePlacement: true,
        iconPitchAlignment: 'viewport',
        // SOS'taki üye her zaman üstte çizilir
        symbolSortKey: const ['case', ['get', 'sos'], 1, 0],
        textField: const ['get', 'ad'],
        textFont: _kalinYazi,
        textSize: 12,
        textOffset: const [0, 2.5],
        textAnchor: 'top',
        textColor: _hex(Renk.murekkep),
        textHaloColor: '#ffffff',
        textHaloWidth: 1.6,
        textOptional: true,
        textPitchAlignment: 'viewport',
      ),
    );
    // Yön oku işaretin üstünde: rozetle çakışsa da görünür
    await _resimler(c).ekle('yon-oku', () async => c.addImage('yon-oku', await HaritaResmi.yonOku(), false, 3));
    await c.addGeoJsonSource('uye-yon', yonNoktalari(uyeler));
    await c.addSymbolLayer(
      'uye-yon',
      'uye-yon',
      const SymbolLayerProperties(
        iconImage: 'yon-oku',
        iconRotate: ['get', 'yon'],
        iconRotationAlignment: 'map',
        // Eğik görünümde ok ekrana dik kalır (haritaya yatırılırsa işaretin altında kaybolur)
        iconPitchAlignment: 'viewport',
        iconAllowOverlap: true,
        iconIgnorePlacement: true,
      ),
      enableInteraction: false,
    );
  }

  static Future<void> uyeleriGuncelle(MapLibreMapController c, List<Member> uyeler) async {
    await _uyeResimleri(c, uyeler);
    await c.setGeoJsonSource('uye-dogruluk', dogrulukHalkalari(uyeler));
    await c.setGeoJsonSource('uye-yon', yonNoktalari(uyeler));
    await c.setGeoJsonSource(uyeKatmani, uyeNoktalari(uyeler));
  }

  /// Üyenin profil fotoğrafı (yoksa ya da alınamazsa null: baş harf çizilir)
  static Future<ui.Image?> _foto(Member m) async {
    final bayt = await FotoOnbellegi.getir(m.id, m.photoVersion);
    if (bayt == null) return null;
    try {
      final kare = await (await ui.instantiateImageCodec(bayt, targetWidth: 132)).getNextFrame();
      return kare.image;
    } catch (e) {
      debugPrint('Profil fotoğrafı çözülemedi: $e');
      return null;
    }
  }

  static Future<void> _uyeResimleri(MapLibreMapController c, List<Member> uyeler) async {
    for (final m in uyeler.where((m) => m.location != null)) {
      final ad = uyeIkonAdi(m);
      await _resimler(c).ekle(ad, () async {
        final foto = await _foto(m);
        await c.addImage(ad, await HaritaResmi.uye(m, foto: foto), false, 3);
        // Fotoğraf alınamadıysa baş harf geçicidir: sonraki güncellemede yeniden denenir
        if (m.photoVersion != null && foto == null) throw const GeciciResim();
      });
    }
  }

  /// Rota renkleri: araç deniz mavisi, yürüyüş turkuaz, bisiklet simit sarısı, diğer gri
  static final rotaRenkleri = {'arac': Renk.deniz, 'yaya': Renk.turkuaz, 'bisiklet': Renk.simit, 'diger': Renk.gri};

  /// Günlük rota: etkinliğe göre renkli çizgi, başlangıç turkuaz, bitiş simit sarısı nokta;
  /// duraklar beyaz noktalar, kaydırma çubuğunun gösterdiği an koyu nokta.
  static Future<void> rotaEkle(MapLibreMapController c, List<HistoryPoint> noktalar) async {
    await c.addGeoJsonSource('rota', rotaParcalari(noktalar));
    await c.addLineLayer(
      'rota',
      'rota-cizgi',
      LineLayerProperties(
        lineColor: [
          'match',
          ['get', 'tur'],
          'arac', _hex(rotaRenkleri['arac']!),
          'yaya', _hex(rotaRenkleri['yaya']!),
          'bisiklet', _hex(rotaRenkleri['bisiklet']!),
          _hex(rotaRenkleri['diger']!),
        ],
        lineWidth: 4,
        lineCap: 'round',
        lineJoin: 'round',
      ),
      filter: const ['==', ['geometry-type'], 'LineString'],
      enableInteraction: false,
    );
    await c.addCircleLayer(
      'rota',
      'rota-uclar',
      CircleLayerProperties(
        circleRadius: 7,
        circleColor: ['match', ['get', 'uc'], 'bas', _hex(Renk.turkuaz), _hex(Renk.simit)],
        circleStrokeColor: '#ffffff',
        circleStrokeWidth: 3,
        circlePitchAlignment: 'viewport',
      ),
      filter: const ['==', ['geometry-type'], 'Point'],
      enableInteraction: false,
    );
  }

  static Future<void> rotaGuncelle(MapLibreMapController c, List<HistoryPoint> noktalar) =>
      c.setGeoJsonSource('rota', rotaParcalari(noktalar));

  static const _bos = {'type': 'FeatureCollection', 'features': <Map<String, dynamic>>[]};

  static Map<String, dynamic> _noktalar(Iterable<(double, double)> konumlar) => {
        'type': 'FeatureCollection',
        'features': [
          for (final (lat, lng) in konumlar)
            {
              'type': 'Feature',
              'properties': const <String, dynamic>{},
              'geometry': {
                'type': 'Point',
                'coordinates': [lng, lat],
              },
            },
        ],
      };

  /// Duraklar ve kaydırma imleci katmanları (rotanın üstünde)
  static Future<void> gecmisKatmanlariEkle(MapLibreMapController c) async {
    await c.addGeoJsonSource('gecmis-durak', _bos);
    await c.addCircleLayer(
      'gecmis-durak',
      'gecmis-durak',
      CircleLayerProperties(circleRadius: 6, circleColor: '#ffffff', circleStrokeColor: _hex(Renk.deniz), circleStrokeWidth: 3, circlePitchAlignment: 'viewport'),
      enableInteraction: false,
    );
    await c.addGeoJsonSource('gecmis-imlec', _bos);
    await c.addCircleLayer(
      'gecmis-imlec',
      'gecmis-imlec',
      CircleLayerProperties(circleRadius: 8, circleColor: _hex(Renk.deniz), circleStrokeColor: '#ffffff', circleStrokeWidth: 3, circlePitchAlignment: 'viewport'),
      enableInteraction: false,
    );
  }

  static Future<void> duraklariGoster(MapLibreMapController c, List<Durak> duraklar) =>
      c.setGeoJsonSource('gecmis-durak', _noktalar(duraklar.map((d) => (d.lat, d.lng))));

  static Future<void> imleciGoster(MapLibreMapController c, HistoryPoint? p) =>
      c.setGeoJsonSource('gecmis-imlec', p == null ? _bos : _noktalar([(p.lat, p.lng)]));

  static String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
}

/// Kamerayı noktalara, boşluklar dışında kalan alana sığdırır. Tek noktada ya da birbirine çok yakın
/// noktalarda yakınlık [tekNoktaYakinlik] ile sınırlıdır (sokak düzeyini aşmaz). Eğim ve yön korunur.
Future<void> noktalaraSigdir(
  MapLibreMapController c,
  List<LatLng> noktalar, {
  EdgeInsets bosluk = const EdgeInsets.all(40),
  double tekNoktaYakinlik = 15.5,
}) async {
  if (noktalar.isEmpty) return;
  final s = sinirlar(noktalar);
  final boyut = _haritaBoyutu(c);
  if (boyut == null || boyut.isEmpty) {
    // Harita henüz yerleşmedi: sınır koymadan sağlayıcının sığdırması
    await c.animateCamera(s == null
        ? CameraUpdate.newLatLngZoom(noktalar.first, tekNoktaYakinlik)
        : CameraUpdate.newLatLngBounds(s, left: bosluk.left, top: bosluk.top, right: bosluk.right, bottom: bosluk.bottom));
    return;
  }
  final k = sigdirma(
    s ?? LatLngBounds(southwest: noktalar.first, northeast: noktalar.first),
    genislik: boyut.width,
    yukseklik: boyut.height,
    sol: bosluk.left,
    ust: bosluk.top,
    sag: bosluk.right,
    alt: bosluk.bottom,
    yon: c.cameraPosition?.bearing ?? 0,
    enFazlaYakinlik: tekNoktaYakinlik,
  );
  await c.animateCamera(CameraUpdate.newLatLngZoom(k.merkez, k.yakinlik));
}
