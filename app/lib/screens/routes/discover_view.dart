import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../data/api_client.dart';
import '../../data/feed_service.dart' show contentChanged;
import '../../data/location_service.dart'
    show LocationProvider, quickLocation;
import '../../data/ride_recorder.dart';
import '../../data/routes_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/moto_rating.dart';
import '../../widgets/route_preview_map.dart';
import '../../widgets/tab_shown.dart';
import '../../widgets/ui.dart';
import 'my_routes_view.dart' show durationText;
import 'route_detail_screen.dart';

/// 3c · Descubrir: todas las rutas públicas de los moteros de MotoVerse.
class DiscoverView extends StatefulWidget {
  const DiscoverView({super.key});

  /// Los tests la sustituyen.
  static LocationProvider location = quickLocation;

  @override
  State<DiscoverView> createState() => _DiscoverViewState();
}

class _DiscoverViewState extends State<DiscoverView>
    with ReloadOnShow<DiscoverView> {
  static const _filters = [
    'Todas',
    'Cerca de ti',
    'Curvas',
    'Puertos',
    'Off-road',
    '+150 km',
  ];
  static const _sorts = {
    'recent': 'Más recientes',
    'rating': 'Mejor valoradas',
    'distance': 'Más cerca',
  };

  int _filter = 0;
  String _sort = 'recent';
  final _text = TextEditingController();
  Timer? _debounce;
  LatLng? _near;

  final _items = <PublicRoute>[];
  String? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    contentChanged.addListener(_changed);
    _load();
  }

  @override
  void onShown() => _load();

  void _changed() {
    if (mounted) _load();
  }

  @override
  void dispose() {
    contentChanged.removeListener(_changed);
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<RouteQuery> _query() async {
    final nearNeeded = _filter == 1 || _sort == 'distance';
    if (nearNeeded && _near == null) {
      final loc = await DiscoverView.location();
      final p = loc.position;
      if (p != null) _near = LatLng(p.lat, p.lng);
    }
    return RouteQuery(
      text: _text.text,
      near: _filter == 1 || _sort == 'distance' ? _near : null,
      minKm: _filter == 5 ? 150 : null,
      tags: switch (_filter) {
        2 => const ['curves'],
        3 => const ['mountain_pass'],
        4 => const ['offroad'],
        _ => const [],
      },
      sort: _sort,
    );
  }

  Future<void> _load() async {
    final token = ++_token;
    setState(() {
      _loading = _items.isEmpty;
      _error = null;
    });
    try {
      final q = await _query();
      if ((_filter == 1 || _sort == 'distance') && q.near == null) {
        throw const ApiException(
          0,
          'NO_LOCATION',
          'Activa la ubicación para ver las rutas cerca de ti.',
        );
      }
      final page = await RoutesApi.search(q);
      if (!mounted || token != _token) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _cursor = page.nextCursor;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || token != _token) return;
      setState(() {
        _items.clear();
        _cursor = null;
        _loading = false;
        _error = e is ApiException
            ? e.message
            : 'No se han podido cargar las rutas.';
      });
    }
  }

  Future<void> _loadMore() async {
    final cursor = _cursor;
    if (cursor == null || _loadingMore || _loading) return;
    final token = _token;
    setState(() => _loadingMore = true);
    try {
      final page = await RoutesApi.search(await _query(), cursor: cursor);
      if (!mounted || token != _token) return;
      setState(() {
        _items.addAll(page.items);
        _cursor = page.nextCursor;
      });
    } catch (_) {
      // Se reintenta al volver a llegar al final.
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _onText(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _load);
  }

  Future<void> _pickSort() async {
    final s = await showRSheet<String>(
      context,
      title: 'Ordenar',
      heightFactor: .4,
      builder: (ctx) => ListView(
        children: [
          for (final e in _sorts.entries)
            ListTile(
              title: Text(e.value),
              trailing: e.key == _sort
                  ? const Icon(Icons.check, color: AppColors.accent)
                  : null,
              onTap: () => Navigator.of(ctx).pop(e.key),
            ),
        ],
      ),
    );
    if (s != null && s != _sort) {
      setState(() => _sort = s);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final side = sidePadding(c.maxWidth, base: 16);
        return NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.extentAfter < 500) _loadMore();
            return false;
          },
          child: RefreshIndicator(
            color: AppColors.accent,
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(side, 4, side, 24),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _text,
                        onChanged: _onText,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _load(),
                        decoration: rInput(
                          context,
                          'Buscar rutas o lugares',
                          prefixIcon: const Icon(
                            Icons.search,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 52,
                      child: OutlinedButton.icon(
                        onPressed: _pickSort,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                          side: const BorderSide(color: AppColors.border),
                          backgroundColor: AppColors.surface,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(
                          Icons.sort,
                          size: 18,
                          color: AppColors.accent,
                        ),
                        label: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 100),
                          child: Text(
                            _sorts[_sort]!,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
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
                            onTap: () {
                              if (_filter == i) return;
                              setState(() => _filter = i);
                              _load();
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.only(top: 60),
                    child: Center(
                      child: CircularProgressIndicator(color: AppColors.accent),
                    ),
                  )
                else if (_error != null)
                  _Empty(
                    icon: Icons.cloud_off_outlined,
                    title: 'No se han podido cargar',
                    text: _error!,
                    onRetry: _load,
                  )
                else if (_items.isEmpty)
                  _Empty(
                    icon: Icons.explore_outlined,
                    title: 'No hay rutas',
                    text: _filter == 0 && _text.text.trim().isEmpty
                        ? 'Todavía nadie ha publicado rutas. Graba una y '
                              'publícala para que salga aquí.'
                        : 'Ninguna ruta pública coincide con lo que buscas.',
                  )
                else
                  for (final r in _items) ...[
                    _PublicRouteCard(
                      route: r,
                      onTap: () async {
                        await push(context, RouteDetailScreen(route: r));
                        if (mounted) _load();
                      },
                    ),
                    const SizedBox(height: 12),
                  ],
                if (_loadingMore)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(
                      child: CircularProgressIndicator(color: AppColors.accent),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({
    required this.icon,
    required this.title,
    required this.text,
    this.onRetry,
  });

  final IconData icon;
  final String title;
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
      child: Column(
        children: [
          Icon(icon, size: 44, color: AppColors.textMuted),
          const SizedBox(height: 12),
          Text(title, style: titleStyle(context, 18)),
          const SizedBox(height: 6),
          Text(
            text,
            textAlign: TextAlign.center,
            style: bodyStyle(context, 14, color: AppColors.textSecondary),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 14),
            SecondaryButton(label: 'Reintentar', onPressed: onRetry),
          ],
        ],
      ),
    );
  }
}

/// Línea de la ruta para el mapa pequeño (salida → pasos → llegada).
List<RideSegment> routePreviewSegments(PublicRoute r) => [
  RideSegment(1)..points.addAll(r.straightLine),
];

String kmText(double km) =>
    km.toStringAsFixed(km < 10 ? 1 : 0).replaceAll('.', ',');

class _PublicRouteCard extends StatelessWidget {
  const _PublicRouteCard({required this.route, required this.onTap});

  final PublicRoute route;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final r = route;
    final avg = r.rating.average;
    final meta = [
      if (r.distanceKm != null) '${kmText(r.distanceKm!)} km',
      if (r.durationMin != null && r.durationMin! > 0)
        durationText(r.durationMin!),
      if (r.distanceFromMeKm != null) 'a ${kmText(r.distanceFromMeKm!)} km',
    ].join(' · ');
    return RCard(
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            child: AspectRatio(
              aspectRatio: 2.6,
              child: RoutePreviewMap(
                trackUrl: r.trackUrl,
                trackId: r.id,
                fallback: r.straightLine,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${r.title} ›',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle(context, 17),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (r.placesText.isNotEmpty) r.placesText,
                    'de ${r.author.name}',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: bodyStyle(context, 13, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    MotoRating(value: avg ?? 0, size: 18),
                    Text(
                      avg == null
                          ? 'Sin valoraciones'
                          : '${avg.toStringAsFixed(1).replaceAll('.', ',')} '
                                '(${r.rating.count})',
                      style: bodyStyle(context, 13, weight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (meta.isNotEmpty)
                      Text(
                        meta,
                        style: bodyStyle(
                          context,
                          13,
                          color: AppColors.accent,
                          weight: FontWeight.w600,
                        ),
                      ),
                    for (final t in r.tags) RouteTagPill(routeTagNames[t] ?? t),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class RouteTagPill extends StatelessWidget {
  const RouteTagPill(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFF22262D),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: bodyStyle(context, 12, weight: FontWeight.w500),
      ),
    );
  }
}
