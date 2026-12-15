import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// En qué punto está la grabación.
enum RecorderState {
  /// Aún no se ha pulsado «Iniciar».
  idle,

  /// Grabando: cada posición nueva alarga la línea y suma kilómetros.
  recording,

  /// Pausa (café): no suma tiempo ni kilómetros.
  paused,

  /// Fin del día: la etapa queda cerrada hasta «Iniciar día nuevo».
  sleeping,
}

/// Tipo de parada marcada en el mapa.
enum StopType { pause, sleep }

/// Parada: dónde y cuándo se pulsó «Pausar» o «Dormir».
class RideStopMark {
  RideStopMark(this.type, this.point, this.startedAt);

  final StopType type;
  final LatLng point;
  final DateTime startedAt;
  DateTime? endedAt;
}

/// Un tramo continuo de línea. Cada reanudación empieza uno nuevo para que
/// la línea no salte en recto si el móvil se movió durante la pausa.
class RideSegment {
  RideSegment(this.day);

  /// Día del viaje (1, 2, 3…): da el color de la línea.
  final int day;
  final List<LatLng> points = [];
}

/// Un punto GPS que llega del móvil (o de los tests).
class GpsFix {
  const GpsFix(
    this.lat,
    this.lng, {
    this.accuracy = 5,
    this.altitude,
    this.speedKmh,
    DateTime? at,
  }) : _at = at;

  final double lat;
  final double lng;

  /// Precisión en metros.
  final double accuracy;
  final double? altitude;
  final double? speedKmh;
  final DateTime? _at;
  DateTime get at => _at ?? DateTime.now();

  factory GpsFix.fromPosition(Position p) => GpsFix(
    p.latitude,
    p.longitude,
    accuracy: p.accuracy,
    altitude: p.altitude,
    speedKmh: p.speed >= 0 ? p.speed * 3.6 : null,
    at: p.timestamp,
  );
}

/// Colores de la línea por día: el primero naranja, luego uno distinto cada día.
const List<Color> dayColors = [
  Color(0xFFFF7A2F), // naranja
  Color(0xFF3FA9F5), // azul
  Color(0xFF3CCB7F), // verde
  Color(0xFFB57BFF), // morado
  Color(0xFFFFC93C), // amarillo
  Color(0xFFFF5C8A), // rosa
];

Color dayColor(int day) => dayColors[(day - 1) % dayColors.length];

/// Graba un recorrido: estado, tramos de línea, paradas, kilómetros y tiempo
/// en marcha. Avisa de cada cambio a la pantalla (ChangeNotifier).
class RideRecorder extends ChangeNotifier {
  RideRecorder({
    required Stream<GpsFix> Function() positions,
    DateTime Function()? clock,
  }) : _positions = positions,
       _clock = clock ?? DateTime.now;

  final Stream<GpsFix> Function() _positions;
  final DateTime Function() _clock;
  StreamSubscription<GpsFix>? _sub;

  RecorderState state = RecorderState.idle;
  int day = 1;
  final List<RideSegment> segments = [];
  final List<RideStopMark> stops = [];

  /// Kilómetros por día (índice 0 = día 1).
  final List<double> _dayMeters = [0];

  /// Última posición conocida (aunque esté en pausa), para el punto del mapa.
  LatLng? current;
  double? altitude;
  DateTime? startedAt;
  DateTime? endedAt;

  /// Tiempo en marcha de tramos ya cerrados, por día, + inicio del actual.
  final List<Duration> _dayTime = [Duration.zero];
  DateTime? _runningSince;

  /// Cuándo empezó y acabó cada día (índice 0 = día 1).
  final List<DateTime> dayStarts = [];
  final List<DateTime?> dayEnds = [];

  /// Errores del GPS (para enseñarlos en pantalla).
  Object? gpsError;

  double get meters => _dayMeters.fold(0, (a, b) => a + b);
  double get km => meters / 1000;
  double dayKm(int d) => d <= _dayMeters.length ? _dayMeters[d - 1] / 1000 : 0;
  int get days => day;

  Duration get movingTime {
    final closed = _dayTime.fold(Duration.zero, (a, b) => a + b);
    final since = _runningSince;
    return since == null ? closed : closed + _clock().difference(since);
  }

  /// Tiempo en marcha de un día ya cerrado (o en curso).
  Duration dayMovingTime(int d) {
    var t = _dayTime[d - 1];
    final since = _runningSince;
    if (d == day && since != null) t += _clock().difference(since);
    return t;
  }

  /// Tramos de un día.
  Iterable<RideSegment> daySegments(int d) => segments.where((s) => s.day == d);

  /// Velocidad media en marcha (km/h).
  double? get avgSpeedKmh {
    final h = movingTime.inMilliseconds / 3600000;
    return h < 1 / 360 ? null : km / h; // menos de 10 s: sin media
  }

