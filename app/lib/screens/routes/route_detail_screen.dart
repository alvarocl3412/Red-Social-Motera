import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/api_client.dart';
import '../../data/gpx.dart';
import '../../data/ride_recorder.dart';
import '../../data/rides_service.dart';
import '../../data/routes_service.dart';
import '../../data/session.dart';
import '../../data/share_links.dart';
import '../../theme/app_theme.dart';
import '../../widgets/moto_rating.dart';
import '../../widgets/report_sheet.dart';
import '../../widgets/ride_map.dart';
import '../../widgets/ui.dart';
import '../meetups/create_meetup_screen.dart';
import '../profile/other_profile_screen.dart';
import 'discover_view.dart' show RouteTagPill, kmText, routePreviewSegments;
import 'my_routes_view.dart' show durationText;
import 'navigate_screen.dart';

/// 3d · Detalle de ruta publicada: mapa con el trazado, datos, valoración
/// con motos (1 a 5) y abrir en Google Maps.
class RouteDetailScreen extends StatefulWidget {
  const RouteDetailScreen({super.key, required this.route});

  /// Lo que ya se sabe de la ruta (de Descubrir); se refresca al abrir.
  final PublicRoute route;

  /// Los tests lo sustituyen.
  static Future<bool> Function(Uri url) openUrl = (u) =>
      launchUrl(u, mode: LaunchMode.externalApplication);

  @override
  State<RouteDetailScreen> createState() => _RouteDetailScreenState();
}

class _RouteDetailScreenState extends State<RouteDetailScreen> {
  late PublicRoute _r = widget.route;
  late RouteRatingInfo _rating = widget.route.rating;
  List<RideSegment>? _track;
  bool _ratingBusy = false;

  static const _labels = MotoRatingInput.labels;

  bool get _mine => _r.author.id == Session.cached?.id;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  /// Nombre, km, el enlace de MotoVerse y el de Google Maps para abrirla.
  Future<String> _shareText() async {
    final r = _r;
    final maps = (await _mapsUrl()).toString();
    final km = r.distanceKm == null ? null : '${r.distanceKm!.round()} km';
    final who = _mine ? 'mi ruta' : 'la ruta de ${r.author.name}';
    return [
      '🏍️ ${r.title}${km == null ? '' : ' · $km'}',
      'Mira $who en MotoVerse:',
      routeLink(r.id),
      '',
      'En Google Maps:',
      maps,
    ].join('\n');
  }

  bool _exporting = false;

