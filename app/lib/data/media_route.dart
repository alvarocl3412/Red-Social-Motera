import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'api_client.dart';

/// Elige por dónde se bajan las fotos y vídeos.
///
/// La API manda enlaces firmados directos a R2 (r2.cloudflarestorage.com). Si
/// la operadora los bloquea (pasa con el fútbol los fines de semana), el mismo
/// enlace se pide a la API en `/media/...`, que lo lee de R2 por dentro. Tras
/// un bloqueo se usa la API durante [blockedFor] y luego se vuelve a probar R2.
class MediaRoute {
  MediaRoute._();

  /// Tiempo máximo para conectar con R2 antes de dar el bloqueo por hecho.
  static Duration connectTimeout = const Duration(seconds: 4);

  /// Cuánto tiempo seguir usando la API tras ver R2 bloqueado.
  static const blockedFor = Duration(minutes: 15);

  static DateTime? _blockedUntil;

  /// Los tests pueden cambiarlo para no tocar la red.
  static Future<bool> Function(Uri uri) canReach = _canReach;

  static bool get blocked {
    final until = _blockedUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  static void markBlocked() => _blockedUntil = DateTime.now().add(blockedFor);

  @visibleForTesting
  static void reset() => _blockedUntil = null;

  static bool isR2(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    return host.endsWith('.r2.cloudflarestorage.com');
  }

  /// El mismo enlace de R2 pero servido por la API (`/media/<clave>?firma`).
  static String viaApi(String url) {
    final uri = Uri.parse(url);
    // La ruta es /<bucket>/<clave>: se quita el bucket.
    final segments = uri.pathSegments.skip(1).map(Uri.encodeComponent);
    return '${ApiClient.baseUrl}/media/${segments.join('/')}'
        '${uri.hasQuery ? '?${uri.query}' : ''}';
  }

  /// Enlace a usar ahora mismo (sin comprobar la red).
  static String current(String url) => isR2(url) && blocked ? viaApi(url) : url;

  /// Enlace a usar, comprobando antes si R2 contesta (para el vídeo, que no
  /// puede reintentar solo).
  static Future<String> resolve(String url) async {
    if (!isR2(url)) return url;
    if (blocked) return viaApi(url);
    if (await canReach(Uri.parse(url))) return url;
    markBlocked();
    return viaApi(url);
  }

  /// Descarga un fichero: primero de R2 y, si no conecta, por la API.
  static Future<Uint8List> download(
    String url, {
    Duration total = const Duration(seconds: 60),
  }) async {
    final first = current(url);
    try {
      return await _get(first, total);
    } on _NoConnection {
      if (first == url && isR2(url)) {
        markBlocked();
        return _get(viaApi(url), total);
      }
      rethrow;
    }
  }

  static Future<bool> _canReach(Uri uri) async {
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final req = await client.openUrl('HEAD', uri);
      final res = await req.close().timeout(connectTimeout * 2);
      await res.drain<void>();
      return true; // Cualquier respuesta (aunque sea un error) = no hay bloqueo.
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  static Future<Uint8List> _get(String url, Duration total) async {
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final HttpClientResponse res;
      try {
        final req = await client.getUrl(Uri.parse(url));
        res = await req.close().timeout(connectTimeout * 2);
      } on SocketException {
        throw const _NoConnection();
      } on TimeoutException {
        throw const _NoConnection();
      } on HandshakeException {
        throw const _NoConnection();
      }
      if (res.statusCode != 200) {
        throw HttpException('HTTP ${res.statusCode}', uri: Uri.parse(url));
      }
      return await consolidateHttpClientResponseBytes(res).timeout(total);
    } finally {
      client.close(force: true);
    }
  }
}

class _NoConnection implements Exception {
  const _NoConnection();
}

/// Imagen de la red que se pasa sola a la API si R2 está bloqueado.
/// Sustituye a [NetworkImage] para las fotos que manda la API.
@immutable
class MediaImage extends ImageProvider<MediaImage> {
  const MediaImage(this.url);

  final String url;

  /// Igual que `Image.network(cacheWidth:)`: decodifica al tamaño de pantalla.
  static ImageProvider sized(String url, {int? cacheWidth, int? cacheHeight}) =>
      ResizeImage.resizeIfNeeded(cacheWidth, cacheHeight, MediaImage(url));

  @override
  Future<MediaImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<MediaImage>(this);

  @override
  ImageStreamCompleter loadImage(MediaImage key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _load(decode),
      scale: 1,
      debugLabel: url,
    );
  }

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await MediaRoute.download(url);
    if (bytes.isEmpty) throw StateError('Imagen vacía: $url');
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) => other is MediaImage && other.url == url;

  @override
  int get hashCode => url.hashCode;

  @override
  String toString() => 'MediaImage("$url")';
}
