import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../services/foto_onbellegi.dart';
import '../services/hareket.dart';
import '../l10n/dil.dart';
import '../theme.dart';

/// Üye avatarı: renkli daire + baş harf. Konumu eskiyse soluk görünür.
class MemberAvatar extends StatelessWidget {
  const MemberAvatar({
    super.key,
    required this.name,
    required this.color,
    this.size = 44,
    this.stale = false,
    this.sos = false,
    this.userId,
    this.photoVersion,
  });

  final String name;
  final String color;
  final double size;
  final bool stale;
  final bool sos;

  /// İkisi de doluysa profil fotoğrafı gösterilir (yüklenene kadar baş harf)
  final int? userId;
  final int? photoVersion;

  Widget _bas(Color c) => CircleAvatar(
        backgroundColor: stale ? Color.lerp(c, Colors.grey, 0.55) : c,
        child: Text(
          initialOf(name),
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.4),
        ),
      );

  Widget _foto(Uint8List bayt) {
    final resim = CircleAvatar(backgroundColor: Colors.white, backgroundImage: MemoryImage(bayt));
    return stale ? ColorFiltered(colorFilter: ColorFilter.mode(Colors.grey.withValues(alpha: 0.55), BlendMode.srcATop), child: resim) : resim;
  }

  @override
  Widget build(BuildContext context) {
    final c = Renk.hex(color);
    final id = userId;
    Widget ic = _bas(c);
    if (id != null && photoVersion != null) {
      final hazir = FotoOnbellegi.hazir(id, photoVersion);
      ic = hazir != null
          ? _foto(hazir)
          : FutureBuilder<Uint8List?>(
              future: FotoOnbellegi.getir(id, photoVersion),
              builder: (context, s) => s.data != null ? _foto(s.data!) : _bas(c),
            );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: sos ? Renk.sos : Colors.white, width: sos ? 3 : 2.5),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2))],
      ),
      padding: const EdgeInsets.all(1.5),
      child: ic,
    );
  }
}

class BatteryBadge extends StatelessWidget {
  const BatteryBadge({super.key, required this.level, this.charging = false});

  final int level;
  final bool charging;

  @override
  Widget build(BuildContext context) {
    final low = level <= 15 && !charging;
    final icon = charging
        ? Icons.battery_charging_full
        : level > 80
            ? Icons.battery_full
            : level > 50
                ? Icons.battery_5_bar
                : level > 20
                    ? Icons.battery_3_bar
                    : Icons.battery_1_bar;
    final color = low ? Renk.sos : Renk.gri;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 16, color: color),
      Text(tx('%$level', '$level%'), style: TextStyle(fontSize: 12.5, color: color, fontWeight: low ? FontWeight.w700 : FontWeight.w500)),
    ]);
  }
}

/// "şimdi", "5 dk önce", "2 sa önce", "dün", "3 gün önce"
String timeAgo(DateTime? t, {DateTime? simdi}) {
  if (t == null) return tx('bilinmiyor', 'unknown');
  final d = (simdi ?? DateTime.now()).difference(t);
  if (d.inSeconds < 60) return tx('şimdi', 'now');
  if (d.inMinutes < 60) return tx('${d.inMinutes} dk önce', '${d.inMinutes} min ago');
  if (d.inHours < 24) return tx('${d.inHours} sa önce', '${d.inHours} hr ago');
  if (d.inDays == 1) return tx('dün', 'yesterday');
  return tx('${d.inDays} gün önce', '${d.inDays} days ago');
}

bool isStale(DateTime? t) => t == null || DateTime.now().difference(t).inMinutes > 60;

IconData placeIcon(String icon) => switch (icon) {
      'home' => Icons.home_rounded,
      'school' => Icons.school_rounded,
      'work' => Icons.work_rounded,
      'gym' => Icons.fitness_center_rounded,
      'shop' => Icons.shopping_bag_rounded,
      'family' => Icons.family_restroom_rounded,
      'park' => Icons.park_rounded,
      'hospital' => Icons.local_hospital_rounded,
      _ => Icons.place_rounded,
    };