  double? _maxSpeed;
  double? get maxSpeedKmh => _maxSpeed;

  int get pauseCount => stops.where((s) => s.type == StopType.pause).length;

  /// Tras volver a abrir la app grabando: el primer punto nuevo empieza un
  /// tramo aparte y suma en línea recta lo recorrido con la app cerrada.
  LatLng? _gapFrom;

  /// ¿Ya se pulsó «Finalizar»? (queda guardar, publicar o descartar).
  bool get finished => endedAt != null;

  /// Todo lo grabado, para guardarlo en el móvil y no perderlo si se cierra
  /// la app.
  Map<String, dynamic> toJson() {
    List<double> ll(LatLng p) => [p.latitude, p.longitude];
    String? t(DateTime? d) => d?.toIso8601String();
    return {
      'v': 1,
      'state': state.name,
      'day': day,
      'segments': [
        for (final s in segments)
          {
            'day': s.day,
            'points': [for (final p in s.points) ll(p)],
          },
      ],
      'stops': [
        for (final s in stops)
          {
            'type': s.type.name,
            'point': ll(s.point),
            'startedAt': t(s.startedAt),
            'endedAt': t(s.endedAt),
          },
      ],
      'dayMeters': _dayMeters,
      'dayTimeMs': [for (final d in _dayTime) d.inMilliseconds],
      'runningSince': t(_runningSince),
      'dayStarts': [for (final d in dayStarts) t(d)],
      'dayEnds': [for (final d in dayEnds) t(d)],
      'current': current == null ? null : ll(current!),
      'altitude': altitude,
      'startedAt': t(startedAt),
      'endedAt': t(endedAt),
      'maxSpeed': _maxSpeed,
    };
  }

  /// Rehace una grabación guardada con [toJson]. Si estaba grabando, el
  /// tiempo en marcha ha seguido corriendo con la app cerrada.
  factory RideRecorder.fromJson(
    Map<String, dynamic> j, {
    required Stream<GpsFix> Function() positions,
    DateTime Function()? clock,
  }) {
    LatLng ll(Object? o) {
      final l = (o as List).cast<num>();
      return LatLng(l[0].toDouble(), l[1].toDouble());
    }

    DateTime? t(Object? o) => o == null ? null : DateTime.parse(o as String);
    final r = RideRecorder(positions: positions, clock: clock);
    r.state = RecorderState.values.byName(j['state'] as String);
    r.day = j['day'] as int;
    for (final s in j['segments'] as List) {
      final m = (s as Map).cast<String, dynamic>();
      r.segments.add(
        RideSegment(m['day'] as int)
          ..points.addAll([for (final p in m['points'] as List) ll(p)]),
      );
    }
    for (final s in j['stops'] as List) {
      final m = (s as Map).cast<String, dynamic>();
      r.stops.add(
        RideStopMark(
          StopType.values.byName(m['type'] as String),
          ll(m['point']),
          t(m['startedAt'])!,
        )..endedAt = t(m['endedAt']),
      );
    }
    r._dayMeters
      ..clear()
      ..addAll([for (final x in j['dayMeters'] as List) (x as num).toDouble()]);
    r._dayTime
      ..clear()
      ..addAll([
        for (final x in j['dayTimeMs'] as List)
          Duration(milliseconds: (x as num).toInt()),
      ]);
    r._runningSince = t(j['runningSince']);
    r.dayStarts.addAll([for (final x in j['dayStarts'] as List) t(x)!]);
    r.dayEnds.addAll([for (final x in j['dayEnds'] as List) t(x)]);
    r.current = j['current'] == null ? null : ll(j['current']);
    r.altitude = (j['altitude'] as num?)?.toDouble();
    r.startedAt = t(j['startedAt']);
    r.endedAt = t(j['endedAt']);
    r._maxSpeed = (j['maxSpeed'] as num?)?.toDouble();
    if (r.state == RecorderState.recording && !r.finished) {
      r._gapFrom = r.current;
      r.segments.add(RideSegment(r.day));
    }
    return r;
  }

  void _listen() {
    _sub ??= _positions().listen(
      _onFix,
      onError: (Object e) {
        gpsError = e;
        notifyListeners();
      },
    );
  }

  void _openSegment() {
    final seg = RideSegment(day);
    final here = current;
    if (here != null) seg.points.add(here);
    segments.add(seg);
    _runningSince = _clock();
  }

  void _closeTime() {
    final since = _runningSince;
    if (since != null) _dayTime[day - 1] += _clock().difference(since);
    _runningSince = null;
  }

  void _endOpenStop() {
    if (stops.isNotEmpty && stops.last.endedAt == null) {
      stops.last.endedAt = _clock();
    }
  }

