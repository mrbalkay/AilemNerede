import 'dart:async';
import 'dart:math' as math;

import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../l10n/dil.dart';
import '../map/aile_haritasi.dart';
import '../services/location_service.dart';
import '../services/sms_yedek.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/afet.dart';
import '../widgets/common.dart';
import '../widgets/sade_olcek.dart';
import '../widgets/sos.dart';
import 'afet_ekrani.dart';
import 'afet_hazirligi_ekrani.dart';
import 'deprem_dudugu_ekrani.dart';
import 'map_tab.dart';

/// Sade görünüm: akıllı telefonu az kullanan aile üyeleri için tek ekran, alt menü yok.
/// Yukarıdan aşağıya: selam ve paylaşım durumu, (afet kontrolü açıksa) "İyi misin?" kartı,
/// "İyiyim" ve "Yardım çağır", ailenin durum cümleleri, hızlı arama ve normal görünüme dönüş.
/// Konum paylaşımı, bildirimler, SOS ve afet modu normal görünümdekiyle aynı çalışır.
///
/// Yazı ölçeği en az 1,3 (telefonunki büyükse o, en çok 2,0), dokunma alanları en az 64 dp;
/// durumlar renkle birlikte yazıyla da söylenir.
class SadeEkran extends StatefulWidget {
  const SadeEkran({super.key});

  /// "Ailene iletildi" onayının ekranda kaldığı süre
  static const onaySuresi = Duration(minutes: 2);

  @override
  State<SadeEkran> createState() => _SadeEkranState();
}

/// "Ben iyiyim" için konum: anlık konum (aynı zamanda aileye de gönderilir), en çok
/// [konumBeklemesi] beklenir; gelmezse check-in konumsuz gider.
Future<SmsKonumu?> sadeAnlikKonum() async {
  try {
    final p = await LocationService.sendNow().timeout(konumBeklemesi);
    return p == null ? null : SmsKonumu(lat: p.latitude, lng: p.longitude, dogruluk: p.accuracy, zaman: p.timestamp);
  } catch (e) {
    debugPrint('Check-in konumu alınamadı: $e');
    return null;
  }
}

/// Check-in konumunu bulan işlev (testler sahtesini verir)
@visibleForTesting
Future<SmsKonumu?> Function() sadeKonumBulucu = sadeAnlikKonum;

/// Arama ve SMS adresini açan işlev (testler açılan adresleri kaydeder)
@visibleForTesting
Future<bool> Function(Uri adres) sadeAdresAcici = adresAc;

/// Kartlardaki düz durum cümlesi; [uyari] kırmızı yazılır (simgeyle birlikte)
typedef SadeCumle = ({String metin, bool uyari});

/// Üyenin sade durum cümleleri: SOS'taysa "Yardım istiyor"; bulunduğu yer ("Şu an: Ev"), değilse
/// "Son görülme 12 dakika önce"; konum yoksa "Konumu henüz yok"; şarjı %15'in altındaysa
/// "Telefonunun şarjı az". Saf işlev: test edilir.
List<SadeCumle> sadeDurumCumleleri(Member m, {DateTime? simdi}) {
  final s = simdi ?? DateTime.now();
  final zaman = m.location?.recordedAt;
  final sonGorulme = zaman == null ? null : tx('Son görülme ${sadeZaman(zaman, simdi: s)}', 'Last seen ${sadeZaman(zaman, simdi: s)}');
  final pil = m.batteryLevel;
  return [
    if (m.sosId != null) (metin: tx('Yardım istiyor', 'Needs help'), uyari: true),
    if (!m.sharingEnabled && !m.isMe)
      (metin: tx('Konumunu paylaşmıyor', 'Not sharing location'), uyari: false)
    else if (m.place != null) ...[
      (metin: tx('Şu an: ${m.place!.name}', 'Now at: ${m.place!.name}'), uyari: false),
      // Konum uzun süredir gelmiyorsa yerin eski olabileceği de söylenir
      if (sonGorulme != null && s.difference(zaman!) > const Duration(hours: 1)) (metin: sonGorulme, uyari: false),
    ] else if (sonGorulme == null)
      (metin: tx('Konumu henüz yok', 'No location yet'), uyari: false)
    else
      (metin: sonGorulme, uyari: false),
    if (pil != null && pil < 15 && !m.batteryCharging) (metin: tx('Telefonunun şarjı az', 'Phone battery is low'), uyari: true),
  ];
}

