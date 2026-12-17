import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';

import '../../data/garage_service.dart';
import '../../data/location_service.dart'
    show LocationProblem, openLocationSettings;
import '../../data/ride_draft.dart';
import '../../data/ride_recorder.dart';
import '../../data/session.dart';
import '../../data/users_service.dart' show thousands;
import '../../theme/app_theme.dart';
import '../../widgets/ride_map.dart';
import '../../widgets/ui.dart';
import 'ride_summary_screen.dart';

/// Pide permiso de ubicación. Devuelve null si se puede usar el GPS.
Future<LocationProblem?> gpsPermission() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return LocationProblem.serviceOff;
    }
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) {
      p = await Geolocator.requestPermission();
    }
    if (p == LocationPermission.denied) return LocationProblem.denied;
    if (p == LocationPermission.deniedForever) {
      return LocationProblem.deniedForever;
    }
    return null;
  } catch (_) {
    return LocationProblem.unavailable;
  }
}

/// 3 · Grabar ruta: mapa real con la línea del GPS, Iniciar → Pausar /
/// Dormir / Finalizar, y elegir moto.
class RecordScreen extends StatefulWidget {
  const RecordScreen({super.key, this.draft});

  /// Grabación guardada en el móvil (ver [RideDraft]) para seguir con ella.
  final Map<String, dynamic>? draft;

  /// Los tests cambian el GPS y el permiso.
  static Stream<GpsFix> Function() positions = gpsPositions;
  static Future<LocationProblem?> Function() permission = gpsPermission;

  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen>
    with WidgetsBindingObserver {
  late final RideRecorder _rec = _recorder()..addListener(_onChange);

  RideRecorder _recorder() {
    final ride = widget.draft?['ride'];
    if (ride is Map<String, dynamic>) {
      try {
        return RideRecorder.fromJson(ride, positions: RecordScreen.positions);
      } catch (e) {
        debugPrint('Grabación guardada ilegible: $e');
      }
    }
    return RideRecorder(positions: RecordScreen.positions);
  }

  /// Guardado en el móvil: al momento si cambia el estado, y como mucho cada
  /// 10 s mientras llegan puntos del GPS.
  DateTime? _savedAt;
  RecorderState? _savedState;
  bool _dropped = false;

  bool _bikesLoaded = false;

  Map<String, dynamic> get _draft => {
    'ride': _rec.toJson(),
    'bikeId': _bikesLoaded ? _bike?.id : widget.draft?['bikeId'],
  };

  Future<void> _persist({bool now = false}) async {
    if (_dropped || _rec.state == RecorderState.idle) return;
    final t = DateTime.now();
    if (!now &&
        _savedState == _rec.state &&
        _savedAt != null &&
        t.difference(_savedAt!) < const Duration(seconds: 10)) {
      return;
    }
    _savedAt = t;
    _savedState = _rec.state;
    await RideDraft.save(_draft);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _persist(now: true);
  }

  final _map = MapController();
  bool _mapReady = false;
  bool _follow = true;
  Timer? _tick;
  LocationProblem? _gpsProblem;
  bool _checking = true;

  List<Motorcycle> _bikes = [];
  Motorcycle? _bike;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkGps();
    _loadBikes();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_rec.state == RecorderState.recording && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _rec.dispose();
    super.dispose();
  }

  Future<void> _checkGps() async {
    setState(() => _checking = true);
    final problem = await RecordScreen.permission();
    if (!mounted) return;
    setState(() {
      _gpsProblem = problem;
      _checking = false;
    });
    if (problem == null) _rec.watch();
  }

  Future<void> _loadBikes() async {
    try {
      final me = await Session.me();
      final bikes = await GarageApi.list(me.id);
      if (!mounted) return;
      final draftBike = widget.draft?['bikeId'];
      setState(() {
        _bikesLoaded = true;
        _bikes = bikes;
        _bike = widget.draft != null
            ? bikes.where((b) => b.id == draftBike).firstOrNull
            : bikes.where((b) => b.isMain).firstOrNull ?? bikes.firstOrNull;
      });
    } catch (_) {
      // Sin garaje: se graba sin moto.
    }
  }

  void _onChange() {
    if (!mounted) return;
    _persist();
    final here = _rec.current;
    if (_follow && _mapReady && here != null) {
      _map.move(here, _map.camera.zoom);
    }
    setState(() {});
  }

  void _recenter() {
    setState(() => _follow = true);
    final here = _rec.current;
    if (_mapReady && here != null) _map.move(here, 16);
  }

  void _start() {
    if (_gpsProblem != null) {
      _checkGps();
      return;
    }
    _rec.start();
  }

