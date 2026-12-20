import 'dart:async';
import 'dart:convert';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Error devuelto por la API de MotoVerse: `{"error": {"code", "message"}}`.
class ApiException implements Exception {
  const ApiException(this.status, this.code, this.message);

  /// Código HTTP (0 si no hubo respuesta, p. ej. sin conexión).
  final int status;
  final String code;
  final String message;

  @override
  String toString() => 'ApiException($status, $code): $message';
}

/// Cliente HTTP de la API de MotoVerse. Añade el token de Firebase Auth y el de
/// App Check a cada petición.
class ApiClient {
  ApiClient({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  static const String baseUrl = 'https://rodada-api.pages.dev';
  static const Duration timeout = Duration(seconds: 15);

  static final ApiClient instance = ApiClient();

  final http.Client _http;

  Future<Map<String, String>> _headers() async {
    final headers = <String, String>{
      'Accept': 'application/json',
      // Sé pasarme a /media si R2 está bloqueado: mándame el enlace directo.
      'X-Media-Direct': '1',
    };
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      headers['Authorization'] =
          'Bearer ${await user.getIdToken().timeout(timeout)}';
    }
    try {
      final appCheck = await FirebaseAppCheck.instance.getToken().timeout(
        timeout,
      );
      if (appCheck != null) headers['X-Firebase-AppCheck'] = appCheck;
    } catch (_) {
      // Sin token de App Check: la API responderá 401 y se mostrará el error.
    }
    return headers;
  }

  /// Cabeceras de sesión (token y App Check), para conexiones que no pasan por
  /// [get]/[post] (el WebSocket de la ubicación en directo).
  Future<Map<String, String>> authHeaders() => _headers();

  /// GET que devuelve el JSON de la respuesta o lanza [ApiException].
  Future<Map<String, dynamic>> get(String path) => _send('GET', path);

  /// POST con cuerpo JSON.
  Future<Map<String, dynamic>> post(String path, Object body) =>
      _send('POST', path, body);

  /// DELETE.
  Future<Map<String, dynamic>> delete(String path) => _send('DELETE', path);

  /// PUT con cuerpo JSON.
  Future<Map<String, dynamic>> put(String path, Object body) =>
      _send('PUT', path, body);

  Future<Map<String, dynamic>> patch(String path, Object body) =>
      _send('PATCH', path, body);

  Future<Map<String, dynamic>> _send(
    String method,
    String path, [
    Object? body,
  ]) async {
    final http.Response res;
    try {
      final request = http.Request(method, Uri.parse('$baseUrl$path'))
        ..headers.addAll(await _headers());
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(body);
      }
      res = await http.Response.fromStream(
        await _http.send(request).timeout(timeout),
      ).timeout(timeout);
    } on TimeoutException {
      throw const ApiException(
        0,
        'TIMEOUT',
        'El servidor no responde. Inténtalo de nuevo.',
      );
    } catch (_) {
      throw const ApiException(
        0,
        'NETWORK',
        'No hay conexión con el servidor.',
      );
    }
    return _decode(res);
  }

  Map<String, dynamic> _decode(http.Response res) {
    Map<String, dynamic>? data;
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map<String, dynamic>) data = decoded;
    } catch (_) {}
    if (res.statusCode >= 200 && res.statusCode < 300) return data ?? {};
    final error = data?['error'];
    if (kDebugMode) debugPrint('API ${res.statusCode}: $error');
    if (error is Map) {
      throw ApiException(
        res.statusCode,
        '${error['code'] ?? 'ERROR'}',
        '${error['message'] ?? 'Algo ha fallado.'}',
      );
    }
    throw ApiException(
      res.statusCode,
      'ERROR',
      'Algo ha fallado (${res.statusCode}).',
    );
  }

  /// Mi perfil. Lanza 403 NOT_REGISTERED si aún no he creado el perfil.
  Future<Map<String, dynamic>> getMe() => get('/v1/me');
}
