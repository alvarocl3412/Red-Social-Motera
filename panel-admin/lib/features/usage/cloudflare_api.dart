import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/secrets.dart';

class CloudflareException implements Exception {
  const CloudflareException(this.message, {this.needsToken = false});
  final String message;
  final bool needsToken;
  @override
  String toString() => message;
}

/// Lo que se ha gastado de un límite. [value] null = no se ha podido leer.
class Meter {
  const Meter(this.label, this.value, this.limit, {this.unit = '', this.note, this.error});
  final String label;
  final double? value;
  final double limit;
  final String unit; // '' (número) o 'bytes'
  final String? note;
  final String? error;

  double? get fraction => value == null ? null : (value! / limit).clamp(0, 1);
}

/// Grupo de medidores (Base de datos, Imágenes, API…).
class MeterGroup {
  const MeterGroup(this.title, this.subtitle, this.meters);
  final String title;
  final String subtitle;
  final List<Meter> meters;
}

/// Límites del plan gratuito de Cloudflare (Workers Free).
class FreeLimits {
  static const d1Bytes = 500 * 1000 * 1000; // por base de datos
  static const d1RowsRead = 5000000; // al día
  static const d1RowsWritten = 100000; // al día
  static const r2Bytes = 10 * 1000 * 1000 * 1000; // 10 GB-mes
  static const r2ClassA = 1000000; // al mes
  static const r2ClassB = 10000000; // al mes
  static const workerRequests = 100000; // al día
}

/// Lee el consumo de la cuenta de Cloudflare con un token de solo lectura
/// (solo «Account Analytics: Read»). El token lo guarda Ajustes cifrado.
class CloudflareApi {
  CloudflareApi({
    required this.accountId,
    required this.databaseName,
    required this.databaseId,
    required this.bucketName,
    required this.workerName,
  });

  /// ID de la cuenta de Cloudflare (no es secreto: sale en las URL del panel).
  final String accountId;
  final String databaseName;
  final String databaseId;
  final String bucketName;
  final String workerName;

  static const _base = 'https://api.cloudflare.com/client/v4';
  String? _token;

  Future<Map<String, dynamic>> _call(String method, String path, [Object? body]) async {
    _token ??= await Secrets.read(Secrets.cloudflareToken);
    if (_token == null) {
      throw const CloudflareException(
        'Falta el token de Cloudflare. Ponlo en Ajustes → Cloudflare.',
        needsToken: true,
      );
    }
    final req = http.Request(method, Uri.parse('$_base$path'))
      ..headers['Authorization'] = 'Bearer $_token'
      ..headers['Content-Type'] = 'application/json';
    if (body != null) req.body = jsonEncode(body);
    final res = await http.Response.fromStream(
      await req.send().timeout(const Duration(seconds: 25)),
    );
    Map<String, dynamic> j;
    try {
      j = (jsonDecode(res.body) as Map).cast<String, dynamic>();
    } catch (_) {
      throw CloudflareException('Cloudflare respondió ${res.statusCode}.');
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw CloudflareException(
        'Cloudflare no acepta el token (${res.statusCode}). Revisa que tenga '
        'el permiso de cuenta «Account Analytics: Read».',
        needsToken: true,
      );
    }
    final errors = j['errors'];
    if (errors is List && errors.isNotEmpty) {
      throw CloudflareException(
        errors.map((e) => e is Map ? (e['message'] ?? e) : e).join(' · '),
      );
    }
    return j;
  }

  Future<Map<String, dynamic>> _graphql(String query, Map<String, dynamic> vars) async {
    final j = await _call('POST', '/graphql', {'query': query, 'variables': vars});
    final accounts = ((j['data'] as Map?)?['viewer'] as Map?)?['accounts'] as List?;
    if (accounts == null || accounts.isEmpty) return {};
    return (accounts.first as Map).cast<String, dynamic>();
  }

  static String _day(DateTime d) => d.toIso8601String().substring(0, 10);
  static double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

