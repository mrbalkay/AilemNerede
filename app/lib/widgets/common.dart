import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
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
      Text('%$level', style: TextStyle(fontSize: 12.5, color: color, fontWeight: low ? FontWeight.w700 : FontWeight.w500)),
    ]);
  }
}

/// "şimdi", "5 dk önce", "2 sa önce", "dün", "3 gün önce"
String timeAgo(DateTime? t) {
  if (t == null) return 'bilinmiyor';
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) return 'şimdi';
  if (d.inMinutes < 60) return '${d.inMinutes} dk önce';
  if (d.inHours < 24) return '${d.inHours} sa önce';
  if (d.inDays == 1) return 'dün';
  return '${d.inDays} gün önce';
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

const placeIconLabels = {
  'home': 'Ev',
  'school': 'Okul',
  'work': 'İş',
  'gym': 'Spor',
  'shop': 'Alışveriş',
  'family': 'Akraba',
  'park': 'Park',
  'hospital': 'Sağlık',
  'pin': 'Diğer',
};

/// Üyenin durum satırı: "📍 Okul · 5 dk önce" / "Hareket halinde · şimdi"
String memberStatus(Member m) {
  if (!m.sharingEnabled && !m.isMe) return 'Konum paylaşımı kapalı';
  final loc = m.location;
  if (loc == null) return 'Henüz konum yok';
  final when = timeAgo(loc.recordedAt);
  if (m.place != null) return '${m.place!.name} · $when';
  if (loc.moving) return 'Hareket halinde · $when';
  return 'Güncellendi: $when';
}

void showError(BuildContext context, Object e) {
  final msg = e is ApiException ? e.message : 'Bir hata oluştu. Lütfen tekrar deneyin.';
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

class Brand extends StatelessWidget {
  const Brand({super.key, this.size = 56});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: Renk.deniz, borderRadius: BorderRadius.circular(size * 0.3)),
      child: Icon(Icons.home_rounded, color: Renk.simit, size: size * 0.55),
    );
  }
}
