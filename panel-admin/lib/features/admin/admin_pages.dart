import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../core/log.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'admin_api.dart';

// ---------------------------------------------------------------------------
// Piezas comunes
// ---------------------------------------------------------------------------

/// Pide el motivo y suspende al usuario (15 días la 1.ª vez, 30 la 2.ª).
Future<bool> confirmBan(
  BuildContext context,
  AdminApi api, {
  required String userId,
  required String name,
  required int banCount,
  String? reportId,
  String? suggestedReason,
}) async {
  if (banCount >= 2) {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Ya tiene 2 suspensiones'),
        content: const Text(
          'La siguiente sanción borra la cuenta para siempre. Por seguridad, '
          'eso solo se puede hacer desde el panel de moderación de la app.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Vale'),
          ),
        ],
      ),
    );
    return false;
  }
  final reason = TextEditingController(text: suggestedReason ?? '');
  final days = banCount == 0 ? 15 : 30;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Suspender a $name'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Será su ${banCount + 1}.ª suspensión: no podrá usar la app durante '
              '$days días.${banCount == 1 ? ' Si vuelve a pasar, la siguiente borra la cuenta.' : ''}',
              style: muted,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: reason,
              autofocus: true,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Motivo (lo verá el usuario)',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: PColors.red),
          onPressed: () => Navigator.pop(c, true),
          child: Text('Suspender $days días'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  if (reason.text.trim().isEmpty) {
    snack(context, 'Escribe el motivo de la suspensión.');
    return false;
  }
  return run(
    context,
    'Suspender a $name',
    () => api.ban(userId, reason.text.trim(), reportId: reportId),
  );
}

/// Ejecuta una acción, la apunta en el registro y avisa del resultado.
Future<bool> run(
  BuildContext context,
  String what,
  Future<Object?> Function() action,
) async {
  try {
    await action();
    OpLog.ok(what);
    if (context.mounted) snack(context, '$what: hecho');
    return true;
  } catch (e) {
    OpLog.error(what, e);
    if (context.mounted) snack(context, '$e');
    return false;
  }
}

void snack(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

class Tag extends StatelessWidget {
  const Tag(this.text, this.color, {super.key});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .15),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
    ),
  );
}

/// Lista paginada genérica con cabecera, filtros y «Cargar más».
class _PagedState<T> {
  final List<T> items = [];
  int total = 0;
  bool loading = false;
  Object? error;
  int request = 0;
}

mixin _Paging<W extends StatefulWidget, T> on State<W> {
  final p = _PagedState<T>();

  Future<Paged<T>> fetch(int offset);

  Future<void> reload() async {
    p.items.clear();
    p.total = 0;
    await more();
  }

  Future<void> more() async {
    final req = ++p.request;
    setState(() {
      p.loading = true;
      p.error = null;
    });
    try {
      final r = await fetch(p.items.length);
      if (req != p.request || !mounted) return;
      setState(() {
        p.items.addAll(r.items);
        p.total = r.total;
      });
    } catch (e) {
      if (req == p.request && mounted) setState(() => p.error = e);
    } finally {
      if (req == p.request && mounted) setState(() => p.loading = false);
    }
  }

  List<Widget> listFooter(String empty) => [
    if (p.error != null)
      Notice(message: '${p.error}', action: 'Reintentar', onAction: more),
    if (p.items.isEmpty && !p.loading && p.error == null)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 56),
        child: Center(child: Text(empty, style: muted)),
      ),
    if (p.loading && p.items.isEmpty)
      const Padding(
        padding: EdgeInsets.all(48),
        child: Center(child: CircularProgressIndicator()),
      ),
    if (p.items.length < p.total) ...[
      const SizedBox(height: 16),
      Center(
        child: OutlinedButton(
          onPressed: p.loading ? null : more,
          child: Text(
            p.loading
                ? 'Cargando…'
                : 'Cargar más (${fmtInt(p.total - p.items.length)} restantes)',
          ),
        ),
      ),
    ],
  ];
}