  /// Empieza a escuchar el GPS para enseñar dónde estás, sin grabar aún.
  void watch() => _listen();

  void start() {
    if (state != RecorderState.idle) return;
    startedAt = _clock();
    dayStarts.add(startedAt!);
    dayEnds.add(null);
    state = RecorderState.recording;
    _openSegment();
    _listen();
    notifyListeners();
  }

  void pause() => _stop(StopType.pause, RecorderState.paused);

  void sleep() {
    if (state != RecorderState.recording) return;
    dayEnds[day - 1] = _clock();
    _stop(StopType.sleep, RecorderState.sleeping);
  }

  void _stop(StopType type, RecorderState next) {
    if (state != RecorderState.recording) return;
    _closeTime();
    final here = current;
    if (here != null) stops.add(RideStopMark(type, here, _clock()));
    state = next;
    notifyListeners();
  }

  /// Reanudar tras una pausa (mismo día y mismo color).
  void resume() {
    if (state != RecorderState.paused) return;
    _endOpenStop();
    state = RecorderState.recording;
    _openSegment();
    notifyListeners();
  }

  /// «Iniciar día nuevo»: siguiente día, otro color.
  void startNewDay() {
    if (state != RecorderState.sleeping) return;
    _endOpenStop();
    day++;
    _dayMeters.add(0);
    _dayTime.add(Duration.zero);
    dayStarts.add(_clock());
    dayEnds.add(null);
    state = RecorderState.recording;
    _openSegment();
    notifyListeners();
  }

  /// Para la grabación. Devuelve false si no se llegó a empezar.
  bool finish() {
    if (state == RecorderState.idle) return false;
    _closeTime();
    _endOpenStop();
    endedAt = _clock();
    dayEnds[day - 1] ??= endedAt;
    _sub?.cancel();
    _sub = null;
    notifyListeners();
    return true;
  }

  /// Se ignoran los puntos imprecisos (> 35 m) y los saltos imposibles.
  void _onFix(GpsFix fix) {
    if (fix.accuracy > 35) return;
    final p = LatLng(fix.lat, fix.lng);
    gpsError = null;
    altitude = fix.altitude ?? altitude;
    final gap = _gapFrom;
    if (gap != null && state == RecorderState.recording) {
      // Lo recorrido con la app cerrada: en línea recta, sin pintar la línea.
      _gapFrom = null;
      final d = const Distance().as(LengthUnit.Meter, gap, p);
      if (d >= 3 && d < 1000000) _dayMeters[day - 1] += d;
    }
    if (state == RecorderState.recording && segments.isNotEmpty) {
      final seg = segments.last;
      if (seg.points.isEmpty) {
        seg.points.add(p);
      } else {
        final d = const Distance().as(LengthUnit.Meter, seg.points.last, p);
        // Menos de 3 m: ruido del GPS parado. Más de 2 km de golpe: salto.
        if (d >= 3 && d < 2000) {
          seg.points.add(p);
          _dayMeters[day - 1] += d;
          final v = fix.speedKmh;
          if (v != null && v < 400 && v > (_maxSpeed ?? 0)) _maxSpeed = v;
        } else if (d >= 2000) {
          // Tras un salto se empieza un tramo nuevo desde el punto bueno.
          segments.add(RideSegment(day)..points.add(p));
        }
      }
    }
    current = p;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

/// Posiciones reales del GPS. En Android usa un servicio en primer plano
/// (con notificación) para seguir grabando con la pantalla apagada.
Stream<GpsFix> gpsPositions() {
  final LocationSettings settings;
  if (defaultTargetPlatform == TargetPlatform.android) {
    settings = AndroidSettings(
      accuracy: LocationAccuracy.best,
      distanceFilter: 5,
      intervalDuration: const Duration(seconds: 2),
      foregroundNotificationConfig: const ForegroundNotificationConfig(
        notificationTitle: 'MotoVerse está grabando tu ruta',
        notificationText: 'Sigue grabando con la pantalla apagada.',
        enableWakeLock: true,
      ),
    );
  } else if (defaultTargetPlatform == TargetPlatform.iOS) {
    settings = AppleSettings(
      accuracy: LocationAccuracy.best,
      distanceFilter: 5,
      activityType: ActivityType.automotiveNavigation,
      allowBackgroundLocationUpdates: true,
      showBackgroundLocationIndicator: true,
      pauseLocationUpdatesAutomatically: false,
    );
  } else {
    settings = const LocationSettings(
      accuracy: LocationAccuracy.best,
      distanceFilter: 5,
    );
  }
  return Geolocator.getPositionStream(
    locationSettings: settings,
  ).map(GpsFix.fromPosition);
}