/// Getter: dil değişince etiketler de değişsin
Map<String, String> get placeIconLabels => {
      'home': tx('Ev', 'Home'),
      'school': tx('Okul', 'School'),
      'work': tx('İş', 'Work'),
      'gym': tx('Spor', 'Gym'),
      'shop': tx('Alışveriş', 'Shopping'),
      'family': tx('Akraba', 'Relatives'),
      'park': tx('Park', 'Park'),
      'hospital': tx('Sağlık', 'Health'),
      'pin': tx('Diğer', 'Other'),
    };

IconData hareketSimgesi(Hareket h) => switch (h) {
      Hareket.driving => Icons.directions_car_rounded,
      Hareket.walking => Icons.directions_walk_rounded,
      Hareket.running => Icons.directions_run_rounded,
      Hareket.cycling => Icons.directions_bike_rounded,
      _ => Icons.circle,
    };

/// Hareket durumunun gösterildiği en eski konum: daha eskisinde "x dk önce görüldü" yazar
const durumTazelik = Duration(minutes: 15);

bool konumTaze(MemberLocation? l, {DateTime? simdi}) =>
    l?.recordedAt != null && (simdi ?? DateTime.now()).difference(l!.recordedAt!) <= durumTazelik;

/// Araçta hızın gösterildiği en düşük hız (km/sa)
const _hizGosterimEsigi = 10;

/// Hareket durumunun kısa adı (geçmiş kaydırma çubuğunda); bilinmiyorsa null
String? hareketAdi(Hareket? h) => switch (h) {
      Hareket.driving => tx('Araçta', 'Driving'),
      Hareket.walking => tx('Yürüyor', 'Walking'),
      Hareket.running => tx('Koşuyor', 'Running'),
      Hareket.cycling => tx('Bisiklette', 'Cycling'),
      Hareket.still => tx('Duruyor', 'Still'),
      _ => null,
    };

/// Üyenin durum satırı: "Araçta · 62 km/sa", "Yürüyor · şimdi", "Okul · 08:10'dan beri", "25 dk önce görüldü"
String memberStatus(Member m, {DateTime? simdi}) {
  if (!m.sharingEnabled && !m.isMe) return tx('Konum paylaşımı kapalı', 'Location sharing off');
  final loc = m.location;
  if (loc == null) return tx('Henüz konum yok', 'No location yet');
  final when = timeAgo(loc.recordedAt, simdi: simdi);
  if (!konumTaze(loc, simdi: simdi)) return tx('$when görüldü', 'seen $when');
  switch (loc.activity) {
    case Hareket.driving:
      final kmsa = loc.speed == null ? 0 : (loc.speed! * 3.6).round();
      return kmsa >= _hizGosterimEsigi ? tx('Araçta · $kmsa km/sa', 'Driving · $kmsa km/h') : tx('Araçta · $when', 'Driving · $when');
    case Hareket.walking:
      return tx('Yürüyor · $when', 'Walking · $when');
    case Hareket.running:
      return tx('Koşuyor · $when', 'Running · $when');
    case Hareket.cycling:
      return tx('Bisiklette · $when', 'Cycling · $when');
    default:
      break;
  }
  if (m.place != null) {
    final since = m.place!.since;
    return since != null ? '${m.place!.name} · ${saatBeri(since.toLocal())}' : '${m.place!.name} · $when';
  }
  if (loc.activity == null && loc.moving) return tx('Hareket halinde · $when', 'On the move · $when');
  return tx('Güncellendi: $when', 'Updated: $when');
}

/// "08:10'dan beri", "14:45'ten beri": ek, saatin okunuşunun son sözcüğüne göre (on'dan, beş'ten)
String saatBeri(DateTime t) {
  String iki(int n) => n.toString().padLeft(2, '0');
  if (Dil.ingilizce) return 'since ${iki(t.hour)}:${iki(t.minute)}';
  // Okunuşun son sözcüğü: dakika varsa dakikanın, yoksa saatin birler ya da onlar basamağı
  final n = t.minute != 0 ? t.minute : t.hour;
  const birler = ['dan', 'den', 'den', 'ten', 'ten', 'ten', 'dan', 'den', 'den', 'dan'];
  const onlar = ['dan', 'dan', 'den', 'dan', 'tan', 'den'];
  final ek = n % 10 != 0 || n == 0 ? birler[n % 10] : onlar[n ~/ 10];
  return "${iki(t.hour)}:${iki(t.minute)}'$ek beri";
}

