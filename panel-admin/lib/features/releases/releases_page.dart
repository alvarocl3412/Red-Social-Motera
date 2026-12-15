import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../apps/app_registry.dart';
import '../../core/format.dart';
import '../../core/log.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'github_api.dart';

/// Pistas de Google Play.
const tracks = {
  'internal': 'Prueba interna',
  'alpha': 'Prueba cerrada',
  'production': 'Producción',
};

/// Datos de una versión nueva.
class ReleaseRequest {
  ReleaseRequest({
    required this.versionName,
    required this.versionCode,
    required this.description,
    required this.notes,
    required this.track,
  }) : id = List.generate(
         6,
         (_) => 'abcdefghjkmnpqrstuvwxyz23456789'[Random().nextInt(31)],
       ).join();

  final String versionName;
  final int versionCode;
  final String description;
  final String notes;
  final String track;
  final String id;
}

/// Fases que se ven en el panel. Las 1-6 las hace GitHub (pasos del flujo
/// «rodada-compilar.yml» que empiezan por su número); la 7, «rodada-publicar.yml».
const phaseTitles = [
  'Cambiar la versión del proyecto',
  'Actualizar los archivos de configuración',
  'Compilar la app (AAB)',
  'Comprobar la compilación',
  'Subir el AAB a Google Play',
  'Preparar la publicación con las notas',
  'Revisar y confirmar',
  'Publicar en Google Play',
];

class ReleasesPage extends StatefulWidget {
  const ReleasesPage({super.key, required this.app});
  final ManagedApp app;

  @override
  State<ReleasesPage> createState() => _ReleasesPageState();
}

class _ReleasesPageState extends State<ReleasesPage> {
  late final _gh = GithubApi(widget.app);
  (String, int)? _version;
  List<WorkflowRun> _builds = [];
  List<WorkflowRun> _publishes = [];
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final r = await Future.wait([
        _gh.currentVersion(),
        _gh.history(GithubApi.buildWorkflow),
        _gh.history(GithubApi.publishWorkflow),
      ]);
      if (!mounted) return;
      setState(() {
        _version = r[0] as (String, int)?;
        _builds = r[1] as List<WorkflowRun>;
        _publishes = r[2] as List<WorkflowRun>;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _newRelease() async {
    final req = await showDialog<ReleaseRequest>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ReleaseFormDialog(current: _version),
    );
    if (req == null || !mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ReleaseProgressDialog(app: widget.app, request: req),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final v = _version;
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        PageHeader(
          title: 'Versiones y actualizaciones',
          subtitle: 'Compila en GitHub y publica en Google Play',
          actions: [
            OutlinedButton.icon(
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Actualizar'),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              onPressed: _newRelease,
              icon: const Icon(Icons.system_update_alt, size: 18),
              label: const Text('Actualizar aplicación'),
            ),
          ],
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: Notice(message: '$_error'),
          ),
        CardGrid(
          children: [
            StatCard(
              label: 'Versión actual del proyecto',
              value: v == null ? '—' : v.$1,
              icon: Icons.tag,
              note: v == null ? 'pubspec.yaml en GitHub' : 'versionCode ${v.$2}',
            ),
            StatCard(
              label: 'Última compilación',
              value: _builds.isEmpty ? '—' : _runState(_builds.first),
              icon: Icons.build_circle_outlined,
              color: PColors.blue,
              note: _builds.isEmpty ? null : _builds.first.title.split(' · id:').first,
            ),
            StatCard(
              label: 'Última publicación',
              value: _publishes.isEmpty ? '—' : _runState(_publishes.first),
              icon: Icons.rocket_launch_outlined,
              color: PColors.green,
              note: _publishes.isEmpty
                  ? null
                  : _publishes.first.title.split(' · id:').first,
            ),
          ],
        ),
        const SizedBox(height: 24),
        PCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Historial', style: h2),
              const SizedBox(height: 12),
              if (_builds.isEmpty && _publishes.isEmpty)
                const Text('Aún no se ha lanzado ninguna versión desde el panel.', style: muted),
              for (final r in [..._builds, ..._publishes]
                ..sort((a, b) => b.createdAt.compareTo(a.createdAt)))
                _historyRow(r),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Tras publicar, Google revisa la versión (de unas horas a unos días) '
          'y la saca sola en cuanto la aprueba. El estado de la revisión se ve '
          'en Play Console y te llega por correo.',
          style: TextStyle(fontSize: 12, color: PColors.textMuted),
        ),
      ],
    );
  }

  String _runState(WorkflowRun r) => !r.done
      ? 'En curso'
      : r.ok
      ? 'Correcta'
      : 'Con error';

  Widget _historyRow(WorkflowRun r) {
    final publish = r.title.startsWith('Publicar');
    final color = !r.done
        ? PColors.blue
        : r.ok
        ? PColors.green
        : PColors.red;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: PColors.border)),
      ),
      child: Row(
        children: [
          Icon(
            publish ? Icons.rocket_launch_outlined : Icons.build_outlined,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.title.split(' · id:').first),
                Text(fmtDateTime(r.createdAt), style: muted),
              ],
            ),
          ),
          Text(_runState(r), style: TextStyle(color: color, fontSize: 12)),
          IconButton(
            tooltip: 'Ver en GitHub',
            onPressed: () => launchUrl(Uri.parse(r.htmlUrl)),
            icon: const Icon(Icons.open_in_new, size: 18),
          ),
        ],
      ),
    );
  }
}

