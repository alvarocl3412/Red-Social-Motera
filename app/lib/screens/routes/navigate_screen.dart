import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../data/location_service.dart'
    show LocationProblem, openLocationSettings;
import '../../data/ride_recorder.dart' show GpsFix;
import '../../data/route_guide.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ride_map.dart';
import '../../widgets/ui.dart';
import '../record/record_screen.dart' show gpsPermission;

/// GPS para guiar: también con la pantalla apagada (servicio en primer plano
/// con notificación), cada segundo.
Stream<GpsFix> navigationPositions() {
  final LocationSettings settings;
  if (defaultTargetPlatform == TargetPlatform.android) {
    settings = AndroidSettings(
      accuracy: LocationAccuracy.best,
      distanceFilter: 3,
      intervalDuration: const Duration(seconds: 1),
      foregroundNotificationConfig: const ForegroundNotificationConfig(
        notificationTitle: 'MotoVerse te está guiando',
        notificationText: 'Sigue la ruta con las indicaciones de voz.',
        enableWakeLock: true,
      ),
    );
  } else if (defaultTargetPlatform == TargetPlatform.iOS) {
    settings = AppleSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 3,
      activityType: ActivityType.automotiveNavigation,
      allowBackgroundLocationUpdates: true,
      showBackgroundLocationIndicator: true,
      pauseLocationUpdatesAutomatically: false,
    );
  } else {
    settings = const LocationSettings(
      accuracy: LocationAccuracy.best,
      distanceFilter: 3,
    );
  }
  return Geolocator.getPositionStream(
    locationSettings: settings,
  ).map(GpsFix.fromPosition);
}

/// Voz del móvil en español.
class _Voice {
  FlutterTts? _tts;

  Future<void> say(String text) async {
    try {
      if (_tts == null) {
        final t = FlutterTts();
        await t.setLanguage('es-ES');
        await t.setSpeechRate(0.5);
        await t.setVolume(1);
        _tts = t;
      }
      await _tts!.stop();
      await _tts!.speak(text);
    } catch (_) {
      // Sin voz: quedan las indicaciones en pantalla.
    }
  }

  Future<void> stop() async {
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}

/// «Empezar ruta»: te guía por el trazado de la ruta dentro de la app, con
/// el mapa siguiéndote, el próximo giro arriba y avisos de voz. Solo usa el
/// trazado (sin servicios de rutas): si te sales te avisa para volver a la
/// línea, pero no busca otro camino.
class NavigateScreen extends StatefulWidget {
  const NavigateScreen({super.key, required this.name, required this.points});

  final String name;
  final List<LatLng> points;

  /// Los tests los sustituyen.
  static Stream<GpsFix> Function() positions = navigationPositions;
  static Future<LocationProblem?> Function() permission = gpsPermission;
  static Future<void> Function(String text)? speak;
  static Future<void> Function(bool on) keepAwake = _keepAwake;

  static Future<void> _keepAwake(bool on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } catch (_) {}
  }

  @override
  State<NavigateScreen> createState() => _NavigateScreenState();
}

/// Tipos de giro que se dicen en voz alta (los leves solo salen en pantalla,
/// para no hablar en cada curva suave).
const _spoken = {
  TurnKind.right,
  TurnKind.left,
  TurnKind.sharpRight,
  TurnKind.sharpLeft,
  TurnKind.uTurn,
  TurnKind.roundabout,
};

class _NavigateScreenState extends State<NavigateScreen> {
  late final RouteGuide _guide = RouteGuide(widget.points);
  final _map = MapController();
  final _voice = _Voice();
  StreamSubscription<GpsFix>? _sub;

  LocationProblem? _gpsProblem;
  bool _waitingGps = true;
  LatLng? _raw;
  GuideFix? _fix;
  double _off = 0;

  /// Aún no has llegado a la línea de la ruta.
  bool _approaching = true;
  bool _offRoute = false;
  bool _arrived = false;
  double _speedKmh = 0;
  bool _follow = true;
  bool _muted = false;
  bool _mapReady = false;

