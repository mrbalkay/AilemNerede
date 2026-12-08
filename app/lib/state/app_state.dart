import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../config.dart';
import '../services/foto_onbellegi.dart';
import '../services/location_service.dart';
import '../services/notifications.dart';
import '../services/push.dart';
import '../widgets/common.dart';
import '../screens/yolculuk_rizasi.dart';
import 'session_store.dart';

enum AppStatus { loading, signedOut, needsCircle, ready }

/// Varsayılanı açık bayraklar: bayrak listesi yüklenemezse de açık sayılır
const _varsayilanAcik = {'activity_status', 'satellite_map', 'history_timeline'};

/// Haritayı yoklama aralığı: çemberde (benden başka) hareket eden biri varsa 5 sn, yoksa 15 sn
Duration yoklamaAraligi(List<Member> uyeler, {DateTime? simdi}) {
  final canli = uyeler.any((m) =>
      !m.isMe && m.sharingEnabled && konumTaze(m.location, simdi: simdi) && (m.location!.activity?.hareketli ?? false));
  return Duration(seconds: canli ? AppConfig.canliPollSeconds : AppConfig.pollSeconds);
}

/// Uygulamanın tek durum kaynağı: oturum, çemberler, seçili çember, yerler, akış yoklaması.
class AppState extends ChangeNotifier {
  AppState() {
    FotoOnbellegi.bagla(api.bytes);
    api.onUnauthorized = (e) {
      signOutMessage = e.isSuspended ? e.message : null;
      _signOutLocal();
    };
  }

  final Api api = Api();
  final _prefs = SharedPreferencesAsync();

  AppStatus status = AppStatus.loading;
  User? user;
  List<CircleSummary> circles = [];
  int? selectedCircleId;
  CircleDetail? detail;
  List<Place> places = [];
  Map<String, bool> features = {};
  bool premium = false;
  bool pushAbroadConsent = false;

  /// Yolculuk özeti rızası; null: hiç sorulmamış (eski hesap), ana ekranda bir kez sorulur.
  bool? tripSummaryConsent;
  bool permissionIntroDone = false;
  String? pendingJoinCode;

  /// Oturum sunucu tarafından kapatıldıysa nedeni (ör. hesap askıya alındı); karşılama ekranında görünür.
  String? signOutMessage;

  Timer? _poll;
  int _lastEventId = 0;
  bool _foreground = true;

  /// Çıkış sürerken (durum henüz signedOut olmadan) konum paylaşımı yeniden başlatılmasın
  bool _cikisSuruyor = false;

  CircleSummary? get selectedCircle => circles.where((c) => c.id == selectedCircleId).firstOrNull;
  bool get sharingAnywhere => circles.any((c) => c.sharingEnabled);
  bool feature(String key) => features[key] ?? _varsayilanAcik.contains(key);

  // ---------------- Oturum ----------------

