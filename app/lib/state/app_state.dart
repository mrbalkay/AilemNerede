import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, AppLifecycleState, WidgetsBinding;
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../config.dart';
import '../services/foto_onbellegi.dart';
import '../services/magaza.dart';
import '../l10n/dil.dart';
import '../services/guncelleme.dart';
import '../services/location_service.dart';
import '../services/notifications.dart';
import '../services/ota_guncelleme.dart' show OtaRizaSorusuKaydi, otaPlatformu;
import '../services/bildirim_yonlendirme.dart';
import '../services/kaza_algilama.dart';
import '../services/kaza_yonlendirme.dart';
import '../services/sos_yedek.dart';
import '../services/push.dart';
import '../services/push_testi.dart';
import '../widgets/common.dart';
import '../screens/kaza_algilama_ekrani.dart' show kazaRizasiGovdesi;
import '../screens/yolculuk_rizasi.dart';
import 'session_store.dart';

/// offline: oturum var ama açılışta sunucuya ulaşılamadı (ağ yok, zaman aşımı, 5xx).
/// Oturum korunur; "Tekrar dene" ile [AppState.bootstrap] yeniden çağrılır.
enum AppStatus { loading, signedOut, needsCircle, ready, offline }

/// Yoklamada gelen olay ve (varış/ayrılışta) yerin kimliği. [telafi]: olay, çember bir süre
/// yoklanmadığı aralıkta oluştu (soğuk açılış, uzun arka plan, askıya alınma): kaçırılan olay.
typedef _Olay = ({FeedEvent olay, int? yerId, bool telafi});

/// Bir çemberin yoklama sonucu: yeni olaylar ve (bütün sayfalar alındıysa) yoklamanın başladığı an
typedef _CemberTuru = ({int cid, List<_Olay> olaylar, DateTime? yoklandi});

/// Gösterilecek yerel bildirim
typedef _YerelBildirim = ({int id, String title, String body, String channel, String? payload});

/// Varsayılanı açık bayraklar: bayrak listesi yüklenemezse de açık sayılır
const _varsayilanAcik = {'activity_status', 'satellite_map', 'history_timeline', 'sade_gorunum'};

/// Haritayı yoklama aralığı: çemberde (benden başka) hareket eden biri varsa 5 sn, yoksa 15 sn
Duration yoklamaAraligi(List<Member> uyeler, {DateTime? simdi}) {
  final canli = uyeler.any((m) =>
      !m.isMe && m.sharingEnabled && konumTaze(m.location, simdi: simdi) && (m.location!.activity?.hareketli ?? false));
  return Duration(seconds: canli ? AppConfig.canliPollSeconds : AppConfig.pollSeconds);
}

/// Uygulamanın tek durum kaynağı: oturum, çemberler, seçili çember, yerler, akış yoklaması.
class AppState extends ChangeNotifier {
  /// [arkaPlan]: iOS'un konum olayıyla arka planda başlattığı başsız motorda (arkaPlanMain) çalışır.
  /// Ekran yoktur: hiçbir izin sorulmaz, ön plan yoklaması yapılmaz, güncelleme denetlenmez;
  /// yalnızca konum paylaşımı ve (push yoksa) seyrek olay yoklaması sürer.
  AppState({this.arkaPlan = false, Api? istemci})
      : api = istemci ?? Api(),
        _foreground = !arkaPlan {
    FotoOnbellegi.bagla(api.bytes);
    api.onUnauthorized = (e) {
      signOutMessage = e.isSuspended ? e.message : null;
      _signOutLocal();
    };
    // Push çalışır/çalışmaz olunca arka plan yoklaması yeniden değerlendirilir
    PushService.degisti.addListener(_pushDegisti);
  }

  final bool arkaPlan;

  final Api api;
  final _prefs = SharedPreferencesAsync();

  AppStatus status = AppStatus.loading;
  User? user;
  List<CircleSummary> circles = [];
  int? selectedCircleId;
  CircleDetail? detail;
  List<Place> places = [];
  Map<String, bool> features = {};
  bool premium = false;

  /// Mağazadaki abonelik ürünleri: ürün kimliği => paket (pro | gold). Fiyatlar mağazadan okunur;
  /// Gold ürünleri sunucu Gold satışını açınca gelir.
  Map<String, String> magazaUrunleri = const {};
  bool goldIlgi = false;

  /// Kişinin kendi aboneliği (başka çemberdeyse ikinci abonelik yerine taşıma önerilir)
  KendiAbonelik? kendiAbonelik;
  SigortaAyari sigorta = const SigortaAyari();
  bool pushAbroadConsent = false;

  /// "Küçük güncellemeleri otomatik al": hata düzeltmeleri için Shorebird'e (ABD) sorulmasına, yani
  /// yurt dışı aktarıma ayrıca verilen açık rıza (ota_abroad). Varsayılan kapalı, kayıt için gerekmez.
  bool otaAbroadConsent = false;

  /// Shorebird'e sorulabilir mi: giriş yapılmış ve küçük güncelleme rızası verilmiş. main bunu her
  /// değişimde OtaGuncelleme.rizaDurumu'na iletir; false olunca denetim hemen durur, bar kalkar.
  bool get otaSorulabilir => otaAbroadConsent && (status == AppStatus.ready || status == AppStatus.needsCircle);

  /// Yolculuk özeti rızası; null: hiç sorulmamış (eski hesap), ana ekranda bir kez sorulur.
  bool? tripSummaryConsent;

  /// Kaza algılama rızası (yolculuk rızasından ayrı, sürümlü); null: verilmemiş ya da eski metne verilmiş
  bool? kazaRizasi;

  /// Sunucu kaza algılamaya erişim verdi (bayrak + Gold ya da yönetim panelinden beta):
  /// GET /features > crash_detection.eligible
  bool kazaErisimi = false;
  bool permissionIntroDone = false;

  /// Sade görünüm (yaşlı aile üyeleri için tek ekran): cihaza özel tercih, sunucuya gitmez.
  /// Bilerek çıkışta sıfırlanır, oturum düşmesinde kalır. Etkin olup olmadığı için [sadeGorunumEtkin].
  bool sadeGorunum = false;
  String? pendingJoinCode;

  /// Mağazadaki yeni sürüm ("Güncelle" barı); null: güncel ya da bilinmiyor
  GuncellemeBilgisi? guncelleme;

  /// Kullanıcı barı bu oturumda kapattı; uygulama yeniden açılınca bar yine çıkar
  bool guncellemeGizli = false;
  DateTime? _guncellemeDenetlendi;

  /// Açılışta sunucu ağ dışı bir hata döndürdüyse (ör. 5xx, bakım) sunucunun mesajı;
  /// ağ yoksa null (Bağlantı yok ekranı kendi metnini gösterir).
  String? offlineMessage;

  /// Oturum sunucu tarafından kapatıldıysa nedeni (ör. hesap askıya alındı); karşılama ekranında görünür.
  String? signOutMessage;

  Timer? _poll;
  bool _foreground;

  /// Arayüz uygulamasında ön/arka plan geçişleri ([yasamDongusunuIzle])
  AppLifecycleListener? _yasamDongusu;

  /// Uygulama açılıştan beri en az bir kez etkin (resumed) oldu
  bool _hicEtkinOldu = false;

  /// Başsız motor kapanıyor ([arkaPlanKapat]): hiçbir iş başlatılmaz
  bool _kapandi = false;

  /// Başsız motorda açılış sunucuya ulaşamadı: Bağlantı yok ekranı olmadığından kendisi yeniden dener
  Timer? _arkaPlanYenidenDeneme;
  static const arkaPlanYenidenDenemeAraligi = Duration(seconds: 60);

  /// Çember başına görülen en son olay kimliği. Kayıt yoksa (ya da null) kimlik bilinmiyor:
  /// ilk başarılı yoklama yalnızca en yeni kimliği alır, geçmişi bildirim olarak yeniden göstermez.
  final Map<int, int> _sonOlay = {};

  /// Çember başına son başarılı olay yoklamasının (ya da başlangıç kimliğinin sunucudan alındığı)
  /// an. Yoksa (soğuk açılışta kayıtlı kimlikten devam) ya da [telafiEsigi]'nden eskiyse,
  /// aradaki olaylar "kaçırılan" ([_Olay.telafi]) sayılır.
  final Map<int, DateTime> _sonYoklama = {};

  /// Yoklama turu sürüyor: yavaş ağda (20 sn zaman aşımı > 15 sn aralık) turlar üst üste binmez
  bool _turSuruyor = false;

  /// Tur sürerken öne gelindi: tur bitince tam bir tur daha yapılır
  bool _turBekliyor = false;
  int _turSayaci = 0;

  /// Bağlantı yok ekranından yeniden açılış sürüyor (düğme ve otomatik deneme üst üste binmez)
  Future<void>? _yenidenAcilis;

  /// Çıkış sürerken (durum henüz signedOut olmadan) konum paylaşımı yeniden başlatılmasın
  bool _cikisSuruyor = false;

