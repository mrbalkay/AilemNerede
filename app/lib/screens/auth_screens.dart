import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../services/push.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final reason = context.watch<AppState>().signOutMessage;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Brand(),
              if (reason != null) ...[
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: const Color(0xFFFDECEC), borderRadius: BorderRadius.circular(12)),
                  child: Text(reason, style: const TextStyle(color: Color(0xFF8A1C20), fontSize: 15, height: 1.4)),
                ),
              ],
              const Spacer(),
              const Text(
                'Okula vardı mı?\nSormadan bil.',
                style: TextStyle(fontSize: 40, height: 1.02, fontWeight: FontWeight.w900, color: Renk.deniz, letterSpacing: -1),
              ),
              const SizedBox(height: 16),
              const Text(
                'Ailen birbirinin konumunu tek haritada görür. Herkes paylaştığını her zaman görür ve istediği an kapatabilir.',
                style: TextStyle(fontSize: 17, color: Renk.gri, height: 1.45),
              ),
              const Spacer(),
              FilledButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RegisterScreen())),
                child: const Text('Hesap oluştur'),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LoginScreen())),
                child: const Text('Giriş yap'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Giriş yap')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(labelText: 'E-posta'),
              validator: (v) => (v ?? '').contains('@') ? null : 'E-posta adresinizi girin',
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _password,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: const InputDecoration(labelText: 'Şifre'),
              validator: (v) => (v ?? '').isEmpty ? 'Şifrenizi girin' : null,
            ),
            const SizedBox(height: 24),
            BusyButton(
              label: 'Giriş yap',
              onPressed: () async {
                if (!_form.currentState!.validate()) return;
                await context.read<AppState>().login(_email.text.trim(), _password.text);
                if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
              },
            ),
            TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ForgotPasswordScreen(email: _email.text.trim()))),
              child: const Text('Şifremi unuttum'),
            ),
          ],
        ),
      ),
    );
  }
}

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _minor = false;
  bool _guardian = false;
  bool _kvkk = false;
  bool _location = false;
  bool _push = false;
  bool _trip = false;

  void _open(String path) => launchUrl(Uri.parse('${AppConfig.siteBase}$path'), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    final canSubmit = _kvkk && _location && (!_minor || _guardian);
    return Scaffold(
      appBar: AppBar(title: const Text('Hesap oluştur')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Adın', helperText: 'Çemberindekiler seni bu adla görür. Takma ad olabilir.'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Adını yaz' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'E-posta'),
              validator: (v) => (v ?? '').contains('@') ? null : 'Geçerli bir e-posta yaz',
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Şifre', helperText: 'En az 8 karakter'),
              validator: (v) => (v ?? '').length < 8 ? 'Şifre en az 8 karakter olmalı' : null,
            ),
            const SizedBox(height: 20),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('18 yaşından küçüğüm'),
              value: _minor,
              onChanged: (v) => setState(() => _minor = v),
            ),
            if (_minor)
              _Check(
                value: _guardian,
                onChanged: (v) => setState(() => _guardian = v),
                child: const Text('Velim veya vasim bu hesabı açmama ve konumumu ailemle paylaşmama izin veriyor.'),
              ),
            const Divider(height: 28),
            _Check(
              value: _kvkk,
              onChanged: (v) => setState(() => _kvkk = v),
              child: Text.rich(TextSpan(children: [
                TextSpan(
                  text: 'KVKK aydınlatma metnini',
                  style: const TextStyle(color: Renk.turkuaz, fontWeight: FontWeight.w700, decoration: TextDecoration.underline),
                  recognizer: TapGestureRecognizer()..onTap = () => _open('/kvkk'),
                ),
                const TextSpan(text: ' ve '),
                TextSpan(
                  text: 'kullanım koşullarını',
                  style: const TextStyle(color: Renk.turkuaz, fontWeight: FontWeight.w700, decoration: TextDecoration.underline),
                  recognizer: TapGestureRecognizer()..onTap = () => _open('/kosullar'),
                ),
                const TextSpan(text: ' okudum.'),
              ])),
            ),
            _Check(
              value: _location,
              onChanged: (v) => setState(() => _location = v),
              child: const Text(
                'Konumumun, pil durumumun ve tanımlı yerlere varış/ayrılış bilgimin yalnızca katıldığım çemberlerin üyeleriyle paylaşılmasına açık rıza veriyorum. Paylaşımı istediğim an kapatabilirim.',
              ),
            ),
            _Check(
              value: _trip,
              onChanged: (v) => setState(() => _trip = v),
              child: const Text(
                'İsteğe bağlı: Araçtayken anlık hızımın ve gidiş yönümün, yolculuk özetlerimin (mesafe, süre, en yüksek hız) çemberlerimin üyelerine gösterilmesine açık rıza veriyorum.',
              ),
            ),
            if (PushService.available)
              _Check(
                value: _push,
                onChanged: (v) => setState(() => _push = v),
                child: const Text(
                  'İsteğe bağlı: Bildirimlerin uygulama kapalıyken de gelebilmesi için bildirim metinlerinin Google Firebase ve Apple bildirim hizmetleri üzerinden (yurt dışı) iletilmesine açık rıza veriyorum.',
                ),
              ),
            const SizedBox(height: 20),
            BusyButton(
              label: 'Hesabı oluştur',
              onPressed: canSubmit
                  ? () async {
                      if (!_form.currentState!.validate()) return;
                      await context.read<AppState>().register(
                            name: _name.text.trim(),
                            email: _email.text.trim(),
                            password: _password.text,
                            minor: _minor,
                            guardian: _guardian,
                            pushAbroad: _push,
                            tripSummary: _trip,
                          );
                      if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                    }
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _Check extends StatelessWidget {
  const _Check({required this.value, required this.onChanged, required this.child});

  final bool value;
  final ValueChanged<bool> onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Checkbox(value: value, onChanged: (v) => onChanged(v ?? false)),
          const SizedBox(width: 4),
          Expanded(child: Padding(padding: const EdgeInsets.only(top: 12), child: DefaultTextStyle.merge(style: const TextStyle(fontSize: 14.5, height: 1.4), child: child))),
        ]),
      ),
    );
  }
}

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.email = ''});

  final String email;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _sent = false;

  @override
  Widget build(BuildContext context) {
    final api = context.read<AppState>().api;
    return Scaffold(
      appBar: AppBar(title: const Text('Şifreni yenile')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-posta')),
          const SizedBox(height: 16),
          if (!_sent)
            BusyButton(
              label: 'Kod gönder',
              onPressed: () async {
                await api.post('/auth/password/forgot', {'email': _email.text.trim()});
                setState(() => _sent = true);
              },
            )
          else ...[
            const Text('E-postana 6 haneli bir kod gönderdik. Kod 30 dakika geçerli.', style: TextStyle(color: Renk.gri)),
            const SizedBox(height: 14),
            TextField(controller: _code, keyboardType: TextInputType.number, maxLength: 6, decoration: const InputDecoration(labelText: 'Kod')),
            TextField(controller: _password, obscureText: true, decoration: const InputDecoration(labelText: 'Yeni şifre (en az 8 karakter)')),
            const SizedBox(height: 20),
            BusyButton(
              label: 'Şifreyi değiştir',
              onPressed: () async {
                await api.post('/auth/password/reset', {
                  'email': _email.text.trim(),
                  'code': _code.text.trim(),
                  'password': _password.text,
                });
                if (!context.mounted) return;
                showInfo(context, 'Şifren değişti. Yeni şifrenle giriş yapabilirsin.');
                Navigator.of(context).pop();
              },
            ),
          ],
        ],
      ),
    );
  }
}
