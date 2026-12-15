import 'dart:convert';

import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../apps/app_registry.dart';
import '../../core/log.dart';
import '../../core/secrets.dart';

class AdmobException implements Exception {
  const AdmobException(this.message, {this.needsLogin = false});
  final String message;
  final bool needsLogin;
  @override
  String toString() => message;
}

/// Métricas de un día (o de un periodo agregado).
class AdDay {
  AdDay(this.day);
  final DateTime day;
  double earnings = 0; // euros
  int impressions = 0;
  int clicks = 0;
  int requests = 0;
  int matched = 0;

  /// Ingresos por cada mil impresiones.
  double get ecpm => impressions == 0 ? 0 : earnings / impressions * 1000;
  double get ctr => impressions == 0 ? 0 : clicks / impressions;
  double get matchRate => requests == 0 ? 0 : matched / requests;

  void add(AdDay o) {
    earnings += o.earnings;
    impressions += o.impressions;
    clicks += o.clicks;
    requests += o.requests;
    matched += o.matched;
  }
}

/// Informes de la API oficial de AdMob (solo lectura), con la cuenta de
/// Google de Alvaro. El inicio de sesión se hace en el navegador una vez por
/// PC; luego se renueva solo.
class AdmobApi {
  AdmobApi(this.app);
  final ManagedApp app;

  static const _scopes = ['https://www.googleapis.com/auth/admob.readonly'];

  static Future<ClientId?> _clientId() async {
    final id = await Secrets.read(Secrets.googleClientId);
    final secret = await Secrets.read(Secrets.googleClientSecret);
    if (id == null) return null;
    return ClientId(id, secret);
  }

  static Future<bool> isLoggedIn() async =>
      await Secrets.read(Secrets.googleCredentials) != null;

  /// Abre el navegador para iniciar sesión con Google y dar permiso de
  /// lectura de AdMob.
  static Future<void> login() async {
    final id = await _clientId();
    if (id == null) {
      throw const AdmobException(
        'Falta el ID de cliente de Google. Ponlo en Ajustes.',
      );
    }
    final client = http.Client();
    try {
      final creds = await obtainAccessCredentialsViaUserConsent(
        id,
        _scopes,
        client,
        (url) => launchUrl(Uri.parse(url)),
      ).timeout(const Duration(minutes: 5));
      if (creds.refreshToken == null) {
        throw const AdmobException(
          'Google no ha dado acceso permanente. Quita el permiso en '
          'myaccount.google.com/permissions y vuelve a conectar.',
        );
      }
      await Secrets.write(Secrets.googleCredentials, jsonEncode(creds.toJson()));
      OpLog.ok('Conectado a AdMob con Google');
    } finally {
      client.close();
    }
  }

  static Future<void> logout() async {
    await Secrets.write(Secrets.googleCredentials, null);
    OpLog.info('Desconectado de AdMob');
  }

  Future<AutoRefreshingAuthClient> _client() async {
    final id = await _clientId();
    final raw = await Secrets.read(Secrets.googleCredentials);
    if (id == null || raw == null) {
      throw const AdmobException('Conecta tu cuenta de Google.', needsLogin: true);
    }
    final creds = AccessCredentials.fromJson(
      (jsonDecode(raw) as Map).cast<String, dynamic>(),
    );
    final c = autoRefreshingClient(id, creds, http.Client());
    c.credentialUpdates.listen(
      (n) => Secrets.write(Secrets.googleCredentials, jsonEncode(n.toJson())),
    );
    return c;
  }

  static Map<String, int> _date(DateTime d) => {
    'year': d.year,
    'month': d.month,
    'day': d.day,
  };

  /// Métricas por día entre [from] y [to] (incluidos), solo de esta app.
  Future<List<AdDay>> daily(DateTime from, DateTime to) async {
    final AutoRefreshingAuthClient c;
    c = await _client();
    try {
      final r = await c
          .post(
            Uri.parse(
              'https://admob.googleapis.com/v1/accounts/'
              '${app.admobPublisherId}/networkReport:generate',
            ),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'reportSpec': {
                'dateRange': {'startDate': _date(from), 'endDate': _date(to)},
                'dimensions': ['DATE'],
                'metrics': [
                  'ESTIMATED_EARNINGS',
                  'IMPRESSIONS',
                  'CLICKS',
                  'AD_REQUESTS',
                  'MATCHED_REQUESTS',
                ],
                'dimensionFilters': [
                  {
                    'dimension': 'APP',
                    'matchesAny': {
                      'values': [app.admobAppId],
                    },
                  },
                ],
                // Sin zona horaria ni moneda: AdMob usa las de la cuenta
                // (solo acepta America/Los_Angeles como zona distinta).
              },
            }),
          )
          .timeout(const Duration(seconds: 30));
      if (r.statusCode == 401 || r.statusCode == 403) {
        throw AdmobException(
          r.statusCode == 403
              ? 'Google no deja leer AdMob con esta cuenta (${_errMsg(r.body)}).'
              : 'La sesión de Google ha caducado. Vuelve a conectar.',
          needsLogin: r.statusCode == 401,
        );
      }
      if (r.statusCode != 200) {
        throw AdmobException('AdMob respondió ${r.statusCode}: ${_errMsg(r.body)}');
      }
      return _parse(r.body);
    } on AccessDeniedException {
      throw const AdmobException(
        'Google ha retirado el acceso. Vuelve a conectar.',
        needsLogin: true,
      );
    } on ServerRequestFailedException catch (e) {
      // Falla al renovar el acceso (sesión caducada o permiso retirado).
      throw AdmobException(
        'La sesión de Google ha caducado. Vuelve a conectar. ($e)',
        needsLogin: true,
      );
    } finally {
      c.close();
    }
  }

  static String _errMsg(String body) {
    try {
      var j = jsonDecode(body);
      if (j is List && j.isNotEmpty) j = j.first; // AdMob responde con una lista
      final e = (j as Map)['error'] as Map;
      final parts = <String>['${e['message']}'];
      for (final d in (e['details'] as List? ?? const [])) {
        for (final v in ((d as Map)['fieldViolations'] as List? ?? const [])) {
          parts.add('${(v as Map)['field']}: ${v['description']}');
        }
      }
      return parts.join(' · ');
    } catch (_) {
      return body.length > 300 ? body.substring(0, 300) : body;
    }
  }

  /// La respuesta es una lista: cabecera, filas y pie.
  static List<AdDay> _parse(String body) {
    final out = <AdDay>[];
    for (final item in jsonDecode(body) as List) {
      final row = (item as Map)['row'] as Map?;
      if (row == null) continue;
      final dv = (row['dimensionValues'] as Map)['DATE'] as Map;
      final s = '${dv['value']}'; // AAAAMMDD
      final d = AdDay(
        DateTime(
          int.parse(s.substring(0, 4)),
          int.parse(s.substring(4, 6)),
          int.parse(s.substring(6, 8)),
        ),
      );
      final m = (row['metricValues'] as Map).cast<String, dynamic>();
      int i(String k) => int.tryParse('${(m[k] as Map?)?['integerValue']}') ?? 0;
      d.earnings =
          (int.tryParse('${(m['ESTIMATED_EARNINGS'] as Map?)?['microsValue']}') ??
              0) /
          1e6;
      d.impressions = i('IMPRESSIONS');
      d.clicks = i('CLICKS');
      d.requests = i('AD_REQUESTS');
      d.matched = i('MATCHED_REQUESTS');
      out.add(d);
    }
    out.sort((a, b) => a.day.compareTo(b.day));
    return out;
  }
}