  CircleSummary? get selectedCircle => circles.where((c) => c.id == selectedCircleId).firstOrNull;
  bool get sharingAnywhere => circles.any((c) => c.sharingEnabled);
  bool feature(String key) => features[key] ?? _varsayilanAcik.contains(key);

  // ---------------- Sade görünüm ----------------

  static const _kSadeGorunum = 'an_sade_gorunum';

  /// Ana ekranda sekmeler yerine sade ekran. Sunucu bayrağı (sade_gorunum) kapatılırsa cihaz normal
  /// görünüme döner; tercih silinmez, bayrak yeniden açılınca geri gelir. Web'de yok (arama, SMS
  /// ve konum paylaşımı telefonda).
  bool get sadeGorunumEtkin => !kIsWeb && sadeGorunum && feature('sade_gorunum');

  Future<void> sadeGorunumAyarla(bool acik) async {
    sadeGorunum = acik;
    notifyListeners();
    await _prefs.setBool(_kSadeGorunum, acik);
  }

  // ---------------- Güncelleme ----------------

  /// Açılışta ve öne her gelişte (en çok saatte bir) mağazadaki sürümü sorar. Web hep günceldir.
  Future<void> guncellemeDenetle({bool zorla = false}) async {
    if (kIsWeb) return;
    final simdi = DateTime.now();
    final son = _guncellemeDenetlendi;
    if (!zorla && son != null && simdi.difference(son) < const Duration(hours: 1)) return;
    _guncellemeDenetlendi = simdi;
    final g = await Guncelleme.denetle(api, platform: SessionStore.platform, kurulu: AppConfig.appVersion);
    if (g?.surum != guncelleme?.surum) {
      guncelleme = g;
      guncellemeGizli = false;
      notifyListeners();
    }
  }

  void guncellemeyiGizle() {
    guncellemeGizli = true;
    notifyListeners();
  }

  // ---------------- Oturum ----------------