// ---------------------------------------------------------------------------
// Rutas, publicaciones y quedadas
// ---------------------------------------------------------------------------

class ContentPage extends StatefulWidget {
  const ContentPage({super.key, required this.api, required this.kind});
  final AdminApi api;
  final ContentKind kind;
  @override
  State<ContentPage> createState() => _ContentPageState();
}

class _ContentPageState extends State<ContentPage>
    with _Paging<ContentPage, ContentItem> {
  final _search = TextEditingController();
  Timer? _debounce;
  bool? _hidden; // null = todos

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void didUpdateWidget(ContentPage old) {
    super.didUpdateWidget(old);
    if (old.kind != widget.kind) {
      _search.clear();
      _hidden = null;
      reload();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Future<Paged<ContentItem>> fetch(int offset) => widget.api.content(
    widget.kind,
    query: _search.text.trim(),
    hidden: _hidden,
    offset: offset,
  );

  @override
  Widget build(BuildContext context) {
    final k = widget.kind;
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        PageHeader(
          title: k.title,
          subtitle: p.loading && p.items.isEmpty
              ? 'Cargando…'
              : '${fmtInt(p.total)} en total · las más nuevas primero',
          actions: [
            OutlinedButton.icon(
              onPressed: p.loading ? null : reload,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Actualizar'),
            ),
          ],
        ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 340,
              child: TextField(
                controller: _search,
                onChanged: (_) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 350), reload);
                },
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Buscar por texto o autor',
                  isDense: true,
                ),
              ),
            ),
            Segmented<bool?>(
              value: _hidden,
              options: const {
                null: 'Todas',
                false: 'Visibles',
                true: 'Ocultas',
              },
              onChanged: (v) {
                setState(() => _hidden = v);
                reload();
              },
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (p.items.isNotEmpty)
          PCard(
            padding: 0,
            child: Column(
              children: [
                for (final (i, it) in p.items.indexed) ...[
                  if (i > 0) const Divider(height: 1, color: PColors.border),
                  _ContentRow(item: it, onTap: () => _open(it)),
                ],
              ],
            ),
          ),
        ...listFooter('No hay ${k.title.toLowerCase()} con estos filtros.'),
      ],
    );
  }

  Future<void> _open(ContentItem it) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (c) => _ContentDetail(api: widget.api, item: it),
    );
    if (changed == true) reload();
  }
}