  /// Avisos ya dichos de cada indicación: 1 = el de lejos, 2 = el de cerca.
  final Map<int, int> _said = {};

  @override
  void initState() {
    super.initState();
    NavigateScreen.keepAwake(true);
    _start();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _voice.stop();
    NavigateScreen.keepAwake(false);
    super.dispose();
  }

  Future<void> _say(String text) async {
    if (_muted) return;
    final s = NavigateScreen.speak;
    if (s != null) return s(text);
    return _voice.say(text);
  }

  Future<void> _start() async {
    final problem = await NavigateScreen.permission();
    if (!mounted) return;
    if (problem != null) {
      setState(() => _gpsProblem = problem);
      return;
    }
    setState(() => _gpsProblem = null);
    _say(
      'Empezamos la ruta ${widget.name}. '
      '${distanceSpoken(_guide.totalM)} en total.',
    );
    _sub = NavigateScreen.positions().listen(
      _onFix,
      onError: (_) {
        if (mounted) setState(() => _gpsProblem = LocationProblem.unavailable);
      },
    );
  }

  void _onFix(GpsFix g) {
    if (!mounted || _arrived) return;
    final p = LatLng(g.lat, g.lng);
    final f = _guide.locate(p, near: _fix?.index);
    final wasOff = _offRoute;
    final wasApproaching = _approaching;
    _raw = p;
    _off = f.offM;
    _waitingGps = false;
    if (g.speedKmh != null) {
      // Suavizado para que la hora de llegada no salte.
      _speedKmh = _speedKmh == 0
          ? g.speedKmh!
          : _speedKmh * .8 + g.speedKmh! * .2;
    }
    if (_approaching) {
      if (f.offM <= 40) {
        _approaching = false;
        _fix = f;
      }
    } else {
      // Con margen para que no cambie a cada momento.
      if (!_offRoute && f.offM > 50 && g.accuracy < 40) _offRoute = true;
      if (_offRoute && f.offM < 30) _offRoute = false;
      if (!_offRoute) _fix = f;
    }
    if (wasApproaching && !_approaching) {
      _say('Ya estás en la ruta.');
    } else if (!wasOff && _offRoute) {
      _say('Te has salido de la ruta. Vuelve a la línea naranja.');
    } else if (wasOff && !_offRoute) {
      _say('Has vuelto a la ruta.');
    }
    final fix = _fix;
    if (fix != null && !_offRoute) {
      if (fix.alongM >= _guide.totalM - 25) {
        _arrived = true;
        _sub?.cancel();
        _say('Has llegado al final de la ruta.');
      } else {
        _announce(fix.alongM);
      }
    }
    setState(() {});
    _moveCamera();
  }

  void _announce(double along) {
    final next = _guide.nextManeuver(along);
    final i = _guide.maneuvers.indexOf(next);
    final dist = next.atM - along;
    final ms = math.max(_speedKmh / 3.6, 8.0);
    final far = math.max(250.0, ms * 20);
    final near = math.max(50.0, ms * 5);
    final stage = _said[i] ?? 0;
    if (next.kind == TurnKind.arrive) {
      if (stage < 1 && dist <= far && dist > near) {
        _said[i] = 1;
        _say('En ${distanceSpoken(dist)}, llegas al final de la ruta.');
      }
      return;
    }
    if (!_spoken.contains(next.kind)) return;
    if (stage < 1 && dist <= far && dist > near * 1.6) {
      _said[i] = 1;
      _say('En ${distanceSpoken(dist)}, ${_lower(next.text)}.');
    } else if (stage < 2 && dist <= near) {
      _said[i] = 2;
      final then = _guide.after(next);
      final soon =
          then != null &&
          then.kind != TurnKind.arrive &&
          _spoken.contains(then.kind) &&
          then.atM - next.atM < 150;
      _said[i + 1] = soon ? 1 : (_said[i + 1] ?? 0);
      _say(
        soon
            ? '${next.text}, y después ${_lower(then.text)}.'
            : '${next.text}.',
      );
    }
  }

