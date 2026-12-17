import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Tipo de indicación.
enum TurnKind {
  straight,
  slightRight,
  right,
  sharpRight,
  slightLeft,
  left,
  sharpLeft,
  uTurn,
  roundabout,
  arrive,
}

/// Una indicación sobre el trazado: qué hacer y a cuántos metros del
/// principio de la ruta.
class Maneuver {
  const Maneuver(this.kind, this.atM, this.point, {this.exitAngle = 0});

  final TurnKind kind;

  /// Metros desde el principio de la ruta.
  final double atM;
  final LatLng point;

  /// En las rotondas: hacia dónde sales (grados, + derecha, − izquierda).
  final double exitAngle;

  /// Hacia dónde se sale de una rotonda, como un giro normal.
  TurnKind get exitKind => turnKindFor(exitAngle);

  /// Texto corto: «Gira a la derecha», «En la rotonda, sigue recto»…
  String get text => switch (kind) {
    TurnKind.roundabout => switch (exitKind) {
      TurnKind.straight ||
      TurnKind.slightLeft ||
      TurnKind.slightRight => 'En la rotonda, sigue recto',
      TurnKind.right ||
      TurnKind.sharpRight => 'En la rotonda, sal a la derecha',
      TurnKind.left ||
      TurnKind.sharpLeft => 'En la rotonda, sal a la izquierda',
      _ => 'En la rotonda, da la vuelta',
    },
    _ => turnText(kind),
  };
}

String turnText(TurnKind k) => switch (k) {
  TurnKind.straight => 'Sigue recto',
  TurnKind.slightRight => 'Ligeramente a la derecha',
  TurnKind.right => 'Gira a la derecha',
  TurnKind.sharpRight => 'Gira muy cerrado a la derecha',
  TurnKind.slightLeft => 'Ligeramente a la izquierda',
  TurnKind.left => 'Gira a la izquierda',
  TurnKind.sharpLeft => 'Gira muy cerrado a la izquierda',
  TurnKind.uTurn => 'Da la vuelta',
  TurnKind.roundabout => 'Rotonda',
  TurnKind.arrive => 'Has llegado al final de la ruta',
};

/// Grados (+ derecha, − izquierda) → tipo de giro.
TurnKind turnKindFor(double a) {
  final m = a.abs();
  if (m < 30) return TurnKind.straight;
  if (m >= 155) return TurnKind.uTurn;
  final right = a > 0;
  if (m < 55) return right ? TurnKind.slightRight : TurnKind.slightLeft;
  if (m < 125) return right ? TurnKind.right : TurnKind.left;
  return right ? TurnKind.sharpRight : TurnKind.sharpLeft;
}

/// Dónde estás respecto a la ruta.
class GuideFix {
  const GuideFix({
    required this.alongM,
    required this.offM,
    required this.snapped,
    required this.bearing,
    required this.index,
  });

  /// Metros recorridos desde el principio de la ruta (el punto más cercano).
  final double alongM;

  /// Metros entre tú y la línea de la ruta.
  final double offM;

  /// Tu posición pegada a la línea.
  final LatLng snapped;

  /// Dirección de la ruta en ese punto (grados desde el norte).
  final double bearing;

  /// Tramo de la ruta (para buscar cerca la próxima vez).
  final int index;
}

/// Guía paso a paso sacada solo del trazado de la ruta (sin ningún servicio
/// de rutas): busca los giros y las rotondas en la forma de la línea y sigue
/// tu posición sobre ella.
class RouteGuide {
  RouteGuide._(this.points, this._x, this._y, this.cum, this.maneuvers);

  /// Separación de los puntos que se usan para medir (metros).
  static const step = 10.0;

  factory RouteGuide(List<LatLng> raw) {
    final clean = <LatLng>[];
    for (final p in raw) {
      if (clean.isEmpty ||
          clean.last.latitude != p.latitude ||
          clean.last.longitude != p.longitude) {
        clean.add(p);
      }
    }
    if (clean.length < 2) {
      throw ArgumentError('La ruta necesita al menos dos puntos');
    }
    final proj = _Projection(clean.first);
    // Quita el temblor del GPS (sobre todo parado en un semáforo) y deja
    // las esquinas, y luego pone un punto cada 10 m.
    final simple = _simplify(
      _thin(_collapseStops(clean.map(proj.to).toList()), 3),
      1,
    );
    final pts = _resample(simple, step);
    final xs = [for (final p in pts) p.x];
    final ys = [for (final p in pts) p.y];
    final cum = <double>[0];
    for (var i = 1; i < pts.length; i++) {
      cum.add(cum.last + _dist(xs[i - 1], ys[i - 1], xs[i], ys[i]));
    }
    final latlngs = [for (final p in pts) proj.from(p)];
    final man = _maneuvers(xs, ys, cum, latlngs);
    return RouteGuide._(latlngs, xs, ys, cum, man).._proj = proj;
  }