  /// Hace todas las lecturas; si una falla, su medidor lleva el error y el
  /// resto se muestra igual.
  Future<List<MeterGroup>> load() async {
    final account = accountId;
    final now = DateTime.now().toUtc();
    final today = _day(now);
    final monthStart = DateTime.utc(now.year, now.month);

    Future<T> safe<T>(Future<T> Function() f, T Function(String e) onError) async {
      try {
        return await f();
      } on CloudflareException catch (e) {
        if (e.needsToken) rethrow;
        return onError(e.message);
      } catch (e) {
        return onError('$e');
      }
    }

    // ---------- Base de datos (D1) ----------
    final weekAgo = _day(now.subtract(const Duration(days: 7)));
    final d1 = await safe<List<Meter>>(() async {
      final a = await _graphql(
        r'''query($a: String!, $d0: Date!, $d: Date!, $db: String!) { viewer { accounts(filter: {accountTag: $a}) {
          size: d1StorageAdaptiveGroups(limit: 1, filter: {date_geq: $d0, date_leq: $d, databaseId: $db}, orderBy: [date_DESC]) {
            max { databaseSizeBytes } dimensions { date } }
          rows: d1AnalyticsAdaptiveGroups(limit: 10, filter: {date_geq: $d, date_leq: $d, databaseId: $db}) {
            sum { rowsRead rowsWritten } } } } }''',
        {'a': account, 'd0': weekAgo, 'd': today, 'db': databaseId},
      );
      final sizes = (a['size'] as List?) ?? const [];
      final size = sizes.isEmpty ? null : _num(((sizes.first as Map)['max'] as Map)['databaseSizeBytes']);
      double read = 0, written = 0;
      for (final g in (a['rows'] as List? ?? const [])) {
        final s = (g as Map)['sum'] as Map;
        read += _num(s['rowsRead']);
        written += _num(s['rowsWritten']);
      }
      return [
        Meter('Tamaño de la base', size, FreeLimits.d1Bytes.toDouble(),
            unit: 'bytes', note: 'Máximo 500 MB por base en el plan gratuito',
            error: size == null ? 'Cloudflare aún no tiene el dato del tamaño.' : null),
        Meter('Filas leídas hoy', read, FreeLimits.d1RowsRead.toDouble(),
            note: 'Se reinicia a las 00:00 UTC'),
        Meter('Filas escritas hoy', written, FreeLimits.d1RowsWritten.toDouble(),
            note: 'Se reinicia a las 00:00 UTC'),
      ];
    }, (e) => [Meter('Base de datos', null, 1, error: e)]);

    // ---------- Imágenes (R2) ----------
    final r2 = await safe<List<Meter>>(() async {
      final a = await _graphql(
        r'''query($a: String!, $t0: Time!, $m0: Time!, $t1: Time!, $b: String!) { viewer { accounts(filter: {accountTag: $a}) {
          storage: r2StorageAdaptiveGroups(limit: 1, filter: {datetime_geq: $t0, datetime_leq: $t1, bucketName: $b}, orderBy: [datetime_DESC]) {
            max { objectCount payloadSize metadataSize } dimensions { datetime } }
          ops: r2OperationsAdaptiveGroups(limit: 1000, filter: {datetime_geq: $m0, datetime_leq: $t1, bucketName: $b}) {
            sum { requests } dimensions { actionType } } } } }''',
        {
          'a': account,
          't0': now.subtract(const Duration(days: 7)).toIso8601String(),
          'm0': monthStart.toIso8601String(),
          't1': now.toIso8601String(),
          'b': bucketName,
        },
      );
      final st = (a['storage'] as List?) ?? const [];
      final max = st.isEmpty ? null : (st.first as Map)['max'] as Map;
      final bytes = max == null ? 0.0 : _num(max['payloadSize']) + _num(max['metadataSize']);
      final objects = max == null ? 0 : _num(max['objectCount']).round();
      double classA = 0, classB = 0;
      for (final g in (a['ops'] as List? ?? const [])) {
        final action = '${((g as Map)['dimensions'] as Map)['actionType']}';
        final n = _num((g['sum'] as Map)['requests']);
        if (action.startsWith('Delete') || action == 'AbortMultipartUpload') continue; // gratis
        if (action.startsWith('Get') || action.startsWith('Head') || action == 'UsageSummary') {
          classB += n;
        } else {
          classA += n;
        }
      }
      return [
        Meter('Espacio usado', bytes, FreeLimits.r2Bytes.toDouble(),
            unit: 'bytes', note: '${_fmtCount(objects)} ficheros (fotos, vídeos y trazados)'),
        Meter('Subidas y listados este mes', classA, FreeLimits.r2ClassA.toDouble(),
            note: 'Operaciones de clase A · se reinicia el día 1'),
        Meter('Lecturas este mes', classB, FreeLimits.r2ClassB.toDouble(),
            note: 'Operaciones de clase B (ver fotos) · se reinicia el día 1'),
      ];
    }, (e) => [Meter('Imágenes', null, 1, error: e)]);

    // ---------- API (Worker) ----------
    final worker = await safe<List<Meter>>(() async {
      final a = await _graphql(
        r'''query($a: String!, $d: Date!, $w: String!) { viewer { accounts(filter: {accountTag: $a}) {
          workersInvocationsAdaptive(limit: 10, filter: {date_geq: $d, date_leq: $d, scriptName: $w}) {
            sum { requests errors } } } } }''',
        {'a': account, 'd': today, 'w': workerName},
      );
      double req = 0, errs = 0;
      for (final g in (a['workersInvocationsAdaptive'] as List? ?? const [])) {
        final s = (g as Map)['sum'] as Map;
        req += _num(s['requests']);
        errs += _num(s['errors']);
      }
      return [
        Meter('Peticiones hoy', req, FreeLimits.workerRequests.toDouble(),
            note: '${_fmtCount(errs.round())} con error · se reinicia a las 00:00 UTC'),
      ];
    }, (e) => [Meter('Peticiones hoy', null, 1, error: e)]);

    return [
      MeterGroup('Base de datos', 'Cloudflare D1 · $databaseName', d1),
      MeterGroup('Imágenes y ficheros', 'Cloudflare R2 · $bucketName', r2),
      MeterGroup('API', 'Cloudflare Workers · $workerName', worker),
    ];
  }

  static String _fmtCount(int n) => n.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
}