void showError(BuildContext context, Object e) {
  final msg = e is ApiException ? e.message : tx('Bir hata oluştu. Lütfen tekrar deneyin.', 'Something went wrong. Please try again.');
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
}

void showInfo(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
}

/// Basit yükleniyor durumlu buton
class BusyButton extends StatefulWidget {
  const BusyButton({super.key, required this.label, required this.onPressed, this.outlined = false});

  final String label;
  final Future<void> Function()? onPressed;
  final bool outlined;

  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _run() async {
    if (_busy || widget.onPressed == null) return;
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = _busy
        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
        : Text(widget.label);
    final onPressed = widget.onPressed == null ? null : _run;
    return widget.outlined
        ? OutlinedButton(onPressed: onPressed, child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(widget.label))
        : FilledButton(onPressed: onPressed, child: child);
  }
}

/// Logo ("Sıcak yuva"): derin geçişli konum işareti, içinde yumuşak köşeli beyaz ev ve
/// pencerede sıcak ışık (server/public/assets/logo.svg ve tool/simgeler.js ile aynı çizim)
class Brand extends StatelessWidget {
  const Brand({super.key, this.size = 56});

  final double size;

  @override
  Widget build(BuildContext context) =>
      Semantics(label: 'Ailem Nerede?', image: true, child: CustomPaint(size: Size.square(size), painter: _LogoPainter()));
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // Logo 48 birimlik kutuda, işaret 2-46 aralığını kaplar
    final k = size.width / 44;
    canvas.scale(k);
    canvas.translate(-2, -2);
    final pin = Path()
      ..moveTo(24, 3)
      ..cubicTo(13.5, 3, 6, 10.8, 6, 20.6)
      ..cubicTo(6, 33.4, 24, 46, 24, 46)
      ..cubicTo(24, 46, 42, 33.4, 42, 20.6)
      ..cubicTo(42, 10.8, 34.5, 3, 24, 3)
      ..close();
    // Yumuşak köşeli ev (SVG yolu: M24 11.2c.55 0 1.1.18 1.55.56l7.07 5.95 ...)
    final ev = Path()
      ..moveTo(24, 11.2)
      ..cubicTo(24.55, 11.2, 25.1, 11.38, 25.55, 11.76)
      ..lineTo(32.62, 17.71)
      ..cubicTo(33.18, 18.21, 33.5, 18.89, 33.5, 19.63)
      ..lineTo(33.5, 27.8)
      ..arcToPoint(const Offset(31.33, 29.97), radius: const Radius.circular(2.17))
      ..lineTo(16.67, 29.97)
      ..arcToPoint(const Offset(14.5, 27.8), radius: const Radius.circular(2.17))
      ..lineTo(14.5, 19.63)
      ..cubicTo(14.5, 18.89, 14.82, 18.2, 15.38, 17.71)
      ..lineTo(22.45, 11.76)
      ..cubicTo(22.9, 11.38, 23.45, 11.2, 24, 11.2)
      ..close();
    canvas.drawPath(
      pin,
      Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF0E5C55), Renk.deniz]).createShader(const Rect.fromLTWH(6, 3, 36, 43)),
    );
    canvas.drawPath(ev, Paint()..color = Colors.white);
    const pencere = Offset(24, 22.1);
    canvas.drawCircle(
      pencere,
      3.45,
      Paint()..shader = const RadialGradient(colors: [Color(0xFFFFE08A), Renk.simit]).createShader(Rect.fromCircle(center: pencere, radius: 3.45)),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Uygulama açılırken gösterilen ekran. Yerel açılış ekranıyla (Android, iOS, web)
/// aynı görsel ve aynı boyutta olduğu için geçişte kayma olmaz.
class SplashView extends StatelessWidget {
  const SplashView({super.key});

  @override
  Widget build(BuildContext context) => const ColoredBox(
        color: Renk.turkuaz,
        child: Center(
          child: Image(image: AssetImage('assets/marka/acilis.png'), width: 240, height: 176, semanticLabel: 'Ailem Nerede?'),
        ),
      );
}
