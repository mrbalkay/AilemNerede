import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../l10n/dil.dart';
import '../services/ota_guncelleme.dart';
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
              Text(
                tx('Okula vardı mı?\nSormadan bil.', 'At school yet?\nKnow without asking.'),
                style: const TextStyle(fontSize: 40, height: 1.02, fontWeight: FontWeight.w900, color: Renk.deniz, letterSpacing: -1),
              ),
              const SizedBox(height: 16),
              Text(
                tx('Ailen birbirinin konumunu tek haritada görür. Herkes paylaştığını her zaman görür ve istediği an kapatabilir.',
                    'Your family sees each other\'s location on one map. Everyone can always see what they are sharing and can turn it off at any time.'),
                style: const TextStyle(fontSize: 17, color: Renk.gri, height: 1.45),
              ),
              const Spacer(),
              FilledButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RegisterScreen())),
                child: Text(tx('Hesap oluştur', 'Create account')),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LoginScreen())),
                child: Text(tx('Giriş yap', 'Log in')),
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
      appBar: AppBar(title: Text(tx('Giriş yap', 'Log in'))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: InputDecoration(labelText: tx('E-posta', 'Email')),
              validator: (v) => (v ?? '').contains('@') ? null : tx('E-posta adresinizi girin', 'Enter your email address'),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _password,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(labelText: tx('Şifre', 'Password')),
              validator: (v) => (v ?? '').isEmpty ? tx('Şifrenizi girin', 'Enter your password') : null,
            ),
            const SizedBox(height: 24),
            BusyButton(
              label: tx('Giriş yap', 'Log in'),
              onPressed: () async {
                if (!_form.currentState!.validate()) return;
                await context.read<AppState>().login(_email.text.trim(), _password.text);
                if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
              },
            ),
            TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ForgotPasswordScreen(email: _email.text.trim()))),
              child: Text(tx('Şifremi unuttum', 'Forgot my password')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kayıtta beyan edilen yaş grubu. 13 yaşından küçükler kendi hesabını açamaz.
enum YasGrubu { yetiskin, genc, cocuk }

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
  /// null: henüz seçilmedi (yaş beyanı zorunlu)
  YasGrubu? _yas;
  bool _guardian = false;
  bool _kvkk = false;
  bool _location = false;
  bool _push = false;

  /// Küçük güncelleme rızası (ota_abroad): isteğe bağlı, varsayılan kapalı
  bool _ota = false;
  bool _trip = false;

  void _open(String path) => launchUrl(Uri.parse('${AppConfig.siteBase}$path'), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    final minor = _yas == YasGrubu.genc;
    final canSubmit = _kvkk && _location && (_yas == YasGrubu.yetiskin || (minor && _guardian));
    return Scaffold(
      appBar: AppBar(title: Text(tx('Hesap oluştur', 'Create account'))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: tx('Adın', 'Your name'),
                helperText: tx('Çemberindekiler seni bu adla görür. Takma ad olabilir.', 'People in your circle see you by this name. A nickname is fine.'),
              ),
              validator: (v) => (v ?? '').trim().isEmpty ? tx('Adını yaz', 'Enter your name') : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(labelText: tx('E-posta', 'Email')),
              validator: (v) => (v ?? '').contains('@') ? null : tx('Geçerli bir e-posta yaz', 'Enter a valid email'),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _password,
              obscureText: true,
              decoration: InputDecoration(labelText: tx('Şifre', 'Password'), helperText: tx('En az 8 karakter', 'At least 8 characters')),
              validator: (v) => (v ?? '').length < 8 ? tx('Şifre en az 8 karakter olmalı', 'Password must be at least 8 characters') : null,
            ),
            const SizedBox(height: 20),
            Text(tx('Yaşın', 'Your age'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            SegmentedButton<YasGrubu>(
              showSelectedIcon: false,
              emptySelectionAllowed: true,
              segments: [
                ButtonSegment(value: YasGrubu.yetiskin, label: Text(tx('18 ve üstü', '18 or older'))),
                ButtonSegment(value: YasGrubu.genc, label: Text(tx('13–17', '13–17'))),
                ButtonSegment(value: YasGrubu.cocuk, label: Text(tx("13'ten küçük", 'Under 13'))),
              ],
              selected: {?_yas},
              onSelectionChanged: (s) => setState(() => _yas = s.firstOrNull),
            ),
            const SizedBox(height: 8),
            if (_yas == YasGrubu.cocuk)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Renk.turkuazAcik, borderRadius: BorderRadius.circular(14)),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    tx('13 yaşından küçükler hesap açamaz. Ailem Nerede? 13 yaş ve üstü içindir.',
                        "Children under 13 can't create an account. Ailem Nerede? is for ages 13 and up."),
                    style: const TextStyle(color: Renk.deniz, height: 1.4),
                  ),
                ),
              ),
            if (minor)
              _Check(
                value: _guardian,
                onChanged: (v) => setState(() => _guardian = v),
                child: Text(tx('Velim veya vasim bu hesabı açmama ve konumumu ailemle paylaşmama izin veriyor.',
                    'My parent or guardian gives me permission to open this account and to share my location with my family.')),
              ),
            const Divider(height: 28),
            _Check(
              value: _kvkk,
              onChanged: (v) => setState(() => _kvkk = v),
              child: Text.rich(TextSpan(children: [
                // İngilizcede fiil başta gelir: "I have read the <bağlantı> and the <bağlantı>."
                if (Dil.ingilizce) const TextSpan(text: 'I have read the '),
                TextSpan(
                  text: tx('KVKK aydınlatma metnini', 'privacy notice'),
                  style: const TextStyle(color: Renk.turkuaz, fontWeight: FontWeight.w700, decoration: TextDecoration.underline),
                  recognizer: TapGestureRecognizer()..onTap = () => _open(tx('/kvkk', '/en/privacy-notice')),
                ),
                TextSpan(text: tx(' ve ', ' and the ')),
                TextSpan(
                  text: tx('kullanım koşullarını', 'terms of use'),
                  style: const TextStyle(color: Renk.turkuaz, fontWeight: FontWeight.w700, decoration: TextDecoration.underline),
                  recognizer: TapGestureRecognizer()..onTap = () => _open(tx('/kosullar', '/en/terms')),
                ),
                TextSpan(text: tx(' okudum.', '.')),
              ])),
            ),
            _Check(
              value: _location,
              onChanged: (v) => setState(() => _location = v),
              child: Text(tx(
                'Konumumun, pil durumumun ve tanımlı yerlere varış/ayrılış bilgimin yalnızca katıldığım çemberlerin üyeleriyle paylaşılmasına açık rıza veriyorum. Paylaşımı istediğim an kapatabilirim.',
                'I give my explicit consent for my location, my battery status and my arrivals at and departures from defined places to be shared only with the members of the circles I join. I can turn sharing off at any time.',
              )),
            ),
            _Check(
              value: _trip,
              onChanged: (v) => setState(() => _trip = v),
              child: Text(tx(
                'İsteğe bağlı: Araçtayken anlık hızımın ve gidiş yönümün, yolculuk özetlerimin (mesafe, süre, en yüksek hız) çemberlerimin üyelerine gösterilmesine açık rıza veriyorum.',
                'Optional: I give my explicit consent for my live speed and heading while in a vehicle, and my trip summaries (distance, duration, top speed), to be shown to the members of my circles.',
              )),
            ),
            if (PushService.available)
              _Check(
                value: _push,
                onChanged: (v) => setState(() => _push = v),
                child: Text(tx(
                  'İsteğe bağlı: Bildirimlerin uygulama kapalıyken de gelebilmesi için bildirim metinlerinin Google Firebase ve Apple bildirim hizmetleri üzerinden (yurt dışı) iletilmesine açık rıza veriyorum.',
                  'Optional: So that notifications can also arrive while the app is closed, I give my explicit consent for the notification texts to be transmitted through the Google Firebase and Apple notification services (abroad, outside Türkiye).',
                )),
              ),
            if (otaPlatformu)
              _Check(
                value: _ota,
                onChanged: (v) => setState(() => _ota = v),
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: tx('İsteğe bağlı. ', 'Optional. ')),
                  TextSpan(text: '${otaRizaBasligi()}: ', style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: otaRizaMetni()),
                ])),
              ),
            const SizedBox(height: 20),
            BusyButton(
              label: tx('Hesabı oluştur', 'Create account'),
              onPressed: canSubmit
                  ? () async {
                      if (!_form.currentState!.validate()) return;
                      await context.read<AppState>().register(
                            name: _name.text.trim(),
                            email: _email.text.trim(),
                            password: _password.text,
                            minor: minor,
                            guardian: _guardian,
                            pushAbroad: _push,
                            otaAbroad: _ota,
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
      appBar: AppBar(title: Text(tx('Şifreni yenile', 'Reset your password'))),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: tx('E-posta', 'Email'))),
          const SizedBox(height: 16),
          if (!_sent)
            BusyButton(
              label: tx('Kod gönder', 'Send code'),
              onPressed: () async {
                await api.post('/auth/password/forgot', {'email': _email.text.trim()});
                setState(() => _sent = true);
              },
            )
          else ...[
            Text(tx('E-postana 6 haneli bir kod gönderdik. Kod 30 dakika geçerli.', 'We sent a 6-digit code to your email. The code is valid for 30 minutes.'), style: const TextStyle(color: Renk.gri)),
            const SizedBox(height: 14),
            TextField(controller: _code, keyboardType: TextInputType.number, maxLength: 6, decoration: InputDecoration(labelText: tx('Kod', 'Code'))),
            TextField(controller: _password, obscureText: true, decoration: InputDecoration(labelText: tx('Yeni şifre (en az 8 karakter)', 'New password (at least 8 characters)'))),
            const SizedBox(height: 20),
            BusyButton(
              label: tx('Şifreyi değiştir', 'Change password'),
              onPressed: () async {
                await api.post('/auth/password/reset', {
                  'email': _email.text.trim(),
                  'code': _code.text.trim(),
                  'password': _password.text,
                });
                if (!context.mounted) return;
                showInfo(context, tx('Şifren değişti. Yeni şifrenle giriş yapabilirsin.', 'Your password has been changed. You can log in with your new password.'));
                Navigator.of(context).pop();
              },
            ),
          ],
        ],
      ),
    );
  }
}
