import 'package:flutter/material.dart';

import '../../data/gpx.dart';
import '../../data/feed_service.dart' show monthsShort, weekdaysShort;
import '../../data/ride_recorder.dart';
import '../../data/rides_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ride_map.dart';
import '../../widgets/ui.dart';
import 'my_routes_view.dart' show durationText;

/// Detalle de lo que grabé y guardé: un recorrido suelto o un viaje de
/// varios días (cada día con su color), con el mapa real del trazado.
class RecordedRideScreen extends StatefulWidget {
  const RecordedRideScreen.ride(SavedRideInfo this.ride, {super.key})
    : trip = null;
  const RecordedRideScreen.trip(SavedTrip this.trip, {super.key}) : ride = null;

  final SavedRideInfo? ride;
  final SavedTrip? trip;

  @override
  State<RecordedRideScreen> createState() => _RecordedRideScreenState();
}

String _date(DateTime d) =>
    '${weekdaysShort[d.weekday - 1]} ${d.day} ${monthsShort[d.month - 1]}';

String _hm(DateTime t) => '${t.hour}:${t.minute.toString().padLeft(2, '0')}';

String _km(double km) {
  final t = km.toStringAsFixed(1).replaceAll('.', ',');
  return t.endsWith(',0') ? t.substring(0, t.length - 2) : t;
}

class _RecordedRideScreenState extends State<RecordedRideScreen> {
  /// Los recorridos (un día cada uno), ya con su trazado.
  List<SavedRideInfo>? _days;
  final List<RideSegment> _segments = [];
  final List<RideStopMark> _stops = [];
  String? _error;
  String? _trackError;
  bool _deleting = false;