class _ContentRow extends StatelessWidget {
  const _ContentRow({required this.item, required this.onTap});
  final ContentItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) =>
      Semantics(button: true, onTap: onTap, child: _row());

  Widget _row() {
    final it = item;
    return InkWell(
      onTap: onTap,
      hoverColor: PColors.cardHover,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            if (it.kind == ContentKind.posts) ...[
              _Thumb(url: it.photoUrl, size: 52),
              const SizedBox(width: 14),
            ],
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          it.title.replaceAll('\n', ' '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: it.hidden ? PColors.textMuted : PColors.text,
                            decoration: it.hidden
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                      ),
                      if (it.hidden) ...[
                        const SizedBox(width: 8),
                        const Tag('Oculta', PColors.textMuted),
                      ],
                      if (it.openReports > 0) ...[
                        const SizedBox(width: 8),
                        Tag(
                          '${it.openReports} denuncia${it.openReports == 1 ? '' : 's'}',
                          PColors.red,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    it.summary,
                    style: const TextStyle(
                      fontSize: 12,
                      color: PColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 3,
              child: Text(
                it.authorUsername == null
                    ? it.authorName
                    : '${it.authorName} · @${it.authorUsername}',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: PColors.textSecondary),
              ),
            ),
            SizedBox(
              width: 150,
              child: Text(
                it.createdAt == null ? '—' : fmtDateTime(it.createdAt!),
                textAlign: TextAlign.right,
                style: const TextStyle(
                  color: PColors.textSecondary,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContentDetail extends StatefulWidget {
  const _ContentDetail({required this.api, required this.item});
  final AdminApi api;
  final ContentItem item;
  @override
  State<_ContentDetail> createState() => _ContentDetailState();
}

/// Nombre en castellano de cada columna (las que no estén se muestran tal cual).
const _labels = {
  'title': 'Título',
  'body': 'Texto',
  'description': 'Descripción',
  'visibility': 'Visible para',
  'source': 'Origen',
  'origin_name': 'Salida',
  'origin': 'Coordenadas de salida',
  'destination_name': 'Llegada',
  'destination': 'Coordenadas de llegada',
  'waypoints_json': 'Paradas',
  'distance_m': 'Distancia',
  'duration_s': 'Duración',
  'track_key': 'Archivo del trazado',
  'rating_count': 'Valoraciones',
  'rating_sum': 'Suma de valoraciones',
  'place_name': 'Lugar',
  'place': 'Coordenadas del lugar',
  'like_count': 'Me gusta',
  'comment_count': 'Comentarios',
  'starts_at': 'Fecha y hora',
  'meeting_point_name': 'Punto de encuentro',
  'meeting_point': 'Coordenadas del punto',
  'meeting_point_city': 'Localidad',
  'meeting_point_province': 'Provincia',
  'max_attendees': 'Plazas',
  'status': 'Estado',
  'going_count': 'Van',
  'started_at': 'Empezó',
  'ended_at': 'Terminó',
  'is_hidden': 'Oculta',
  'created_at': 'Creada',
  'updated_at': 'Actualizada',
  'motorcycle': 'Moto',
  'route_title': 'Ruta',
  'club': 'Club',
  'tags': 'Etiquetas',
  'used_in_posts': 'Usada en publicaciones',
  'used_in_meetups': 'Usada en quedadas',
  'id': 'ID',
};

/// Columnas que no aportan (o que ya salen de otra forma).
const _skip = {
  'user_id', 'organizer_id', 'motorcycle_id', 'route_id', 'club_id',
  'author_username', 'author_name', 'origin_lat', 'origin_lng',
  'destination_lat', 'destination_lng', 'place_lat', 'place_lng',
  'meeting_point_lat', 'meeting_point_lng',
};

String? _fmtValue(String key, Object? v) {
  if (v == null || (v is String && v.trim().isEmpty)) return null;
  if (key.endsWith('_at') && v is num) return fmtDateTime(ts(v)!);
  return switch (key) {
    'distance_m' => '${fmtDec((v as num) / 1000, 1)} km',
    'duration_s' => () {
      final m = ((v as num) / 60).round();
      return m >= 60 ? '${m ~/ 60} h ${m % 60} min' : '$m min';
    }(),
    'visibility' => visibilityLabel(v),
    'source' => switch (v) {
      'recorded' => 'Grabada con el GPS',
      'generated' => 'Generada por la app',
      _ => 'Creada a mano',
    },
    'status' => v == 'cancelled' ? 'Cancelada' : 'Programada',
    'is_hidden' => v == 1 ? 'Sí' : 'No',
    'tags' => '$v'
        .replaceAll('mountain_pass', 'puertos de montaña')
        .replaceAll('curves', 'curvas')
        .replaceAll('offroad', 'tierra'),
    'waypoints_json' => () {
      final s = '$v';
      if (s == '[]') return null;
      final names = RegExp(r'"name"\s*:\s*"([^"]*)"').allMatches(s).map((m) => m.group(1)).toList();
      return names.isEmpty ? s : names.join(' → ');
    }(),
    _ => '$v',
  };
}

class _ContentDetailState extends State<_ContentDetail> {
  late bool _hidden = widget.item.hidden;
  bool _busy = false;
  bool _changed = false;
  Map<String, dynamic>? _d;
  Object? _error;

  @override
  void initState() {
    super.initState();
    widget.api
        .contentDetail(widget.item.kind, widget.item.id)
        .then((d) => mounted ? setState(() => _d = d) : null)
        .catchError((Object e) => mounted ? setState(() => _error = e) : null);
  }

  List<(String, String)> _rows() {
    final it = widget.item;
    final d = _d;
    final j = d == null ? it.j : (d['item'] as Map).cast<String, dynamic>();
    String coords(String p) {
      final lat = j['${p}_lat'], lng = j['${p}_lng'];
      return lat == null ? '' : '${(lat as num).toStringAsFixed(5)}, ${(lng as num).toStringAsFixed(5)}';
    }

    final all = <String, Object?>{
      ...j,
      if (j.containsKey('origin_lat')) 'origin': coords('origin'),
      if (j.containsKey('destination_lat')) 'destination': coords('destination'),
      if (j.containsKey('place_lat')) 'place': coords('place'),
      if (j.containsKey('meeting_point_lat')) 'meeting_point': coords('meeting_point'),
      if (d != null)
        for (final k in ['motorcycle', 'route_title', 'club', 'tags', 'used_in_posts', 'used_in_meetups'])
          if (d.containsKey(k)) k: d[k],
    };
    final rows = <(String, String)>[
      ('Autor', it.authorUsername == null ? it.authorName : '${it.authorName} (@${it.authorUsername})'),
      if (it.kind == ContentKind.routes && asInt(j['rating_count']) > 0)
        ('Nota media', '${fmtDec(asInt(j['rating_sum']) / asInt(j['rating_count']), 1)} ★'),
      if (it.openReports > 0) ('Denuncias pendientes', '${it.openReports}'),
    ];
    // Primero las columnas con nombre conocido, en ese orden; luego el resto
    final keys = [
      for (final k in _labels.keys) if (all.containsKey(k)) k,
      for (final k in all.keys) if (!_labels.containsKey(k)) k,
    ];
    for (final k in keys) {
      if (_skip.contains(k)) continue;
      final v = _fmtValue(k, all[k]);
      if (v != null && v.isNotEmpty) rows.add((_labels[k] ?? k, v));
    }
    return rows;
  }

  Future<void> _delete() async {
    final it = widget.item;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('¿Eliminar esta ${it.kind.one}?'),
        content: Text(
          '«${it.title.replaceAll('\n', ' ')}» de ${it.authorName} se borrará para siempre, '
          '${switch (it.kind) {
            ContentKind.posts => 'con sus fotos, comentarios y me gusta',
            ContentKind.routes => 'con su trazado y valoraciones. Las publicaciones y quedadas que la usan se quedarán sin ruta',
            ContentKind.meetups => 'con sus asistentes y comentarios',
          }}. No se puede deshacer. Si solo quieres que no se vea, usa «Ocultar».',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PColors.red),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Eliminar para siempre'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final done = await run(context, 'Eliminar ${it.kind.one}', () => widget.api.deleteContent(it.kind, it.id));
    if (!mounted) return;
    if (done) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
    }
  }

  Widget _list(String title, List items, String Function(Map<String, dynamic>) line) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 14),
      Text('$title (${items.length}${items.length >= 20 && title.contains('omentario') ? '+' : ''})', style: const TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      for (final r in items)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: SelectableText('• ${line((r as Map).cast<String, dynamic>())}', style: const TextStyle(color: PColors.textSecondary, fontSize: 13)),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final d = _d;
    return AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text(it.title.replaceAll('\n', ' '), maxLines: 2, overflow: TextOverflow.ellipsis)),
          if (_hidden) const Tag('Oculta', PColors.textMuted),
        ],
      ),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_error != null) Notice(message: 'No se han podido cargar todos los datos: $_error'),
              if (d == null && _error == null) const LinearProgressIndicator(),
              for (final r in _rows())
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 190, child: Text(r.$1, style: muted)),
                      Expanded(child: SelectableText(r.$2)),
                    ],
                  ),
                ),
              if (d?['photos'] is List && (d!['photos'] as List).isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('Fotos (${(d['photos'] as List).length})', style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in (d['photos'] as List).cast<Map>())
                      Tooltip(
                        message: 'Abrir en grande',
                        child: InkWell(
                          onTap: p['url'] == null ? null : () => launchUrl(Uri.parse('${p['url']}')),
                          child: _Thumb(url: p['url'] as String?, size: 200),
                        ),
                      ),
                  ],
                ),
              ],
              if (d?['attendees'] is List && (d!['attendees'] as List).isNotEmpty)
                _list('Apuntados', d['attendees'] as List, (a) => '${a['display_name']} (@${a['username']}) · ${switch (a['response']) {
                  'going' => 'va',
                  'maybe' => 'quizá',
                  _ => 'no va',
                }}'),
              if (d?['comments'] is List && (d!['comments'] as List).isNotEmpty)
                _list('Últimos comentarios', d['comments'] as List, (c) => '@${c['username'] ?? '—'}: ${c['body']}${c['is_hidden'] == 1 ? ' (oculto)' : ''}'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _busy ? null : _delete,
          icon: const Icon(Icons.delete_outline, size: 18),
          label: const Text('Eliminar'),
          style: TextButton.styleFrom(foregroundColor: PColors.red),
        ),
        OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  final ok = await run(
                    context,
                    _hidden ? 'Mostrar ${it.kind.one}' : 'Ocultar ${it.kind.one}',
                    () => widget.api.setHidden(it.kind.api, it.id, !_hidden),
                  );
                  if (!mounted) return;
                  setState(() {
                    _busy = false;
                    if (ok) {
                      _hidden = !_hidden;
                      _changed = true;
                    }
                  });
                },
          icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
          label: Text(_hidden ? 'Volver a mostrar' : 'Ocultar'),
          style: OutlinedButton.styleFrom(foregroundColor: _hidden ? PColors.green : PColors.yellow),
        ),
        TextButton(onPressed: () => Navigator.pop(context, _changed), child: const Text('Cerrar')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Denuncias
// ---------------------------------------------------------------------------

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.api, required this.onChanged});
  final AdminApi api;

  /// Para refrescar el contador del menú.
  final VoidCallback onChanged;
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage>
    with _Paging<ReportsPage, Report> {
  String _status = 'open';

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  Future<Paged<Report>> fetch(int offset) =>
      widget.api.reports(_status, offset: offset);

  Future<void> _done() async {
    widget.onChanged();
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        PageHeader(
          title: 'Denuncias',
          subtitle: _status == 'open'
              ? '${fmtInt(p.total)} pendientes de revisar · las más nuevas primero'
              : '${fmtInt(p.total)} en total',
          actions: [
            OutlinedButton.icon(
              onPressed: p.loading ? null : reload,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Actualizar'),
            ),
          ],
        ),
        Segmented<String>(
          value: _status,
          options: const {
            'open': 'Pendientes',
            'removed': 'Contenido retirado',
            'dismissed': 'Descartadas',
          },
          onChanged: (v) {
            setState(() => _status = v);
            reload();
          },
        ),
        const SizedBox(height: 16),
        for (final r in p.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _ReportCard(report: r, api: widget.api, onDone: _done),
          ),
        ...listFooter(
          _status == 'open'
              ? 'No hay denuncias pendientes. ¡Todo en orden!'
              : 'No hay denuncias aquí.',
        ),
      ],
    );
  }
}

