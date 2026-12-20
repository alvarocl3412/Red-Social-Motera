import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as ll;

import '../../data/demo.dart';
import '../../data/location_service.dart';
import '../../data/meetups_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/meetup_card.dart';
import '../../widgets/ride_map.dart';
import '../../widgets/ui.dart';
import 'meetup_detail_screen.dart';

/// Quedadas en el mapa: un pin por quedada (con el día dentro), tu posición y
/// el círculo del radio. Al tocar un pin sale abajo una tarjeta para abrirla.
class MeetupsMapView extends StatefulWidget {
  const MeetupsMapView({
    super.key,
    required this.near,
    required this.radiusKm,
    required this.radii,
    required this.onRadius,
    this.text = '',
  });

  /// Mi ubicación (null si no hay permiso: entonces se encuadran las quedadas).
  final LatLng? near;
  final double radiusKm;
  final List<double> radii;
  final ValueChanged<double> onRadius;
  final String text;

  /// Como mucho se piden estas páginas de 20 para pintar el mapa.
  static const maxPages = 5;

  @override
  State<MeetupsMapView> createState() => _MeetupsMapViewState();
}

class _MeetupsMapViewState extends State<MeetupsMapView> {
  final _map = MapController();
  List<DemoMeetup>? _items;
  String? _error;
  String? _selected;
  final Map<String, bool> _joined = {};
  bool _ready = false;

  ll.LatLng? get _me => widget.near == null
      ? null
      : ll.LatLng(widget.near!.lat, widget.near!.lng);