  late final _Projection _proj;

  /// Puntos de la ruta cada [step] metros.
  final List<LatLng> points;
  final List<double> _x, _y;

  /// Metros desde el principio hasta cada punto.
  final List<double> cum;

  /// Indicaciones en orden; la última es la llegada.
  final List<Maneuver> maneuvers;

  double get totalM => cum.last;
  LatLng get start => points.first;

  /// Siguiente indicación a partir de [alongM] metros.
  Maneuver nextManeuver(double alongM) => maneuvers.firstWhere(
    (m) => m.atM > alongM + 5,
    orElse: () => maneuvers.last,
  );

  /// La indicación que va después de [m] (o null si es la llegada).
  Maneuver? after(Maneuver m) {
    final i = maneuvers.indexOf(m);
    return i < 0 || i + 1 >= maneuvers.length ? null : maneuvers[i + 1];
  }

  /// Dónde estás sobre la ruta. Con [near] (el tramo de la última vez) se
  /// busca primero desde ahí hacia delante, para no saltar a otro trozo de
  /// la ruta que pase cerca (rutas en ida y vuelta o que se cruzan).
  GuideFix locate(LatLng p, {int? near}) {
    final q = _proj.to(p);
    if (near != null) {
      final lo = math.max(0, near - 20);
      final hi = math.min(_x.length - 1, near + 400);
      final f = _closest(q, lo, hi);
      if (f.offM <= 60) return f;
    }
    // Sin pista o lejos: el primer tramo que pase cerca, y si ninguno, el
    // más cercano de toda la ruta.
    var best = _closest(q, 0, _x.length - 1);
    if (best.offM <= 60) {
      for (var lo = 0; lo < _x.length - 1; lo += 200) {
        final f = _closest(q, lo, math.min(_x.length - 1, lo + 200));
        if (f.offM <= 60) {
          best = f;
          break;
        }
      }
    }
    return best;
  }

  GuideFix _closest(_Xy q, int lo, int hi) {
    var bestD = double.infinity;
    var bestI = lo;
    var bestT = 0.0;
    for (var i = lo; i < hi; i++) {
      final ax = _x[i], ay = _y[i];
      final dx = _x[i + 1] - ax, dy = _y[i + 1] - ay;
      final len2 = dx * dx + dy * dy;
      var t = len2 == 0 ? 0.0 : ((q.x - ax) * dx + (q.y - ay) * dy) / len2;
      t = t.clamp(0.0, 1.0);
      final px = ax + t * dx, py = ay + t * dy;
      final d = _dist(px, py, q.x, q.y);
      if (d < bestD) {
        bestD = d;
        bestI = i;
        bestT = t;
      }
    }
    final i = bestI;
    final sx = _x[i] + bestT * (_x[i + 1] - _x[i]);
    final sy = _y[i] + bestT * (_y[i + 1] - _y[i]);
    return GuideFix(
      alongM: cum[i] + bestT * (cum[i + 1] - cum[i]),
      offM: bestD,
      snapped: _proj.from(_Xy(sx, sy)),
      bearing: _bearing(_x[i], _y[i], _x[i + 1], _y[i + 1]),
      index: i,
    );
  }

