import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

/// Dominio de los enlaces para compartir. Si algún día hay dominio propio,
/// se cambia aquí, en `shareHost` de android/app/build.gradle.kts y en la API
/// (las páginas /r, /p y /m y /.well-known/assetlinks.json).
const shareBaseUrl = 'https://rodada-api.pages.dev';

String routeLink(String id) => '$shareBaseUrl/r/$id';
String postLink(String id) => '$shareBaseUrl/p/$id';
String meetupLink(String id) => '$shareBaseUrl/m/$id';

enum ShareKind { route, post, meetup }

/// Lo que abre un enlace: una ruta, una publicación o una quedada.
typedef ShareTarget = ({ShareKind kind, String id});

/// Lee un enlace de MotoVerse (`https://dominio/r/id`…). null si no es nuestro.
ShareTarget? parseShareLink(Uri uri) {
  final base = Uri.parse(shareBaseUrl);
  if (uri.host != base.host || uri.pathSegments.length != 2) return null;
  final id = uri.pathSegments[1];
  if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) return null;
  final kind = switch (uri.pathSegments[0]) {
    'r' => ShareKind.route,
    'p' => ShareKind.post,
    'm' => ShareKind.meetup,
    _ => null,
  };
  return kind == null ? null : (kind: kind, id: id);
}

/// Enlaces que abren la app (Android App Links). El último que llega espera
/// en [pending] hasta que haya sesión y la pantalla principal lo abra, así
/// funciona también con la app cerrada o sin haber iniciado sesión.
class DeepLinks {
  DeepLinks._();

  static final pending = ValueNotifier<ShareTarget?>(null);
  static StreamSubscription<Uri>? _sub;

  static Future<void> start() async {
    if (_sub != null || kIsWeb) return;
    try {
      // uriLinkStream también entrega el enlace con el que se abrió la app.
      _sub = AppLinks().uriLinkStream.listen(_received, onError: (_) {});
    } catch (e) {
      debugPrint('Enlaces no disponibles: $e');
    }
  }

  static void _received(Uri uri) {
    final t = parseShareLink(uri);
    if (t != null) pending.value = t;
  }

  /// Saca el enlace pendiente (para abrirlo una sola vez).
  static ShareTarget? take() {
    final t = pending.value;
    pending.value = null;
    return t;
  }
}