class _ReportCard extends StatefulWidget {
  const _ReportCard({
    required this.report,
    required this.api,
    required this.onDone,
  });
  final Report report;
  final AdminApi api;
  final Future<void> Function() onDone;
  @override
  State<_ReportCard> createState() => _ReportCardState();
}

class _ReportCardState extends State<_ReportCard> {
  bool _busy = false;

  Future<void> _act(Future<bool> Function() f) async {
    setState(() => _busy = true);
    final ok = await f();
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) await widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.report;
    final owner = r.owner;
    final open = r.status == 'open';
    final ownerName = owner == null
        ? null
        : '${owner['display_name']} (@${owner['username']})';
    final ownerBans = asInt(owner?['ban_count']);
    final suspendedUntil = ts(owner?['banned_until']);
    final suspended =
        suspendedUntil != null && suspendedUntil.isAfter(DateTime.now());
    return PCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Tag(r.reasonLabel, PColors.red),
              const SizedBox(width: 8),
              Tag(r.typeLabel, PColors.blue),
              if (r.onTarget > 1) ...[
                const SizedBox(width: 8),
                Tag('${r.onTarget} denuncias sobre esto', PColors.yellow),
              ],
              const Spacer(),
              Text(
                r.createdAt == null
                    ? ''
                    : '${fmtDateTime(r.createdAt!)} · ${ago(r.createdAt!)}',
                style: const TextStyle(fontSize: 12, color: PColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: PColors.bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: PColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!r.targetExists)
                  const Text(
                    'El contenido ya no existe (lo borró su autor).',
                    style: muted,
                  )
                else
                  SelectableText(
                    r.targetText ?? '',
                    style: const TextStyle(height: 1.4),
                  ),
                if (r.targetHidden) ...[
                  const SizedBox(height: 8),
                  const Tag('Ya está oculto', PColors.textMuted),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 24,
            runSpacing: 6,
            children: [
              _kv(
                'Autor',
                ownerName == null
                    ? '—'
                    : '$ownerName${ownerBans > 0 ? ' · $ownerBans suspensión${ownerBans == 1 ? '' : 'es'}' : ''}${suspended ? ' · suspendido' : ''}',
              ),
              _kv(
                'Denunciado por',
                r.reporterUsername == null
                    ? r.reporterName
                    : '${r.reporterName} (@${r.reporterUsername})',
              ),
              if (r.resolvedAt != null)
                _kv('Revisada', fmtDateTime(r.resolvedAt!)),
            ],
          ),
          if (r.details != null && r.details!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            _kv('Comentario', r.details!),
          ],
          if (open) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _act(
                          () => run(
                            context,
                            'Descartar denuncia',
                            () => widget.api.resolve(r.id, 'dismiss'),
                          ),
                        ),
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text('Descartar (está bien)'),
                ),
                if (r.targetType != 'user' && r.targetExists)
                  FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _act(
                            () => run(
                              context,
                              'Retirar contenido',
                              () => widget.api.resolve(r.id, 'remove'),
                            ),
                          ),
                    icon: const Icon(Icons.visibility_off_outlined, size: 18),
                    label: const Text('Retirar contenido'),
                    style: FilledButton.styleFrom(
                      backgroundColor: PColors.accent,
                    ),
                  ),
                if (owner != null && owner['is_admin'] != 1 && !suspended)
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _act(() async {
                            final ok = await confirmBan(
                              context,
                              widget.api,
                              userId: '${owner['id']}',
                              name: '${owner['display_name']}',
                              banCount: ownerBans,
                              reportId: r.id,
                              suggestedReason:
                                  '${r.reasonLabel}: ${r.typeLabel.toLowerCase()} denunciado',
                            );
                            if (ok && context.mounted) {
                              // Al suspender, la denuncia se cierra retirando el contenido
                              await run(
                                context,
                                'Cerrar denuncia',
                                () => widget.api.resolve(
                                  r.id,
                                  r.targetType == 'user' ? 'dismiss' : 'remove',
                                ),
                              );
                            }
                            return ok;
                          }),
                    icon: const Icon(Icons.block, size: 18),
                    label: Text(
                      'Suspender al autor (${ownerBans == 0 ? 15 : 30} días)',
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: PColors.red,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '$k: ',
          style: const TextStyle(color: PColors.textMuted),
        ),
        TextSpan(
          text: v,
          style: const TextStyle(color: PColors.textSecondary),
        ),
      ],
    ),
    style: const TextStyle(fontSize: 13),
  );
}

