import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Grabación en curso guardada en el móvil, para que no se pierda aunque se
/// cierre la app. Se borra al guardar, publicar o descartar la ruta.
class RideDraft {
  RideDraft._();

  /// Los tests las sustituyen.
  static Future<Map<String, dynamic>?> Function() load = _load;
  static Future<void> Function(Map<String, dynamic> data) save = _save;
  static Future<void> Function() clear = _clear;

  static Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File(p.join(dir.path, 'grabacion_en_curso.json'));
  }

  static Future<Map<String, dynamic>?> _load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString());
      return j is Map<String, dynamic> ? j : null;
    } catch (e) {
      debugPrint('Grabación guardada ilegible: $e');
      return null;
    }
  }

  /// Escribe en un fichero aparte y lo renombra: si el móvil mata la app a
  /// medio escribir, queda la copia anterior entera.
  static Future<void> _save(Map<String, dynamic> data) async {
    try {
      final f = await _file();
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(data), flush: true);
      await tmp.rename(f.path);
    } catch (e) {
      debugPrint('No se pudo guardar la grabación: $e');
    }
  }

  static Future<void> _clear() async {
    try {
      final f = await _file();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
