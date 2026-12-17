import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import 'api_client.dart';

/// Foto elegida por el usuario, lista para subir (JPEG, ya reducida).
class PickedPhoto {
  const PickedPhoto(this.bytes, {this.width, this.height});
  final Uint8List bytes;
  final int? width;
  final int? height;
}

/// Subidas a R2 con enlace firmado (POST /v1/uploads y luego PUT).
class Uploads {
  /// Los tests la sustituyen. Devuelve null si el usuario cancela.
  static Future<PickedPhoto?> Function({
    required ImageSource source,
    double maxSide,
  })
  pickPhoto = _pickPhoto;

  /// Varias fotos de la galería (hasta [limit]). Vacía si se cancela.
  static Future<List<PickedPhoto>> Function({int limit, double maxSide})
  pickPhotos = _pickPhotos;

  /// Sube [bytes] y devuelve la clave de R2.
  static Future<String> Function(
    String purpose,
    Uint8List bytes, {
    String contentType,
  })
  upload = _upload;
}

Future<PickedPhoto?> _pickPhoto({
  required ImageSource source,
  double maxSide = 1600,
}) async {
  final f = await ImagePicker().pickImage(
    source: source,
    maxWidth: maxSide,
    maxHeight: maxSide,
    imageQuality: 82,
    requestFullMetadata: false,
  );
  if (f == null) return null;
  final bytes = await f.readAsBytes();
  if (bytes.length > 2 * 1024 * 1024) {
    throw const ApiException(
      413,
      'TOO_BIG',
      'La foto es demasiado grande (máx. 2 MB).',
    );
  }
  return PickedPhoto(bytes);
}

Future<List<PickedPhoto>> _pickPhotos({
  int limit = 10,
  double maxSide = 1600,
}) async {
  final files = await ImagePicker().pickMultiImage(
    maxWidth: maxSide,
    maxHeight: maxSide,
    imageQuality: 82,
    limit: limit < 2 ? 2 : limit,
    requestFullMetadata: false,
  );
  final out = <PickedPhoto>[];
  for (final f in files.take(limit)) {
    final bytes = await f.readAsBytes();
    // Las de más de 2 MB (ya reducidas) se saltan: el servidor no las acepta.
    if (bytes.length <= 2 * 1024 * 1024) out.add(PickedPhoto(bytes));
  }
  return out;
}

Future<String> _upload(
  String purpose,
  Uint8List bytes, {
  String contentType = 'image/jpeg',
}) async {
  final ticket = await ApiClient.instance.post('/v1/uploads', {
    'purpose': purpose,
    'content_type': contentType,
    'size_bytes': bytes.length,
  });
  final headers = <String, String>{
    for (final e in ((ticket['headers'] as Map?) ?? {}).entries)
      '${e.key}': '${e.value}',
  };
  headers.putIfAbsent('Content-Type', () => contentType);
  final http.Response res;
  try {
    res = await http
        .put(
          Uri.parse('${ticket['upload_url']}'),
          headers: headers,
          body: bytes,
        )
        .timeout(const Duration(seconds: 90));
  } catch (_) {
    throw const ApiException(0, 'NETWORK', 'No se ha podido subir la foto.');
  }
  if (res.statusCode < 200 || res.statusCode >= 300) {
    throw ApiException(
      res.statusCode,
      'UPLOAD_FAILED',
      'No se ha podido subir la foto.',
    );
  }
  return '${ticket['key']}';
}