/// Ventana con el formulario de la versión nueva.
class ReleaseFormDialog extends StatefulWidget {
  const ReleaseFormDialog({super.key, this.current});
  final (String, int)? current;

  @override
  State<ReleaseFormDialog> createState() => _ReleaseFormDialogState();
}

class _ReleaseFormDialogState extends State<ReleaseFormDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: _nextName());
  late final _code = TextEditingController(
    text: '${(widget.current?.$2 ?? 0) + 1}',
  );
  final _desc = TextEditingController();
  final _notes = TextEditingController();
  String _track = 'alpha';

  String _nextName() {
    final c = widget.current?.$1;
    if (c == null) return '1.0.0';
    final p = c.split('.').map(int.parse).toList();
    return '${p[0]}.${p[1]}.${p[2] + 1}';
  }

  @override
  void dispose() {
    for (final c in [_name, _code, _desc, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cur = widget.current;
    return AlertDialog(
      title: const Text('Actualizar aplicación'),
      content: SizedBox(
        width: 560,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (cur != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      'Ahora: ${cur.$1} (versionCode ${cur.$2})',
                      style: muted,
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _name,
                        decoration: const InputDecoration(
                          labelText: 'Número de versión',
                          helperText: 'Ejemplo: 1.2.0',
                        ),
                        validator: (v) =>
                            RegExp(r'^\d+\.\d+\.\d+$').hasMatch(v?.trim() ?? '')
                            ? null
                            : 'Formato 1.2.0',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _code,
                        decoration: const InputDecoration(
                          labelText: 'Código de versión (versionCode)',
                          helperText: 'Tiene que ser mayor que el anterior',
                        ),
                        validator: (v) {
                          final n = int.tryParse(v?.trim() ?? '');
                          if (n == null || n < 1) return 'Número entero';
                          if (cur != null && n <= cur.$2) {
                            return 'Mayor que ${cur.$2}';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _desc,
                  minLines: 3,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    labelText: 'Descripción de la actualización',
                    helperText:
                        'Para ti: novedades, mejoras y correcciones. Se guarda '
                        'en el historial de GitHub.',
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _notes,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Notas de la versión (Google Play)',
                    helperText: 'Lo que verán los usuarios en «Novedades».',
                  ),
                  validator: (v) => (v?.trim().isEmpty ?? true)
                      ? 'Escribe las novedades para Google Play'
                      : null,
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: _track,
                  decoration: const InputDecoration(
                    labelText: 'Dónde se publica',
                  ),
                  items: [
                    for (final e in tracks.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => setState(() => _track = v!),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(
              context,
              ReleaseRequest(
                versionName: _name.text.trim(),
                versionCode: int.parse(_code.text.trim()),
                description: _desc.text.trim(),
                notes: _notes.text.trim(),
                track: _track,
              ),
            );
          },
          child: const Text('Empezar'),
        ),
      ],
    );
  }
}

/// Ventana que sigue el proceso fase a fase.
class ReleaseProgressDialog extends StatefulWidget {
  const ReleaseProgressDialog({
    super.key,
    required this.app,
    required this.request,
  });
  final ManagedApp app;
  final ReleaseRequest request;

  @override
  State<ReleaseProgressDialog> createState() => _ReleaseProgressDialogState();
}

class _ReleaseProgressDialogState extends State<ReleaseProgressDialog> {
  late final _gh = GithubApi(widget.app);
  final _states = List.filled(phaseTitles.length, PhaseState.pending);
  String? _error;
  WorkflowRun? _run;
  bool _awaitingConfirm = false;
  bool _finished = false;
  Timer? _poll;

  ReleaseRequest get r => widget.request;

  @override
  void initState() {
    super.initState();
    _startBuild();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  String get _title =>
      '${widget.app.name} ${r.versionName} (${r.versionCode}) · '
      '${tracks[r.track]}';

  Future<void> _startBuild() async {
    try {
      setState(() => _states[0] = PhaseState.running);
      OpLog.info('Versión $_title: lanzando la compilación en GitHub');
      await _gh.dispatch(GithubApi.buildWorkflow, {
        'version_name': r.versionName,
        'version_code': '${r.versionCode}',
        'release_notes': r.notes,
        'description': r.description,
        'track': r.track,
        'request_id': r.id,
      });
      _follow(GithubApi.buildWorkflow, 0, 6, onSuccess: () {
        setState(() {
          _states[6] = PhaseState.running;
          _awaitingConfirm = true;
        });
        OpLog.ok('Versión $_title compilada y subida como borrador');
      });
    } catch (e) {
      _fail(0, e);
    }
  }

  Future<void> _publish() async {
    setState(() {
      _awaitingConfirm = false;
      _states[6] = PhaseState.done;
      _states[7] = PhaseState.running;
    });
    try {
      OpLog.info('Versión $_title: publicando');
      await _gh.dispatch(GithubApi.publishWorkflow, {
        'version_code': '${r.versionCode}',
        'version_name': r.versionName,
        'track': r.track,
        'request_id': '${r.id}p',
      });
      _follow(GithubApi.publishWorkflow, 7, 1, requestId: '${r.id}p', onSuccess: () {
        setState(() => _finished = true);
        OpLog.ok('Versión $_title enviada a Google Play');
      });
    } catch (e) {
      _fail(7, e);
    }
  }

  void _fail(int phase, Object e) {
    _poll?.cancel();
    OpLog.error('Versión $_title', e);
    if (!mounted) return;
    setState(() {
      _states[phase] = PhaseState.failed;
      _error = '$e';
    });
  }

  /// Sigue la ejecución: pone cada fase según el paso de GitHub con su número.
  void _follow(
    String workflow,
    int first,
    int count, {
    String? requestId,
    required VoidCallback onSuccess,
  }) {
    _poll?.cancel();
    final started = DateTime.now();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) async {
      try {
        _run ??= await _gh.findRun(workflow, requestId ?? r.id);
        final run = _run;
        if (run == null) {
          if (DateTime.now().difference(started).inMinutes >= 3) {
            _fail(first, 'GitHub no ha empezado la ejecución en 3 minutos.');
          }
          return;
        }
        final steps = await _gh.steps(run.id);
        final latest = await _gh.run(run.id);
        if (!mounted) return;
        setState(() {
          for (var i = 0; i < count; i++) {
            final n = first + i + 1;
            final s = steps.where((x) => x.name.startsWith('$n ·')).firstOrNull;
            if (s == null) continue;
            _states[first + i] = switch ((s.status, s.conclusion)) {
              ('completed', 'success') => PhaseState.done,
              ('completed', 'skipped') => PhaseState.skipped,
              ('completed', _) => PhaseState.failed,
              ('in_progress', _) => PhaseState.running,
              _ => PhaseState.pending,
            };
          }
        });
        if (latest.done) {
          _poll?.cancel();
          _run = null;
          if (latest.ok) {
            for (var i = first; i < first + count; i++) {
              if (_states[i] != PhaseState.skipped) _states[i] = PhaseState.done;
            }
            onSuccess();
          } else {
            final bad = _states.indexWhere((s) => s == PhaseState.failed);
            _fail(
              bad < 0 ? first : bad,
              'Ha fallado en GitHub. Mira el detalle en «Ver en GitHub».',
            );
            _run = latest;
          }
        }
      } catch (e) {
        _fail(first, e);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Actualizar a ${r.versionName}'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < phaseTitles.length; i++)
                PhaseRow(
                  index: i + 1,
                  title: phaseTitles[i],
                  state: _states[i],
                  detail: i == 2 && _states[i] == PhaseState.running
                      ? 'Suele tardar entre 8 y 15 minutos'
                      : null,
                ),
              if (_awaitingConfirm) ...[
                const SizedBox(height: 16),
                _review(),
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                Notice(message: _error!),
              ],
              if (_finished) ...[
                const SizedBox(height: 16),
                const Notice(
                  icon: Icons.check_circle_outline,
                  color: PColors.green,
                  message:
                      'Enviada a Google Play. Google la revisará y la publicará '
                      'sola cuando la apruebe.',
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (_run != null)
          TextButton.icon(
            onPressed: () => launchUrl(Uri.parse(_run!.htmlUrl)),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const Text('Ver en GitHub'),
          ),
        if (_awaitingConfirm)
          FilledButton.icon(
            onPressed: _confirm,
            icon: const Icon(Icons.rocket_launch_outlined, size: 18),
            label: const Text('Publicar'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            _finished || _error != null || _awaitingConfirm
                ? 'Cerrar'
                : 'Seguir en segundo plano',
          ),
        ),
      ],
    );
  }

  Widget _review() => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: PColors.bg,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: PColors.accent.withValues(alpha: .5)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Revisa antes de publicar', style: h2),
        const SizedBox(height: 12),
        _kv('App', '${widget.app.name} (${widget.app.androidPackage})'),
        _kv('Versión', '${r.versionName} · versionCode ${r.versionCode}'),
        _kv('Dónde', tracks[r.track]!),
        _kv('Notas para Google Play', r.notes),
        if (r.description.isNotEmpty) _kv('Descripción', r.description),
        const SizedBox(height: 8),
        const Text(
          'Ahora mismo está subida a Google Play como borrador. Al pulsar '
          '«Publicar» se envía a revisión. Si cierras sin publicar, el borrador '
          'se queda en Play Console.',
          style: muted,
        ),
      ],
    ),
  );

  Widget _kv(String k, String v) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 170, child: Text(k, style: muted)),
        Expanded(child: SelectableText(v)),
      ],
    ),
  );

  Future<void> _confirm() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Publicar esta versión?'),
        content: Text(
          'Se enviará ${r.versionName} a «${tracks[r.track]}» de Google Play. '
          'Google la revisará y, si la aprueba, saldrá sola a los usuarios.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sí, publicar'),
          ),
        ],
      ),
    );
    if (ok == true) _publish();
  }
}
