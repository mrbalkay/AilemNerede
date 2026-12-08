// Gold ön gösterimi: sigorta teklif talebi. Kişinin yazdığı bilgiler, açık rızasıyla acenteye iletilir.
// Konum, geçmiş ya da sürüş verisi gönderilmez.

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/dil.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import 'sigorta_onerileri.dart';

/// Telefon numarası denetimi (sunucuyla aynı kural): 10-15 rakam; +, boşluk, parantez ve tire serbest
String? telefonHatasi(String v) {
  final t = v.trim();
  final rakam = t.replaceAll(RegExp(r'\D'), '');
  if (!RegExp(r'^\+?[\d\s()\-]+$').hasMatch(t) || rakam.length < 10 || rakam.length > 15) {
    return tx('Telefon numaranı kontrol et.', 'Please check your phone number.');
  }
  return null;
}

class TeklifTalebiEkrani extends StatefulWidget {
  const TeklifTalebiEkrani({super.key, this.tur});

  final String? tur;

  @override
  State<TeklifTalebiEkrani> createState() => _TeklifTalebiEkraniState();
}

class _TeklifTalebiEkraniState extends State<TeklifTalebiEkrani> {
  final _telefon = TextEditingController();
  final _not = TextEditingController();
  String? _tur;
  bool _riza = false;
  String? _hata;
  String? _gonderildi;

  @override
  void initState() {
    super.initState();
    _tur = widget.tur;
  }

  @override
  void dispose() {
    _telefon.dispose();
    _not.dispose();
    super.dispose();
  }

  Future<void> _gonder() async {
    final app = context.read<AppState>();
    setState(() => _hata = null);
    if (_tur == null) {
      setState(() => _hata = tx('Sigorta türünü seç.', 'Choose the type of insurance.'));
      return;
    }
    final t = telefonHatasi(_telefon.text);
    if (t != null) {
      setState(() => _hata = t);
      return;
    }
    if (!_riza) {
      setState(() => _hata = tx('Devam etmek için bilgilerinin acenteye iletilmesine onay vermelisin.', 'To continue, please agree to sharing your details with the agency.'));
      return;
    }
    final r = await app.api.post('/insurance/requests', {
      'type': _tur,
      'phone': _telefon.text.trim(),
      if (_not.text.trim().isNotEmpty) 'note': _not.text.trim(),
      'consent': true,
    });
    if (mounted) setState(() => _gonderildi = r['agency_name'] as String? ?? '');
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final sigorta = app.sigorta;
    final acente = sigorta.agencyName ?? '';
    return Scaffold(
      appBar: AppBar(title: Text(tx('Teklif iste', 'Request a quote'))),
      body: !sigorta.available
          ? Padding(
              padding: const EdgeInsets.all(24),
              child: Text(tx('Uygulamadan teklif isteme yakında.', 'Requesting quotes in the app is coming soon.'), style: const TextStyle(fontSize: 16)),
            )
          : _gonderildi != null
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.check_circle_rounded, color: Renk.turkuaz, size: 56),
                    const SizedBox(height: 12),
                    Text(tx('Talebin iletildi', 'Your request has been sent'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Renk.deniz)),
                    const SizedBox(height: 8),
                    Text(tx('$_gonderildi seni kısa süre içinde arayacak. E-posta adresine de bir özet gönderdik.', '$_gonderildi will call you shortly. We also sent a summary to your email.'),
                        style: const TextStyle(height: 1.4)),
                    const SizedBox(height: 20),
                    FilledButton(onPressed: () => Navigator.of(context).pop(), child: Text(tx('Tamam', 'Done'))),
                  ]),
                )
              : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                  Text(tx('Bilgilerini $acente acentesine iletiriz; acente seni arayıp teklif hazırlar. Konumun ya da geçmişin paylaşılmaz.',
                      'We pass your details to $acente, who will call you with a quote. Your location and history are not shared.'),
                      style: const TextStyle(color: Renk.gri, height: 1.4)),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: _tur,
                    decoration: InputDecoration(labelText: tx('Sigorta türü', 'Type of insurance')),
                    items: [for (final t in sigorta.types) DropdownMenuItem(value: t, child: Text(sigortaAdi(t)))],
                    onChanged: (v) => setState(() => _tur = v),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _telefon,
                    keyboardType: TextInputType.phone,
                    autofillHints: const [AutofillHints.telephoneNumber],
                    decoration: InputDecoration(labelText: tx('Telefon', 'Phone'), hintText: '+90 5xx xxx xx xx'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _not,
                    maxLength: 1000,
                    maxLines: 3,
                    decoration: InputDecoration(labelText: tx('Not (isteğe bağlı)', 'Note (optional)'), hintText: tx('Örn. aracın modeli, poliçe bitiş tarihi', 'E.g. car model, policy end date')),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _riza,
                    onChanged: (v) => setState(() => _riza = v ?? false),
                    title: Text(
                      tx('Adımın, e-posta adresimin, telefon numaramın, seçtiğim sigorta türünün ve notumun teklif hazırlanması için $acente acentesine iletilmesine açık rıza veriyorum.',
                          'I explicitly consent to my name, email address, phone number, chosen insurance type and note being shared with $acente so they can prepare a quote.'),
                      style: const TextStyle(fontSize: 14, height: 1.35),
                    ),
                  ),
                  if (sigorta.agencyLicense != null)
                    Text(tx('Acente levha no: ${sigorta.agencyLicense}', 'Agency licence no: ${sigorta.agencyLicense}'), style: const TextStyle(fontSize: 12, color: Renk.gri)),
                  if (_hata != null)
                    Padding(padding: const EdgeInsets.only(top: 8), child: Text(_hata!, style: const TextStyle(color: Renk.sos, fontWeight: FontWeight.w600))),
                  const SizedBox(height: 16),
                  BusyButton(label: tx('Teklif iste', 'Request a quote'), onPressed: _gonder),
                  const SizedBox(height: 8),
                  Text(tx('Rızanı istediğin zaman geri alabilirsin; acentenin elindeki bilgiler için doğrudan acenteye başvurabilirsin. Ayrıntılar gizlilik politikasında.',
                      'You can withdraw your consent at any time; for the details the agency holds, contact the agency directly. See the privacy policy for details.'),
                      style: const TextStyle(fontSize: 12, color: Renk.gri)),
                ]),
    );
  }
}