/// Kısaltmasız göreli zaman: "az önce", "12 dakika önce", "3 saat önce", "dün", "4 gün önce"
String sadeZaman(DateTime t, {DateTime? simdi}) {
  final d = (simdi ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return tx('az önce', 'just now');
  if (d.inMinutes < 60) return tx('${d.inMinutes} dakika önce', d.inMinutes == 1 ? '1 minute ago' : '${d.inMinutes} minutes ago');
  if (d.inHours < 24) return tx('${d.inHours} saat önce', d.inHours == 1 ? '1 hour ago' : '${d.inHours} hours ago');
  if (d.inDays == 1) return tx('dün', 'yesterday');
  return tx('${d.inDays} gün önce', '${d.inDays} days ago');
}

class _SadeEkranState extends State<SadeEkran> {
  LocationAccess? _erisim;

  /// Ayarlar'dan dönünce izin değişmiş olabilir
  late final AppLifecycleListener _yasamDongusu;
  List<SmsKisisi> _kisiler = const [];

  bool _gonderiliyor = false;
  bool _iletildi = false;
  Timer? _onayZamanlayici;

  /// SMS yedeği: afet yanıtı internetsiz gidemedi
  bool _smsPaneli = false;
  bool _smsIyi = true;
  SmsKonumu? _smsKonum;

  @override
  void initState() {
    super.initState();
    _yasamDongusu = AppLifecycleListener(onResume: _erisimiDenetle);
    _erisimiDenetle();
    _kisileriOku();
    // Aynı liste afet hazırlığında da düzenlenir (sade ekranın üstünde açılan afet ekranından)
    SmsKisileri.degisti.addListener(_kisileriOku);
  }

  @override
  void dispose() {
    SmsKisileri.degisti.removeListener(_kisileriOku);
    _yasamDongusu.dispose();
    _onayZamanlayici?.cancel();
    super.dispose();
  }

  Future<void> _erisimiDenetle() async {
    try {
      final a = await LocationService.access();
      if (mounted) setState(() => _erisim = a);
    } catch (e) {
      debugPrint('Konum izni okunamadı: $e');
    }
  }

  Future<void> _kisileriOku() async {
    final k = await SmsKisileri.oku();
    if (mounted) setState(() => _kisiler = k);
  }

  AppState get _app => context.read<AppState>();

  /// Seçili çemberin açık afet kontrolü (bayrak kapalıysa ya da kontrol bittiyse null)
  AfetKontrol? _acikAfet(AppState app) {
    final k = app.afet;
    return k != null && k.etkin && app.detail != null ? k : null;
  }

  void _iletildiGoster() {
    _onayZamanlayici?.cancel();
    setState(() {
      _iletildi = true;
      _smsPaneli = false;
    });
    _onayZamanlayici = Timer(SadeEkran.onaySuresi, () {
      if (mounted) setState(() => _iletildi = false);
    });
  }

  // ---------------- İyiyim ----------------

  /// Afet kontrolü açıksa ona "iyiyim" yanıtı, değilse ailene "Ben iyiyim" (check-in). Ayrıntı
  /// gelmeden düğme kapalı: açık bir afet kontrolü olup olmadığı henüz bilinmiyor.
  /// Check-in SOS gibi kişinin bütün çemberlerine gider: sade ekranda çember seçici yok.
  Future<void> _iyiyim() async {
    final app = _app;
    if (_acikAfet(app) != null) return _afetYanitla(true);
    if (app.detail == null || _gonderiliyor) return;
    final cemberler = app.circles.isNotEmpty
        ? app.circles
        : [CircleSummary(id: app.detail!.id, name: app.detail!.name, role: 'member', sharingEnabled: false)];
    setState(() {
      _gonderiliyor = true;
      _iletildi = false;
    });
    try {
      // Konum yalnızca paylaşımı açık çemberlere eklenir (paylaşımı yalnızca SOS aşar)
      final konum = cemberler.any((c) => c.sharingEnabled) ? await sadeKonumBulucu() : null;
      // Sunucu 60 sn içindeki ikinci basışta {"duplicate": true} döner: aile zaten haberdar
      final sonuclar = await Future.wait([
        for (final c in cemberler)
          _app.api
              .post('/circles/${c.id}/checkin', {
                if (konum != null && c.sharingEnabled) 'lat': konum.lat,
                if (konum != null && c.sharingEnabled) 'lng': konum.lng,
                if (konum?.dogruluk != null && c.sharingEnabled) 'accuracy': konum!.dogruluk,
              })
              .then<Object?>((_) => null, onError: (Object e) => e),
      ]);
      final hatalar = sonuclar.whereType<Object>().toList();
      if (hatalar.length < sonuclar.length) {
        if (mounted) _iletildiGoster();
        return;
      }
      final hata = hatalar.first;
      if (mounted) showError(context, hata);
      // Sunucuda sade görünüm kapatılmış (acil geri alma): bayraklar yenilenir, normal görünüme dönülür
      if (hata is ApiException && hata.code == 'feature_disabled') await app.bayraklariYenile();
    } finally {
      if (mounted) setState(() => _gonderiliyor = false);
    }
  }

  /// Afet ekranındaki yanıt akışı: konum GPS'ten (en çok konumBeklemesi), internet yoksa SMS yedeği
  Future<void> _afetYanitla(bool iyi) async {
    final app = _app;
    final k = _acikAfet(app);
    final cid = app.detail?.id;
    if (k == null || cid == null || _gonderiliyor) return;
    setState(() {
      _gonderiliyor = true;
      _iletildi = false;
    });
    final konum = await smsKonumu();
    if (!mounted) return;
    try {
      await app.afetYanitla(cid, k.id, iyi: iyi, lat: konum?.lat, lng: konum?.lng, dogruluk: konum?.dogruluk);
      if (mounted) _iletildiGoster();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isNetwork) {
        setState(() {
          _smsPaneli = true;
          _smsIyi = iyi;
          _smsKonum = konum;
        });
        // Konumsuz açıldıysa arka planda yeniden denenir; gelince SMS metni güncellenir (afet ekranındaki gibi)
        if (konum == null) unawaited(_smsKonumunuYenile());
      } else {
        showError(context, e);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _gonderiliyor = false);
    }
  }

  /// SMS metnindeki konum; alınamazsa öncekisi kalır
  Future<void> _smsKonumunuYenile() async {
    final konum = await smsKonumu();
    if (mounted && konum != null) setState(() => _smsKonum = konum);
  }

  Future<void> _smsGonder(SmsKisisi k) async {
    final ok = await sadeAdresAcici(smsAdresi(k.telefon, smsMetni(iyi: _smsIyi, konum: _smsKonum)));
    if (!ok && mounted) showInfo(context, tx('Mesaj uygulaması açılamadı.', 'Couldn\'t open the messaging app.'));
  }

  // ---------------- Arama ----------------

  Future<void> _ara(Uri adres) async {
    final ok = await sadeAdresAcici(adres);
    if (!ok && mounted) showInfo(context, tx('Arama açılamadı. Numarayı telefonundan ara.', 'Couldn\'t start the call. Dial the number from your phone.'));
  }

  Future<void> _yakinEkle() async {
    final k = await showDialog<SmsKisisi>(context: context, builder: (_) => const SadeOlcek(child: SmsKisiPenceresi(sade: true)));
    if (k == null || !mounted) return;
    // Diskteki güncel listeye eklenir: başka ekranda yapılan değişiklikler silinmesin
    final yeni = [...await SmsKisileri.oku(), k].take(SmsKisisi.enFazla).toList();
    await SmsKisileri.kaydet(yeni);
    if (mounted) setState(() => _kisiler = yeni);
  }

  // ---------------- Paylaşım ----------------

  /// Seçili çemberde (ekrandaki aile) paylaşım açık mı
  bool _paylasiyor(AppState app) => app.selectedCircle?.sharingEnabled ?? false;

  Future<void> _paylasimiDuzelt(AppState app) async {
    if (!_paylasiyor(app)) {
      await showSharingSheet(context);
      return;
    }
    try {
      await konumIzniniDuzelt(context, app);
    } catch (e) {
      if (mounted) showError(context, e);
    }
    await _erisimiDenetle();
  }

  Future<void> _normaleDon() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => SadeOlcek(
        child: AlertDialog(
          title: Text(tx('Normal görünüme dönülsün mü?', 'Switch back to normal view?')),
          content: Text(tx('Haritalı, sekmeli görünüm açılır. Sade görünümü Ben > Uygulama bölümünden yeniden açabilirsin.',
              'The tabbed view with the map opens. You can turn simple view back on under Me > App.')),
          actions: [
            TextButton(style: TextButton.styleFrom(minimumSize: const Size(64, 64)), onPressed: () => Navigator.pop(c, false), child: Text(tx('Vazgeç', 'Cancel'))),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(120, 64)),
              onPressed: () => Navigator.pop(c, true),
              child: Text(tx('Normal görünüm', 'Normal view')),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) await _app.sadeGorunumAyarla(false);
  }

  // ---------------- Görünüm ----------------

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final d = app.detail;
    final ben = d?.me;
    final afet = _acikAfet(app);
    final digerleri = d?.members.where((m) => !m.isMe).toList() ?? const <Member>[];
    return SadeOlcek(
      child: Scaffold(
        body: SafeArea(
          child: RefreshIndicator(
            onRefresh: app.refreshDetail,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: [
              _selam(app),
              const SizedBox(height: 16),
              if (ben?.sosId case final sos?) ...[MySosBanner(sosId: sos), const SizedBox(height: 16)],
              if (afet != null) ...[_afetKarti(afet, ben), const SizedBox(height: 16)],
              if (_smsPaneli) ...[_smsKarti(), const SizedBox(height: 16)],
              _BuyukDugme(
                key: const ValueKey('sade-iyiyim'),
                renk: AfetRenk.iyi,
                simge: Icons.check_circle_rounded,
                metin: tx('İyiyim', "I'm OK"),
                anlam: tx('İyiyim: ailene iyi olduğunu bildir', "I'm OK: tell your family you're OK"),
                onTap: _gonderiliyor || d == null ? null : _iyiyim,
              ),
              if (_gonderiliyor) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
              if (_iletildi) _onay(),
              const SizedBox(height: 12),
              _BuyukDugme(
                key: const ValueKey('sade-yardim'),
                renk: Renk.sos,
                simge: Icons.sos_rounded,
                metin: tx('Yardım çağır', 'Call for help'),
                anlam: tx('Yardım çağır: ailene acil uyarı gönder', 'Call for help: send an emergency alert to your family'),
                onTap: () => sosGonder(context, sade: true),
              ),
              const SizedBox(height: 12),
              _BuyukDugme(
                key: const ValueKey('sade-duduk'),
                renk: DudukRenk.koyu,
                simge: Icons.campaign_rounded,
                metin: tx('Deprem düdüğü', 'Earthquake whistle'),
                anlam: tx('Deprem düdüğü: yüksek sesli düdük çal, internet gerekmez', 'Earthquake whistle: sound a loud whistle, no internet needed'),
                onTap: () => depremDuduguAc(context),
              ),
              _Baslik(tx('Ailem', 'My family')),
              if (d == null)
                const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
              else if (digerleri.isEmpty)
                Text(tx('Çemberinde henüz senden başka kimse yok.', 'There\'s no one else in your circle yet.'), style: const TextStyle(fontSize: 16, color: Renk.gri))
              else
                for (final m in digerleri)
                  Padding(padding: const EdgeInsets.only(bottom: 10), child: _UyeKarti(uye: m)),
              _Baslik(tx('Ara', 'Call')),
              ..._aramaBolumu(),
              const SizedBox(height: 24),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size.fromHeight(64), foregroundColor: Renk.gri),
                onPressed: _normaleDon,
                child: Text(tx('Normal görünüme dön', 'Back to normal view'), style: const TextStyle(decoration: TextDecoration.underline)),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _selam(AppState app) {
    final ad = app.user?.name ?? '';
    final calisiyor = _paylasiyor(app) && !paylasimIzniYok(_erisim);
    final renk = calisiyor ? AfetRenk.iyi : Renk.sos;
    final metin = calisiyor
        ? tx('Konumun ailenle paylaşılıyor', 'Your location is shared with your family')
        : tx('Konumun gönderilmiyor. Düzeltmek için dokun', "Your location isn't being sent. Tap to fix");
    final satir = Row(children: [
      Icon(calisiyor ? Icons.location_on_rounded : Icons.location_off_rounded, color: renk, size: 28),
      const SizedBox(width: 8),
      Expanded(child: Text(metin, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: renk))),
    ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(header: true, child: Text(tx('Merhaba $ad', 'Hello $ad'), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: Renk.deniz))),
      const SizedBox(height: 6),
      if (calisiyor)
        satir
      else
        Semantics(
          button: true,
          label: metin,
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _paylasimiDuzelt(app),
            child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 64), child: satir),
          ),
        ),
    ]);
  }

  Widget _onay() => Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.check_rounded, color: AfetRenk.iyi, size: 28),
            const SizedBox(width: 6),
            Flexible(child: Text(tx('Ailene iletildi', 'Sent to your family'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AfetRenk.iyi))),
          ]),
        ),
      );

  Widget _afetKarti(AfetKontrol k, Member? ben) {
    final benim = ben == null ? null : k.uye(ben.id);
    final soru = benim == null || benim.bekliyor;
    final cid = _app.detail!.id;
    return _Kart(
      kenar: AfetRenk.bant,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (k.isTest) ...[const Align(alignment: Alignment.centerLeft, child: DenemeEtiketi(buyuk: true)), const SizedBox(height: 8)],
        if (soru) ...[
          Semantics(header: true, child: Text(tx('İyi misin?', 'Are you OK?'), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: Renk.deniz))),
          const SizedBox(height: 12),
          _BuyukDugme(
            key: const ValueKey('sade-afet-iyi'),
            renk: AfetRenk.iyi,
            simge: Icons.check_circle_rounded,
            metin: tx('İyiyim', "I'm safe"),
            anlam: tx('İyiyim: afet sorusuna iyi olduğunu yanıtla', "I'm safe: answer the emergency check that you're OK"),
            onTap: _gonderiliyor ? null : () => _afetYanitla(true),
          ),
          const SizedBox(height: 10),
          _BuyukDugme(
            key: const ValueKey('sade-afet-yardim'),
            renk: AfetRenk.yardim,
            simge: Icons.sos_rounded,
            metin: tx('Yardım lazım', 'I need help'),
            anlam: tx('Yardım lazım: ailene yardım istediğini bildir', 'I need help: tell your family you need help'),
            onTap: _gonderiliyor ? null : () => _afetYanitla(false),
          ),
        ] else ...[
          Row(children: [
            Icon(afetDurumu(benim).simge, color: afetDurumu(benim).renk, size: 32),
            const SizedBox(width: 8),
            Expanded(
              child: Text(tx('Durumun: ${afetDurumu(benim).metin}', 'Your status: ${afetDurumu(benim).metin}'),
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: afetDurumu(benim).renk)),
            ),
          ]),
        ],
        const SizedBox(height: 8),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size.fromHeight(64)),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AfetEkrani(circleId: cid))),
          child: Text(tx('Ailenin durumunu gör', "See your family's status")),
        ),
      ]),
    );
  }

  Widget _smsKarti() => _Kart(
        renk: const Color(0xFFFFF4E5),
        kenar: AfetRenk.bant,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tx('İnternet yok gibi görünüyor. Durumunu SMS ile bildir', 'You seem to be offline. Tell your status by SMS'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Renk.deniz)),
          const SizedBox(height: 10),
          if (_kisiler.isEmpty)
            Text(tx('SMS gönderilecek yakının yok. Aşağıdan ekleyebilirsin.', 'You have no contacts to text. You can add them below.'), style: const TextStyle(fontSize: 16))
          else
            for (final k in _kisiler)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Semantics(
                  button: true,
                  label: tx('${k.ad} kişisine SMS gönder', 'Send SMS to ${k.ad}'),
                  excludeSemantics: true,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(64), backgroundColor: AfetRenk.bant),
                    onPressed: () => _smsGonder(k),
                    icon: const Icon(Icons.sms_rounded),
                    label: Text(tx('SMS: ${k.ad}', 'SMS: ${k.ad}')),
                  ),
                ),
              ),
          Text(tx('Mesaj uygulaması açılır, "Gönder"e sen basarsın.', 'Your messaging app opens; you tap "Send" yourself.'), style: const TextStyle(color: Renk.gri)),
        ]),
      );

  List<Widget> _aramaBolumu() => [
        for (final k in _kisiler)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              button: true,
              label: tx('${k.ad} kişisini ara', 'Call ${k.ad}'),
              excludeSemantics: true,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(64),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                onPressed: () => _ara(aramaAdresi(k.telefon)),
                icon: const Icon(Icons.phone_rounded, size: 28),
                label: Text(tx('Ara: ${k.ad}', 'Call: ${k.ad}')),
              ),
            ),
          ),
        if (_kisiler.isEmpty) ...[
          Text(tx('Aramak istediğin kişileri ekle. Yalnızca bu telefonda saklanır.', 'Add the people you want to call. Stored only on this phone.'),
              style: const TextStyle(fontSize: 16, color: Renk.gri)),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(64), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
            onPressed: _yakinEkle,
            icon: const Icon(Icons.person_add_alt_1_rounded, size: 28),
            label: Text(tx('Yakınlarını ekle', 'Add your contacts')),
          ),
          const SizedBox(height: 10),
        ] else if (_kisiler.length < SmsKisisi.enFazla)
          TextButton.icon(
            style: TextButton.styleFrom(minimumSize: const Size.fromHeight(64)),
            onPressed: _yakinEkle,
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: Text(tx('Yakın ekle', 'Add a contact')),
          ),
        Semantics(
          button: true,
          label: tx('112 acil çağrı merkezini ara', 'Call 112 emergency number'),
          excludeSemantics: true,
          child: FilledButton.icon(
            key: const ValueKey('sade-112'),
            style: FilledButton.styleFrom(
              backgroundColor: Renk.sos,
              minimumSize: const Size.fromHeight(64),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
            ),
            onPressed: () => _ara(acilAramaAdresi),
            icon: const Icon(Icons.phone_in_talk_rounded, size: 28),
            label: Text(tx('112 Acil', '112 Emergency')),
          ),
        ),
      ];
}

