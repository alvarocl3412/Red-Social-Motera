import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../data/ride_recorder.dart';
import '../data/rides_service.dart';
import 'ride_map.dart';

/// Mapa real pequeño (no se mueve) con el trazado de una ruta. Descarga el
/// trazado grabado si lo hay; mientras tanto (o si no hay) pinta [fallback].
class RoutePreviewMap extends StatefulWidget {
  const RoutePreviewMap({
    super.key,
    required this.trackUrl,
    this.trackId,
    this.fallback = const [],
  });

  /// Enlace firmado del trazado (cambia cada hora: la caché va por [trackId]).
  final String? trackUrl;

  /// Id estable para no volver a descargar el mismo trazado.
  final String? trackId;
  final List<LatLng> fallback;

  static final _cache = <String, List<List<LatLng>>>{};

  @override
  State<RoutePreviewMap> createState() => _RoutePreviewMapState();
}

class _RoutePreviewMapState extends State<RoutePreviewMap> {
  List<List<LatLng>>? _lines;

  String? get _key => widget.trackId ?? widget.trackUrl;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final key = _key;
    final url = widget.trackUrl;
    if (key == null || url == null) return;
    final cached = RoutePreviewMap._cache[key];
    if (cached != null) {
      _lines = cached;
      return;
    }
    try {
      final lines = await MyRidesApi.track(url);
      RoutePreviewMap._cache[key] = lines;
      if (mounted) setState(() => _lines = lines);
    } catch (_) {
      // Se queda la línea aproximada.
    }
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    final segments = lines != null && lines.any((l) => l.length > 1)
        ? [
            for (final l in lines)
              if (l.length > 1) RideSegment(1)..points.addAll(l),
          ]
        : [
            if (widget.fallback.length > 1)
              RideSegment(1)..points.addAll(widget.fallback),
          ];
    return IgnorePointer(
      child: RideMap(
        key: ValueKey(lines != null),
        segments: segments,
        stops: const [],
        interactive: false,
        fit: true,
        zoom: 11,
        initialCenter: widget.fallback.isEmpty ? null : widget.fallback.first,
      ),
    );
  }
}