  List<DemoMeetup> get _pins => [
    for (final m in _items ?? const <DemoMeetup>[])
      if (m.lat != null && m.lng != null) m,
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MeetupsMapView old) {
    super.didUpdateWidget(old);
    if (old.radiusKm != widget.radiusKm ||
        old.text != widget.text ||
        old.near?.lat != widget.near?.lat ||
        old.near?.lng != widget.near?.lng) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _items = null;
    });
    try {
      final all = <DemoMeetup>[];
      String? cursor;
      for (var i = 0; i < MeetupsMapView.maxPages; i++) {
        final page = await MeetupsApi.search(
          near: widget.near,
          radiusKm: widget.radiusKm,
          text: widget.text,
          cursor: cursor,
        );
        all.addAll(page.items);
        cursor = page.nextCursor;
        if (cursor == null) break;
      }
      if (!mounted) return;
      setState(() {
        _items = all;
        if (!all.any((m) => m.id == _selected)) _selected = null;
      });
      _frame();
    } catch (e) {
      if (mounted) {
        setState(() => _error = errorText(e, 'No se han podido cargar.'));
      }
    }
  }

  /// Encuadra el círculo del radio (o todas las quedadas si no hay ubicación).
  CameraFit? _cameraFit() {
    final me = _me;
    if (me != null) {
      final r = widget.radiusKm * 1000;
      const d = ll.Distance();
      return CameraFit.bounds(
        bounds: LatLngBounds.fromPoints([
          d.offset(me, r, 0),
          d.offset(me, r, 90),
          d.offset(me, r, 180),
          d.offset(me, r, 270),
        ]),
        padding: const EdgeInsets.fromLTRB(16, 70, 16, 16),
      );
    }
    final pts = [for (final m in _pins) ll.LatLng(m.lat!, m.lng!)];
    if (pts.length > 1) {
      return CameraFit.coordinates(
        coordinates: pts,
        padding: const EdgeInsets.fromLTRB(40, 90, 40, 40),
        maxZoom: 12,
      );
    }
    return null;
  }

  void _frame() {
    if (!_ready) return;
    final fit = _cameraFit();
    if (fit != null) {
      _map.fitCamera(fit);
    } else if (_pins.length == 1) {
      _map.move(ll.LatLng(_pins.first.lat!, _pins.first.lng!), 11);
    }
  }

  void _centerOnMe() {
    final me = _me;
    if (me == null) return;
    _map.move(me, math.max(_map.camera.zoom, 11));
  }

  Future<void> _toggleJoin(DemoMeetup m) async {
    final was = _joined[m.id] ?? m.myResponse == 'going';
    setState(() => _joined[m.id] = !was);
    try {
      final (_, r) = await MeetupsApi.setAttendance(
        m.id,
        !was ? 'going' : 'not_going',
      );
      if (mounted) showCalendarSnack(context, r);
    } catch (_) {
      if (!mounted) return;
      setState(() => _joined[m.id] = was);
      showSnack(context, 'No se ha podido guardar. Inténtalo de nuevo.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = _me;
    final pins = _pins;
    final sel = pins.where((m) => m.id == _selected).firstOrNull;
    final ordered = [
      for (final m in pins)
        if (m.id != _selected) m,
      ?sel,
    ];
    return Stack(
      children: [
        Positioned.fill(
          child: FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: me ?? RideMap.fallbackCenter,
              initialZoom: 9,
              initialCameraFit: _cameraFit(),
              backgroundColor: const Color(0xFF161A20),
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
              onMapReady: () {
                _ready = true;
                _frame();
              },
              onTap: (_, _) {
                if (_selected != null) setState(() => _selected = null);
              },
            ),
            children: [
              if (RideMap.showTiles)
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.rodada.rodada',
                  maxZoom: 19,
                  tileBuilder: darkModeTileBuilder,
                ),
              if (me != null)
                CircleLayer(
                  circles: [
                    CircleMarker(
                      point: me,
                      radius: widget.radiusKm * 1000,
                      useRadiusInMeter: true,
                      color: AppColors.accent.withValues(alpha: .06),
                      borderColor: AppColors.accent.withValues(alpha: .5),
                      borderStrokeWidth: 1.5,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  if (me != null)
                    Marker(
                      point: me,
                      width: 44,
                      height: 44,
                      child: const _MeDot(),
                    ),
                  for (final m in ordered)
                    Marker(
                      point: ll.LatLng(m.lat!, m.lng!),
                      width: m.id == _selected ? 44 : 34,
                      height: m.id == _selected ? 56 : 44,
                      alignment: Alignment.topCenter,
                      child: _Pin(
                        key: ValueKey('pin-${m.id}'),
                        day: m.day,
                        selected: m.id == _selected,
                        label: '${m.title}, ${m.day} ${m.month}',
                        onTap: () => setState(() => _selected = m.id),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        // Radio y recuento, encima del mapa.
        Positioned(
          left: 12,
          right: 12,
          top: 10,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (me != null)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final r in widget.radii)
                      _FloatingChip(
                        label: '${r.round()} km',
                        selected: r == widget.radiusKm,
                        onTap: () => widget.onRadius(r),
                      ),
                  ],
                ),
              const SizedBox(height: 8),
              _Badge(text: _status(pins.length)),
            ],
          ),
        ),
        if (me != null)
          AnimatedPositioned(
            duration: const Duration(milliseconds: 180),
            right: 12,
            bottom: sel != null ? 176 : 16,
            child: Material(
              color: AppColors.surface,
              shape: const CircleBorder(
                side: BorderSide(color: AppColors.borderStrong),
              ),
              elevation: 4,
              child: IconButton(
                tooltip: 'Centrar en mi ubicación',
                onPressed: _centerOnMe,
                icon: const Icon(Icons.my_location, color: AppColors.accent),
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
              ),
            ),
          ),
        if (sel != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: _SelectedCard(
              meetup: sel,
              joined: _joined[sel.id] ?? sel.myResponse == 'going',
              onClose: () => setState(() => _selected = null),
              onJoin: () => _toggleJoin(sel),
              onOpen: () => push(
                context,
                MeetupDetailScreen(meetupId: sel.id, initial: sel),
              ),
            ),
          ),
      ],
    );
  }

  String _status(int n) {
    if (_error != null) return _error!;
    if (_items == null) return 'Cargando quedadas…';
    final where = widget.near == null
        ? 'próximas'
        : 'a menos de ${widget.radiusKm.round()} km';
    if (n == 0) return 'No hay quedadas $where';
    return n == 1 ? '1 quedada $where' : '$n quedadas $where';
  }
}

class _MeDot extends StatelessWidget {
  const _MeDot();

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF6FA8FF).withValues(alpha: .2),
          ),
        ),
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF6FA8FF),
            border: Border.all(color: AppColors.textPrimary, width: 3),
          ),
        ),
      ],
    );
  }
}