class _Baslik extends StatelessWidget {
  const _Baslik(this.metin);

  final String metin;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 28, 4, 10),
        child: Semantics(header: true, child: Text(metin, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Renk.deniz))),
      );
}

class _Kart extends StatelessWidget {
  const _Kart({required this.child, this.renk = Colors.white, this.kenar = Renk.cizgi});

  final Widget child;
  final Color renk;
  final Color kenar;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: renk, borderRadius: BorderRadius.circular(20), border: Border.all(color: kenar, width: 2)),
        child: child,
      );
}

/// Dev düğme: simge ve yazı, en az 80 dp; ekran okuyucuya [anlam] söylenir
class _BuyukDugme extends StatelessWidget {
  const _BuyukDugme({super.key, required this.renk, required this.simge, required this.metin, required this.anlam, required this.onTap});

  final Color renk;
  final IconData simge;
  final String metin;
  final String anlam;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: onTap != null,
        label: anlam,
        excludeSemantics: true,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: renk,
            minimumSize: const Size.fromHeight(88),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
          onPressed: onTap,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(simge, size: 36),
            const SizedBox(width: 12),
            Flexible(child: Text(metin, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900))),
          ]),
        ),
      );
}

/// Üye kartı: fotoğraf/baş harf, ad ve düz durum cümleleri. Konumu görülebiliyorsa dokununca
/// tam ekran harita o üyeye odaklı açılır.
class _UyeKarti extends StatelessWidget {
  const _UyeKarti({required this.uye});

