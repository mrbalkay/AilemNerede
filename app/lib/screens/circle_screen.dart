import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../api/models.dart';
import '../l10n/dil.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Davet kodunu göster ve paylaş
Future<void> showInviteSheet(BuildContext context, CircleDetail d) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => _InviteSheet(circleId: d.id),
  );
}

class _InviteSheet extends StatelessWidget {
  const _InviteSheet({required this.circleId});

  final int circleId;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final d = app.detail;
    final inv = d?.invite;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tx('${d?.name ?? 'Çember'} davet kodu', '${d?.name ?? 'Circle'} invite code'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Renk.deniz)),
          const SizedBox(height: 6),
          Text(tx('Aile üyen uygulamayı kendi telefonuna kurup bu kodla katılır. Kimse habersizce eklenemez.', 'Your family member installs the app on their own phone and joins with this code. Nobody can be added without knowing.'), style: const TextStyle(color: Renk.gri)),
          const SizedBox(height: 18),
          if (inv == null)
            Text(tx('Geçerli bir davet kodu yok. Yöneticiden yeni kod oluşturmasını iste.', 'There is no valid invite code. Ask an admin to create a new one.'))
          else ...[
            GestureDetector(
              onTap: () {
                Clipboard.setData(ClipboardData(text: inv.code));
                showInfo(context, tx('Kod kopyalandı', 'Code copied'));
              },
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 18),
                decoration: BoxDecoration(
                  color: Renk.turkuazAcik,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Renk.turkuaz, width: 2),
                ),
                alignment: Alignment.center,
                child: Text(inv.code, style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900, letterSpacing: 8, color: Renk.deniz)),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              inv.expiresAt == null
                  ? ''
                  : tx('Son geçerlilik: ${DateFormat('d MMMM HH:mm', Dil.kod).format(inv.expiresAt!)}', 'Expires: ${DateFormat('d MMMM HH:mm', Dil.kod).format(inv.expiresAt!)}'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Renk.gri),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => SharePlus.instance.share(ShareParams(
                subject: tx('Ailem Nerede? daveti', 'Ailem Nerede? invitation'),
                text: tx('${d!.name} çemberine katıl! Ailem Nerede? uygulamasını indir ve şu kodu gir: ${inv.code}\n${inv.url}',
                    'Join the ${d.name} circle! Download the Ailem Nerede? app and enter this code: ${inv.code}\n${inv.url}'),
              )),
              icon: const Icon(Icons.ios_share_rounded),
              label: Text(tx('Daveti paylaş', 'Share invite')),
            ),
          ],
          if (d?.isAdmin == true) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () async {
                try {
                  await app.api.post('/circles/$circleId/invite');
                  await app.refreshDetail();
                } catch (e) {
                  if (context.mounted) showError(context, e);
                }
              },
              child: Text(tx('Yeni kod oluştur (eskisi geçersiz olur)', 'Create new code (the old one stops working)')),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Çember yönetimi: ad, üyeler, roller, ayrılma
class CircleManageScreen extends StatelessWidget {
  const CircleManageScreen({super.key, required this.circleId});

  final int circleId;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (app.selectedCircleId != circleId) {
      WidgetsBinding.instance.addPostFrameCallback((_) => app.selectCircle(circleId));
    }
    final d = app.detail?.id == circleId ? app.detail : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(d?.name ?? tx('Çember', 'Circle')),
        actions: [
          if (d?.isAdmin == true)
            IconButton(icon: const Icon(Icons.edit_rounded), tooltip: tx('Adını değiştir', 'Rename'), onPressed: () => _rename(context, d!)),
        ],
      ),
      body: d == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(children: [
              ListTile(
                leading: const Icon(Icons.person_add_alt_1_rounded),
                title: Text(tx('Üye davet et', 'Invite a member'), style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(d.invite?.code ?? tx('Kod yok', 'No code')),
                onTap: () => showInviteSheet(context, d),
              ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text(tx('Üyeler (${d.members.length})', 'Members (${d.members.length})'), style: const TextStyle(fontWeight: FontWeight.w800, color: Renk.deniz)),
              ),
              for (final m in d.members)
                ListTile(
                  leading: MemberAvatar(name: m.name, color: m.avatarColor, size: 40, userId: m.id, photoVersion: m.photoVersion),
                  title: Text(m.isMe ? tx('${m.name} (sen)', '${m.name} (you)') : m.name),
                  subtitle: Text([
                    m.role == 'admin' ? tx('Yönetici', 'Admin') : tx('Üye', 'Member'),
                    m.sharingEnabled ? tx('Paylaşım açık', 'Sharing on') : tx('Paylaşım kapalı', 'Sharing off'),
                  ].join(' · ')),
                  trailing: d.isAdmin && !m.isMe
                      ? PopupMenuButton<String>(
                          onSelected: (v) => _memberAction(context, d, m, v),
                          itemBuilder: (_) => [
                            PopupMenuItem(value: 'role', child: Text(m.role == 'admin' ? tx('Yöneticilikten çıkar', 'Remove as admin') : tx('Yönetici yap', 'Make admin'))),
                            PopupMenuItem(value: 'remove', child: Text(tx('Çemberden çıkar', 'Remove from circle'))),
                          ],
                        )
                      : null,
                ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.exit_to_app_rounded, color: Renk.sos),
                title: Text(tx('Çemberden ayrıl', 'Leave circle'), style: const TextStyle(color: Renk.sos, fontWeight: FontWeight.w700)),
                onTap: () => _leave(context, d),
              ),
            ]),
    );
  }

  Future<void> _rename(BuildContext context, CircleDetail d) async {
    final c = TextEditingController(text: d.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tx('Çember adı', 'Circle name')),
        content: TextField(controller: c, maxLength: 60, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tx('Vazgeç', 'Cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(tx('Kaydet', 'Save'))),
        ],
      ),
    );
    if (name == null || name.isEmpty || !context.mounted) return;
    final app = context.read<AppState>();
    try {
      await app.api.patch('/circles/${d.id}', {'name': name});
      await app.reloadCircles();
      await app.refreshDetail();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _memberAction(BuildContext context, CircleDetail d, Member m, String action) async {
    final app = context.read<AppState>();
    try {
      if (action == 'role') {
        await app.api.patch('/circles/${d.id}/members/${m.id}', {'role': m.role == 'admin' ? 'member' : 'admin'});
      } else {
        final ok = await _confirm(context, tx('${m.name} çemberden çıkarılsın mı?', 'Remove ${m.name} from the circle?'), tx('Artık bu çemberin konumlarını göremez.', 'They will no longer be able to see this circle\'s locations.'));
        if (!ok) return;
        await app.api.delete('/circles/${d.id}/members/${m.id}');
      }
      await app.refreshDetail();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _leave(BuildContext context, CircleDetail d) async {
    final ok = await _confirm(context, tx('${d.name} çemberinden ayrılmak istiyor musun?', 'Do you want to leave the ${d.name} circle?'), tx('Konumun bu çemberle paylaşılmaz. Tekrar katılmak için yeni davet kodu gerekir.', 'Your location will no longer be shared with this circle. You will need a new invite code to join again.'));
    if (!ok || !context.mounted) return;
    try {
      await context.read<AppState>().leaveCircle(d.id);
      if (context.mounted) Navigator.of(context).pop();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }
}

Future<bool> _confirm(BuildContext context, String title, String body) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tx('Vazgeç', 'Cancel'))),
        TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tx('Evet', 'Yes'), style: const TextStyle(color: Renk.sos))),
      ],
    ),
  );
  return ok == true;
}