  Future<void> _finish() async {
    final ok = await confirmAction(
      context,
      title: '¿Terminar la ruta?',
      message: 'Se para la grabación y podrás guardarla o publicarla.',
      confirm: 'Finalizar',
      danger: false,
    );
    if (!ok || !mounted) return;
    _rec.removeListener(_onChange);
    _rec.finish();
    await _persist(now: true);
    _dropped = true; // desde aquí la guarda el resumen
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => RideSummaryScreen(ride: _rec, bike: _bike),
      ),
    );
  }

  Future<void> _leave() async {
    final ok = await confirmAction(
      context,
      title: '¿Salir sin guardar?',
      message: 'Se perderá lo que llevas grabado.',
      confirm: 'Salir',
    );
    if (!ok || !mounted) return;
    _dropped = true;
    await RideDraft.clear();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _pickMoto() async {
    const none = 'none';
    final picked = await showRSheet<String>(
      context,
      title: '¿Con qué moto vas?',
      heightFactor: .55,
      builder: (ctx) => ListView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Text(
              'Los kilómetros de esta ruta se suman a la moto que elijas.',
              style: bodyStyle(ctx, 13, color: AppColors.textSecondary),
            ),
          ),
          for (final b in _bikes)
            _SheetOption(
              icon: Icons.two_wheeler,
              title: b.name,
              subtitle: [
                if (b.isMain) 'Principal',
                '${thousands(b.odometerKm)} km',
              ].join(' · '),
              selected: b.id == _bike?.id,
              onTap: () => Navigator.of(ctx).pop(b.id),
            ),
          _SheetOption(
            icon: Icons.block,
            title: 'Sin moto',
            subtitle: 'Los km solo cuentan en tu perfil',
            selected: _bike == null,
            onTap: () => Navigator.of(ctx).pop(none),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    setState(
      () => _bike = picked == none
          ? null
          : _bikes.firstWhere((b) => b.id == picked),
    );
    _persist(now: true);
  }

  String get _status => switch (_rec.state) {
    RecorderState.idle => 'Listo para grabar',
    RecorderState.recording => 'Grabando',
    RecorderState.paused => 'En pausa',
    RecorderState.sleeping => 'Durmiendo · fin del día ${_rec.day}',
  };

  String get _hint => switch (_rec.state) {
    RecorderState.idle =>
      _gpsProblem != null
          ? _gpsText(_gpsProblem!)
          : 'Pulsa Iniciar cuando vayas a salir.',
    RecorderState.recording =>
      'Sigue grabando con la pantalla apagada. Al terminar puedes publicarla.',
    RecorderState.paused => 'Pausa marcada con un café en el mapa.',
    RecorderState.sleeping =>
      'Día ${_rec.day} cerrado. Mañana sigues el viaje con otro color.',
  };

  String _gpsText(LocationProblem p) => switch (p) {
    LocationProblem.serviceOff => 'Activa la ubicación del móvil para grabar.',
    LocationProblem.denied => 'MotoVerse necesita tu ubicación para grabar.',
    LocationProblem.deniedForever =>
      'Permite la ubicación a MotoVerse en los ajustes para grabar.',
    LocationProblem.unavailable => 'No se encuentra el GPS.',
  };

  @override
  Widget build(BuildContext context) {
    final state = _rec.state;
    final t = _rec.movingTime.inSeconds;
    String two(int n) => n.toString().padLeft(2, '0');
    final time = '${t ~/ 3600}:${two(t % 3600 ~/ 60)}:${two(t % 60)}';
    final avg = _rec.avgSpeedKmh;
    final alt = _rec.altitude;
    final dot = switch (state) {
      RecorderState.recording => AppColors.accent,
      RecorderState.idle => AppColors.textSecondary,
      _ => const Color(0xFFFFC93C),
    };

    return PopScope(
      canPop: state == RecorderState.idle,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        body: Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RideMap(
                    controller: _map,
                    segments: _rec.segments,
                    stops: _rec.stops,
                    current: _rec.current,
                    onReady: () {
                      _mapReady = true;
                      final here = _rec.current;
                      if (here != null) _map.move(here, 16);
                    },
                    onUserMove: () {
                      if (_follow) setState(() => _follow = false);
                    },
                  ),
                  if (!_follow && _rec.current != null)
                    Positioned(
                      right: 12,
                      bottom: 36,
                      child: FloatingActionButton.small(
                        heroTag: 'recenter',
                        tooltip: 'Centrar en mi posición',
                        backgroundColor: AppColors.background,
                        foregroundColor: AppColors.accent,
                        onPressed: _recenter,
                        child: const Icon(Icons.my_location),
                      ),
                    ),
                  if (_rec.current == null && _gpsProblem == null)
                    Center(
                      child: _Pill(
                        text: _checking
                            ? 'Comprobando el GPS…'
                            : 'Buscando señal GPS…',
                        muted: true,
                      ),
                    ),
                  SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 12, 0),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          RBackButton(
                            background: AppColors.background.withValues(
                              alpha: .85,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: _Pill(dot: dot, text: _status),
                          ),
                          const Spacer(),
                          if (_rec.day > 1 || state == RecorderState.sleeping)
                            _Pill(
                              dot: dayColor(_rec.day),
                              text: 'Día ${_rec.day}',
                              muted: true,
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              decoration: const BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: LayoutBuilder(
                builder: (context, c) {
                  final side = sidePadding(c.maxWidth, base: 20);
                  final compact = MediaQuery.sizeOf(context).height < 700;
                  final h = compact ? 52.0 : 58.0;
                  return Padding(
                    padding: EdgeInsets.fromLTRB(
                      side,
                      compact ? 12 : 18,
                      side,
                      0,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _rec.km.toStringAsFixed(1).replaceAll('.', ','),
                          textAlign: TextAlign.center,
                          style: titleStyle(
                            context,
                            compact ? 48 : 60,
                          ).copyWith(height: 1),
                        ),
                        Text(
                          'kilómetros',
                          textAlign: TextAlign.center,
                          style: bodyStyle(
                            context,
                            13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        SizedBox(height: compact ? 8 : 12),
                        Row(
                          children: [
                            _Stat(time, 'tiempo'),
                            _Stat(
                              avg == null ? '–' : '${avg.round()} km/h',
                              'media',
                            ),
                            _Stat(
                              alt == null ? '–' : '${thousands(alt.round())} m',
                              'altitud',
                            ),
                          ],
                        ),
                        SizedBox(height: compact ? 8 : 12),
                        _bikeRow(context),
                        SizedBox(height: compact ? 8 : 12),
                        _buttons(h),
                        const SizedBox(height: 8),
                        Text(
                          _hint,
                          textAlign: TextAlign.center,
                          style: bodyStyle(
                            context,
                            12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        if (state == RecorderState.idle &&
                            _gpsProblem != null &&
                            _gpsProblem != LocationProblem.unavailable)
                          TextButton(
                            onPressed: () => openLocationSettings(_gpsProblem!),
                            child: const Text('Abrir ajustes'),
                          ),
                        SizedBox(
                          height:
                              MediaQuery.paddingOf(context).bottom +
                              (compact ? 8 : 14),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buttons(double h) {
    Widget main(String label, IconData icon, VoidCallback onTap) =>
        PrimaryButton(label: label, icon: icon, height: h, onPressed: onTap);
    Widget other(String label, IconData icon, VoidCallback onTap) =>
        SecondaryButton(
          label: label,
          icon: icon,
          height: h,
          padding: 8,
          borderColor: RColors.disabled,
          onPressed: onTap,
        );
    final finish = other('Finalizar', Icons.flag_outlined, _finish);
    final row = switch (_rec.state) {
      RecorderState.idle => [
        Expanded(
          child: main(
            _gpsProblem == null ? 'Iniciar' : 'Reintentar GPS',
            Icons.play_arrow_rounded,
            _start,
          ),
        ),
      ],
      RecorderState.recording => [
        Expanded(child: main('Pausar', Icons.pause_rounded, _rec.pause)),
        const SizedBox(width: 8),
        Expanded(child: other('Dormir', Icons.hotel_outlined, _rec.sleep)),
        const SizedBox(width: 8),
        Expanded(child: finish),
      ],
      RecorderState.paused => [
        Expanded(
          child: main('Reanudar', Icons.play_arrow_rounded, _rec.resume),
        ),
        const SizedBox(width: 10),
        Expanded(child: finish),
      ],
      RecorderState.sleeping => [
        Expanded(
          flex: 3,
          child: main(
            'Iniciar día nuevo',
            Icons.wb_sunny_outlined,
            _rec.startNewDay,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(flex: 2, child: finish),
      ],
    };
    return Row(children: row);
  }

  Widget _bikeRow(BuildContext context) {
    final bike = _bike;
    return Material(
      color: RColors.sheet,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: RColors.inputBorder),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _pickMoto,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: RColors.accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.two_wheeler,
                  color: AppColors.accent,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bike?.name ?? 'Sin moto',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: bodyStyle(context, 15, weight: FontWeight.w600),
                    ),
                    Text(
                      bike == null
                          ? 'Esta ruta no suma km a ninguna moto'
                          : [
                              if (bike.isMain) 'Principal',
                              '${thousands(bike.odometerKm)} km',
                            ].join(' · '),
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
              Text(
                'Cambiar ›',
                style: bodyStyle(
                  context,
                  13,
                  color: AppColors.accent,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, style: titleStyle(context, 22)),
        ),
        Text(
          label,
          style: bodyStyle(context, 12, color: AppColors.textSecondary),
        ),
      ],
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, this.dot, this.muted = false});
  final String text;
  final Color? dot;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.background.withValues(alpha: .85),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot != null) ...[
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: bodyStyle(
                context,
                13,
                weight: muted ? FontWeight.w400 : FontWeight.w600,
                color: muted ? AppColors.textSecondary : AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Row used in the stop and bike sheets.
class _SheetOption extends StatelessWidget {
  const _SheetOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFF1F2228) : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: RColors.accentSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: AppColors.accent, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: bodyStyle(context, 15, weight: FontWeight.w600),
                      ),
                      Text(
                        subtitle,
                        style: bodyStyle(
                          context,
                          13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  const Icon(Icons.check_circle, color: AppColors.accent),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
