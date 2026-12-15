import 'package:flutter/material.dart';

import '../../data/demo.dart' show RouteKind;
import '../../data/gpx.dart';
import '../../data/feed_service.dart'
    show contentChanged, monthsShort, weekdaysShort;
import '../../data/ride_recorder.dart' show dayColor;
import '../../data/rides_service.dart';
import '../../data/routes_service.dart';
import '../../data/users_service.dart' show thousands;
import '../../theme/app_theme.dart';
import '../../widgets/route_preview_map.dart';
import '../../widgets/tab_shown.dart';
import '../../widgets/ui.dart';
import 'recorded_ride_screen.dart';
import 'route_detail_screen.dart';

/// Small colored label with the kind of route (VIAJE, GRABADA…).
class KindTag extends StatelessWidget {
  const KindTag(this.text, {super.key, required this.bg, required this.fg});

  factory KindTag.of(RouteKind kind, {int days = 0}) => switch (kind) {
    RouteKind.trip => KindTag(
      'VIAJE · $days DÍAS',
      bg: const Color(0xFF1E2633),
      fg: RColors.blue,
    ),
    RouteKind.recorded => const KindTag(
      'GRABADA',
      bg: RColors.accentSoft,
      fg: RColors.accentLight,
    ),
    RouteKind.generated => const KindTag(
      'GENERADA',
      bg: Color(0xFF1E2633),
      fg: Color(0xFF9CC2FF),
    ),
    RouteKind.saved => const KindTag(
      'GUARDADA',
      bg: Color(0xFF22262D),
      fg: AppColors.textPrimary,
    ),
  };

  final String text;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: bodyStyle(
          context,
          10.5,
          color: fg,
          weight: FontWeight.w700,
        ).copyWith(letterSpacing: .6),
      ),
    );
  }
}

/// 3b · Mis rutas: lo que tengo guardado en la base de datos (recorridos
/// grabados, viajes de varios días y rutas guardadas desde el generador).
class MyRoutesView extends StatefulWidget {
  const MyRoutesView({super.key});

  @override
  State<MyRoutesView> createState() => _MyRoutesViewState();
}

/// Una fila de la lista: un recorrido suelto, un viaje o una ruta guardada.
class _Item {
  _Item.ride(SavedRideInfo this.ride)
    : trip = null,
      route = null,
      published = ride.routeId != null;
  _Item.trip(SavedTrip this.trip, {required this.published})
    : ride = null,
      route = null;
  _Item.route(PublicRoute this.route)
    : ride = null,
      trip = null,
      published = false;

  final SavedRideInfo? ride;
  final SavedTrip? trip;
  final PublicRoute? route;

  /// Publicada como ruta (un viaje, si alguna de sus etapas lo está).
  final bool published;

  DateTime get date =>
      ride?.startedAt ??
      route?.createdAt ??
      trip!.stages.firstOrNull?.startedAt ??
      trip!.createdAt;
}

