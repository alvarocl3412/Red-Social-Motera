// La API manda los avisos por token FCM (message.token). La versión 17 marca
// getToken/onTokenRefresh/deleteToken como antiguos en favor de register(),
// que da otro identificador (FID); siguen funcionando, así que se usan.
// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'notifications_service.dart';

/// Notificaciones push (Firebase Cloud Messaging).
///
/// Al entrar en la app se pide permiso (Android 13 o más nuevo e iOS), se
/// saca el token de este móvil y se registra en la API
/// (POST /v1/me/devices). Al cerrar sesión se quita (DELETE).
/// Con la app abierta, el aviso llega a [onForeground]; si está cerrada o en
/// segundo plano lo enseña el propio móvil y al tocarlo se llama a [onOpen].
class Push {
  Push._();

  /// Los tests la sustituyen para no tocar Firebase.
  static Future<void> Function() start = _start;
  static Future<void> Function() stop = _stop;

  /// Toque en una notificación (con su `type`, `target_type`, `target_id`).
  static void Function(Map<String, dynamic> data)? onOpen;

  /// Aviso que llega con la app abierta: (texto, datos).
  static void Function(String body, Map<String, dynamic> data)? onForeground;

  static String? _deviceId;
  static String? _token;
  static final _subs = <StreamSubscription<dynamic>>[];
}

Future<void> _start() async {
  try {
    final fm = FirebaseMessaging.instance;
    final perm = await fm.requestPermission();
    if (perm.authorizationStatus == AuthorizationStatus.denied) return;
    final token = await fm.getToken();
    if (token != null) await _register(token);

    for (final s in Push._subs) {
      await s.cancel();
    }
    Push._subs
      ..clear()
      ..add(fm.onTokenRefresh.listen(_register))
      ..add(
        FirebaseMessaging.onMessage.listen((m) {
          Unread.refresh();
          final body = m.notification?.body;
          if (body != null) Push.onForeground?.call(body, m.data);
        }),
      )
      ..add(
        FirebaseMessaging.onMessageOpenedApp.listen(
          (m) => Push.onOpen?.call(m.data),
        ),
      );
    // La app estaba cerrada y se ha abierto tocando una notificación.
    final first = await fm.getInitialMessage();
    if (first != null) Push.onOpen?.call(first.data);
  } catch (e) {
    debugPrint('Push: $e');
  }
}

Future<void> _register(String token) async {
  if (token == Push._token && Push._deviceId != null) return;
  final d = await ApiClient.instance.post('/v1/me/devices', {
    'fcm_token': token,
    'platform': Platform.isIOS ? 'ios' : 'android',
  });
  Push._token = token;
  Push._deviceId = d['id'] as String?;
}

/// Al cerrar sesión: este móvil deja de recibir los avisos de esta cuenta.
Future<void> _stop() async {
  for (final s in Push._subs) {
    await s.cancel();
  }
  Push._subs.clear();
  final id = Push._deviceId;
  Push._deviceId = null;
  Push._token = null;
  try {
    if (id != null) await ApiClient.instance.delete('/v1/me/devices/$id');
  } catch (e) {
    debugPrint('Push: $e');
  }
  try {
    await FirebaseMessaging.instance.deleteToken();
  } catch (e) {
    debugPrint('Push: $e');
  }
}
