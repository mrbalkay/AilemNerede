// Paketler: Pro (satın alınabilir) ve Gold (yakında; sigorta önerileri ve teklif talebi ön gösterimde).
// Bir abonelik bütün çemberi kapsar. Fiyatlar mağazadan okunur.

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api/models.dart';
import '../../config.dart';
import '../../l10n/dil.dart';
import '../../services/magaza.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import 'sigorta_ekrani.dart';
import 'teklif_talebi_ekrani.dart';

class PaketlerEkrani extends StatefulWidget {
  const PaketlerEkrani({super.key});

  @override
  State<PaketlerEkrani> createState() => _PaketlerEkraniState();
}

class _PaketlerEkraniState extends State<PaketlerEkrani> {
  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    if (app.feature('premium') && !app.plan.pro) {
      app.satinAlma.urunleriYukle(app.magazaUrunleri);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: Text(tx('Paketler', 'Plans'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Text(
          tx('Bugün kullandığın her şey ücretsiz kalır. Paketler ek özellik getirir; bir abonelik bütün çemberini kapsar.',
              "Everything you use today stays free. Plans add extra features; one subscription covers your whole circle."),
          style: const TextStyle(color: Renk.gri, height: 1.4),
        ),
        const SizedBox(height: 16),
        const _ProKarti(),
        if (app.feature('gold_preview')) ...[
          const SizedBox(height: 16),
          const _GoldKarti(),
        ],
      ]),
    );
  }
}

class _Kart extends StatelessWidget {
  const _Kart({required this.baslik, required this.renk, required this.rozet, required this.children});

  final String baslik;
  final Color renk;
  final Widget rozet;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: renk, width: 2),
        ),
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.workspace_premium_rounded, color: renk, size: 28),
            const SizedBox(width: 8),
            Expanded(child: Text(baslik, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Renk.deniz))),
            rozet,
          ]),
          const SizedBox(height: 12),
          ...children,
        ]),
      );
}

class _Rozet extends StatelessWidget {
  const _Rozet(this.metin, {this.renk = Renk.turkuazAcik, this.yazi = Renk.deniz});

  final String metin;
  final Color renk;
  final Color yazi;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: renk, borderRadius: BorderRadius.circular(99)),
        child: Text(metin, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: yazi)),
      );
}

class _Madde extends StatelessWidget {
  const _Madde(this.metin, {this.alt, this.sag, this.ikon = Icons.check_circle_rounded, this.renk = Renk.turkuaz});

  final String metin;
  final String? alt;
  final Widget? sag;
  final IconData ikon;
  final Color renk;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(ikon, color: renk, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(metin, style: const TextStyle(fontSize: 15, height: 1.35, fontWeight: FontWeight.w600)),
              if (alt != null) Text(alt!, style: const TextStyle(fontSize: 13, color: Renk.gri, height: 1.35)),
            ]),
          ),
          if (sag != null) ...[const SizedBox(width: 8), sag!],
        ]),
      );
}

// ---------------- Pro ----------------

class _ProKarti extends StatelessWidget {
  const _ProKarti();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final plan = app.plan;
    final satilik = app.feature('premium');
    return _Kart(
      baslik: 'Pro',
      renk: Renk.turkuaz,
      rozet: plan.pro
          ? _Rozet(tx('Etkin', 'Active'), renk: Renk.turkuaz, yazi: Colors.white)
          : satilik
              ? const SizedBox.shrink()
              : _Rozet(tx('Çok yakında', 'Coming very soon')),
      children: [
        _Madde(tx('90 günlük konum geçmişi', '90 days of location history'), alt: tx('Ücretsiz pakette 30 gün', '30 days on the free plan')),
        _Madde(tx('Çember başına 100 yer', '100 places per circle'), alt: tx('Ücretsiz pakette 30 yer', '30 places on the free plan')),
        _Madde(tx('Sürüş raporu', 'Driving report'),
            alt: tx('Üye başına yolculuklar, toplam km ve en yüksek hız (yolculuk özeti paylaşan üyeler için)', 'Trips, total distance and top speed for each member (for members who share trip summaries)')),
        _Madde(tx('Tek abonelik bütün çemberi kapsar', 'One subscription covers your whole circle'),
            alt: tx('Satın alan kişi çemberde kaldıkça herkes yararlanır', 'Everyone benefits as long as the person who bought it stays in the circle')),
        const SizedBox(height: 6),
        if (plan.pro)
          _ProEtkin(cemberAdi: app.detail?.name ?? '')
        else if (satilik)
          ChangeNotifierProvider<PaketSatinAlma>.value(
            value: app.satinAlma,
            child: _ProSatinAl(
              cemberAdi: app.detail?.name ?? '',
              // Kişinin aboneliği başka çemberdeyse ikinci abonelik satılmaz, taşıma önerilir
              baskaCember: app.kendiAbonelik != null && app.kendiAbonelik!.cemberId != app.detail?.id ? app.kendiAbonelik : null,
            ),
          )
        else
          Text(tx('Pro mağazalarda çok yakında. Bugün kullandığın hiçbir şey değişmez.', "Pro is coming to the stores very soon. Nothing you use today changes."),
              style: const TextStyle(color: Renk.gri)),
      ],
    );
  }
}