// ---------------------------------------------------------------------------
// Sugerencias
// ---------------------------------------------------------------------------

class SuggestionsPage extends StatefulWidget {
  const SuggestionsPage({
    super.key,
    required this.api,
    required this.onChanged,
  });
  final AdminApi api;
  final VoidCallback onChanged;
  @override
  State<SuggestionsPage> createState() => _SuggestionsPageState();
}

class _SuggestionsPageState extends State<SuggestionsPage>
    with _Paging<SuggestionsPage, Suggestion> {
  String _status = 'new';

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  Future<Paged<Suggestion>> fetch(int offset) =>
      widget.api.suggestions(_status, offset: offset);

  Future<void> _set(Suggestion s, String status, String what) async {
    final ok = await run(
      context,
      what,
      () => widget.api.setSuggestion(s.id, status),
    );
    if (ok) {
      widget.onChanged();
      await reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        PageHeader(
          title: 'Sugerencias',
          subtitle:
              'Lo que te envían los usuarios desde Ajustes → Enviar sugerencia',
          actions: [
            OutlinedButton.icon(
              onPressed: p.loading ? null : reload,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Actualizar'),
            ),
          ],
        ),
        Segmented<String>(
          value: _status,
          options: const {
            'new': 'Nuevas',
            'read': 'Leídas',
            'done': 'Hechas',
            'all': 'Todas',
          },
          onChanged: (v) {
            setState(() => _status = v);
            reload();
          },
        ),
        const SizedBox(height: 16),
        for (final s in p.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: PCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Tag(s.categoryLabel, switch (s.category) {
                        'bug' => PColors.red,
                        'other' => PColors.blue,
                        _ => PColors.yellow,
                      }),
                      if (s.status == 'new') ...[
                        const SizedBox(width: 8),
                        const Tag('Nueva', PColors.green),
                      ],
                      if (s.status == 'done') ...[
                        const SizedBox(width: 8),
                        const Tag('Hecha', PColors.purple),
                      ],
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          s.username == null
                              ? s.userName
                              : '${s.userName} · @${s.username}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: PColors.textSecondary),
                        ),
                      ),
                      Text(
                        s.createdAt == null
                            ? ''
                            : '${fmtDateTime(s.createdAt!)}${s.appVersion == null ? '' : ' · app ${s.appVersion}'}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: PColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    s.body,
                    style: const TextStyle(height: 1.45, fontSize: 15),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    children: [
                      if (s.status == 'new')
                        OutlinedButton.icon(
                          onPressed: () => _set(s, 'read', 'Marcar como leída'),
                          icon: const Icon(
                            Icons.mark_email_read_outlined,
                            size: 18,
                          ),
                          label: const Text('Marcar como leída'),
                        ),
                      if (s.status != 'done')
                        OutlinedButton.icon(
                          onPressed: () => _set(s, 'done', 'Marcar como hecha'),
                          icon: const Icon(Icons.task_alt, size: 18),
                          label: const Text('Hecha'),
                        ),
                      if (s.status != 'new')
                        TextButton(
                          onPressed: () => _set(s, 'new', 'Marcar como nueva'),
                          child: const Text('Volver a nueva'),
                        ),
                      TextButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: s.body));
                          snack(context, 'Texto copiado');
                        },
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('Copiar'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ...listFooter(
          _status == 'new'
              ? 'No hay sugerencias nuevas.'
              : 'No hay sugerencias aquí.',
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Eliminar un usuario
// ---------------------------------------------------------------------------

/// Pide escribir el @usuario y borra la cuenta con todo su contenido.
Future<bool> confirmDeleteUser(
  BuildContext context,
  AdminApi api, {
  required String userId,
  required String name,
  required String username,
}) async {
  final typed = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setD) => AlertDialog(
        title: Text('Eliminar la cuenta de $name'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Se borrarán para siempre su perfil, publicaciones, fotos, rutas, '
                'salidas grabadas, quedadas, mensajes y motos, y su cuenta de '
                'Google/correo en Firebase. No se puede deshacer.\n\n'
                'Podría volver a registrarse. Si lo que quieres es echarle, usa '
                '«Suspender».',
                style: muted,
              ),
              const SizedBox(height: 16),
              Text('Escribe @$username para confirmar:'),
              const SizedBox(height: 8),
              TextField(
                controller: typed,
                autofocus: true,
                onChanged: (_) => setD(() {}),
                decoration: InputDecoration(hintText: '@$username'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PColors.red),
            onPressed: typed.text.trim().replaceFirst('@', '') == username ? () => Navigator.pop(c, true) : null,
            child: const Text('Eliminar cuenta'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return false;
  var firebase = true;
  final done = await run(context, 'Eliminar la cuenta de $name', () async {
    firebase = await api.deleteUser(userId);
    return null;
  });
  if (done && !firebase && context.mounted) {
    snack(context, 'Cuenta borrada en MotoVerse, pero no se pudo borrar en Firebase. Bórrala a mano en la consola de Firebase → Authentication.');
  }
  return done;
}

// ---------------------------------------------------------------------------
// Ajustes: avisos por correo
// ---------------------------------------------------------------------------

class EmailSettingsCard extends StatefulWidget {
  const EmailSettingsCard({super.key, required this.api});
  final AdminApi api;
  @override
  State<EmailSettingsCard> createState() => _EmailSettingsCardState();
}

class _EmailSettingsCardState extends State<EmailSettingsCard> {
  final _to = TextEditingController();
  final _key = TextEditingController();
  EmailSettings? _s;
  Object? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _to.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await widget.api.emailSettings();
      if (!mounted) return;
      setState(() {
        _s = s;
        _error = null;
        _to.text = s.emailTo ?? '';
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final key = _key.text.trim();
    final ok = await run(
      context,
      'Guardar avisos por correo',
      () => widget.api.saveEmailSettings(emailTo: _to.text.trim(), resendKey: key.isEmpty ? null : key),
    );
    if (ok) _key.clear();
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return PCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.mail_outline, color: PColors.accent, size: 20),
              const SizedBox(width: 10),
              const Expanded(child: Text('Avisos por correo', style: h2)),
              TextButton.icon(
                onPressed: () => launchUrl(Uri.parse('https://resend.com/api-keys')),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Abrir Resend'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Cada sugerencia que envíe un usuario te llegará también por correo. '
            'Se envía con Resend (gratis hasta 3.000 al mes): crea una cuenta con '
            'tu correo, pulsa «Create API key» y pega aquí la clave (empieza por re_). '
            'Sin dominio propio, Resend solo deja enviar al correo con el que te registraste.',
            style: muted,
          ),
          const SizedBox(height: 16),
          if (_error != null)
            Notice(message: '$_error', action: 'Reintentar', onAction: _load)
          else if (s == null)
            const LinearProgressIndicator()
          else ...[
            TextField(
              controller: _to,
              decoration: const InputDecoration(labelText: 'Enviar a (tu correo)'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _key,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'Clave de Resend',
                hintText: s.hasKey ? '•••••••• (guardada; escribe para cambiarla)' : 're_…',
                suffixIcon: s.hasKey ? const Icon(Icons.lock, size: 18, color: PColors.green) : null,
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: s.suggestions,
              onChanged: _busy
                  ? null
                  : (v) async {
                      await run(context, v ? 'Activar correo de sugerencias' : 'Desactivar correo de sugerencias', () => widget.api.saveEmailSettings(suggestions: v));
                      _load();
                    },
              title: const Text('Avisarme de cada sugerencia nueva'),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy || !s.hasKey || (s.emailTo ?? '').isEmpty
                      ? null
                      : () async {
                          setState(() => _busy = true);
                          await run(context, 'Correo de prueba enviado', widget.api.testEmail);
                          if (mounted) setState(() => _busy = false);
                        },
                  icon: const Icon(Icons.send_outlined, size: 18),
                  label: const Text('Enviar prueba'),
                ),
                const SizedBox(width: 12),
                FilledButton(onPressed: _busy ? null : _save, child: const Text('Guardar')),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Miniatura de una foto; si no hay o falla, un hueco con un icono.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.url, required this.size});
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final empty = Container(
      width: size,
      height: size,
      color: PColors.cardHover,
      child: Icon(Icons.image_outlined, color: PColors.textMuted, size: size / 3),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: url == null
          ? empty
          : Image.network(
              url!,
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: (size * 2).round(),
              errorBuilder: (_, __, ___) => empty,
              loadingBuilder: (_, child, progress) => progress == null ? child : empty,
            ),
    );
  }
}