class _MyRoutesViewState extends State<MyRoutesView>
    with ReloadOnShow<MyRoutesView> {
  int _filter = 0;
  static const _filters = [
    'Todas',
    'Grabadas',
    'Viajes',
    'Publicadas',
    'Generadas',
    'Importadas',
  ];

  List<SavedRideInfo>? _rides;
  List<SavedTrip>? _trips;

  /// Rutas guardadas desde el generador o importadas de un GPX. Las
  /// publicadas desde un recorrido ya salen como ese recorrido, así que no se
  /// repiten.
  List<PublicRoute> _routes = const [];
  String? _error;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    contentChanged.addListener(_changed);
    _load();
  }

  @override
  void dispose() {
    contentChanged.removeListener(_changed);
    super.dispose();
  }

  /// Al volver a «Mis rutas» se piden otra vez (sin vaciar la lista).
  @override
  void onShown() => _load();

  void _changed() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    final token = ++_token;
    setState(() => _error = null);
    try {
      final r = await Future.wait([
        MyRidesApi.rides(),
        MyRidesApi.trips(),
        RoutesApi.mine(),
      ]);
      if (!mounted || token != _token) return;
      setState(() {
        _rides = r[0] as List<SavedRideInfo>;
        _trips = r[1] as List<SavedTrip>;
        _routes = [
          for (final x in r[2] as List<PublicRoute>)
            if (x.source == 'generated' || x.source == 'manual') x,
        ];
      });
    } catch (e) {
      if (mounted && token == _token) {
        setState(
          () => _error = errorText(e, 'No se han podido cargar tus rutas.'),
        );
      }
    }
  }

  List<_Item> get _items {
    final rides = _rides ?? const [];
    final trips = (_trips ?? const []).where((t) => t.stages.isNotEmpty);
    // Viajes publicados: alguna de sus etapas tiene ruta.
    final publishedTrips = {
      for (final r in rides)
        if (r.tripId != null && r.routeId != null) r.tripId!,
    };
    final items = <_Item>[
      if (_filter <= 1 || _filter == 3)
        for (final r in rides)
          if (r.tripId == null && (_filter != 3 || r.routeId != null))
            _Item.ride(r),
      if (_filter == 0 || _filter == 2 || _filter == 3)
        for (final t in trips)
          if (_filter != 3 || publishedTrips.contains(t.id))
            _Item.trip(t, published: publishedTrips.contains(t.id)),
      for (final r in _routes)
        if (_filter == 0 ||
            (_filter == 4 && r.source == 'generated') ||
            (_filter == 5 && r.source == 'manual'))
          _Item.route(r),
    ];
    items.sort((a, b) => b.date.compareTo(a.date));
    return items;
  }

  bool _importing = false;

  /// Elige un .gpx del móvil, pregunta el nombre y lo guarda como ruta mía.
  Future<void> _importGpx() async {
    if (_importing) return;
    final GpxTrack? track;
    try {
      track = await pickAndReadGpx();
    } catch (e) {
      if (mounted) showSnack(context, gpxErrorText(e));
      return;
    }
    if (track == null || !mounted) return;
    final name = TextEditingController(text: track.name ?? 'Ruta importada');
    var visibility = 'private';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          backgroundColor: RColors.sheet,
          title: Text(
            'Importar ruta',
            style: bodyStyle(ctx, 18, weight: FontWeight.w600),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_km(track!.distanceKm)} km · ${track.pointCount} puntos',
                style: bodyStyle(ctx, 13, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: name,
                maxLength: 100,
                decoration: rInput(ctx, 'Nombre de la ruta'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: visibility == 'public',
                onChanged: (v) =>
                    set(() => visibility = v ? 'public' : 'private'),
                activeTrackColor: AppColors.accent,
                title: Text('Pública', style: bodyStyle(ctx, 15)),
                subtitle: Text(
                  visibility == 'public'
                      ? 'Sale en Descubrir para todos'
                      : 'Solo la ves tú',
                  style: bodyStyle(ctx, 13, color: AppColors.textSecondary),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Importar'),
            ),
          ],
        ),
      ),
    );
    final title = name.text.trim();
    name.dispose();
    if (ok != true || !mounted) return;
    setState(() => _importing = true);
    try {
      await RoutesApi.saveImported(
        track,
        title: title.isEmpty ? 'Ruta importada' : title,
        visibility: visibility,
      );
      if (!mounted) return;
      setState(() => _filter = 5);
      showSnack(context, 'Ruta importada');
    } catch (e) {
      if (mounted) showSnack(context, gpxErrorText(e));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _open(_Item item) async {
    if (item.route != null) {
      final changed = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => RouteDetailScreen(route: item.route!),
        ),
      );
      if (changed == true && mounted) _load();
      return;
    }
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => item.trip != null
            ? RecordedRideScreen.trip(item.trip!)
            : RecordedRideScreen.ride(item.ride!),
      ),
    );
    if (changed == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_rides == null || _trips == null) {
      return _error == null
          ? const StatusView.loading()
          : StatusView.error(message: _error!, onAction: _load);
    }
    final items = _items;
    final year = DateTime.now().year;
    final kmYear = _rides!
        .where((r) => r.startedAt.year == year)
        .fold<double>(0, (a, r) => a + r.distanceKm);
    // Cada ruta cuenta una vez (un viaje publicado entero marca todas sus
    // etapas con la misma ruta).
    final published = {
      for (final r in _rides!)
        if (r.routeId != null) r.routeId!,
    }.length;
    return RefreshIndicator(
      onRefresh: _load,
      child: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 16);
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(side, 4, side, 24),
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < _filters.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: RChip(
                          label: _filters[i],
                          selected: _filter == i,
                          onTap: () => setState(() => _filter = i),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              RCard(
                padding: const EdgeInsets.symmetric(
                  vertical: 14,
                  horizontal: 8,
                ),
                child: Row(
                  children: [
                    _summary(
                      context,
                      thousands(kmYear.round()),
                      'km este año',
                      accent: true,
                    ),
                    _summary(
                      context,
                      '${_rides!.length}',
                      _rides!.length == 1 ? 'recorrido' : 'recorridos',
                    ),
                    _summary(
                      context,
                      '$published',
                      published == 1 ? 'publicada' : 'publicadas',
                    ),
                  ],
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _importing ? null : _importGpx,
                  icon: _importing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upload_file_outlined, size: 18),
                  label: const Text('Importar GPX'),
                ),
              ),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: StatusView(
                    icon: Icons.route_outlined,
                    title: _empty
                        ? 'Aún no tienes rutas'
                        : 'Nada en este filtro',
                    text: _empty
                        ? 'Graba una ruta con el botón naranja o guarda una del generador: aparecerá aquí.'
                        : _filter == 4
                        ? 'Genera una ruta y pulsa «Guardar ruta».'
                        : _filter == 5
                        ? 'Pulsa «Importar GPX» y elige un fichero .gpx.'
                        : null,
                  ),
                ),
              for (final it in items) ...[
                _RouteTile(item: it, onTap: () => _open(it)),
                const SizedBox(height: 10),
              ],
            ],
          );
        },
      ),
    );
  }

  bool get _empty => _rides!.isEmpty && _trips!.isEmpty && _routes.isEmpty;

  Widget _summary(
    BuildContext context,
    String v,
    String l, {
    bool accent = false,
  }) => Expanded(
    child: Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            v,
            style: titleStyle(
              context,
              22,
            ).copyWith(color: accent ? AppColors.accent : null),
          ),
        ),
        Text(l, style: bodyStyle(context, 12, color: AppColors.textSecondary)),
      ],
    ),
  );
}