  bool get _isTrip => widget.trip != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _trackError = null;
    });
    try {
      final days = _isTrip
          ? await Future.wait([
              for (final s in widget.trip!.stages) MyRidesApi.ride(s.rideId),
            ])
          : [await MyRidesApi.ride(widget.ride!.id)];
      final segments = <RideSegment>[];
      final stops = <RideStopMark>[];
      String? trackError;
      for (var i = 0; i < days.length; i++) {
        final r = days[i];
        final day = r.dayNumber ?? i + 1;
        stops.addAll(r.stops);
        final url = r.trackUrl;
        if (url == null) continue;
        try {
          for (final line in await MyRidesApi.track(url)) {
            segments.add(RideSegment(day)..points.addAll(line));
          }
        } catch (e) {
          trackError = 'No se ha podido cargar el mapa del recorrido.';
        }
      }
      if (!mounted) return;
      setState(() {
        _days = days;
        _segments
          ..clear()
          ..addAll(segments);
        _stops
          ..clear()
          ..addAll(stops);
        _trackError = trackError;
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = errorText(e, 'No se ha podido cargar la ruta.'),
        );
      }
    }
  }

  bool _exporting = false;

  /// Comparte el trazado grabado (todas las etapas) como fichero .gpx.
  Future<void> _exportGpx(String title) async {
    if (_exporting || _segments.isEmpty) return;
    setState(() => _exporting = true);
    try {
      await exportGpx(
        title: title,
        segments: [for (final s in _segments) s.points],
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
      title: _isTrip ? '¿Borrar el viaje?' : '¿Borrar el recorrido?',
      message: _isTrip
          ? 'El viaje desaparece, pero cada día se queda como un recorrido suelto.'
          : 'Se borra el trazado y se restan sus kilómetros de tu perfil y de la moto.',
      confirm: 'Borrar',
    );
    if (!ok || !mounted) return;
    setState(() => _deleting = true);
    try {
      if (_isTrip) {
        await MyRidesApi.deleteTrip(widget.trip!.id);
      } else {
        await MyRidesApi.deleteRide(widget.ride!.id);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      showSnack(context, errorText(e, 'No se ha podido borrar.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    final ride = widget.ride;
    final start = ride?.startedAt ?? trip!.stages.first.startedAt;
    final title = trip?.title ?? 'Ruta del ${_date(start)}';
    final subtitle = trip != null
        ? 'Viaje · ${trip.days} ${trip.days == 1 ? 'día' : 'días'} · desde el ${_date(start)}'
        : '${_date(ride!.startedAt)} · ${_hm(ride.startedAt)} – ${_hm(ride.endedAt)}';

    return Scaffold(
      appBar: RHeader(
        title: title,
        subtitle: subtitle,
        actions: [
          if (_segments.isNotEmpty)
            IconButton(
              tooltip: 'Exportar GPX',
              onPressed: _exporting ? null : () => _exportGpx(title),
              icon: const Icon(Icons.file_download_outlined),
            ),
          IconButton(
            tooltip: 'Borrar',
            onPressed: _deleting ? null : _delete,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: _days == null
          ? (_error == null
                ? const StatusView.loading()
                : StatusView.error(message: _error!, onAction: _load))
          : _content(context),
    );
  }

  Widget _content(BuildContext context) {
    final days = _days!;
    final km = days.fold<double>(0, (a, r) => a + r.distanceKm);
    final min = days.fold<int>(0, (a, r) => a + r.durationMin);
    final avg = min > 0 ? km / (min / 60) : null;
    final bikes = {
      for (final r in days)
        if (r.bikeName != null) r.bikeName!,
    };
    final published = days.any((r) => r.routeId != null);

    return LayoutBuilder(
      builder: (context, c) {
        final side = sidePadding(c.maxWidth, base: 16);
        final mapH = (c.maxWidth * .8).clamp(220.0, 420.0);
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            SizedBox(
              height: mapH,
              child: _segments.any((s) => s.points.length > 1)
                  ? RideMap(segments: _segments, stops: _stops, fit: true)
                  : Container(
                      color: const Color(0xFF1A1D23),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _trackError ?? 'Este recorrido no tiene puntos GPS.',
                        textAlign: TextAlign.center,
                        style: bodyStyle(
                          context,
                          14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(side, 14, side, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RCard(
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                      horizontal: 6,
                    ),
                    child: Row(
                      children: [
                        _stat(context, _km(km), 'km'),
                        _stat(context, durationText(min), 'en moto'),
                        _stat(
                          context,
                          avg == null ? '–' : '${avg.round()}',
                          'km/h media',
                        ),
                        _stat(
                          context,
                          _isTrip ? '${days.length}' : '${_stops.length}',
                          _isTrip ? 'días' : 'paradas',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    [
                      bikes.isEmpty ? 'Sin moto' : bikes.join(', '),
                      published
                          ? 'Publicada como ruta'
                          : 'Privada · solo la ves tú',
                    ].join(' · '),
                    style: bodyStyle(
                      context,
                      13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (_isTrip) ...[
                    const SizedBox(height: 18),
                    Text(
                      'ETAPAS',
                      style: bodyStyle(
                        context,
                        12,
                        color: AppColors.textSecondary,
                        weight: FontWeight.w700,
                      ).copyWith(letterSpacing: 1),
                    ),
                    const SizedBox(height: 8),
                    for (var i = 0; i < days.length; i++) ...[
                      _stage(context, days[i], days[i].dayNumber ?? i + 1),
                      const SizedBox(height: 8),
                    ],
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _stat(BuildContext context, String v, String l) => Expanded(
    child: Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(v, style: titleStyle(context, 20)),
        ),
        Text(
          l,
          textAlign: TextAlign.center,
          style: bodyStyle(context, 12, color: AppColors.textSecondary),
        ),
      ],
    ),
  );

  Widget _stage(BuildContext context, SavedRideInfo r, int day) {
    final color = dayColor(day);
    return RCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: .18),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: color, width: 1.5),
            ),
            child: Text(
              '$day',
              style: titleStyle(context, 18).copyWith(color: color),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Día $day · ${_date(r.startedAt)}',
                  style: bodyStyle(context, 12, color: AppColors.textMuted),
                ),
                Text(
                  '${_km(r.distanceKm)} km · ${durationText(r.durationMin)}'
                  '${r.stops.isEmpty ? '' : ' · ${r.stops.length} ${r.stops.length == 1 ? 'parada' : 'paradas'}'}',
                  style: bodyStyle(context, 15, weight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