  Future<void> bootstrap() async {
    // Her açılışta: oturumdan bağımsız, giriş ekranında da bar çıkar
    // Bağlantı yok ekranının otomatik denemelerinde saatlik sınır geçerli
    if (!arkaPlan) unawaited(guncellemeDenetle(zorla: status != AppStatus.offline));
    permissionIntroDone = await _prefs.getBool('an_perm_intro_done') ?? false;
    sadeGorunum = await _prefs.getBool(_kSadeGorunum) ?? false;
    _readJoinCodeFromUrl();
    final String? token;
    try {
      token = await SessionStore.token();
    } on SessionStoreUnavailable {
      // iOS anahtarlığı okunamadı (ör. telefon kilitliyken arka planda açılış). Oturum bilinmiyor,
      // kapalı sayılmaz: "Bağlantı yok" ekranı kendiliğinden yeniden dener.
      offlineMessage = null;
      if (_acilisSuruyor) _set(AppStatus.offline);
      await _cevrimdisiPaylasim();
      return;
    }
    if (token == null) {
      _set(AppStatus.signedOut);
      return;
    }
    // Eski kurulumların anahtarlık kaydı kilitliyken de okunabilir hale getirilir (tekrar çağrılabilir)
    try {
      await SessionStore.migrateAccessibility();
    } catch (e) {
      debugPrint('Anahtarlık taşınamadı: $e');
    }
    offlineMessage = null;
    try {
      await _loadMe();
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        signOutMessage = e.isSuspended ? e.message : null;
        await _signOutLocal();
      } else if (_acilisSuruyor) {
        // Ağ yok / zaman aşımı / sunucu hatası: oturumu (token) koru, "Tekrar dene" ekranı.
        // Yalnızca 401 (ya da askı) oturumu kapatır.
        offlineMessage = e.isNetwork ? null : e.message;
        _set(AppStatus.offline);
        await _cevrimdisiPaylasim();
      }
    } catch (_) {
      // Beklenmeyen yanıt (ör. otel/kafe ağının giriş sayfası JSON yerine HTML döner → TypeError)
      // ya da anahtarlık okunamadı: açılış ekranında sonsuza dek kalmasın, "Tekrar dene" ekranına geç.
      if (_acilisSuruyor) {
        _set(AppStatus.offline);
        await _cevrimdisiPaylasim();
      }
    }
  }

  /// Açılış henüz sonuçlanmadı (ilk açılış ya da Bağlantı yok ekranından yeniden deneme)
  bool get _acilisSuruyor => status == AppStatus.loading || status == AppStatus.offline;

  /// Açılış sunucuya ulaşamadı ama oturum var ve paylaşım en son açıktı: konum yine toplanır,
  /// noktalar kuyrukta bekler ve bağlantı gelince gönderilir.
  Future<void> _cevrimdisiPaylasim() async {
    _arkaPlandaYenidenDene();
    if (!LocationService.supported || !permissionIntroDone || _cikisSuruyor || _kapandi) return;
    if (await _prefs.getBool(_kPaylasimSon) != true) return;
    try {
      await LocationService.start();
    } catch (e) {
      debugPrint('Çevrimdışı konum paylaşımı başlatılamadı: $e');
    }
  }

  static const _kPaylasimSon = 'an_sharing_last';

  void _arkaPlandaYenidenDene() {
    if (!arkaPlan || _kapandi) return;
    _arkaPlanYenidenDeneme?.cancel();
    _arkaPlanYenidenDeneme = Timer(arkaPlanYenidenDenemeAraligi, () {
      _arkaPlanYenidenDeneme = null;
      if (status == AppStatus.offline && !_kapandi) unawaited(retryBootstrap());
    });
  }

  /// Paylaşımın son bilinen durumu (açılış çevrimdışı kalırsa kullanılır)
  void _paylasimiHatirla() => unawaited(_prefs.setBool(_kPaylasimSon, sharingAnywhere));

  /// Bağlantı yok ekranındaki "Tekrar dene" ve otomatik yeniden deneme. Ekran yerinde kalır
  /// (açılış ekranına dönülmez); aynı anda gelen denemeler tek açılışta birleşir.
  Future<void> retryBootstrap() {
    if (status != AppStatus.offline) _set(AppStatus.loading);
    return _yenidenAcilis ??= bootstrap().whenComplete(() => _yenidenAcilis = null);
  }

  /// Web'de /app/#/katil/KOD bağlantısından gelen davet kodu
  void _readJoinCodeFromUrl() {
    if (!kIsWeb) return;
    final frag = Uri.base.fragment;
    final m = RegExp(r'katil/([A-Za-z0-9]{6,8})').firstMatch(frag);
    if (m != null) pendingJoinCode = m.group(1)!.toUpperCase();
  }

  Future<Map<String, dynamic>> _device() async => {
        'install_id': await SessionStore.installId(),
        'platform': SessionStore.platform,
        'app_version': AppConfig.appVersion,
        'channel_schema': LocalNotifications.kanalSemasi,
      };

  Future<void> login(String email, String password) async {
    final r = await api.post('/auth/login', {'email': email, 'password': password, 'device': await _device()});
    await _afterAuth(r);
  }

  Future<void> register({
    required String name,
    required String email,
    required String password,
    required bool minor,
    required bool guardian,
    required bool pushAbroad,
    required bool otaAbroad,
    required bool tripSummary,
  }) async {
    final r = await api.post('/auth/register', {
      ...kayitGovdesi(
          name: name,
          email: email,
          password: password,
          minor: minor,
          guardian: guardian,
          pushAbroad: pushAbroad,
          otaAbroad: otaAbroad,
          tripSummary: tripSummary),
      'device': await _device(),
    });
    // Kayıt ekranı güncelleme ve bildirim (push) rızalarını sordu: ana ekranda yeniden sorulmaz (kutuyu
    // boş bırakan kişiye aynı rıza hemen yeniden sorulmasın). Ana ekran açılmadan (_afterAuth hazır
    // duruma geçirmeden) işaretlenir.
    final uid = ((r['user'] as Map?)?['id'] as num?)?.toInt();
    if (otaPlatformu && uid != null) {
      try {
        await OtaRizaSorusuKaydi.isaretle(uid);
      } catch (e) {
        debugPrint('Güncelleme rızası sorusu işaretlenemedi: $e');
      }
    }
    if (PushService.available && uid != null) {
      try {
        await PushRizaSorusuKaydi.isaretle(uid);
      } catch (e) {
        debugPrint('Bildirim rızası sorusu işaretlenemedi: $e');
      }
    }
    await _afterAuth(r);
  }

  /// Kayıt isteğinin gövdesi (cihaz bilgisi hariç). 13 yaşından küçükler kayıt olamaz:
  /// 13-17 yaş ("minor") kaydında veli izni ve "13 yaşından büyüğüm" beyanı gönderilir.
  @visibleForTesting
  static Map<String, dynamic> kayitGovdesi({
    required String name,
    required String email,
    required String password,
    required bool minor,
    required bool guardian,
    required bool pushAbroad,
    required bool otaAbroad,
    required bool tripSummary,
  }) =>
      {
        'name': name,
        'email': email,
        'password': password,
        'age_group': minor ? 'minor' : 'adult',
        'consents': {
          'kvkk_notice': true,
          'location': true,
          if (minor) 'guardian': guardian,
          if (minor) 'age_13_plus': true,
          'push_abroad': pushAbroad,
          'ota_abroad': otaAbroad,
          ...yolculukRizasi(tripSummary),
        },
      };

  Future<void> _afterAuth(Map<String, dynamic> r) async {
    final u = User.fromJson(r['user'] as Map<String, dynamic>);
    await SessionStore.save(r['token'] as String, u.id);
    signOutMessage = null;
    await _loadMe();
  }

  Future<void> _loadMe() async {
    final r = await api.get('/me');
    user = User.fromJson(r['user'] as Map<String, dynamic>);
    pushAbroadConsent = (r['consents'] as Map?)?['push_abroad'] == true;
    // Başka cihazdan geri alındıysa da buradan öğrenilir (eski sunucu alanı göndermez: kapalı)
    otaAbroadConsent = (r['consents'] as Map?)?['ota_abroad'] == true;
    final trip = (r['consents'] as Map?)?['trip_summary'];
    tripSummaryConsent = trip is bool ? trip : null;
    kazaRizasi = kazaRizasiOku(r['consents']);
    circles = (r['circles'] as List).map((c) => CircleSummary.fromJson(c as Map<String, dynamic>)).toList();
    _paylasimiHatirla();
    await _loadFeatures();
    // Push kaydı arka planda sürer; sonucu (PushService.degisti) arka plan yoklamasını yeniden
    // değerlendirir. Başsız motorda bildirim izni sorulmaz. Rıza başka cihazdan geri alındıysa
    // bu süreçteki kayıt kapatılır. Çember yokken de kaydedilir: çember kurulunca ya da katılınca
    // (uygulama yeniden açılmadan) gelen ilk SOS da push ile ulaşsın. Çember yokken bildirim izni
    // penceresi açılmaz (çember kurma ekranına binmesin): jeton izinsiz de alınır, izin ana ekrandaki
    // ilk sorularda istenir.
    if (pushAbroadConsent) {
      unawaited(PushService.enable(api, izinIste: !arkaPlan && circles.isNotEmpty));
    } else if (PushService.acik) {
      unawaited(PushService.disable());
    }
    if (circles.isEmpty) {
      selectedCircleId = null;
      detail = null;
      _set(AppStatus.needsCircle);
      return;
    }
    final saved = await _prefs.getInt('an_selected_circle');
    selectedCircleId = circles.any((c) => c.id == saved) ? saved : circles.first.id;
    _set(AppStatus.ready);
    try {
      await Future.wait([refreshDetail(), refreshPlaces(), _olaylariHazirla(kayitliIlk: true)]);
    } catch (e) {
      // Ayrıntılar yüklenemese de konum paylaşımı, bildirimler ve yoklama kurulmalı;
      // eksikler ilk yoklamada / ekran yenilemesinde gelir.
      debugPrint('İlk yükleme eksik kaldı: $e');
    }
    _startPolling();
    // Yarım kalan satın alım ya da yenileme varsa mağaza şimdi iletir; sunucuya doğrulatılır
    if (!arkaPlan && feature('premium')) satinAlma.baslat();
    try {
      await syncTracking();
    } catch (e) {
      debugPrint('Konum takibi başlatılamadı: $e');
    }
  }

  Future<void> _loadFeatures() async {
    try {
      await _bayraklariOku();
    } catch (_) {
      features = {};
    }
  }

  /// Öne gelişte ve sunucu "özellik kapalı" dediğinde bayraklar yeniden okunur: ör. sade görünümün
  /// acil geri alınması uygulamanın yeniden açılmasını beklemez. Alınamazsa eskileri kalır
  /// (çevrimdışı öne gelişte açık özellikler kapanmasın).
  Future<void> bayraklariYenile() async {
    try {
      await _bayraklariOku();
    } catch (e) {
      debugPrint('Özellik bayrakları yenilenemedi: $e');
      return;
    }
    notifyListeners();
  }

  Future<void> _bayraklariOku() async {
    final r = await api.get('/features');
    features = (r['flags'] as Map<String, dynamic>).map((k, v) => MapEntry(k, v == true));
    premium = (r['premium'] as Map?)?['active'] == true;
    kendiAbonelik = KendiAbonelik.fromJson((r['premium'] as Map?)?['own']);
    magazaUrunleri = magazaUrunleriOku(r['store']);
    goldIlgi = (r['gold'] as Map?)?['interested'] == true;
    sigorta = r['insurance'] is Map<String, dynamic> ? SigortaAyari.fromJson(r['insurance'] as Map<String, dynamic>) : const SigortaAyari();
    // Kaza algılama: eligible (bayrak + Gold ya da beta), consent (güncel metne verilmiş rıza; yoksa null)
    final kaza = r['crash_detection'];
    kazaErisimi = kaza is Map && kaza['eligible'] == true;
    if (kaza is Map && kaza.containsKey('consent')) kazaRizasi = kazaRizasiOku({'crash_detection': kaza['consent']});
    await _kazaAyariniYaz();
  }

  // ---------------- Kaza algılama ----------------

  /// Kaza algılama bu hesapta kullanılabilir: sunucu bayrağı açık ve erişim (Gold ya da beta) var.
  /// Web'de yok (sensör ve konum paylaşımı telefonda).
  bool get kazaAlgilamaKullanilabilir => !kIsWeb && feature('crash_detection') && kazaErisimi;

  /// Algılama açık: kullanılabilir ve rıza verilmiş
  bool get kazaAlgilamaEtkin => kazaAlgilamaKullanilabilir && kazaRizasi == true;

  /// Ayar (Ben satırı ve ekran) görünür: kullanılabilir ya da rıza verilmiş. Erişim kalksa da
  /// (bayrak, Gold, beta) kişi rızasını geri alıp kaza kayıtlarını sildirebilmeli.
  bool get kazaAyariGorunur => kazaAlgilamaKullanilabilir || kazaRizasi == true;

  /// /me consents.crash_detection: true/false; sürüm eskiyse ya da hiç verilmediyse null
  static bool? kazaRizasiOku(Object? consents) {
    final v = consents is Map ? consents['crash_detection'] : null;
    return v is bool ? v : null;
  }

  /// Konum paylaşımının çalıştığı isolate (Android ön plan hizmeti) cihazdaki ayarı okur; algılamaya
  /// hemen haber verilir (iOS'ta aynı motorda, Android'de hizmete veriyle). Rıza yoksa (başka cihazdan
  /// geri alındıysa da) telefondaki aday kayıtları silinir.
  Future<void> _kazaAyariniYaz() async {
    await KazaAyari.yaz(kazaAlgilamaEtkin);
    unawaited(KazaYonlendirme.etkinlikDegisti().catchError((Object e) => debugPrint('Kaza algılamaya haber verilemedi: $e')));
    if (kazaRizasi != true) await _kazaKayitlariniSil();
  }

  Future<void> _kazaKayitlariniSil() async {
    try {
      await KazaKayitlari.sil();
    } catch (e) {
      debugPrint('Kaza kayıtları silinemedi: $e');
    }
  }

  /// Ayrı, sürümlü rıza. Geri alınınca algılama durur, telefondaki aday kayıtları silinir (sunucu
  /// da kişinin kaza kayıtlarını siler).
  Future<void> setKazaRizasi(bool granted) async {
    await api.put('/me/consents', kazaRizasiGovdesi(granted));
    kazaRizasi = granted;
    await _kazaAyariniYaz();
    notifyListeners();
  }

  /// Gönderilen kaza bildiriminden sonra "Aslında iyiyim": çembere crash_cancelled gider
  Future<void> kazaYanlisAlarm(int kayitId) => api.post('/crash-events/$kayitId/status', {'status': 'false_alarm'});

  /// GET /features store: items ([{id, tier}]) ya da eski sunucunun products listesi (hepsi Pro)
  static Map<String, String> magazaUrunleriOku(Object? store) {
    if (store is! Map) return const {};
    final items = store['items'];
    if (items is List) {
      return {
        for (final u in items)
          if (u is Map && u['id'] is String && u['tier'] is String) u['id'] as String: u['tier'] as String,
      };
    }
    final products = store['products'];
    return products is List ? {for (final id in products.whereType<String>()) id: 'pro'} : const {};
  }

  /// Paketler ekranı: satın alma, Gold satışı ya da Gold ön gösterimi açıksa ya da çember zaten Pro ise görünür
  bool get paketlerGorunur => feature('premium') || feature('gold_sale') || feature('gold_preview') || (detail?.plan.pro ?? false);

  /// Seçili çemberin paketi
  Plan get plan => detail?.plan ?? Plan.ucretsiz;

  Future<void> goldIlgiAyarla(bool ilgili) async {
    final r = ilgili ? await api.post('/gold/interest') : await api.delete('/gold/interest');
    goldIlgi = r['interested'] == true;
    notifyListeners();
  }

  /// Mağaza kaynağı (testlerde sahtesiyle değiştirilir)
  static MagazaKaynagi Function() magazaKaynagi = IapMagaza.new;
  PaketSatinAlma? _satinAlma;

  /// Satın alma akışı; ilk kullanımda mağazayı dinlemeye başlar (bekleyen satın alımlar da gelir)
  PaketSatinAlma get satinAlma => _satinAlma ??= PaketSatinAlma(
        kaynak: magazaKaynagi(),
        api: api,
        cemberId: () => selectedCircleId,
        paketYenile: paketiYenile,
        kendiAbonelik: () => kendiAbonelik,
      )..baslat();

  /// Satın alma ya da geri yüklemeden sonra paket ve özellikler yeniden okunur
  Future<void> paketiYenile() async {
    await Future.wait([_loadFeatures(), refreshDetail()]);
    notifyListeners();
  }

  Future<void> logout() async {
    // Bağlantı yokken sunucuyu bekleme (20 sn'ye kadar sürebilir); oturumu yerelde kapat.
    if (status != AppStatus.offline) {
      try {
        await api.post('/auth/logout');
      } catch (_) {}
    }
    await _signOutLocal(bilerek: true);
  }

  Future<void> deleteAccount(String password) async {
    await api.delete('/me', {'password': password});
    await _signOutLocal(bilerek: true);
  }

  /// [bilerek]: kullanıcı çıkış yaptı ya da hesabını sildi. Oturum düşmesinde (401, askı) false.
  Future<void> _signOutLocal({bool bilerek = false}) async {
    _cikisSuruyor = true;
    try {
      _poll?.cancel();
      _poll = null;
      await LocationService.stop();
      await PushService.disable();
      await SessionStore.clear();
      for (final id in _sonOlay.keys) {
        unawaited(_prefs.remove('$_kSonOlay$id'));
      }
      _sonOlay.clear();
      _sonYoklama.clear();
      unawaited(_prefs.remove(_kPaylasimSon));
      // Sade görünüm hesaba değil kuruluma bağlı. Bilerek çıkışta silinir (başka biri giriş yaparsa
      // normal görünümle başlar); oturum düşmesinde kalır: aynı kişi yeniden girince kullanamadığı
      // sekmeli görünümle karşılaşmasın (uzaktan açma yok).
      if (bilerek) {
        sadeGorunum = false;
        unawaited(_prefs.remove(_kSadeGorunum));
      }
      // Çembere ait afet önbelleği (üyelerin durumları) çıkışta silinir; SMS kişileri ve afet çantası
      // kişinin cihazına aittir, kalır
      unawaited(afetOnbelleginiSil());
      user = null;
      circles = [];
      detail = null;
      places = [];
      selectedCircleId = null;
      kazaRizasi = null;
      kazaErisimi = false;
      // Aynı telefonda başka biri giriş yaparsa önceki kişinin güncelleme rızası geçmez
      otaAbroadConsent = false;
      await KazaAyari.yaz(false);
      // Telefondaki kaza adayları (konumlu) ve süren geri sayımın kopyası hesaba aittir: aynı telefonda
      // başka biri giriş yaparsa kalmaz
      await _kazaKayitlariniSil();
      try {
        await KazaDevri.sil();
      } catch (e) {
        debugPrint('Kaza devir kaydı silinemedi: $e');
      }
      KazaYonlendirme.ekran.value = null;
      _set(AppStatus.signedOut);
    } finally {
      _cikisSuruyor = false;
    }
  }

  Future<void> markPermissionIntroDone() async {
    permissionIntroDone = true;
    await _prefs.setBool('an_perm_intro_done', true);
    await syncTracking();
    notifyListeners();
  }

  // ---------------- Çemberler ----------------

  Future<void> reloadCircles() async {
    final r = await api.get('/circles');
    circles = (r['circles'] as List).map((c) => CircleSummary.fromJson(c as Map<String, dynamic>)).toList();
    _paylasimiHatirla();
    if (circles.isEmpty) {
      _poll?.cancel();
      _poll = null;
      await LocationService.stop();
      detail = null;
      selectedCircleId = null;
      _set(AppStatus.needsCircle);
      return;
    }
    if (!circles.any((c) => c.id == selectedCircleId)) {
      await selectCircle(circles.first.id);
    }
    await syncTracking();
    notifyListeners();
  }

  Future<void> createCircle(String name) async {
    final r = await api.post('/circles', {'name': name});
    await _enterCircle(CircleDetail.fromJson(r));
  }

  Future<void> joinCircle(String code) async {
    final r = await api.post('/circles/join', {'code': code});
    pendingJoinCode = null;
    await _enterCircle(CircleDetail.fromJson(r));
  }

  Future<void> _enterCircle(CircleDetail d) async {
    selectedCircleId = d.id;
    await _prefs.setInt('an_selected_circle', d.id);
    detail = d;
    final wasReady = status == AppStatus.ready;
    await reloadCircles();
    await refreshPlaces();
    await _olaylariHazirla();
    if (!wasReady) _set(AppStatus.ready);
    _startPolling();
  }

  Future<void> selectCircle(int id) async {
    selectedCircleId = id;
    detail = null;
    places = [];
    notifyListeners();
    await _prefs.setInt('an_selected_circle', id);
    // Olay kimlikleri bütün çemberler için zaten izleniyor (bildirimler her çemberden gelir)
    await Future.wait([refreshDetail(), refreshPlaces()]);
  }

  Future<void> refreshDetail() async {
    final id = selectedCircleId;
    if (id == null) return;
    try {
      final r = await api.get('/circles/$id');
      if (id == selectedCircleId) {
        detail = CircleDetail.fromJson(r);
        // Afet ekranı önbellekten anında açılsın: son kontrol cihazda tutulur
        if (afetModu && r.containsKey('disaster')) unawaited(_afetSakla(id, r['disaster']));
        notifyListeners();
      }
    } on ApiException catch (e) {
      if (e.status == 404) await reloadCircles();
    }
  }

  Future<void> refreshPlaces() async {
    final id = selectedCircleId;
    if (id == null) return;
    final r = await api.get('/circles/$id/places');
    if (id == selectedCircleId) {
      places = (r['places'] as List).map((p) => Place.fromJson(p as Map<String, dynamic>)).toList();
      notifyListeners();
    }
  }

  Future<void> setSharing(int circleId, bool enabled) async {
    await api.put('/circles/$circleId/sharing', {'enabled': enabled});
    await reloadCircles();
    await refreshDetail();
  }

  Future<void> leaveCircle(int circleId) async {
    final uid = user?.id;
    await api.delete('/circles/$circleId/members/$uid');
    await reloadCircles();
  }

  void _kullaniciGuncelle(Map<String, dynamic> r) {
    final u = r['user'];
    if (u is Map<String, dynamic>) user = User.fromJson(u);
    notifyListeners();
  }

  /// Ad ve renk; haritadaki kendi işaretin de yenilenir
  Future<void> profilKaydet(String ad, String renk) async {
    _kullaniciGuncelle(await api.patch('/me', {'name': ad.trim(), 'avatar_color': renk}));
    await refreshDetail();
  }

  /// Sunucu bu cihaz dışındaki oturumları kapatır
  Future<void> sifreDegistir(String mevcut, String yeni) async =>
      _kullaniciGuncelle(await api.patch('/me', {'current_password': mevcut, 'password': yeni}));

  /// Sunucu kare 512 px JPEG'e çevirir, konum üst verisini atar
  Future<void> fotoYukle(Uint8List bayt) async {
    _kullaniciGuncelle(await api.post('/me/photo', {'photo': base64Encode(bayt)}));
    await refreshDetail();
  }

  Future<void> fotoSil() async {
    _kullaniciGuncelle(await api.delete('/me/photo'));
    await refreshDetail();
  }

  /// Yeni adrese 6 haneli kod gider (adres kullanılıyor olsa da yanıt aynıdır)
  Future<void> epostaKoduIste(String eposta, String sifre) async {
    await api.post('/me/email', {'email': eposta.trim(), 'current_password': sifre});
  }

  Future<void> epostaDogrula(String kod) async => _kullaniciGuncelle(await api.post('/me/email/verify', {'code': kod.trim()}));

  /// Kişinin kendi alacağı düşük pil ve yolculuk özeti bildirimleri
  Future<void> bildirimTercihi({bool? dusukPil, bool? yolculuk}) async =>
      _kullaniciGuncelle(await api.patch('/me', {'notify_battery_low': ?dusukPil, 'notify_trips': ?yolculuk}));

  /// Geri alınırsa sunucu saklanan yolculuk özetlerini siler.
  Future<void> setTripSummaryConsent(bool granted) async {
    await api.put('/me/consents', yolculukRizasi(granted));
    tripSummaryConsent = granted;
    // Geri alınınca sunucu akıştaki özetleri siler: akış yeniden yüklensin
    if (!granted) feedVersion++;
    notifyListeners();
  }

  /// Küçük güncelleme rızası. Dinleyenlere duyurulur: main OTA denetimini hemen açar ya da durdurur.
  Future<void> setOtaConsent(bool granted) async {
    await api.put('/me/consents', {'ota_abroad': granted});
    otaAbroadConsent = granted;
    notifyListeners();
  }

  /// Bildirim (push) rızası. [metinSurumu]: ana ekrandaki rıza sorusunun metin sürümü
  /// ([PushRizaSorusuKaydi.metinSurumu]); sunucu rızayı o metnin sürümüyle kaydeder. Kişi bir kez karar verdi
  /// (açtı ya da kapattı): ana ekrandaki soru bu cihazda bu hesaba artık sorulmaz.
  Future<void> setPushConsent(bool granted, {String? metinSurumu}) async {
    await api.put('/me/consents', {'push_abroad': granted, 'push_abroad_version': ?metinSurumu});
    pushAbroadConsent = granted;
    final uid = user?.id;
    if (uid != null) {
      try {
        await PushRizaSorusuKaydi.isaretle(uid);
      } catch (e) {
        debugPrint('Bildirim rızası sorusu işaretlenemedi: $e');
      }
    }
    if (granted) {
      await PushService.enable(api);
    } else {
      await PushService.disable();
    }
    // Push durumu arka plan yoklamasının gerekip gerekmediğini değiştirir
    _startPolling();
    notifyListeners();
  }

  /// Bildirim denemesi (POST /me/push-test): sunucu kişinin jetonlu cihazlarına hemen bir deneme
  /// bildirimi gönderir ve cihaz başına sonucu döner (Hesap ayarları > Bildirimler)
  /// Sunucu bu cihazın jetonunu kayıtsız bulup sildiyse push çalışmıyor sayılır (SOS yedeği açılır) ve
  /// yeni jetonla yeniden kaydedilir.
  Future<PushTestSonucu> pushTesti() async {
    final sonuc = PushTestSonucu.fromJson(await api.post('/me/push-test', {}));
    if (sonuc.buCihazJetonuSilindi) unawaited(PushService.jetonGecersiz());
    return sonuc;
  }

  // ---------------- Konum paylaşımı ----------------

  /// Paylaşım açık bir çember varsa ve izinler verilmişse servisi çalıştırır; yoksa durdurur.
  Future<void> syncTracking() async {
    if (!LocationService.supported || !permissionIntroDone || _kapandi) return;
    if (sharingAnywhere && status == AppStatus.ready && !_cikisSuruyor) {
      await LocationService.start();
    } else {
      await LocationService.stop();
    }
  }

  // ---------------- Akış yoklaması ----------------

  static const _kSonOlay = 'an_last_event_';

  /// Ön plandaki yoklama aralığı
  static const onPlanAraligi = Duration(seconds: AppConfig.pollSeconds);

  /// Arka plandaki olay yoklaması: süreç canlıysa (iOS arka plan konumu, Android ön plan servisi)
  /// push olmadan da varış/ayrılış bildirimleri gelir. Süreç askıya alınırsa zamanlayıcı zaten çalışmaz.
  static const arkaPlanAraligi = Duration(seconds: 60);

  /// Bundan eski olaylar bildirim olarak gösterilmez, yalnızca Akış'ta görünür
  /// (sunucunun yer ve yolculuk bildirimlerindeki 30 dakikalık sınırıyla aynı).
  static const bayatOlay = Duration(minutes: 30);

  /// Bir turda en çok bu kadar ayrı bildirim; fazlası için ayrıca tek bir özet bildirimi
  static const enFazlaBildirim = 5;

  /// Özet bildiriminin sabit kimliği: yeni özet eskisinin yerine geçer
  static const ozetBildirimNo = 0x7FFFFF00;

  /// Sunucunun push gönderdiği olay türleri (Events::text başlığı olanlar; place_created push'suz).
  /// Yerel bildirimler aynı kuralı izler.
  /// Afet modunda "İyi misin?" (afet_soru) ve durum özeti (afet_durum) kişiye göre hedeflenir
  /// (etki alanındakiler / diğerleri): akıştan herkese aynı yerel bildirim olarak gösterilmez;
  /// push'suz cihazda afet_durum olayı görülünce kişinin durumuna göre biri gösterilir
  /// ([_afetBildirimleri]).
  static const bildirimTurleri = {
    'arrive', 'leave', 'sos', 'sos_resolved', 'sos_cancelled', 'battery_low', 'member_joined',
    'member_left', 'sharing_paused', 'sharing_resumed', 'crash_detected', 'crash_cancelled', 'trip_completed',
    'afet_basladi', 'afet_iyi', 'afet_yardim', 'afet_duzeltme', 'checkin',
  };

  /// Özet bildirimine katlanmayan, her zaman ayrı gösterilen türler
  static const _sosTurleri = {'sos', 'sos_resolved', 'sos_cancelled', 'crash_detected', 'crash_cancelled', 'afet_basladi', 'afet_yardim'};
  static const _yerTurleri = {'place_created', 'place_updated', 'place_deleted'};

  /// Kimliği henüz bilinmeyen çemberlerin başlangıç noktası. [kayitliIlk]: soğuk açılışta önceki
  /// oturumda kaydedilen kimlikten devam edilir (aradaki taze olaylar bildirilir, eskiler Akış'ta kalır).
  Future<void> _olaylariHazirla({bool kayitliIlk = false}) async {
    await Future.wait([
      for (final c in circles)
        if (!_sonOlay.containsKey(c.id)) _cemberiHazirla(c.id, kayitliIlk: kayitliIlk),
    ]);
  }

  Future<void> _cemberiHazirla(int cid, {bool kayitliIlk = false}) async {
    if (kayitliIlk) {
      final kayitli = await _prefs.getInt('$_kSonOlay$cid');
      if (kayitli != null && kayitli > 0) {
        // Önceki oturumdan kalan kimlik: aradaki olaylar kaçırılmış sayılır (_sonYoklama yok)
        _olayIlerlet(cid, kayitli);
        return;
      }
    }
    try {
      final basla = DateTime.now();
      final r = await api.get('/circles/$cid/events?limit=1');
      final list = r['events'] as List;
      // Hiç olay yoksa 0: sonraki her olay yenidir
      _olayIlerlet(cid, list.isEmpty ? 0 : (list.first as Map<String, dynamic>)['id'] as int);
      _sonYoklama[cid] = basla;
    } catch (e) {
      // Kimlik bilinmiyor kalır: ilk başarılı yoklama yalnızca en yeniyi alır, geçmişi bildirmez
      debugPrint('Olay başlangıcı alınamadı ($cid): $e');
    }
  }

  /// Çemberin son olay kimliği yalnızca ileri gider; kalıcı olarak saklanır.
  void _olayIlerlet(int cid, int id) {
    final eski = _sonOlay[cid];
    if (eski != null && eski >= id) return;
    _sonOlay[cid] = id;
    unawaited(_prefs.setInt('$_kSonOlay$cid', id));
  }

  /// Arayüz uygulaması (main) çağırır: ön/arka plan geçişleri burada izlenir; ekranlardan bağımsız
  /// (Bağlantı yok ekranındayken de doğru kalır). Başlangıç: henüz ileti yoksa (null) normal açılış.
  void yasamDongusunuIzle() {
    if (arkaPlan || _yasamDongusu != null) return;
    final durum = WidgetsBinding.instance.lifecycleState;
    _foreground = durum == null || durum == AppLifecycleState.resumed;
    _hicEtkinOldu = durum == AppLifecycleState.resumed;
    _yasamDongusu = AppLifecycleListener(onStateChange: yasamDurumuDegisti);
  }

  @visibleForTesting
  void yasamDurumuDegisti(AppLifecycleState durum) {
    switch (durum) {
      case AppLifecycleState.resumed:
        _hicEtkinOldu = true;
        setForeground(true);
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        setForeground(false);
      case AppLifecycleState.inactive:
        // Hiç etkin olmadan "inactive": sahne arka planda bağlandı (konum olayıyla açılış).
        // Normal açılışta hemen ardından "resumed" gelir.
        if (!_hicEtkinOldu && _foreground) setForeground(false);
      case AppLifecycleState.detached:
        break;
    }
  }

  bool get onPlanda => _foreground;

  void setForeground(bool fg) {
    if (arkaPlan || _kapandi) return;
    _foreground = fg;
    if (fg) {
      unawaited(guncellemeDenetle());
      // Push kaydı başarısız kalmışsa beklemeden yeniden denenir (ağ değişmiş olabilir)
      if (pushAbroadConsent) PushService.yenidenDene();
      _startPolling();
      // 15 sn beklemeden: harita, Akış, yerler ve kaçırılan bildirimler hemen yenilenir
      if (status == AppStatus.ready && !_cikisSuruyor) {
        unawaited(_tick(tam: true));
        // Bayraklar da: sunucudan kapatılan özellik (ör. sade görünüm) soğuk açılışı beklemeden kapanır
        unawaited(bayraklariYenile());
      }
      if (sharingAnywhere && permissionIntroDone && !_cikisSuruyor) {
        // Konum izni Ayarlar'dan değiştirilmiş olabilir: iOS akışı yeni izne göre yeniden kurulur
        if (status == AppStatus.ready) unawaited(LocationService.start());
        LocationService.sendNow();
      }
    } else {
      // Durdurmak yerine (süreç canlı kalıyorsa) seyrek arka plan yoklamasına geçilir
      _startPolling();
    }
  }

  Duration? _pollAraligi;
  /// Arka planda olay yoklaması sürsün mü: push çalışmıyorsa ve konum paylaşımı süreci canlı
  /// tutabiliyorsa. Süreç askıya alınırsa zamanlayıcı ateşlenmez; bu bir sorun değildir.
  bool get arkaPlanYoklamasi => !PushService.active && LocationService.supported && permissionIntroDone && sharingAnywhere;

  /// Push durumu değişti: arka plandaysa yoklama kurulur/kaldırılır (ön planda aralık aynı kalır)
  void _pushDegisti() {
    if (!_foreground) _startPolling();
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = null;
    _pollAraligi = null;
    if (status != AppStatus.ready || _cikisSuruyor || _kapandi) return;
    if (_foreground) {
      // Çemberde hareket eden biri varken daha sık (yoklamaAraligi)
      final aralik = _pollAraligi = yoklamaAraligi(detail?.members ?? const []);
      _poll = Timer.periodic(aralik, (_) => _tick());
    } else if (arkaPlanYoklamasi) {
      _poll = Timer.periodic(arkaPlanAraligi, (_) => _tick(arkaPlan: true));
    }
  }

  /// Biri hareket etmeye başlayınca ya da durunca ön plan yoklamasının sıklığı değişir
  void _yoklamaAraliginiGuncelle() {
    if (!_foreground || _pollAraligi == null || _poll == null || !_poll!.isActive) return;
    if (yoklamaAraligi(detail?.members ?? const []) != _pollAraligi) _startPolling();
  }

  /// Bir yoklama turu. [tam]: öne gelindi; yerler ve Akış her durumda yenilenir.
  /// [arkaPlan]: yalnızca olaylar sorulur ve bildirim gösterilir (ekran çizilmiyor).
  Future<void> _tick({bool tam = false, bool arkaPlan = false}) async {
    if (_turSuruyor) {
      // Üst üste binme yok; öne gelme isteği kaybolmasın, tur bitince yapılır
      if (tam) _turBekliyor = true;
      return;
    }
    if (status != AppStatus.ready || _cikisSuruyor || _kapandi) return;
    _turSuruyor = true;
    try {
      var yerler = tam;
      if (!arkaPlan) {
        // Ayrıntı alınamasa da (ör. giriş sayfası HTML döner) olaylar yine sorulur
        try {
          await refreshDetail();
        } catch (e) {
          debugPrint('Çember ayrıntısı yenilenemedi: $e');
        }
        _yoklamaAraliginiGuncelle();
        // Sunucu yer düzenleme/silme için olay üretmiyor: dakikada bir yerler de yenilenir
        if (++_turSayaci % 4 == 0) yerler = true;
      }
      final secili = selectedCircleId;
      final turlar = await _yeniOlaylar();
      final yeni = [for (final c in turlar) ...c.olaylar]..sort((a, b) => a.olay.id.compareTo(b.olay.id));
      final seciliYeni = yeni.where((o) => o.olay.circleId == secili).toList();
      if (seciliYeni.any((o) => _yerTurleri.contains(o.olay.type))) yerler = true;
      if (yerler) {
        try {
          await refreshPlaces();
        } catch (e) {
          debugPrint('Yerler yenilenemedi: $e');
        }
      }
      // Başsız motor kapanıyorsa olaylar bu motorda gösterilmez ve imleç ilerlemez:
      // arayüz motoru aynı olayları kendi yoklamasında alır.
      if (_kapandi) return;
      await _bildir(yeni);
      // İmleç ancak bildirim kararından sonra ilerler: gösterilmesi gereken olay kaybolmaz
      if (!_cikisSuruyor && status != AppStatus.signedOut) {
        for (final c in turlar) {
          for (final o in c.olaylar) {
            _olayIlerlet(c.cid, o.olay.id);
          }
          if (c.yoklandi != null) _sonYoklama[c.cid] = c.yoklandi!;
        }
      }
      if (tam || seciliYeni.isNotEmpty) feedVersion++;
      notifyListeners();
    } catch (e) {
      debugPrint('Yoklama turu tamamlanamadı: $e');
    } finally {
      _turSuruyor = false;
      if (_turBekliyor) {
        _turBekliyor = false;
        unawaited(_tick(tam: true));
      }
    }
  }

  /// Bu kadar süre yoklanmamış bir çemberin yeni olayları kaçırılmış ([_Olay.telafi]) sayılır
  /// (arka plan aralığının iki katı: arka plan yoklaması sürüyorsa olaylar canlı sayılır).
  static const telafiEsigi = Duration(seconds: 120);

  /// Bütün çemberlerin yeni olayları (bildirimler her çemberden gelir). İmleç burada ilerlemez.
  Future<List<_CemberTuru>> _yeniOlaylar() => Future.wait([for (final c in circles) _cemberOlaylari(c.id)]);

  Future<_CemberTuru> _cemberOlaylari(int cid) async {
    if (_sonOlay[cid] == null) {
      // Başlangıç alınamamıştı: şimdi yalnızca en yeni kimlik alınır, geçmiş bildirilmez
      await _cemberiHazirla(cid);
      return (cid: cid, olaylar: const <_Olay>[], yoklandi: null);
    }
    final basla = DateTime.now();
    final onceki = _sonYoklama[cid];
    final telafi = onceki == null || basla.difference(onceki) > telafiEsigi;
    const sayfa = 100;
    final out = <_Olay>[];
    var son = _sonOlay[cid]!;
    DateTime? yoklandi;
    try {
      // Uzun aradan sonra birikenler tek turda alınır (sunucu en eskiden başlayarak sayfalar)
      for (var i = 0; i < 5; i++) {
        final r = await api.get('/circles/$cid/events?after_id=$son&limit=$sayfa');
        final list = (r['events'] as List).cast<Map<String, dynamic>>();
        for (final j in list) {
          final e = FeedEvent.fromJson(j);
          if (e.id <= son) continue;
          son = e.id;
          out.add((olay: e, yerId: j['place_id'] as int?, telafi: telafi));
        }
        if (list.length < sayfa) break;
      }
      yoklandi = basla;
    } catch (e) {
      debugPrint('Olaylar alınamadı ($cid): $e');
    }
    return (cid: cid, olaylar: out, yoklandi: yoklandi);
  }

  /// Yeni olaylar yerel bildirim olarak gösterilir:
  /// - kaçırılan ([_Olay.telafi]) olaylar yalnızca push rızası kapalıysa ya da bu cihazda push
  ///   hiç kurulamıyorsa ([PushService.available] false: Firebase yapılandırılmamış) (rıza açıksa
  ///   push ile gelmişlerdir; Akış'ta görünürler),
  /// - canlı olaylar, bu süreçte push kaydı doğrulanmadıysa ([PushService.active] false).
  /// Bayat olanlar yalnızca Akış'ta kalır, yer başına bildirim ayarına uyulur, en çok
  /// [enFazlaBildirim] ayrı bildirim.
  Future<void> _bildir(List<_Olay> yeni) async {
    if (yeni.isEmpty) return;
    final push = PushService.active;
    // Push bu cihazda hiç kurulamıyorsa kaçırılan olaylar push ile de gelmemiştir
    // Sunucu jetonu saklamadıysa (kayitReddedildi) da push ile gelmemişlerdir
    final telafiPushIle =
        pushAbroadConsent && PushService.available && !PushService.sunucuJetonuGecersiz && !PushService.kayitReddedildi;
    final simdi = DateTime.now();
    final yerOnbellek = <int, List<Place>?>{};
    final gorulen = <String>{};
    final secilen = <FeedEvent>[];
    final afetDurumlari = <FeedEvent>[];
    for (final o in yeni) {
      // Push gösterir. SOS burada işaretlenmez: push'un gerçekten geldiği bilinmiyor (kayıt başarılı olsa da
      // sunucuda FCM kapalı olabilir); gelirse push yolu işaretler, gelmezse Firebase'siz yedek gösterir
      if (o.telafi ? telafiPushIle : push) continue;
      if (o.olay.type == 'afet_durum') {
        // Kişiye göre hedeflenir: ne gösterileceği çemberin kontrolüne bakılarak belirlenir
        final t = o.olay.createdAt;
        if (t == null || simdi.difference(t) <= bayatOlay) afetDurumlari.add(o.olay);
        continue;
      }
      if (!await _bildirilsinMi(o, simdi, yerOnbellek)) continue;
      final e = o.olay;
      // Aynı uyarı kişinin her çemberine ayrı yazılır (pil, yolculuk): bir kez gösterilir
      if (!gorulen.add('${e.type}|${e.actorId}|${e.refId}|${e.title}|${e.body}')) continue;
      // Arka plan servisi (Firebase'siz yedek), push ya da öbür ortak çemberin olayı bu basışı zaten
      // gösterdiyse yeniden çalmaz. Aynı etkin SOS'a yeniden basılırsa (yeni olay, aynı ref_id) çalar.
      final sosNo = e.type == 'sos' ? e.refId : null;
      if (sosNo != null && !await SosYedekBildirimi.isaretle(sosNo, e.createdAt)) continue;
      secilen.add(e);
    }
    final sos = secilen.where((e) => _sosTurleri.contains(e.type));
    final diger = secilen.where((e) => !_sosTurleri.contains(e.type)).toList();
    final ayri = diger.length > enFazlaBildirim ? diger.sublist(diger.length - enFazlaBildirim) : diger;
    final goster = <_YerelBildirim>[
      for (final e in [...sos, ...ayri])
        (id: e.id, title: e.title!, body: e.body, channel: LocalNotifications.kanal(e.type), payload: BildirimYonlendirme.yuk(e.type, e.circleId, uyeId: e.actorId)),
      ...await _afetBildirimleri(afetDurumlari),
    ]..sort((a, b) => a.id.compareTo(b.id));
    try {
      for (final b in goster) {
        await LocalNotifications.show(id: b.id, title: b.title, body: b.body, channel: b.channel, payload: b.payload);
      }
      if (diger.length > enFazlaBildirim) {
        final n = secilen.length;
        await LocalNotifications.show(
          id: ozetBildirimNo,
          title: tx('$n yeni bildirim', '$n new alerts'),
          body: tx('Hepsi Akış sekmesinde.', 'See them all in the Activity tab.'),
        );
      }
    } catch (e) {
      debugPrint('Bildirim gösterilemedi: $e');
    }
  }

  /// Afet modunun kişiye hedeflenen bildirimleri push'suz cihazda. Sunucu "İyi misin?"i (afet_soru)
  /// yalnızca push ile gönderir, akışa yazmaz; akışa çember başına afet_durum yazar (ref_id = kontrol).
  /// afet_durum görülünce çemberin kontrolü sorulur:
  /// - kişi bu depremde herhangi bir çemberinde sorulmuş ve yanıt bekliyorsa tek bir yerel
  ///   "İyi misin?" (kanal acil),
  /// - sorulmuşsa ama yanıtlamışsa hiçbir şey,
  /// - hiçbir çemberinde sorulmamışsa olayın kendi metni (afet_durum, kanal uyarı),
  /// - kontrol bitmiş ya da yerine yenisi açılmışsa hiçbir şey; kontrol sorulamazsa olayın metni.
  /// Aynı kontrol için tek bildirim: gösterilen kontroller cihazda tutulur.
  Future<List<_YerelBildirim>> _afetBildirimleri(List<FeedEvent> olaylar) async {
    final benId = user?.id;
    if (olaylar.isEmpty || benId == null) return const [];
    final bildirilen = await _afetBildirilenler();
    final adaylar = <(FeedEvent, AfetKontrol?, bool)>[];
    for (final e in olaylar) {
      final kid = e.refId;
      if (kid == null || !bildirilen.add(kid)) continue;
      try {
        final ham = _afetNesnesi(await api.get('/circles/${e.circleId}/disaster'));
        await _afetSakla(e.circleId, ham);
        _afetiUygula(e.circleId, ham);
        final k = AfetKontrol.jsondan(ham);
        // Bitmiş ya da daha büyük bir depremle yenisi açılmış (onun da afet_durum olayı vardır)
        if (k == null || k.id != kid) continue;
        adaylar.add((e, k, true));
      } catch (err) {
        debugPrint('Afet kontrolü alınamadı (${e.circleId}): $err');
        adaylar.add((e, null, false));
      }
    }
    await _afetBildirilenleriYaz(bildirilen);

    String depremAnahtari(AfetKontrol k) => k.earthquake != null ? 'd${k.earthquake!.id}' : 'k${k.id}';
    // Kişinin sorulduğu depremler (sunucu da soru giden kişiye ayrıca durum özeti göndermez)
    final sorulanDepremler = {
      for (final (_, k, _) in adaylar)
        if (k != null && (k.uye(benId)?.asked ?? false)) depremAnahtari(k),
    };
    final sorulanGosterildi = <String>{};
    final out = <_YerelBildirim>[];
    for (final (e, k, alindi) in adaylar) {
      if (alindi && k != null) {
        final anahtar = depremAnahtari(k);
        final ben = k.uye(benId);
        if (ben != null && ben.asked) {
          if (ben.bekliyor && sorulanGosterildi.add(anahtar)) {
            final m = k.earthquake?.buyuklukMetni;
            out.add((
              id: e.id,
              title: '${k.isTest ? tx('Deneme: ', 'Test: ') : ''}${tx('İyi misin?', 'Are you OK?')}',
              body: m == null
                  ? tx('Ailene durumunu bildir.', 'Let your family know how you are.')
                  : tx('Yakınında $m büyüklüğünde deprem oldu (AFAD). Ailene durumunu bildir.',
                      'A magnitude $m earthquake occurred near you (AFAD). Let your family know how you are.'),
              channel: LocalNotifications.kanal('afet_soru'),
              payload: BildirimYonlendirme.yuk('afet_soru', e.circleId),
            ));
          }
          continue;
        }
        if (sorulanDepremler.contains(anahtar)) continue;
      }
      if (e.title == null) continue;
      out.add((
        id: e.id,
        title: e.title!,
        body: e.body,
        channel: LocalNotifications.kanal(e.type),
        payload: BildirimYonlendirme.yuk(e.type, e.circleId),
      ));
    }
    return out;
  }

  /// Bildirimi gösterilmiş kontrollerin en çok bu kadarı tutulur
  static const _afetBildirilenSiniri = 50;

  Future<Set<int>> _afetBildirilenler() async {
    final ham = await _jsonOku(_kAfetBildirilen);
    return ham is List ? ham.whereType<int>().toSet() : <int>{};
  }

  Future<void> _afetBildirilenleriYaz(Set<int> kimlikler) async {
    final liste = kimlikler.toList()..sort();
    await _jsonYaz(_kAfetBildirilen, liste.length > _afetBildirilenSiniri ? liste.sublist(liste.length - _afetBildirilenSiniri) : liste);
  }

  Future<bool> _bildirilsinMi(_Olay o, DateTime simdi, Map<int, List<Place>?> yerOnbellek) async {
    final e = o.olay;
    if (e.title == null || !bildirimTurleri.contains(e.type)) return false;
    // Sunucu da olayı yapana bildirim göndermez
    if (e.actorId != null && e.actorId == user?.id) return false;
    final t = e.createdAt;
    if (t != null && simdi.difference(t) > bayatOlay) return false;
    if (e.type == 'trip_completed') {
      // Sunucu geç gelen (bitişi 30 dk'dan eski) yolculuk özetini push'lamaz
      final bitis = DateTime.tryParse('${e.data['ended_at'] ?? ''}');
      if (bitis != null && simdi.difference(bitis) > bayatOlay) return false;
    }
    if ((e.type == 'arrive' || e.type == 'leave') && o.yerId != null) {
      final yer = (await _yerAyarlari(e.circleId, yerOnbellek))?.where((p) => p.id == o.yerId).firstOrNull;
      if (yer != null && !(e.type == 'arrive' ? yer.notifyArrive : yer.notifyLeave)) return false;
    }
    return true;
  }

  /// Kullanıcının yer başına bildirim ayarları: seçili çemberinki elde, diğerleri gerektikçe sorulur.
  Future<List<Place>?> _yerAyarlari(int cid, Map<int, List<Place>?> onbellek) async {
    if (cid == selectedCircleId && places.any((p) => p.circleId == cid)) return places;
    if (onbellek.containsKey(cid)) return onbellek[cid];
    try {
      final r = await api.get('/circles/$cid/places');
      return onbellek[cid] = (r['places'] as List).map((p) => Place.fromJson(p as Map<String, dynamic>)).toList();
    } catch (_) {
      return onbellek[cid] = null;
    }
  }

  /// Akış ekranı yeni olay geldiğinde yenilensin diye
  int feedVersion = 0;

  // ---------------- Afet modu ----------------

  /// Afet modu bayrağı: varsayılan kapalı (1.3.0 yayımlanınca yönetim panelinden açılır)
  bool get afetModu => feature('afet_modu');

  /// Seçili çemberin etkin afet kontrolü; bayrak kapalıysa null
  AfetKontrol? get afet => afetModu ? detail?.disaster : null;

  /// Önbellek anahtarları (SharedPreferences; sunucunun JSON'u olduğu gibi saklanır)
  /// Çember başına: '$_kAfet<çember>' (afet çantası 'an_afet_cantasi' de bu önekle başlar: önek
  /// tek başına süzgeç olarak kullanılmaz, bkz. [afetOnbellekAnahtari])
  static const _kAfet = 'an_afet_';
  static const _kBulusma = 'an_bulusma_';
  static const _kToplanma = 'an_toplanma';
  static const _kDepremler = 'an_depremler';

  /// Push'suz cihazda yerel bildirimi gösterilmiş afet kontrolleri (aynı kontrol için tek bildirim)
  static const _kAfetBildirilen = 'an_afet_bildirilen';
  static final _cemberAnahtari = RegExp('^(?:$_kAfet|$_kBulusma)\\d+\$');

  /// Çıkışta silinen, hesaba/çembere bağlı afet önbelleği anahtarı mı. Afet çantası ve SMS kişileri
  /// kişinin cihazına aittir, silinmez.
  @visibleForTesting
  static bool afetOnbellekAnahtari(String k) => _cemberAnahtari.hasMatch(k) || k == _kToplanma || k == _kAfetBildirilen;

  /// Son yazılan kontrol (aynısı her yoklamada yeniden yazılmasın)
  final Map<int, String> _afetSon = {};

  Future<Object?> _jsonOku(String anahtar) async {
    try {
      final ham = await _prefs.getString(anahtar);
      return ham == null ? null : jsonDecode(ham);
    } catch (e) {
      debugPrint('Önbellek okunamadı ($anahtar): $e');
      return null;
    }
  }

  Future<void> _jsonYaz(String anahtar, Object? deger) async {
    try {
      await _prefs.setString(anahtar, jsonEncode(deger));
    } catch (e) {
      debugPrint('Önbelleğe yazılamadı ($anahtar): $e');
    }
  }

  Future<void> _afetSakla(int cid, Object? ham) async {
    final metin = jsonEncode(ham);
    if (_afetSon[cid] == metin) return;
    _afetSon[cid] = metin;
    await _jsonYaz('$_kAfet$cid', ham);
  }

  /// Çıkışta (ve hesap silinince) çembere ait afet önbelleği silinir; afet çantası ve SMS kişileri kalır
  @visibleForTesting
  Future<void> afetOnbelleginiSil() async {
    _afetSon.clear();
    try {
      final anahtarlar = await _prefs.getKeys();
      for (final k in anahtarlar) {
        if (afetOnbellekAnahtari(k)) await _prefs.remove(k);
      }
    } catch (e) {
      debugPrint('Afet önbelleği silinemedi: $e');
    }
  }

  /// Sunucu kontrolü ya {"disaster": {...}|null} sarmalında ya da doğrudan nesne olarak döndürebilir
  static Object? _afetNesnesi(Map<String, dynamic> r) => r.containsKey('disaster') ? r['disaster'] : (r['id'] != null ? r : null);

  void _afetiUygula(int cid, Object? ham) {
    if (cid == selectedCircleId && detail?.id == cid) {
      detail = detail!.afetle(AfetKontrol.jsondan(ham));
      notifyListeners();
    }
  }

  /// Çemberin cihazda saklanan son afet kontrolü (afet ekranı ağ beklemeden açılır)
  Future<AfetKontrol?> afetOnbellekten(int cid) async => AfetKontrol.jsondan(await _jsonOku('$_kAfet$cid'));

  /// GET /circles/{id}/disaster: etkin kontrol yoksa null
  Future<AfetKontrol?> afetYenile(int cid) async {
    final ham = _afetNesnesi(await api.get('/circles/$cid/disaster'));
    await _afetSakla(cid, ham);
    _afetiUygula(cid, ham);
    return AfetKontrol.jsondan(ham);
  }

  /// Elle başlatma ("İyi misin?" çemberdeki herkese). [deneme]: bildirimler "Deneme: " önekiyle gider.
  /// Çemberde etkin kontrol varsa sunucu onu döndürür.
  Future<AfetKontrol?> afetBaslat(int cid, {bool deneme = false}) async {
    final r = await api.post('/circles/$cid/disaster', {if (deneme) 'test': true});
    final ham = _afetNesnesi(r);
    if (ham == null) return afetYenile(cid);
    await _afetSakla(cid, ham);
    _afetiUygula(cid, ham);
    return AfetKontrol.jsondan(ham);
  }

  /// "İyiyim" (safe) ya da "Yardım lazım" (help); not en çok 140 karakter. Konum verilirse yalnızca
  /// yanıta yazılır. Ağ hatası ApiException.isNetwork ile döner (SMS yedeği gösterilir).
  Future<AfetKontrol?> afetYanitla(int cid, int kontrolId, {required bool iyi, String? not, double? lat, double? lng, double? dogruluk}) async {
    final n = not?.trim();
    final r = await api.post('/disaster/$kontrolId/respond', {
      'status': iyi ? 'safe' : 'help',
      if (n != null && n.isNotEmpty) 'note': n.length > 140 ? n.substring(0, 140) : n,
      if (lat != null && lng != null) 'lat': lat,
      if (lat != null && lng != null) 'lng': lng,
      if (lat != null && lng != null && dogruluk != null) 'accuracy': dogruluk,
    });
    final ham = _afetNesnesi(r);
    if (ham is Map<String, dynamic> && ham['members'] is List) {
      await _afetSakla(cid, ham);
      _afetiUygula(cid, ham);
      return AfetKontrol.jsondan(ham);
    }
    try {
      return await afetYenile(cid);
    } catch (_) {
      // Yanıt gitti; ekran sonraki yenilemede güncellenir
      return null;
    }
  }

  /// Afet modunu bitirir (herhangi bir üye)
  Future<void> afetBitir(int cid, int kontrolId) async {
    await api.post('/disaster/$kontrolId/end');
    await _afetSakla(cid, null);
    _afetiUygula(cid, null);
  }

  /// Buluşma noktaları: önce cihazdaki son liste
  Future<List<BulusmaNoktasi>> bulusmaOnbellekten(int cid) async => _noktalar(await _jsonOku('$_kBulusma$cid'));

  static List<BulusmaNoktasi> _noktalar(Object? ham) =>
      ham is List ? ham.whereType<Map<String, dynamic>>().map(BulusmaNoktasi.fromJson).toList() : const [];

  Future<List<BulusmaNoktasi>> bulusmaNoktalari(int cid) async {
    final r = await api.get('/circles/$cid/meeting-points');
    final ham = r['meeting_points'] ?? r['points'] ?? const [];
    await _jsonYaz('$_kBulusma$cid', ham);
    return _noktalar(ham);
  }

  Future<List<BulusmaNoktasi>> bulusmaEkle(int cid, {required String ad, required double lat, required double lng, String? not}) async {
    await api.post('/circles/$cid/meeting-points', _bulusmaGovdesi(ad, lat, lng, not));
    return bulusmaNoktalari(cid);
  }

  Future<List<BulusmaNoktasi>> bulusmaGuncelle(int cid, int id, {required String ad, required double lat, required double lng, String? not}) async {
    await api.patch('/meeting-points/$id', _bulusmaGovdesi(ad, lat, lng, not));
    return bulusmaNoktalari(cid);
  }

  Future<List<BulusmaNoktasi>> bulusmaSil(int cid, int id) async {
    await api.delete('/meeting-points/$id');
    return bulusmaNoktalari(cid);
  }

  static Map<String, dynamic> _bulusmaGovdesi(String ad, double lat, double lng, String? not) => {
        'name': ad.trim(),
        'lat': lat,
        'lng': lng,
        'note': (not?.trim().isEmpty ?? true) ? null : not!.trim(),
      };

  /// En yakın toplanma alanları (10 km içinde); bölgede kayıt yoksa coverage false
  Future<ToplanmaSonucu> toplanmaAlanlari(double lat, double lng, {int limit = 3}) async {
    final r = await api.get('/assembly-areas?lat=${lat.toStringAsFixed(5)}&lng=${lng.toStringAsFixed(5)}&limit=$limit');
    await _jsonYaz(_kToplanma, r);
    return ToplanmaSonucu.fromJson(r);
  }

  Future<ToplanmaSonucu?> toplanmaOnbellekten() async {
    final ham = await _jsonOku(_kToplanma);
    return ham is Map<String, dynamic> ? ToplanmaSonucu.fromJson(ham) : null;
  }

  /// Son depremler (AFAD, son 7 gün, M≥3)
  Future<SonDepremler> sonDepremler() async {
    final r = await api.get('/earthquakes?min=3&limit=50');
    await _jsonYaz(_kDepremler, r);
    return SonDepremler.fromJson(r);
  }

  Future<SonDepremler?> depremlerOnbellekten() async {
    final ham = await _jsonOku(_kDepremler);
    return ham is Map<String, dynamic> ? SonDepremler.fromJson(ham) : null;
  }

  void _set(AppStatus s) {
    status = s;
    notifyListeners();
  }

  /// iOS başsız motoru, arayüz motoru gelince kapatılmadan önce (AppDelegate → "arkaPlanKapat"):
  /// zamanlayıcılar ve bu motorun konum akışı durur. Yerel önemli-konum izlemesi açık kalır.
  Future<void> arkaPlanKapat() async {
    _kapandi = true;
    _poll?.cancel();
    _poll = null;
    _arkaPlanYenidenDeneme?.cancel();
    _arkaPlanYenidenDeneme = null;
    await LocationService.motorKapaniyor();
  }

  @override
  void dispose() {
    PushService.degisti.removeListener(_pushDegisti);
    _poll?.cancel();
    _arkaPlanYenidenDeneme?.cancel();
    _yasamDongusu?.dispose();
    _satinAlma?.dispose();
    super.dispose();
  }
}