class _ProEtkin extends StatelessWidget {
  const _ProEtkin({required this.cemberAdi});

  final String cemberAdi;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tx('"$cemberAdi" çemberi Pro. Çemberdeki herkes yararlanıyor.', 'The "$cemberAdi" circle has Pro. Everyone in it benefits.'),
            style: const TextStyle(fontWeight: FontWeight.w700, color: Renk.deniz)),
        const SizedBox(height: 4),
        Text(tx('Aboneliği satın alan kişi mağaza hesabından yönetir ya da iptal eder.', 'The person who bought the subscription manages or cancels it in their store account.'),
            style: const TextStyle(color: Renk.gri, fontSize: 13)),
        if (!kIsWeb)
          TextButton.icon(
            onPressed: aboneligiYonet,
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: Text(tx('Aboneliği yönet', 'Manage subscription')),
          ),
      ]);
}

/// Mağazanın abonelik yönetimi sayfası
Future<void> aboneligiYonet() => launchUrl(
      Uri.parse(defaultTargetPlatform == TargetPlatform.iOS
          ? 'https://apps.apple.com/account/subscriptions'
          : 'https://play.google.com/store/account/subscriptions?package=${AppConfig.androidPaketAdi}'),
      mode: LaunchMode.externalApplication,
    );

class _ProSatinAl extends StatelessWidget {
  const _ProSatinAl({required this.cemberAdi, this.baskaCember});

  final String cemberAdi;
  final KendiAbonelik? baskaCember;

  void _ac(String yol) => launchUrl(Uri.parse('${AppConfig.siteBase}$yol'), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    final s = context.watch<PaketSatinAlma>();
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    final baska = baskaCember;
    final buMagaza = baska != null && baska.platform == (ios ? 'apple' : 'google');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (baska != null) ...[
        Text(
          tx('Pro aboneliğin "${baska.cemberAdi}" çemberinde. Bir abonelik tek çemberi kapsar; ikinci bir abonelik almak yerine onu bu çembere taşıyabilirsin. "${baska.cemberAdi}" çemberi o zaman ücretsiz pakete döner.',
              'Your Pro subscription is on the "${baska.cemberAdi}" circle. One subscription covers one circle; instead of buying a second one you can move it to this circle. The "${baska.cemberAdi}" circle then goes back to the free plan.'),
          style: const TextStyle(height: 1.4),
        ),
        const SizedBox(height: 8),
        if (buMagaza)
          FilledButton(onPressed: s.isleniyor ? null : s.geriYukle, child: Text(tx('Aboneliği bu çembere taşı', 'Move subscription to this circle')))
        else
          Text(
            baska.platform == 'apple'
                ? tx('Aboneliğin App Store\'da. Taşımak için bu ekranı iPhone\'unda aç.', 'Your subscription is on the App Store. Open this screen on your iPhone to move it.')
                : tx('Aboneliğin Google Play\'de. Taşımak için bu ekranı Android telefonunda aç.', 'Your subscription is on Google Play. Open this screen on your Android phone to move it.'),
            style: const TextStyle(color: Renk.gri),
          ),
      ] else if (s.yukleniyor)
        const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
      else if (!s.hazir || s.urunler.isEmpty)
        Text(tx('Mağazaya şu an ulaşılamıyor. Biraz sonra tekrar dene.', "The store can't be reached right now. Please try again later."),
            style: const TextStyle(color: Renk.gri))
      else
        for (final u in s.urunler)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FilledButton(
              onPressed: s.isleniyor ? null : () => s.satinAl(u.id),
              child: Text(u.yillik ? tx('Yıllık · ${u.fiyat}', 'Yearly · ${u.fiyat}') : tx('Aylık · ${u.fiyat}', 'Monthly · ${u.fiyat}')),
            ),
          ),
      if (s.isleniyor) const LinearProgressIndicator(),
      if (s.hata != null)
        Padding(padding: const EdgeInsets.only(top: 8), child: Text(s.hata!, style: const TextStyle(color: Renk.sos, fontWeight: FontWeight.w600))),
      if (s.bilgi != null)
        Padding(padding: const EdgeInsets.only(top: 8), child: Text(s.bilgi!, style: const TextStyle(color: Renk.deniz, fontWeight: FontWeight.w600))),
      const SizedBox(height: 8),
      Text(
        tx(
          'Pro, "$cemberAdi" çemberinin tüm üyeleri için geçerlidir. Ödeme, onayınla ${ios ? 'Apple Kimliği' : 'Google Play'} hesabından alınır. '
              'Abonelik, dönem bitiminden en az 24 saat önce iptal edilmezse aynı süre ve fiyatla kendiliğinden yenilenir; yenileme ücreti dönem bitmeden önceki 24 saat içinde alınır. '
              'Aboneliği mağaza hesabının ayarlarından yönetebilir ve iptal edebilirsin.',
          'Pro applies to everyone in the "$cemberAdi" circle. Payment is charged to your ${ios ? 'Apple Account' : 'Google Play account'} when you confirm. '
              'The subscription renews automatically for the same period and price unless cancelled at least 24 hours before the end of the current period; renewal is charged within 24 hours before the period ends. '
              'You can manage and cancel it in your store account settings.',
        ),
        style: const TextStyle(fontSize: 12, color: Renk.gri, height: 1.4),
      ),
      Wrap(children: [
        TextButton(onPressed: () => _ac(tx('/kosullar', '/en/terms')), child: Text(tx('Kullanım koşulları', 'Terms of use'))),
        TextButton(onPressed: () => _ac(tx('/gizlilik', '/en/privacy')), child: Text(tx('Gizlilik politikası', 'Privacy policy'))),
        TextButton(onPressed: s.isleniyor ? null : s.geriYukle, child: Text(tx('Satın alımları geri yükle', 'Restore purchases'))),
      ]),
    ]);
  }
}