  /// Descarga el trazado y lo comparte como fichero .gpx (para el GPS de la
  /// moto u otras apps). Sin trazado, salida, pasos y llegada.
  Future<void> _exportGpx() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    final r = _r;
    try {
      final url = r.trackUrl;
      final segments = url == null
          ? const <List<LatLng>>[]
          : await MyRidesApi.track(url);
      await exportGpx(
        title: r.title,
        segments: segments,
        routePoints: r.straightLine,
      );
    } catch (e) {
      if (mounted) {
        showSnack(context, errorText(e, 'No se ha podido exportar.'));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _delete() async {
    final ok = await confirmAction(
      context,
      title: '¿Borrar esta ruta?',
      message: 'Desaparecerá de «Mis rutas» y de Descubrir.',
      confirm: 'Borrar',
    );
    if (!ok || !mounted) return;
    try {
      await RoutesApi.delete(_r.id);
      if (!mounted) return;
      showSnack(context, 'Ruta borrada');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _refresh() async {
    try {
      final r = await RoutesApi.get(_r.id);
      if (!mounted) return;
      setState(() {
        _r = r;
        _rating = r.rating;
      });
    } catch (_) {
      // Nos quedamos con lo que venía de Descubrir.
    }
    final url = _r.trackUrl;
    if (url == null) return;
    try {
      final lines = await MyRidesApi.track(url);
      if (!mounted || lines.isEmpty) return;
      setState(
        () => _track = [
          for (final l in lines)
            if (l.length > 1) RideSegment(1)..points.addAll(l),
        ],
      );
    } catch (_) {
      // Sin trazado: se ve la línea salida → llegada.
    }
  }

  Future<void> _rate(int v) async {
    if (_ratingBusy) return;
    final before = _rating;
    final value = v == _rating.mine ? null : v; // tocar tu voto lo quita
    setState(() {
      _ratingBusy = true;
      _rating = RouteRatingInfo(
        average: before.average,
        count: before.count,
        mine: value,
      );
    });
    try {
      final r = await RoutesApi.rate(_r.id, value);
      if (mounted) setState(() => _rating = r);
    } catch (e) {
      if (!mounted) return;
      setState(() => _rating = before);
      showSnack(
        context,
        e is ApiException ? e.message : 'No se ha podido guardar tu voto.',
      );
    } finally {
      if (mounted) setState(() => _ratingBusy = false);
    }
  }

  /// Google Maps siguiendo el trazado entero (si aún no se ha descargado,
  /// se espera a él). Sin trazado: salida, pasos y llegada.
  Future<Uri> _mapsUrl() async {
    var track = _track;
    final url = _r.trackUrl;
    if (track == null && url != null) {
      try {
        track = [
          for (final l in await MyRidesApi.track(url))
            if (l.length > 1) RideSegment(1)..points.addAll(l),
        ];
      } catch (_) {
        // Sin trazado: la línea salida → pasos → llegada.
      }
    }
    final points = [
      for (final s in track ?? const <RideSegment>[]) ...s.points,
    ];
    return points.length > 1
        ? googleMapsUrl(points)
        : googleMapsUrl(_r.straightLine);
  }

  bool _starting = false;

  /// «Empezar ruta»: la app te guía por el trazado.
  Future<void> _navigate() async {
    if (_starting) return;
    setState(() => _starting = true);
    var track = _track;
    final url = _r.trackUrl;
    if (track == null && url != null) {
      try {
        track = [
          for (final l in await MyRidesApi.track(url))
            if (l.length > 1) RideSegment(1)..points.addAll(l),
        ];
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _starting = false);
    final points = [
      for (final s in track ?? const <RideSegment>[]) ...s.points,
    ];
    if (points.length < 2) {
      showSnack(
        context,
        'Esta ruta no tiene el trazado para guiarte. Usa «Abrir en Maps».',
      );
      return;
    }
    await push(context, NavigateScreen(name: _r.title, points: points));
  }

  Future<void> _openMaps() async {
    final ok = await RouteDetailScreen.openUrl(await _mapsUrl());
    if (!ok && mounted) showSnack(context, 'No se ha podido abrir Maps.');
  }

  String _dateText(DateTime d) {
    const m = [
      'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
      'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
    ];
    return '${d.day} ${m[d.month - 1]} ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final avg = _rating.average;
    final segments = _track ?? routePreviewSegments(r);
    final source = switch (r.source) {
      'recorded' => 'Grabada',
      'generated' => 'Generada',
      'manual' => 'Importada',
      _ => 'Ruta',
    };
    return Scaffold(
      appBar: RHeader(
        title: r.title,
        actions: [
          IconButton(
            tooltip: 'Exportar GPX',
            onPressed: _exporting ? null : _exportGpx,
            icon: const Icon(
              Icons.file_download_outlined,
              color: AppColors.textPrimary,
            ),
          ),
          if (_mine)
            IconButton(
              tooltip: 'Compartir',
              onPressed: () => shareAsText(context, _shareText),
              icon: const Icon(
                Icons.share_outlined,
                color: AppColors.textPrimary,
              ),
            ),
          if (_mine)
            IconButton(
              tooltip: 'Borrar ruta',
              onPressed: _delete,
              icon: const Icon(
                Icons.delete_outline,
                color: AppColors.textPrimary,
              ),
            ),
          if (!_mine)
            IconButton(
              tooltip: 'Más opciones',
              onPressed: () => showReportMenu(
                context,
                what: 'ruta',
                user: r.author.username,
                firstName: r.author.name.split(' ').first,
                shareText: _shareText,
              ),
              icon: const Icon(Icons.more_horiz, color: AppColors.textPrimary),
            ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 20);
          final mapH = (c.maxWidth * .62).clamp(200.0, 380.0);
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    SizedBox(
                      height: mapH,
                      child: RideMap(
                        key: ValueKey(_track == null),
                        segments: segments,
                        stops: const [],
                        initialCenter: LatLng(r.origin.lat, r.origin.lng),
                        fit: true,
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(side, 16, side, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: _mine
                                ? null
                                : () => push(
                                    context,
                                    OtherProfileScreen(userId: r.author.id),
                                  ),
                            child: Row(
                              children: [
                                Avatar(
                                  name: r.author.name,
                                  image: r.author.avatarUrl,
                                  size: 40,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _mine ? 'Tu ruta' : r.author.name,
                                        style: bodyStyle(
                                          context,
                                          15,
                                          weight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        '$source · ${_dateText(r.createdAt)}',
                                        style: bodyStyle(
                                          context,
                                          12.5,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (r.placesText.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                const Icon(
                                  Icons.place_outlined,
                                  size: 18,
                                  color: AppColors.accent,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    r.placesText,
                                    style: bodyStyle(context, 14),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 16),
                          RCard(
                            padding: const EdgeInsets.symmetric(
                              vertical: 14,
                              horizontal: 6,
                            ),
                            child: Row(
                              children: [
                                StatCell(
                                  value: r.distanceKm == null
                                      ? '—'
                                      : '${kmText(r.distanceKm!)} km',
                                  label: 'distancia',
                                ),
                                StatCell(
                                  value:
                                      r.durationMin == null ||
                                          r.durationMin == 0
                                      ? '—'
                                      : durationText(r.durationMin!),
                                  label: 'duración',
                                ),
                                StatCell(
                                  value: '${_rating.count}',
                                  label: _rating.count == 1 ? 'voto' : 'votos',
                                ),
                              ],
                            ),
                          ),
                          if (r.tags.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                for (final t in r.tags)
                                  RouteTagPill(routeTagNames[t] ?? t),
                              ],
                            ),
                          ],
                          const SizedBox(height: 12),
                          RCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      avg == null
                                          ? '—'
                                          : avg
                                                .toStringAsFixed(1)
                                                .replaceAll('.', ','),
                                      style: titleStyle(context, 28),
                                    ),
                                    MotoRating(value: avg ?? 0),
                                    Text(
                                      avg == null
                                          ? 'Nadie la ha valorado aún'
                                          : '${_rating.count} '
                                                '${_rating.count == 1 ? 'voto' : 'votos'}',
                                      style: bodyStyle(
                                        context,
                                        13,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                const Divider(
                                  color: AppColors.border,
                                  height: 1,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  _rating.mine != null
                                      ? 'Tu valoración: '
                                            '${_labels[_rating.mine! - 1]}'
                                      : 'Valora esta ruta',
                                  style: bodyStyle(
                                    context,
                                    15,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                MotoRatingInput(
                                  value: _rating.mine ?? 0,
                                  onChanged: _rate,
                                ),
                              ],
                            ),
                          ),
                          if ((r.description ?? '').trim().isNotEmpty) ...[
                            const SizedBox(height: 16),
                            Text(
                              r.description!.trim(),
                              style: bodyStyle(context, 14.5, height: 1.5),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Container(
                  padding: EdgeInsets.fromLTRB(side, 12, side, 12),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: AppColors.border)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PrimaryButton(
                        label: 'Empezar ruta',
                        icon: Icons.navigation,
                        height: 52,
                        loading: _starting,
                        onPressed: _navigate,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: SecondaryButton(
                              label: 'Abrir en Maps',
                              onPressed: _openMaps,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: SecondaryButton(
                              label: 'Crear quedada',
                              onPressed: () =>
                                  push(context, const CreateMeetupScreen()),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