  final Member uye;

  @override
  Widget build(BuildContext context) {
    final m = uye;
    final cumleler = sadeDurumCumleleri(m);
    final haritada = m.location != null && m.sharingEnabled;
    final etiket = [
      m.name,
      ...cumleler.map((c) => c.metin),
      if (haritada) tx('Haritada görmek için dokun', 'Tap to see on the map'),
    ].join('. ');
    final sos = m.sosId != null;
    return Semantics(
      button: haritada,
      label: etiket,
      excludeSemantics: true,
      child: Material(
        color: sos ? const Color(0xFFFFECEC) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: sos ? Renk.sos : Renk.cizgi, width: 2)),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: haritada ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SadeHarita(uyeId: m.id))) : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 88),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                MemberAvatar(name: m.name, color: m.avatarColor, size: 60, userId: m.id, photoVersion: m.photoVersion, sos: sos),
                const SizedBox(width: 14),
                Expanded(child: _UyeYazisi(uye: m, cumleler: cumleler)),
                if (haritada) const Icon(Icons.chevron_right_rounded, size: 32, color: Renk.gri),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _UyeYazisi extends StatelessWidget {
  const _UyeYazisi({required this.uye, required this.cumleler});

  final Member uye;
  final List<SadeCumle> cumleler;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(uye.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Renk.murekkep)),
        for (final c in cumleler)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (c.uyari) ...[const Icon(Icons.warning_amber_rounded, color: Renk.sos, size: 22), const SizedBox(width: 4)],
              Expanded(
                child: Text(c.metin, style: TextStyle(fontSize: 17, fontWeight: c.uyari ? FontWeight.w800 : FontWeight.w500, color: c.uyari ? Renk.sos : Renk.murekkep)),
              ),
            ]),
          ),
      ]);
}