// ---------------- Gold ----------------

class _GoldKarti extends StatelessWidget {
  const _GoldKarti();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final sigorta = app.sigorta;
    final onGosterim = _Rozet(tx('Ön gösterimde', 'Preview'), renk: Renk.simit);
    final yakinda = _Rozet(tx('Yakında', 'Soon'), renk: Renk.kagit, yazi: Renk.gri);
    void ac(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    return _Kart(
      baslik: 'Gold',
      renk: Renk.simit,
      rozet: _Rozet(tx('Yakında', 'Coming soon'), renk: Renk.simit),
      children: [
        Text(tx("Pro'daki her şey, artı ailene özel sigorta ve güvenlik hizmetleri.", 'Everything in Pro, plus insurance and safety services for your family.'),
            style: const TextStyle(color: Renk.gri, height: 1.4)),
        const SizedBox(height: 12),
        _Madde(tx('Sana özel sigorta önerileri', 'Insurance suggestions for you'),
            alt: tx('Beş kısa soru; yanıtların telefonunda kalır', 'Five short questions; your answers stay on your phone'),
            ikon: Icons.shield_outlined, renk: Renk.simit, sag: onGosterim),
        _Madde(tx('Sigorta teklifi iste', 'Request an insurance quote'),
            alt: sigorta.available && sigorta.agencyName != null
                ? tx('${sigorta.agencyName} seni arar', '${sigorta.agencyName} will call you')
                : tx('Lisanslı acentemiz seni arar', 'Our licensed agency will call you'),
            ikon: Icons.request_quote_outlined, renk: Renk.simit, sag: sigorta.available ? onGosterim : yakinda),
        _Madde(tx('Kaza algılama ve çember uyarısı', 'Crash detection and circle alert'), ikon: Icons.car_crash_outlined, renk: Renk.gri, sag: yakinda),
        _Madde(tx('7/24 yol yardımı', '24/7 roadside assistance'), ikon: Icons.support_agent_rounded, renk: Renk.gri, sag: yakinda),
        _Madde(tx('Güvenli sürüşe sigorta indirimi', 'Insurance discount for safe driving'),
            alt: tx('Yalnızca açık rızanla; konum verin asla satılmaz', 'Only with your explicit consent; your location is never sold'),
            ikon: Icons.savings_outlined, renk: Renk.gri, sag: yakinda),
        const SizedBox(height: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Renk.simit, foregroundColor: Renk.murekkep),
          onPressed: () => ac(const SigortaEkrani()),
          icon: const Icon(Icons.shield_rounded),
          label: Text(tx('Sigorta önerilerini gör', 'See insurance suggestions')),
        ),
        if (sigorta.available)
          OutlinedButton(onPressed: () => ac(const TeklifTalebiEkrani()), child: Text(tx('Teklif iste', 'Request a quote'))),
        const SizedBox(height: 4),
        BusyButton(
          outlined: true,
          label: app.goldIlgi ? tx('Haber vereceğiz ✓ (vazgeç)', "We'll let you know ✓ (undo)") : tx('Gold çıkınca haber ver', 'Notify me when Gold launches'),
          onPressed: () => app.goldIlgiAyarla(!app.goldIlgi),
        ),
        if (sigorta.available && sigorta.agencyName != null) ...[
          const SizedBox(height: 10),
          Text(
            [
              tx('Sigorta hizmetleri ${sigorta.agencyName} aracılığıyla sunulur.', 'Insurance services are provided through ${sigorta.agencyName}.'),
              if (sigorta.agencyLicense != null) tx('Levha no: ${sigorta.agencyLicense}', 'Licence no: ${sigorta.agencyLicense}'),
            ].join(' '),
            style: const TextStyle(fontSize: 12, color: Renk.gri),
          ),
        ],
      ],
    );
  }
}