  Future<void> bootstrap() async {
    permissionIntroDone = await _prefs.getBool('an_perm_intro_done') ?? false;
    _readJoinCodeFromUrl();
    if (await SessionStore.token() == null) {
      _set(AppStatus.signedOut);
      return;
    }
    try {
      await _loadMe();
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        signOutMessage = e.isSuspended ? e.message : null;
        await _signOutLocal();
      } else {
        // Çevrimdışı: son bilinen durumla devam etmek yerine yeniden dene ekranı
        _set(AppStatus.signedOut);
      }
    }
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
    required bool tripSummary,
  }) async {
    final r = await api.post('/auth/register', {
      'name': name,
      'email': email,
      'password': password,
      'age_group': minor ? 'minor' : 'adult',
      'consents': {
        'kvkk_notice': true,
        'location': true,
        if (minor) 'guardian': guardian,
        'push_abroad': pushAbroad,
        ...yolculukRizasi(tripSummary),
      },
      'device': await _device(),
    });
    await _afterAuth(r);
  }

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
    final trip = (r['consents'] as Map?)?['trip_summary'];
    tripSummaryConsent = trip is bool ? trip : null;
    circles = (r['circles'] as List).map((c) => CircleSummary.fromJson(c as Map<String, dynamic>)).toList();
    await _loadFeatures();
    if (circles.isEmpty) {
      selectedCircleId = null;
      detail = null;
      _set(AppStatus.needsCircle);
      return;
    }
    final saved = await _prefs.getInt('an_selected_circle');
    selectedCircleId = circles.any((c) => c.id == saved) ? saved : circles.first.id;
    _set(AppStatus.ready);
    await Future.wait([refreshDetail(), refreshPlaces(), _primeEvents()]);
    await syncTracking();
    if (pushAbroadConsent) unawaited(PushService.enable(api));
    _startPolling();
  }

  Future<void> _loadFeatures() async {
    try {
      final r = await api.get('/features');
      features = (r['flags'] as Map<String, dynamic>).map((k, v) => MapEntry(k, v == true));
      premium = (r['premium'] as Map?)?['active'] == true;
    } catch (_) {
      features = {};
    }
  }

  Future<void> logout() async {
    try {
      await api.post('/auth/logout');
    } catch (_) {}
    await _signOutLocal();
  }

  Future<void> deleteAccount(String password) async {
    await api.delete('/me', {'password': password});
    await _signOutLocal();
  }

  Future<void> _signOutLocal() async {
    _cikisSuruyor = true;
    try {
      _poll?.cancel();
      await LocationService.stop();
      await PushService.disable();
      await SessionStore.clear();
      user = null;
      circles = [];
      detail = null;
      places = [];
      selectedCircleId = null;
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
    if (circles.isEmpty) {
      _poll?.cancel();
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
    await _primeEvents();
    if (!wasReady) _set(AppStatus.ready);
    _startPolling();
  }

  Future<void> selectCircle(int id) async {
    selectedCircleId = id;
    detail = null;
    places = [];
    notifyListeners();
    await _prefs.setInt('an_selected_circle', id);
    await Future.wait([refreshDetail(), refreshPlaces(), _primeEvents()]);
  }

  Future<void> refreshDetail() async {
    final id = selectedCircleId;
    if (id == null) return;
    try {
      final r = await api.get('/circles/$id');
      if (id == selectedCircleId) {
        detail = CircleDetail.fromJson(r);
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

  Future<void> setPushConsent(bool granted) async {
    await api.put('/me/consents', {'push_abroad': granted});
    pushAbroadConsent = granted;
    if (granted) {
      await PushService.enable(api);
    } else {
      await PushService.disable();
    }
    notifyListeners();
  }

  // ---------------- Konum paylaşımı ----------------

  /// Paylaşım açık bir çember varsa ve izinler verilmişse servisi çalıştırır; yoksa durdurur.
  Future<void> syncTracking() async {
    if (!LocationService.supported || !permissionIntroDone) return;
    if (sharingAnywhere && status == AppStatus.ready && !_cikisSuruyor) {
      await LocationService.start();
    } else {
      await LocationService.stop();
    }
  }

  // ---------------- Akış yoklaması ----------------

  Future<void> _primeEvents() async {
    final id = selectedCircleId;
    if (id == null) return;
    try {
      final r = await api.get('/circles/$id/events?limit=1');
      final list = r['events'] as List;
      _lastEventId = list.isEmpty ? 0 : (list.first as Map<String, dynamic>)['id'] as int;
    } catch (_) {}
  }

  void setForeground(bool fg) {
    _foreground = fg;
    if (fg) {
      _startPolling();
      refreshDetail();
      if (sharingAnywhere && permissionIntroDone && !_cikisSuruyor) {
        // Konum izni Ayarlar'dan değiştirilmiş olabilir: iOS akışı yeni izne göre yeniden kurulur
        if (status == AppStatus.ready) unawaited(LocationService.start());
        LocationService.sendNow();
      }
    } else {
      _poll?.cancel();
    }
  }

  Duration? _pollAraligi;

  void _startPolling() {
    _poll?.cancel();
    if (status != AppStatus.ready || !_foreground) return;
    final aralik = _pollAraligi = yoklamaAraligi(detail?.members ?? const []);
    _poll = Timer.periodic(aralik, (_) => _tick());
  }

  /// Biri hareket etmeye başlayınca ya da durunca yoklama sıklığı değişir
  void _yoklamaAraliginiGuncelle() {
    if (_poll == null || !_poll!.isActive) return;
    if (yoklamaAraligi(detail?.members ?? const []) != _pollAraligi) _startPolling();
  }

  Future<void> _tick() async {
    await refreshDetail();
    _yoklamaAraliginiGuncelle();
    final id = selectedCircleId;
    if (id == null) return;
    try {
      final r = await api.get('/circles/$id/events?after_id=$_lastEventId');
      final events = (r['events'] as List).map((e) => FeedEvent.fromJson(e as Map<String, dynamic>)).toList();
      for (final e in events) {
        _lastEventId = e.id > _lastEventId ? e.id : _lastEventId;
        // Push çalışıyorsa bildirim zaten geldi; değilse uygulama içinden göster
        if (!PushService.active && e.actorId != user?.id && e.title != null) {
          await LocalNotifications.show(id: e.id, title: e.title!, body: e.body, channel: e.type.startsWith('sos') ? 'sos' : 'alerts');
        }
      }
      if (events.isNotEmpty) feedVersion++;
      if (events.any((e) => e.type == 'place_created')) await refreshPlaces();
      notifyListeners();
    } catch (_) {}
  }

  /// Akış ekranı yeni olay geldiğinde yenilensin diye
  int feedVersion = 0;

  void _set(AppStatus s) {
    status = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }
}
