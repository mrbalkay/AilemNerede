import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../config.dart';
import '../services/guncelleme.dart';
import '../services/location_service.dart';
import '../services/notifications.dart';
import '../services/push.dart';
import 'session_store.dart';

/// offline: oturum var ama açılışta sunucuya ulaşılamadı (ağ yok, zaman aşımı, 5xx).
/// Oturum korunur; "Tekrar dene" ile [AppState.bootstrap] yeniden çağrılır.
enum AppStatus { loading, signedOut, needsCircle, ready, offline }

/// Uygulamanın tek durum kaynağı: oturum, çemberler, seçili çember, yerler, akış yoklaması.
class AppState extends ChangeNotifier {
  AppState() {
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
  int _lastEventId = 0;
  bool _foreground = true;

  /// Çıkış sürerken (durum henüz signedOut olmadan) konum paylaşımı yeniden başlatılmasın
  bool _cikisSuruyor = false;

  CircleSummary? get selectedCircle => circles.where((c) => c.id == selectedCircleId).firstOrNull;
  bool get sharingAnywhere => circles.any((c) => c.sharingEnabled);
  bool feature(String key) => features[key] ?? false;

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
    unawaited(guncellemeDenetle(zorla: true));
    permissionIntroDone = await _prefs.getBool('an_perm_intro_done') ?? false;
    _readJoinCodeFromUrl();
    if (await SessionStore.token() == null) {
      _set(AppStatus.signedOut);
      return;
    }
    offlineMessage = null;
    try {
      await _loadMe();
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        signOutMessage = e.isSuspended ? e.message : null;
        await _signOutLocal();
      } else if (status == AppStatus.loading) {
        // Ağ yok / zaman aşımı / sunucu hatası: oturumu (token) koru, "Tekrar dene" ekranı.
        // Yalnızca 401 (ya da askı) oturumu kapatır.
        offlineMessage = e.isNetwork ? null : e.message;
        _set(AppStatus.offline);
      }
    } catch (_) {
      // Beklenmeyen yanıt (ör. otel/kafe ağının giriş sayfası JSON yerine HTML döner → TypeError):
      // açılış ekranında sonsuza dek kalmasın, "Tekrar dene" ekranına geç.
      if (status == AppStatus.loading) _set(AppStatus.offline);
    }
  }

  /// Bağlantı yok ekranındaki "Tekrar dene"
  Future<void> retryBootstrap() async {
    _set(AppStatus.loading);
    await bootstrap();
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
      ...kayitGovdesi(name: name, email: email, password: password, minor: minor, guardian: guardian, pushAbroad: pushAbroad, tripSummary: tripSummary),
      'device': await _device(),
    });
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
          'trip_summary': tripSummary,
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
    try {
      await Future.wait([refreshDetail(), refreshPlaces(), _primeEvents()]);
    } catch (e) {
      // Ayrıntılar yüklenemese de konum paylaşımı, bildirimler ve yoklama kurulmalı;
      // eksikler ilk yoklamada / ekran yenilemesinde gelir.
      debugPrint('İlk yükleme eksik kaldı: $e');
    }
    _startPolling();
    if (pushAbroadConsent) unawaited(PushService.enable(api));
    try {
      await syncTracking();
    } catch (e) {
      debugPrint('Konum takibi başlatılamadı: $e');
    }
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
    // Bağlantı yokken sunucuyu bekleme (20 sn'ye kadar sürebilir); oturumu yerelde kapat.
    if (status != AppStatus.offline) {
      try {
        await api.post('/auth/logout');
      } catch (_) {}
    }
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

  /// Geri alınırsa sunucu saklanan yolculuk özetlerini siler.
  Future<void> setTripSummaryConsent(bool granted) async {
    await api.put('/me/consents', {'trip_summary': granted});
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
      unawaited(guncellemeDenetle());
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

  void _startPolling() {
    _poll?.cancel();
    if (status != AppStatus.ready || !_foreground) return;
    _poll = Timer.periodic(const Duration(seconds: AppConfig.pollSeconds), (_) => _tick());
  }

  Future<void> _tick() async {
    await refreshDetail();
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
