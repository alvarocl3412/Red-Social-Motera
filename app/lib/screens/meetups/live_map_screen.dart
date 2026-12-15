import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../data/live_location.dart';
import '../../data/location_service.dart'
    show LocationProblem, openLocationSettings;
import '../../theme/app_theme.dart';
import '../../widgets/ride_map.dart';
import '../../widgets/ui.dart';
import '../record/record_screen.dart' show gpsPermission;

/// Mapa en directo de una quedada: dónde va cada uno del grupo y el botón
/// para compartir (o dejar de compartir) mi ubicación.
class LiveMapScreen extends StatefulWidget {
  const LiveMapScreen({
    super.key,
    required this.meetupId,
    required this.title,
    this.meetingPoint,
  });

  final String meetupId;
  final String title;

  /// Punto de encuentro: centro del mapa hasta que haya posiciones.
  final LatLng? meetingPoint;

  /// Los tests no piden permisos de verdad.
  static Future<LocationProblem?> Function() permission = gpsPermission;

  @override
  State<LiveMapScreen> createState() => _LiveMapScreenState();
}

class _LiveMapScreenState extends State<LiveMapScreen> {
  late final LiveMeetup _live = LiveMeetup.open(widget.meetupId, widget.title)
    ..addListener(_changed);
  final _map = MapController();
  bool _mapReady = false;
  bool _fitted = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Refresca los «hace 20 s».
    _tick = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _live.removeListener(_changed);
    _live.release();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (!_fitted && _mapReady && _points.isNotEmpty) {
      _fitted = true;
      _fitAll();
    }
  }

  List<LatLng> get _points => [
    for (final p in _live.others.values) p.point,
    ?_live.myPoint,
  ];

  void _fitAll() {
    final pts = _points;
    if (!_mapReady || pts.isEmpty) return;
    if (pts.length == 1) {
      _map.move(pts.first, 15);
    } else {
      _map.fitCamera(
        CameraFit.coordinates(
          coordinates: pts,
          padding: const EdgeInsets.fromLTRB(48, 48, 48, 200),
          maxZoom: 16,
        ),
      );
    }
  }

  void _centerMe() {
    final me = _live.myPoint;
    if (me != null && _mapReady) _map.move(me, 16);
  }

  Future<void> _toggleShare() async {
    if (_live.sharing) {
      _live.stopSharing();
      showSnack(context, 'Has dejado de compartir tu ubicación.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: RColors.sheet,
        title: Text(
          'Compartir mi ubicación',
          style: bodyStyle(ctx, 18, weight: FontWeight.w600),
        ),
        content: Text(
          '• Solo la ven los que van a esta quedada.\n'
          '• Se sigue enviando con la pantalla apagada: verás una notificación fija mientras compartes.\n'
          '• Se apaga sola cuando termina la quedada, o cuando pulses «Dejar de compartir».\n'
          '• No se guarda ningún historial: solo tu última posición mientras dura la quedada.',
          style: bodyStyle(ctx, 14, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Compartir'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final problem = await LiveMapScreen.permission();
    if (!mounted) return;
    if (problem != null) {
      showSnack(
        context,
        problem == LocationProblem.serviceOff
            ? 'Activa la ubicación del móvil para compartirla.'
            : 'Da permiso de ubicación a MotoVerse para compartirla.',
      );
      if (problem != LocationProblem.unavailable) {
        await openLocationSettings(problem);
      }
      return;
    }
    _live.startSharing();
  }

  String get _statusText {
    final n = _live.others.length;
    return switch (_live.status) {
      LiveStatus.connecting => 'Conectando…',
      LiveStatus.offline => _live.error ?? 'Sin conexión. Reintentando…',
      LiveStatus.ended => 'La quedada ha terminado.',
      LiveStatus.refused => _live.error ?? 'No disponible.',
      LiveStatus.live =>
        n == 0
            ? 'Nadie más está compartiendo todavía.'
            : n == 1
            ? '1 motero compartiendo'
            : '$n moteros compartiendo',
    };
  }

  @override
  Widget build(BuildContext context) {
    final others = _live.others.values.toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    final canShare =
        _live.status == LiveStatus.live ||
        _live.status == LiveStatus.offline ||
        _live.sharing;
    return Scaffold(
      appBar: RHeader(title: 'En directo', subtitle: widget.title),
      body: Stack(
        children: [
          Positioned.fill(
            child: FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: widget.meetingPoint ?? RideMap.fallbackCenter,
                initialZoom: 13,
                backgroundColor: const Color(0xFFE8E4DC),
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
                onMapReady: () {
                  _mapReady = true;
                  _changed();
                },
              ),
              children: [
                if (RideMap.showTiles)
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.rodada.rodada',
                    maxZoom: 19,
                  ),
                MarkerLayer(
                  markers: [
                    if (widget.meetingPoint != null)
                      Marker(
                        point: widget.meetingPoint!,
                        width: 30,
                        height: 30,
                        child: const Icon(
                          Icons.flag,
                          color: AppColors.accent,
                          size: 28,
                        ),
                      ),
                    for (final p in others)
                      Marker(
                        point: p.point,
                        width: 120,
                        height: 74,
                        alignment: Alignment.topCenter,
                        child: _RiderPin(pos: p),
                      ),
                    if (_live.myPoint != null)
                      Marker(
                        point: _live.myPoint!,
                        width: 22,
                        height: 22,
                        child: Container(
                          decoration: BoxDecoration(
                            color: RColors.blue,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 3),
                          ),
                        ),
                      ),
                  ],
                ),
                const SimpleAttributionWidget(
                  source: Text('OpenStreetMap'),
                  alignment: Alignment.topRight,
                ),
              ],
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: SafeArea(
              top: false,
              child: RCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _live.status == LiveStatus.live
                              ? Icons.sensors
                              : Icons.sensors_off,
                          size: 18,
                          color: _live.status == LiveStatus.live
                              ? AppColors.accent
                              : AppColors.textMuted,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _statusText,
                            style: bodyStyle(context, 14),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Ver a todos',
                          onPressed: _points.isEmpty ? null : _fitAll,
                          icon: const Icon(Icons.zoom_out_map),
                        ),
                        if (_live.myPoint != null)
                          IconButton(
                            tooltip: 'Centrar en mí',
                            onPressed: _centerMe,
                            icon: const Icon(Icons.my_location),
                          ),
                      ],
                    ),
                    if (_live.sharing)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Estás compartiendo tu ubicación con el grupo.',
                          style: bodyStyle(
                            context,
                            12.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    if (canShare)
                      _live.sharing
                          ? SecondaryButton(
                              label: 'Dejar de compartir',
                              onPressed: _toggleShare,
                            )
                          : PrimaryButton(
                              label: 'Compartir mi ubicación',
                              onPressed: _toggleShare,
                            ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Foto, nombre y «hace 20 s» de un motero en el mapa.
class _RiderPin extends StatelessWidget {
  const _RiderPin({required this.pos});
  final LivePosition pos;

  @override
  Widget build(BuildContext context) {
    final old = DateTime.now().difference(pos.at) > const Duration(minutes: 2);
    return Opacity(
      opacity: old ? .55 : 1,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.accent, width: 2.5),
            ),
            child: Avatar(name: pos.name, image: pos.avatarUrl, size: 34),
          ),
          const SizedBox(height: 2),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: .7),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '${pos.name} · ${liveAgo(pos.at)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: bodyStyle(context, 11, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