/// Sade görünümün tam ekran haritası: bir üyeye odaklı, üstte dev "Geri" düğmesi. Üye hareket ettikçe
/// kamera onu izler.
class SadeHarita extends StatefulWidget {
  const SadeHarita({super.key, required this.uyeId});

  final int uyeId;

  @override
  State<SadeHarita> createState() => _SadeHaritaState();
}

/// Haritada üyeye odaklanırken boşluk: nokta, üstteki Geri düğmesinin ve üye kartının ([katmanAlti]:
/// katmanın ekrandaki alt kenarı) altında kalır
EdgeInsets sadeHaritaBoslugu(double katmanAlti) => EdgeInsets.fromLTRB(40, katmanAlti + 40, 40, 60);

class _SadeHaritaState extends State<SadeHarita> {
  MapLibreMapController? _c;
  bool _hazir = false;
  Object? _sonUyeler;

  /// Üstteki Geri + üye kartı katmanı; odak boşluğu onun alt kenarından hesaplanır
  final _katman = GlobalKey();

  double _katmanAlti() {
    final k = _katman.currentContext?.findRenderObject();
    if (k is! RenderBox || !k.hasSize) return 180;
    return k.localToGlobal(Offset.zero).dy + k.size.height;
  }

  Member? _uye(AppState app) => app.detail?.members.where((m) => m.id == widget.uyeId).firstOrNull;

