import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../l10n/dil.dart';
import '../theme.dart';

/// Üye avatarı: renkli daire + baş harf. Konumu eskiyse soluk görünür.
class MemberAvatar extends StatelessWidget {
  const MemberAvatar({super.key, required this.name, required this.color, this.size = 44, this.stale = false, this.sos = false});

  final String name;
  final String color;
  final double size;
  final bool stale;
  final bool sos;

  @override
  Widget build(BuildContext context) {
    final c = Renk.hex(color);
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
      child: CircleAvatar(
        backgroundColor: stale ? Color.lerp(c, Colors.grey, 0.55) : c,
        child: Text(
          initialOf(name),
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.4),
        ),
      ),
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
String timeAgo(DateTime? t) {
  if (t == null) return tx('bilinmiyor', 'unknown');
  final d = DateTime.now().difference(t);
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

/// Üyenin durum satırı: "📍 Okul · 5 dk önce" / "Hareket halinde · şimdi"
String memberStatus(Member m) {
  if (!m.sharingEnabled && !m.isMe) return tx('Konum paylaşımı kapalı', 'Location sharing off');
  final loc = m.location;
  if (loc == null) return tx('Henüz konum yok', 'No location yet');
  final when = timeAgo(loc.recordedAt);
  if (m.place != null) return '${m.place!.name} · $when';
  if (loc.moving) return tx('Hareket halinde · $when', 'On the move · $when');
  return tx('Güncellendi: $when', 'Updated: $when');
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

/// Sitedeki logo: koyu yeşil konum işareti, içinde beyaz ev ve sarı nokta
/// (server/public/assets/logo.svg ile aynı çizim)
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
    final ev = Path()
      ..moveTo(24, 12.5)
      ..lineTo(14.5, 21)
      ..lineTo(17.2, 21)
      ..lineTo(17.2, 30.5)
      ..lineTo(30.8, 30.5)
      ..lineTo(30.8, 21)
      ..lineTo(33.5, 21)
      ..close();
    canvas.drawPath(pin, Paint()..color = Renk.deniz);
    canvas.drawPath(ev, Paint()..color = Colors.white);
    canvas.drawCircle(const Offset(24, 24.6), 2.6, Paint()..color = Renk.simit);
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