String _km(double km) {
  final t = km.toStringAsFixed(1).replaceAll('.', ',');
  return t.endsWith(',0') ? t.substring(0, t.length - 2) : t;
}

String durationText(int min) => min < 60
    ? '$min min'
    : '${min ~/ 60} h ${(min % 60).toString().padLeft(2, '0')}';

String _date(DateTime d) =>
    '${weekdaysShort[d.weekday - 1]} ${d.day} ${monthsShort[d.month - 1]}';

class _RouteTile extends StatelessWidget {
  const _RouteTile({required this.item, required this.onTap});

  final _Item item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (item.route != null) return _routeTile(context, item.route!);
    final ride = item.ride;
    final trip = item.trip;
    final km = ride?.distanceKm ?? trip!.distanceKm;
    final min = ride?.durationMin ?? trip!.durationMin;
    final stops =
        ride?.stops.length ?? trip!.stages.fold<int>(0, (a, s) => a + s.stops);
    final title = trip?.title ?? 'Ruta del ${_date(ride!.startedAt)}';
    final meta = [
      if (trip != null && trip.open) 'Viaje sin terminar',
      if (item.published) 'Publicada',
      if (ride?.bikeName != null) ride!.bikeName!,
      if (stops > 0) stops == 1 ? '1 parada' : '$stops paradas',
    ].join(' · ');
    return RCard(
      padding: const EdgeInsets.all(10),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: const Color(0xFF1A1D23),
              borderRadius: BorderRadius.circular(12),
            ),
            child: trip == null
                ? (ride!.trackUrl == null
                      ? const Icon(
                          Icons.route,
                          color: AppColors.accent,
                          size: 30,
                        )
                      : RoutePreviewMap(
                          trackUrl: ride.trackUrl,
                          trackId: ride.id,
                        ))
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var d = 1; d <= trip.days.clamp(1, 4); d++)
                        Container(
                          width: 7,
                          height: 30,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          decoration: BoxDecoration(
                            color: dayColor(d),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                    ],
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    KindTag.of(
                      trip != null ? RouteKind.trip : RouteKind.recorded,
                      days: trip?.days ?? 0,
                    ),
                    Text(
                      _date(item.date),
                      style: bodyStyle(context, 12, color: AppColors.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle(context, 16),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_km(km)} km · ${durationText(min)}',
                  style: bodyStyle(
                    context,
                    13,
                    color: AppColors.accent,
                    weight: FontWeight.w600,
                  ),
                ),
                if (meta.isNotEmpty)
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: bodyStyle(
                      context,
                      12,
                      color: AppColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.textMuted),
        ],
      ),
    );
  }

  Widget _routeTile(BuildContext context, PublicRoute r) {
    final meta = [
      switch (r.visibility) {
        'public' => 'Pública',
        'followers' => 'Solo seguidores',
        _ => 'Privada',
      },
      if (r.waypoints.isNotEmpty)
        r.waypoints.length == 1 ? '1 parada' : '${r.waypoints.length} paradas',
    ].join(' · ');
    return RCard(
      padding: const EdgeInsets.all(10),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: const Color(0xFF1A1D23),
              borderRadius: BorderRadius.circular(12),
            ),
            child: RoutePreviewMap(
              trackUrl: r.trackUrl,
              trackId: r.id,
              fallback: r.straightLine,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (r.source == 'manual')
                      const KindTag(
                        'IMPORTADA',
                        bg: Color(0xFF22262D),
                        fg: AppColors.textPrimary,
                      )
                    else
                      KindTag.of(RouteKind.generated),
                    Text(
                      _date(r.createdAt),
                      style: bodyStyle(context, 12, color: AppColors.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  r.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle(context, 16),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (r.distanceKm != null) '${_km(r.distanceKm!)} km',
                    if (r.durationMin != null) durationText(r.durationMin!),
                  ].join(' · '),
                  style: bodyStyle(
                    context,
                    13,
                    color: AppColors.accent,
                    weight: FontWeight.w600,
                  ),
                ),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: bodyStyle(context, 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.textMuted),
        ],
      ),
    );
  }
}
