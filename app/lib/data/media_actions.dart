import 'dart:io';

import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;

import 'media_route.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Una foto o vídeo de la app (URL firmada de R2).
class MediaItem {
  const MediaItem(this.url, {this.isVideo = false});
  final String url;
  final bool isVideo;
}

/// Guardar en la galería y compartir con otras apps (WhatsApp, Instagram…).
class MediaActions {
  MediaActions._();

  /// Los tests las sustituyen. Devuelven cuántos archivos se han guardado.
  static Future<int> Function(List<MediaItem> items) saveToGallery = _save;

  static Future<void> Function(List<MediaItem> items, {String? text}) share =
      _share;
}

/// Descarga los archivos a la carpeta temporal.
Future<List<File>> _download(List<MediaItem> items) async {
  final dir = await getTemporaryDirectory();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final files = <File>[];
  for (var i = 0; i < items.length; i++) {
    final it = items[i];
    final http.Response res;
    try {
      final bytes = await MediaRoute.download(
        it.url,
        total: const Duration(seconds: 90),
      );
      res = http.Response.bytes(bytes, 200);
    } catch (_) {
      throw const MediaActionException('No se ha podido descargar.');
    }
    final type = it.url.contains('.png')
        ? 'image/png'
        : it.url.contains('.webp')
        ? 'image/webp'
        : '';
    final ext = it.isVideo
        ? 'mp4'
        : type.contains('png')
        ? 'png'
        : type.contains('webp')
        ? 'webp'
        : 'jpg';
    final f = File('${dir.path}/rodada_${stamp}_$i.$ext');
    await f.writeAsBytes(res.bodyBytes);
    files.add(f);
  }
  return files;
}

Future<int> _save(List<MediaItem> items) async {
  if (!await Gal.hasAccess(toAlbum: true) &&
      !await Gal.requestAccess(toAlbum: true)) {
    throw const MediaActionException(
      'Da permiso a MotoVerse para guardar en la galería.',
    );
  }
  final files = await _download(items);
  try {
    for (var i = 0; i < files.length; i++) {
      if (items[i].isVideo) {
        await Gal.putVideo(files[i].path, album: 'MotoVerse');
      } else {
        await Gal.putImage(files[i].path, album: 'MotoVerse');
      }
    }
  } on GalException catch (e) {
    throw MediaActionException(
      e.type == GalExceptionType.notEnoughSpace
          ? 'No queda espacio en el móvil.'
          : 'No se ha podido guardar en la galería.',
    );
  } finally {
    for (final f in files) {
      f.delete().ignore();
    }
  }
  return files.length;
}

Future<void> _share(List<MediaItem> items, {String? text}) async {
  final files = await _download(items);
  await SharePlus.instance.share(
    ShareParams(
      // share_plus no acepta una lista vacía: solo texto → sin archivos.
      files: files.isEmpty
          ? null
          : [
              for (var i = 0; i < files.length; i++)
                XFile(
                  files[i].path,
                  mimeType: items[i].isVideo ? 'video/mp4' : 'image/jpeg',
                ),
            ],
      text: text,
    ),
  );
}

class MediaActionException implements Exception {
  const MediaActionException(this.message);
  final String message;
  @override
  String toString() => message;
}