/// Pin con forma de gota y el día de la quedada dentro.
class _Pin extends StatelessWidget {
  const _Pin({
    super.key,
    required this.day,
    required this.selected,
    required this.label,
    required this.onTap,
  });

  final int day;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: CustomPaint(
          painter: _PinPainter(selected: selected),
          child: Align(
            alignment: const Alignment(0, -.42),
            child: Text(
              '$day',
              style: titleStyle(context, selected ? 17 : 13).copyWith(
                height: 1,
                color: selected ? Colors.white : AppColors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PinPainter extends CustomPainter {
  const _PinPainter({required this.selected});
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final r = w / 2 - 2;
    final path = Path()
      ..moveTo(w / 2, h - 1)
      ..cubicTo(w / 2, h - 1, 2, h * .62, 2, r + 2)
      ..arcToPoint(Offset(w - 2, r + 2), radius: Radius.circular(r))
      ..cubicTo(w - 2, h * .62, w / 2, h - 1, w / 2, h - 1)
      ..close();
    canvas.drawShadow(path, Colors.black, 3, false);
    canvas.drawPath(
      path,
      Paint()..color = selected ? AppColors.accent : AppColors.surface,
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = selected ? AppColors.textPrimary : AppColors.accent,
    );
  }

  @override
  bool shouldRepaint(_PinPainter old) => old.selected != selected;
}

class _FloatingChip extends StatelessWidget {
  const _FloatingChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.accent : AppColors.surface,
      elevation: 3,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? AppColors.accent : AppColors.borderStrong,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: bodyStyle(
                context,
                13,
                color: selected ? Colors.white : AppColors.textPrimary,
                weight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.background.withValues(alpha: .88),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: bodyStyle(context, 12, color: AppColors.textSecondary),
      ),
    );
  }
}

class _SelectedCard extends StatelessWidget {
  const _SelectedCard({
    required this.meetup,
    required this.joined,
    required this.onClose,
    required this.onJoin,
    required this.onOpen,
  });

  final DemoMeetup meetup;
  final bool joined;
  final VoidCallback onClose;
  final VoidCallback onJoin;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final m = meetup;
    final info = [
      m.when,
      if (m.km > 0) '${m.km} km',
      m.going == 1 ? '1 apuntado' : '${m.going} apuntados',
    ].join(' · ');
    return Material(
      color: AppColors.surface,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DateBox(day: m.day, month: m.month),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 2),
                      Text(
                        m.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: bodyStyle(context, 16, weight: FontWeight.w600),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        info,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: bodyStyle(
                          context,
                          13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          const Icon(
                            Icons.place_outlined,
                            size: 14,
                            color: AppColors.accent,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              m.distanceKm == null
                                  ? m.city
                                  : '${m.city} · ${distanceText(m.distanceKm!)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: bodyStyle(context, 13),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar',
                  onPressed: onClose,
                  icon: const Icon(Icons.close, color: AppColors.textSecondary),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Row(
                children: [
                  if (!m.cancelled && !m.finished) ...[
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: OutlinedButton(
                          onPressed: onJoin,
                          style: OutlinedButton.styleFrom(
                            backgroundColor: joined
                                ? AppColors.accent
                                : Colors.transparent,
                            foregroundColor: Colors.white,
                            side: const BorderSide(
                              color: AppColors.accent,
                              width: 1.5,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(joined ? '✓ Apuntado' : 'Apuntarme'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: SizedBox(
                      height: 44,
                      child: OutlinedButton(
                        onPressed: onOpen,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                          side: const BorderSide(color: Color(0xFF3A404B)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('Ver quedada ›'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
