import 'dart:typed_data';
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../state/session_store.dart';

class ApiException implements Exception {
  final int status;
  final String code;
  final String message;

  ApiException(this.status, this.code, this.message);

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
    final token = await SessionStore.token();
    final req = http.Request(method, Uri.parse('${AppConfig.apiBase}$path'));
    req.headers['Accept'] = 'application/json';
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }

    http.Response res;
    try {
      res = await http.Response.fromStream(await _client.send(req).timeout(_timeout));
    } on TimeoutException {
      throw ApiException(0, 'timeout', 'Sunucu yanıt vermedi. İnternet bağlantınızı kontrol edin.');
    } catch (_) {
      throw ApiException(0, 'network', 'Sunucuya ulaşılamadı. İnternet bağlantınızı kontrol edin.');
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
      err?['message'] as String? ?? 'Beklenmeyen bir hata oluştu (${res.statusCode}).',
    );
    if (e.isUnauthorized && token != null) onUnauthorized?.call(e);
    throw e;
  }
}