  static String _lower(String s) =>
      s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);

  LatLng? get _me => _fix != null && !_offRoute ? _fix!.snapped : _raw;

  void _moveCamera() {
    final me = _me;
    if (!_follow || !_mapReady || me == null) return;
    final heading = _fix != null && !_offRoute ? _fix!.bearing : 0.0;
    try {
      _map.moveAndRotate(me, 17, -heading);
    } catch (_) {}
  }

  Future<void> _exit() async {
    if (_arrived) {
      Navigator.of(context).pop();
      return;
    }
    final ok = await confirmAction(
      context,
      title: '¿Terminar la navegación?',
      message: 'Dejarás de recibir las indicaciones de esta ruta.',
      confirm: 'Terminar',
      danger: false,
    );
    if (ok && mounted) Navigator.of(context).pop();
  }

  IconData _icon(Maneuver m) => switch (m.kind) {
    TurnKind.straight => Icons.straight,
    TurnKind.slightRight => Icons.turn_slight_right,
    TurnKind.right => Icons.turn_right,
    TurnKind.sharpRight => Icons.turn_sharp_right,
    TurnKind.slightLeft => Icons.turn_slight_left,
    TurnKind.left => Icons.turn_left,
    TurnKind.sharpLeft => Icons.turn_sharp_left,
    TurnKind.uTurn => Icons.u_turn_left,
    TurnKind.roundabout => switch (m.exitKind) {
      TurnKind.left || TurnKind.sharpLeft => Icons.roundabout_left,
      _ => Icons.roundabout_right,
    },
    TurnKind.arrive => Icons.sports_score,
  };

  String get _eta {
    final remaining = _guide.totalM - (_fix?.alongM ?? 0);
    final kmh = _speedKmh > 15 ? _speedKmh : 45.0;
    final at = DateTime.now().add(
      Duration(seconds: (remaining / (kmh / 3.6)).round()),
    );
    final hh = at.hour.toString().padLeft(2, '0');
    final mm = at.minute.toString().padLeft(2, '0');
    return '${distanceText(remaining)} · llegada $hh:$mm';
  }

  Widget _banner(BuildContext context) {
    final String big;
    final String small;
    IconData icon;
    Color color = AppColors.accent;
    String? then;
    if (_gpsProblem != null) {
      icon = Icons.location_off;
      big = 'Sin GPS';
      small = switch (_gpsProblem!) {
        LocationProblem.serviceOff => 'Activa la ubicación del móvil.',
        LocationProblem.denied ||
        LocationProblem.deniedForever => 'MotoVerse necesita tu ubicación.',
        LocationProblem.unavailable => 'No se encuentra el GPS.',
      };
    } else if (_waitingGps) {
      icon = Icons.gps_not_fixed;
      big = 'Buscando GPS…';
      small = widget.name;
    } else if (_arrived) {
      icon = Icons.sports_score;
      big = '¡Has llegado!';
      small = 'Fin de la ruta ${widget.name}';
    } else if (_approaching) {
      icon = Icons.near_me;
      big = distanceText(_off);
      small = 'Ve hasta la ruta (la línea naranja)';
    } else if (_offRoute) {
      icon = Icons.wrong_location;
      color = const Color(0xFFD64545);
      big = 'Fuera de ruta';
      small = 'Vuelve a la línea naranja · ${distanceText(_off)}';
    } else {
      final along = _fix!.alongM;
      final next = _guide.nextManeuver(along);
      icon = _icon(next);
      big = distanceText(math.max(0, next.atM - along));
      small = next.text;
      final after = _guide.after(next);
      if (after != null && after.atM - next.atM < 300) {
        then = 'Después: ${_lower(after.text)}';
      }
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 10)],
      ),
      child: Row(
        children: [
          Icon(icon, size: 52, color: Colors.white),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  big,
                  style: titleStyle(context, 30).copyWith(color: Colors.white),
                ),
                Text(
                  small,
                  style: bodyStyle(
                    context,
                    16,
                    weight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                if (then != null)
                  Text(
                    then,
                    style: bodyStyle(context, 13, color: Colors.white70),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = _me;
    final done = _fix == null
        ? const <LatLng>[]
        : _guide.points.sublist(0, _fix!.index + 1);
    final next = _fix == null || _offRoute || _arrived
        ? null
        : _guide.nextManeuver(_fix!.alongM);
    final heading = _fix?.bearing ?? 0;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _exit();
      },
      child: Scaffold(
        body: Stack(
          children: [
            FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: _guide.start,
                initialZoom: 16,
                backgroundColor: const Color(0xFFE8E4DC),
                onMapReady: () {
                  _mapReady = true;
                  _moveCamera();
                },
                onPositionChanged: (_, hasGesture) {
                  if (hasGesture && _follow) setState(() => _follow = false);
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
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: _guide.points,
                      strokeWidth: 11,
                      color: Colors.black.withValues(alpha: .35),
                    ),
                    Polyline(
                      points: _guide.points,
                      strokeWidth: 8,
                      color: AppColors.accent,
                    ),
                    if (done.length > 1)
                      Polyline(
                        points: done,
                        strokeWidth: 8,
                        color: const Color(0xFF9AA0AA),
                      ),
                  ],
                ),
                MarkerLayer(
                  markers: [
                    if (next != null && next.kind != TurnKind.arrive)
                      Marker(
                        point: next.point,
                        width: 30,
                        height: 30,
                        rotate: true,
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppColors.accent,
                              width: 3,
                            ),
                          ),
                          child: Icon(
                            _icon(next),
                            size: 17,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                    Marker(
                      point: _guide.points.last,
                      width: 34,
                      height: 34,
                      rotate: true,
                      child: const Icon(
                        Icons.sports_score,
                        color: Colors.black87,
                        size: 30,
                      ),
                    ),
                    if (me != null)
                      Marker(
                        point: me,
                        width: 46,
                        height: 46,
                        child: Transform.rotate(
                          angle: heading * math.pi / 180,
                          child: Container(
                            decoration: BoxDecoration(
                              color: AppColors.accent,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 3),
                              boxShadow: const [
                                BoxShadow(color: Colors.black38, blurRadius: 6),
                              ],
                            ),
                            child: const Icon(
                              Icons.navigation,
                              color: Colors.white,
                              size: 26,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            SafeArea(
              child: Column(
                children: [
                  _banner(context),
                  if (_gpsProblem != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: FilledButton(
                        onPressed: () async {
                          await openLocationSettings(_gpsProblem!);
                          if (mounted) _start();
                        },
                        child: const Text('Dar permiso de ubicación'),
                      ),
                    ),
                  const Spacer(),
                  if (!_follow && me != null)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 14, bottom: 10),
                        child: FloatingActionButton.extended(
                          heroTag: 'recenter',
                          backgroundColor: AppColors.surface,
                          foregroundColor: AppColors.textPrimary,
                          onPressed: () {
                            setState(() => _follow = true);
                            _moveCamera();
                          },
                          icon: const Icon(Icons.navigation),
                          label: const Text('Centrar'),
                        ),
                      ),
                    ),
                  Container(
                    margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: const [
                        BoxShadow(color: Colors.black45, blurRadius: 10),
                      ],
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _arrived ? 'Ruta terminada' : _eta,
                                style: bodyStyle(
                                  context,
                                  16,
                                  weight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                widget.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: bodyStyle(
                                  context,
                                  13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: _muted ? 'Activar la voz' : 'Silenciar',
                          onPressed: () {
                            setState(() => _muted = !_muted);
                            if (_muted) _voice.stop();
                          },
                          icon: Icon(
                            _muted ? Icons.volume_off : Icons.volume_up,
                          ),
                        ),
                        const SizedBox(width: 4),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: _arrived
                                ? AppColors.accent
                                : const Color(0xFFD64545),
                          ),
                          onPressed: _exit,
                          child: Text(_arrived ? 'Cerrar' : 'Terminar'),
                        ),
                      ],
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
