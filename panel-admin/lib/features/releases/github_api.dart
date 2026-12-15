import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../apps/app_registry.dart';
import '../../core/secrets.dart';

class GithubException implements Exception {
  const GithubException(this.message, {this.needsToken = false});
  final String message;
  final bool needsToken;
  @override
  String toString() => message;
}

/// Un paso de una ejecución de GitHub Actions.
class RunStep {
  const RunStep(this.name, this.status, this.conclusion);
  final String name;
  final String status; // queued, in_progress, completed
  final String? conclusion; // success, failure, skipped, cancelled
}

class WorkflowRun {
  const WorkflowRun({
    required this.id,
    required this.status,
    required this.conclusion,
    required this.htmlUrl,
    required this.title,
    required this.createdAt,
  });

  factory WorkflowRun.fromJson(Map<String, dynamic> j) => WorkflowRun(
    id: (j['id'] as num).toInt(),
    status: '${j['status']}',
    conclusion: j['conclusion'] as String?,
    htmlUrl: '${j['html_url']}',
    title: '${j['display_title'] ?? j['name'] ?? ''}',
    createdAt: DateTime.parse('${j['created_at']}').toLocal(),
  );

  final int id;
  final String status;
  final String? conclusion;
  final String htmlUrl;
  final String title;
  final DateTime createdAt;

  bool get done => status == 'completed';
  bool get ok => conclusion == 'success';
}

/// GitHub Actions: compila la app y la sube a Google Play en la nube, para
/// que cualquier PC con el panel pueda sacar una versión sin Flutter.
class GithubApi {
  GithubApi(this.app);
  final ManagedApp app;

  static const buildWorkflow = 'rodada-compilar.yml';
  static const publishWorkflow = 'rodada-publicar.yml';

  Future<Map<String, String>> _headers() async {
    final t = await Secrets.read(Secrets.githubToken);
    if (t == null) {
      throw const GithubException(
        'Falta el token de GitHub. Ponlo en Ajustes.',
        needsToken: true,
      );
    }
    return {
      'Authorization': 'Bearer $t',
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
    };
  }

  Uri _u(String path, [Map<String, String>? q]) =>
      Uri.https('api.github.com', '/repos/${app.githubRepo}$path', q);

  Future<http.Response> _send(
    Future<http.Response> Function(Map<String, String> h) f,
  ) async {
    final h = await _headers();
    final http.Response r;
    try {
      r = await f(h).timeout(const Duration(seconds: 30));
    } catch (e) {
      throw GithubException('No hay conexión con GitHub ($e).');
    }
    if (r.statusCode == 401) {
      throw const GithubException(
        'El token de GitHub no vale o ha caducado. Cámbialo en Ajustes.',
        needsToken: true,
      );
    }
    if (r.statusCode == 403 || r.statusCode == 404) {
      String msg = '';
      try {
        msg = '${(jsonDecode(r.body) as Map)['message']}';
      } catch (_) {}
      throw GithubException(
        'GitHub no deja hacerlo (${r.statusCode} $msg). Revisa que el token '
        'tenga permiso de «Actions» y «Contents» en ${app.githubRepo} y que '
        'los flujos estén en la rama principal.',
      );
    }
    return r;
  }

  /// Versión actual del proyecto (línea «version:» de pubspec.yaml).
  Future<(String, int)?> currentVersion() async {
    final r = await _send(
      (h) => http.get(
        _u('/contents/${app.appFolder}/pubspec.yaml'),
        headers: {...h, 'Accept': 'application/vnd.github.raw+json'},
      ),
    );
    if (r.statusCode != 200) return null;
    final m = RegExp(
      r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)',
      multiLine: true,
    ).firstMatch(r.body);
    if (m == null) return null;
    return (m.group(1)!, int.parse(m.group(2)!));
  }

  /// Lanza un flujo. [requestId] va en el título de la ejecución para
  /// encontrarla después.
  Future<void> dispatch(String workflow, Map<String, String> inputs) async {
    final r = await _send(
      (h) => http.post(
        _u('/actions/workflows/$workflow/dispatches'),
        headers: {...h, 'Content-Type': 'application/json'},
        body: jsonEncode({'ref': 'main', 'inputs': inputs}),
      ),
    );
    if (r.statusCode != 204) {
      throw GithubException('GitHub respondió ${r.statusCode}: ${r.body}');
    }
  }

  /// Busca la ejecución cuyo título contiene [requestId].
  Future<WorkflowRun?> findRun(String workflow, String requestId) async {
    final r = await _send(
      (h) => http.get(
        _u('/actions/workflows/$workflow/runs', {
          'event': 'workflow_dispatch',
          'per_page': '15',
        }),
        headers: h,
      ),
    );
    if (r.statusCode != 200) return null;
    for (final run in ((jsonDecode(r.body) as Map)['workflow_runs'] as List)) {
      final w = WorkflowRun.fromJson((run as Map).cast());
      if (w.title.contains(requestId)) return w;
    }
    return null;
  }

  Future<WorkflowRun> run(int id) async {
    final r = await _send((h) => http.get(_u('/actions/runs/$id'), headers: h));
    return WorkflowRun.fromJson((jsonDecode(r.body) as Map).cast());
  }

  Future<List<RunStep>> steps(int runId) async {
    final r = await _send(
      (h) => http.get(_u('/actions/runs/$runId/jobs'), headers: h),
    );
    if (r.statusCode != 200) return const [];
    final jobs = (jsonDecode(r.body) as Map)['jobs'] as List;
    return [
      for (final j in jobs)
        for (final s in ((j as Map)['steps'] as List? ?? const []))
          RunStep(
            '${(s as Map)['name']}',
            '${s['status']}',
            s['conclusion'] as String?,
          ),
    ];
  }

  /// Últimas versiones lanzadas (compilaciones y publicaciones).
  Future<List<WorkflowRun>> history(String workflow) async {
    final r = await _send(
      (h) => http.get(
        _u('/actions/workflows/$workflow/runs', {'per_page': '10'}),
        headers: h,
      ),
    );
    if (r.statusCode != 200) return const [];
    return [
      for (final run in ((jsonDecode(r.body) as Map)['workflow_runs'] as List))
        WorkflowRun.fromJson((run as Map).cast()),
    ];
  }
}
