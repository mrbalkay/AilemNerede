import 'dart:typed_data';
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../l10n/dil.dart';
import '../state/session_store.dart';

class ApiException implements Exception {
  final int status;
  final String code;
  final String message;

  ApiException(this.status, this.code, this.message, {this.retryAfter});

  /// Sunucunun Retry-After başlığı (429/503); yoksa null
  final Duration? retryAfter;

  /// Oturum artık kullanılamaz: süresi doldu (401) ya da hesap askıya alındı.
  bool get isUnauthorized => status == 401 || isSuspended;

  /// Hesap yönetim panelinden askıya alındı; mesaj kullanıcıya gösterilir.
  bool get isSuspended => code == 'account_suspended';
  bool get isNetwork => status == 0;

  @override
  String toString() => message;
}

/// Ailem Nerede? REST istemcisi. Hem ana uygulama hem arka plan konum servisi kullanır.
class Api {
  Api({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const _timeout = Duration(seconds: 20);

  /// Oturum düşerse (401 ya da askı) çağrılır; uygulama giriş ekranına döner.
  void Function(ApiException e)? onUnauthorized;

  Future<Map<String, dynamic>> get(String path) => _send('GET', path);
  Future<Map<String, dynamic>> post(String path, [Map<String, dynamic>? body]) => _send('POST', path, body);
  Future<Map<String, dynamic>> put(String path, Map<String, dynamic> body) => _send('PUT', path, body);
  Future<Map<String, dynamic>> patch(String path, Map<String, dynamic> body) => _send('PATCH', path, body);
  Future<Map<String, dynamic>> delete(String path, [Map<String, dynamic>? body]) => _send('DELETE', path, body);

  /// JSON olmayan yanıt (profil fotoğrafı). 404 → null; diğer hatalar ApiException.
  Future<Uint8List?> bytes(String path) async {
    final token = await SessionStore.token();
    final req = http.Request('GET', Uri.parse('${AppConfig.apiBase}$path'));
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    http.Response res;
    try {
      res = await http.Response.fromStream(await _client.send(req).timeout(_timeout));
    } on TimeoutException {
      throw ApiException(0, 'timeout', 'Sunucu yanıt vermedi. İnternet bağlantınızı kontrol edin.');
    } catch (_) {
      throw ApiException(0, 'network', 'Sunucuya ulaşılamadı. İnternet bağlantınızı kontrol edin.');
    }
    if (res.statusCode == 200) return res.bodyBytes;
    if (res.statusCode == 404) return null;
    throw ApiException(res.statusCode, 'http_${res.statusCode}', 'Beklenmeyen bir hata oluştu (${res.statusCode}).');
  }

  Future<Map<String, dynamic>> _send(String method, String path, [Map<String, dynamic>? body]) async {
    final String? token;
    try {
      token = await SessionStore.token();
    } on SessionStoreUnavailable catch (e) {
      // Anahtarlık şu an okunamıyor (ör. iPhone kilitli): jetonsuz istek 401 alıp oturumu
      // kapatmasın; ağ hatası gibi geçici sayılır. Nedeni iletide görünür (cihaz deposu sorunu ağdan ayırt edilsin).
      throw ApiException(0, 'network',
          '${tx('Sunucuya ulaşılamadı. İnternet bağlantınızı kontrol edin.', 'Couldn\'t reach the server. Check your internet connection.')} (${hataNedeni(e)})');
    }
    // Zaman aşımında bağlantı da kapatılır (yarım kalan gövde soketi tutmasın)
    final iptal = Completer<void>();
    final req = http.AbortableRequest(method, Uri.parse('${AppConfig.apiBase}$path'), abortTrigger: iptal.future);
    req.headers['Accept'] = 'application/json';
    // Sunucu hata mesajlarını, akış metinlerini ve bildirimleri bu dile göre yazar
    req.headers['Accept-Language'] = Dil.kod;
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }

    http.Response res;
    try {
      // Süre sınırı tüm alışverişi kapsar: bağlantı, başlıklar VE gövde. Yalnızca send() sınırlanırsa
      // başlıklar gelip gövde takıldığında istek sonsuza dek bekler.
      res = await _client.send(req).then(http.Response.fromStream).timeout(_timeout);
    } on TimeoutException {
      if (!iptal.isCompleted) iptal.complete();
      throw ApiException(0, 'timeout', tx('Sunucu yanıt vermedi. İnternet bağlantınızı kontrol edin.', 'The server didn\'t respond. Check your internet connection.'));
    } catch (e) {
      // Teknik neden iletiye eklenir: kullanıcının ekran görüntüsünden sorunun ağ mı, TLS mi,
      // ad çözümleme mi olduğu anlaşılır
      throw ApiException(0, 'network',
          '${tx('Sunucuya ulaşılamadı. İnternet bağlantınızı kontrol edin.', 'Couldn\'t reach the server. Check your internet connection.')} (${hataNedeni(e)})');
    }

    Map<String, dynamic> json = const {};
    if (res.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic>) json = decoded;
      } catch (_) {
        // HTML hata sayfası vb.
      }
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return json;

    final err = json['error'] as Map<String, dynamic>?;
    final e = ApiException(
      res.statusCode,
      err?['code'] as String? ?? 'http_${res.statusCode}',
      err?['message'] as String? ?? tx('Beklenmeyen bir hata oluştu (${res.statusCode}).', 'An unexpected error occurred (${res.statusCode}).'),
      retryAfter: _retryAfter(res.headers['retry-after']),
    );
    if (e.isUnauthorized && token != null) onUnauthorized?.call(e);
    throw e;
  }

  /// Bağlantı hatasının kısa teknik açıklaması (ör. "HandshakeException: CERTIFICATE_VERIFY_FAILED ...")
  static String hataNedeni(Object e) {
    var m = e.toString().replaceAll(RegExp(r',?\s*uri=\S+'), '').replaceFirst('ClientException with ', '').trim();
    if (m.length > 160) m = '${m.substring(0, 160)}…';
    return m;
  }

  /// Retry-After: saniye cinsinden (HTTP tarih biçimi desteklenmez); en çok 1 saat
  static Duration? _retryAfter(String? v) {
    final s = int.tryParse(v?.trim() ?? '');
    if (s == null || s < 0) return null;
    return Duration(seconds: s > 3600 ? 3600 : s);
  }
}