  static List<Maneuver> _maneuvers(
    List<double> x,
    List<double> y,
    List<double> cum,
    List<LatLng> ll,
  ) {
    final n = x.length;
    // Giro en cada punto (grados, + derecha).
    final d = List<double>.filled(n, 0);
    for (var i = 1; i < n - 1; i++) {
      final b1 = _bearing(x[i - 1], y[i - 1], x[i], y[i]);
      final b2 = _bearing(x[i], y[i], x[i + 1], y[i + 1]);
      d[i] = _norm(b2 - b1);
    }
    final used = List<bool>.filled(n, false);
    final out = <Maneuver>[];

    // Rotondas (en España se gira a la izquierda dentro): mucho giro a la
    // izquierda en poco espacio, con un giro a la derecha justo al entrar.
    // Una curva de herradura no tiene ese giro a la derecha antes.
    var i = 1;
    while (i < n - 1) {
      var sum = 0.0, minSum = 0.0, minEnd = i;
      for (var j = i; j < math.min(n - 1, i + 13); j++) {
        sum += d[j];
        if (sum < minSum) {
          minSum = sum;
          minEnd = j;
        }
      }
      if (d[i] < 0 && minSum <= -100 && cum[minEnd] - cum[i] <= 90) {
        var entryRight = 0.0;
        var a = i;
        for (var k = i - 1; k >= math.max(1, i - 4); k--) {
          if (d[k] > 0) {
            entryRight += d[k];
            a = k;
          } else if (d[k] < -2) {
            break;
          }
        }
        if (entryRight >= 15) {
          var b = minEnd;
          for (var k = minEnd + 1; k < math.min(n - 1, minEnd + 5); k++) {
            if (d[k] > 0) {
              b = k;
            } else if (d[k] < -2) {
              break;
            }
          }
          var net = 0.0;
          for (var k = a; k <= b; k++) {
            net += d[k];
            used[k] = true;
          }
          out.add(
            Maneuver(TurnKind.roundabout, cum[a], ll[a], exitAngle: _norm(net)),
          );
          i = b + 1;
          continue;
        }
      }
      i++;
    }

    // Giros: suma de lo que gira la línea en 60 m; uno por curva (el punto
    // donde más gira).
    final w = List<double>.filled(n, 0);
    for (var k = 1; k < n - 1; k++) {
      if (used[k]) continue;
      var s = 0.0;
      for (var j = math.max(1, k - 3); j <= math.min(n - 2, k + 3); j++) {
        if (!used[j]) s += d[j];
      }
      w[k] = s;
    }
    for (var k = 1; k < n - 1; k++) {
      final a = w[k].abs();
      if (a < 30 || used[k]) continue;
      var isPeak = true;
      for (var j = math.max(1, k - 5); j <= math.min(n - 2, k + 5); j++) {
        if (j == k) continue;
        final b = w[j].abs();
        if (b > a || (b == a && j < k)) {
          isPeak = false;
          break;
        }
      }
      if (!isPeak) continue;
      // El giro va en la esquina: el punto que más gira de esa curva.
      var at = k;
      for (var j = math.max(1, k - 3); j <= math.min(n - 2, k + 3); j++) {
        if (!used[j] && d[j].abs() > d[at].abs()) at = j;
      }
      // No avisar de un giro pegado a una rotonda (ya va en ella).
      final nearRb = out.any(
        (m) => m.kind == TurnKind.roundabout && (m.atM - cum[at]).abs() < 40,
      );
      if (nearRb) continue;
      var kind = turnKindFor(w[k]);
      if (kind == TurnKind.uTurn) {
        // Media vuelta de verdad (vuelves por la misma carretera) o una curva
        // de herradura: en la herradura la ida y la vuelta van separadas.
        final a0 = math.max(0, at - 5), b0 = math.min(n - 1, at + 5);
        if (_dist(x[a0], y[a0], x[b0], y[b0]) > 15) {
          kind = w[k] > 0 ? TurnKind.sharpRight : TurnKind.sharpLeft;
        }
      }
      out.add(Maneuver(kind, cum[at], ll[at]));
    }
    out.sort((a, b) => a.atM.compareTo(b.atM));
    out.add(Maneuver(TurnKind.arrive, cum.last, ll.last));
    return out;
  }
}

class _Xy {
  const _Xy(this.x, this.y);
  final double x, y;
}

/// Plano local en metros (vale de sobra para una ruta en moto).
class _Projection {
  _Projection(LatLng o)
    : _lat0 = o.latitude,
      _lng0 = o.longitude,
      _k = math.cos(o.latitude * math.pi / 180);
  final double _lat0, _lng0, _k;
  static const _m = 111320.0;

  _Xy to(LatLng p) =>
      _Xy((p.longitude - _lng0) * _m * _k, (p.latitude - _lat0) * _m);
  LatLng from(_Xy p) => LatLng(p.y / _m + _lat0, p.x / (_m * _k) + _lng0);
}

double _dist(double ax, double ay, double bx, double by) {
  final dx = bx - ax, dy = by - ay;
  return math.sqrt(dx * dx + dy * dy);
}