  Future<void> _stilHazir() async {
    final c = _c;
    if (c == null) return;
    final app = context.read<AppState>();
    final uyeler = app.detail?.members ?? const <Member>[];
    _sonUyeler = app.detail?.members;
    try {
      HaritaKatmani.stilYuklendi(c);
      await HaritaKatmani.yerleriEkle(c, app.places);
      await HaritaKatmani.uyeleriEkle(c, uyeler);
      _hazir = true;
      await _odakla();
    } catch (e) {
      debugPrint('Sade harita kurulamadı: $e');
    }
  }

  Future<void> _odakla() async {
    final c = _c;
    final l = mounted ? _uye(context.read<AppState>())?.location : null;
    if (c == null || l == null) return;
    await noktalaraSigdir(c, [LatLng(l.lat, l.lng)], bosluk: sadeHaritaBoslugu(_katmanAlti()), tekNoktaYakinlik: 16);
  }

  /// Yeni konumlar gelince işaretler güncellenir ve kamera üyeyi izler
  void _senkronla(AppState app) {
    final c = _c;
    final uyeler = app.detail?.members;
    if (c == null || !_hazir || uyeler == null || identical(uyeler, _sonUyeler)) return;
    _sonUyeler = uyeler;
    HaritaKatmani.uyeleriGuncelle(c, uyeler).then((_) => _odakla()).catchError((Object e) => debugPrint('Sade harita güncellenemedi: $e'));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final m = _uye(app);
    final l = m?.location;
    _senkronla(app);
    return SadeOlcek(
      child: Scaffold(
        body: Stack(children: [
          if (l != null)
            Semantics(
              label: tx('${m!.name} haritada', '${m.name} on the map'),
              child: TemelHarita(
                baslangic: CameraPosition(target: LatLng(l.lat, l.lng), zoom: 16),
                onMapCreated: (c) => _c = c,
                onStyleLoaded: _stilHazir,
                egilebilir: false,
              ),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: HaritaUstu(
                // Büyük yazıda kart uzasa da katman ekranın üst yarısında kalır, kart kendi içinde kayar:
                // haritadaki üye görünür kalsın
                child: ConstrainedBox(
                  key: _katman,
                  constraints: BoxConstraints(maxHeight: math.max(160, MediaQuery.sizeOf(context).height / 2 - MediaQuery.paddingOf(context).top - 8)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                    Semantics(
                      button: true,
                      label: tx('Geri dön', 'Go back'),
                      excludeSemantics: true,
                      child: FilledButton.icon(
                        key: const ValueKey('sade-harita-geri'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(72),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                          textStyle: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
                        ),
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_rounded, size: 32),
                        label: Text(tx('Geri', 'Back')),
                      ),
                    ),
                    if (m != null) ...[
                      const SizedBox(height: 10),
                      Flexible(
                        child: Material(
                          key: const ValueKey('sade-harita-kart'),
                          color: Colors.white,
                          elevation: 4,
                          borderRadius: BorderRadius.circular(20),
                          clipBehavior: Clip.antiAlias,
                          child: SingleChildScrollView(padding: const EdgeInsets.all(14), child: _UyeYazisi(uye: m, cumleler: sadeDurumCumleleri(m))),
                        ),
                      ),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
