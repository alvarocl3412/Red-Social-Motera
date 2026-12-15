import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Una línea del registro de operaciones.
class LogEntry {
  LogEntry(this.at, this.level, this.message);
  final DateTime at;
  final String level; // info, ok, error
  final String message;

  @override
  String toString() =>
      '${at.toIso8601String()} [${level.toUpperCase()}] $message';
}

/// Registro de operaciones y errores. Se ve en «Registro» y se guarda en
/// %APPDATA%\com.rodada\panel_admin\registro.log (sin claves).
class OpLog extends ChangeNotifier {
  OpLog._();
  static final instance = OpLog._();

  final List<LogEntry> entries = [];
  File? _file;

  static void info(String m) => instance._add('info', m);
  static void ok(String m) => instance._add('ok', m);
  static void error(String m, [Object? e]) =>
      instance._add('error', e == null ? m : '$m: $e');

  Future<void> _ensureFile() async {
    if (_file != null) return;
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}${Platform.pathSeparator}registro.log');
    } catch (_) {}
  }

  void _add(String level, String message) {
    final e = LogEntry(DateTime.now(), level, message);
    entries.insert(0, e);
    if (entries.length > 500) entries.removeLast();
    notifyListeners();
    debugPrint(e.toString());
    _ensureFile().then((_) {
      try {
        _file?.writeAsStringSync('$e\n', mode: FileMode.append);
      } catch (_) {}
    });
  }

  Future<String?> filePath() async {
    await _ensureFile();
    return _file?.path;
  }
}