/// Grados desde el norte, en el sentido de las agujas del reloj.
double _bearing(double ax, double ay, double bx, double by) {
  final b = math.atan2(bx - ax, by - ay) * 180 / math.pi;
  return (b + 360) % 360;
}

/// Ángulo entre −180 y 180.
double _norm(double a) {
  var r = a % 360;
  if (r > 180) r -= 360;
  if (r <= -180) r += 360;
  return r;
}

/// Douglas-Peucker sin recursión (las rutas largas tienen muchos puntos).
List<_Xy> _simplify(List<_Xy> p, double tol) {
  if (p.length < 3) return p;
  final keep = List<bool>.filled(p.length, false);
  keep[0] = keep[p.length - 1] = true;
  final stack = <(int, int)>[(0, p.length - 1)];
  while (stack.isNotEmpty) {
    final (a, b) = stack.removeLast();
    if (b <= a + 1) continue;
    final ax = p[a].x, ay = p[a].y, bx = p[b].x, by = p[b].y;
    final dx = bx - ax, dy = by - ay;
    final len = math.sqrt(dx * dx + dy * dy);
    var maxD = -1.0, idx = a;
    for (var i = a + 1; i < b; i++) {
      final d = len == 0
          ? _dist(ax, ay, p[i].x, p[i].y)
          : ((p[i].x - ax) * dy - (p[i].y - ay) * dx).abs() / len;
      if (d > maxD) {
        maxD = d;
        idx = i;
      }
    }
    if (maxD > tol) {
      keep[idx] = true;
      stack
        ..add((a, idx))
        ..add((idx, b));
    }
  }
  return [
    for (var i = 0; i < p.length; i++)
      if (keep[i]) p[i],
  ];
}

/// Parado (semáforo, gasolinera) el GPS baila unos metros: si 3 puntos o más
/// seguidos quedan a menos de 8 m del primero, se quedan en uno.
List<_Xy> _collapseStops(List<_Xy> p) {
  final out = <_Xy>[];
  var i = 0;
  while (i < p.length) {
    var j = i + 1;
    while (j < p.length && _dist(p[i].x, p[i].y, p[j].x, p[j].y) < 8) {
      j++;
    }
    if (j - i >= 4) {
      var sx = 0.0, sy = 0.0;
      for (var k = i; k < j; k++) {
        sx += p[k].x;
        sy += p[k].y;
      }
      out.add(_Xy(sx / (j - i), sy / (j - i)));
      i = j;
    } else {
      out.add(p[i]);
      i++;
    }
  }
  return out;
}

/// Quita los puntos a menos de [minGap] metros del anterior.
List<_Xy> _thin(List<_Xy> p, double minGap) {
  final out = <_Xy>[p.first];
  for (var i = 1; i < p.length - 1; i++) {
    if (_dist(out.last.x, out.last.y, p[i].x, p[i].y) >= minGap) out.add(p[i]);
  }
  out.add(p.last);
  return out;
}

/// Un punto cada [step] metros, sin perder las esquinas.
List<_Xy> _resample(List<_Xy> p, double step) {
  final out = <_Xy>[p.first];
  for (var i = 1; i < p.length; i++) {
    final a = out.last, b = p[i];
    final len = _dist(a.x, a.y, b.x, b.y);
    final parts = (len / step).ceil();
    for (var k = 1; k <= parts; k++) {
      final t = k / parts;
      out.add(_Xy(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t));
    }
  }
  return out;
}

/// «350 m», «1,2 km», «12 km».
String distanceText(double m) {
  if (m < 50) return '${(m / 5).round() * 5} m';
  if (m < 1000) return '${(m / 50).round() * 50} m';
  if (m < 10000) {
    return '${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
  }
  return '${(m / 1000).round()} km';
}

/// Lo mismo para decirlo en voz alta: «350 metros», «1,2 kilómetros».
String distanceSpoken(double m) {
  if (m < 1000) {
    final r = m < 100 ? (m / 10).round() * 10 : (m / 50).round() * 50;
    return '$r metros';
  }
  final km = m / 1000;
  if (km < 10) {
    final t = km.toStringAsFixed(1).replaceAll('.', ',');
    return t.endsWith(',0')
        ? '${t.split(',').first} kilómetros'
        : '$t kilómetros';
  }
  return '${km.round()} kilómetros';
}
