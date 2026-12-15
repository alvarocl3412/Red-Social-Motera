import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/ride_recorder.dart';
import '../theme/app_theme.dart';

/// Mapa del grabador: calles de OpenStreetMap, la línea de cada día con su
/// color, las paradas (café / dormir), la salida y tu posición.
class RideMap extends StatelessWidget {
  const RideMap({
    super.key,
    required this.segments,
    required this.stops,
    this.current,
    this.controller,
    this.initialCenter,
    this.interactive = true,
    this.onUserMove,
    this.onReady,
    this.fit = false,
    this.zoom = 16,
  });

  /// Los tests no descargan teselas (no hay red).
  static bool showTiles = true;

  /// Centro por defecto si todavía no hay GPS (Torrelavega).
  static const fallbackCenter = LatLng(43.3497, -4.0476);

  final List<RideSegment> segments;
  final List<RideStopMark> stops;
  final LatLng? current;
  final MapController? controller;
  final LatLng? initialCenter;
  final bool interactive;

  /// Se llama cuando el usuario arrastra el mapa con el dedo.
  final VoidCallback? onUserMove;

  /// El mapa ya se puede mover con el controlador.
  final VoidCallback? onReady;

  /// Encuadra todo el recorrido al abrir (siempre si no es interactivo).
  final bool fit;

  /// Zoom inicial si no hay recorrido que encuadrar.
  final double zoom;

  LatLng? get _start {
    for (final s in segments) {
      if (s.points.isNotEmpty) return s.points.first;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final start = _start;
    final allPoints = [for (final s in segments) ...s.points];
    final cameraFit = (fit || !interactive) && allPoints.length > 1
        ? CameraFit.coordinates(
            coordinates: allPoints,
            padding: const EdgeInsets.all(28),
            maxZoom: 16,
          )
        : null;
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: initialCenter ?? current ?? start ?? fallbackCenter,
        initialZoom: zoom,
        initialCameraFit: cameraFit,
        backgroundColor: const Color(0xFFE8E4DC),
        interactionOptions: InteractionOptions(
          flags: interactive
              ? InteractiveFlag.all & ~InteractiveFlag.rotate
              : InteractiveFlag.none,
        ),
        onMapReady: onReady,
        onPositionChanged: (_, hasGesture) {
          if (hasGesture) onUserMove?.call();
        },
      ),
      children: [
        if (showTiles)
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.rodada.rodada',
            maxZoom: 19,
          ),
        PolylineLayer(
          polylines: [
            for (final s in segments)
              if (s.points.length > 1) ...[
                // Borde oscuro para que la línea se vea sobre cualquier calle.
                Polyline(
                  points: s.points,
                  strokeWidth: 9,
                  color: Colors.black.withValues(alpha: .35),
                ),
                Polyline(
                  points: s.points,
                  strokeWidth: 6,
                  color: dayColor(s.day),
                ),
              ],
          ],
        ),
        MarkerLayer(
          markers: [
            if (start != null)
              Marker(
                point: start,
                width: 18,
                height: 18,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.black87, width: 3),
                  ),
                ),
              ),
            if (current != null && interactive)
              Marker(
                point: current!,
                width: 30,
                height: 30,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 4),
                    boxShadow: const [
                      BoxShadow(color: Colors.black38, blurRadius: 6),
                    ],
                  ),
                ),
              ),
            // Las paradas encima de tu punto, para que el café se vea.
            for (final s in stops)
              Marker(
                point: s.point,
                width: 34,
                height: 34,
                child: _StopIcon(s.type),
              ),
          ],
        ),
        RichAttributionWidget(
          alignment: AttributionAlignment.bottomLeft,
          showFlutterMapAttribution: false,
          attributions: [
            TextSourceAttribution(
              'OpenStreetMap',
              onTap: () => launchUrl(
                Uri.parse('https://www.openstreetmap.org/copyright'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _StopIcon extends StatelessWidget {
  const _StopIcon(this.type);
  final StopType type;

  @override
  Widget build(BuildContext context) {
    final sleep = type == StopType.sleep;
    return Container(
      decoration: BoxDecoration(
        color: sleep ? const Color(0xFF2B3A67) : const Color(0xFF6F4E37),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4)],
      ),
      child: Icon(
        sleep ? Icons.hotel : Icons.local_cafe,
        color: Colors.white,
        size: 17,
      ),
    );
  }
}
