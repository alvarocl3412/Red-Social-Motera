import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:rodada/data/route_guide.dart';

// Rutas de prueba dibujadas en metros (x = este, y = norte) cerca de
// Torrelavega.
const _lat0 = 43.35, _lng0 = -4.05;
final _k = math.cos(_lat0 * math.pi / 180);
LatLng _m(double x, double y) =>
    LatLng(_lat0 + y / 111320, _lng0 + x / (111320 * _k));

List<LatLng> _line(double x0, double y0, double x1, double y1) {
  final n = (math.sqrt(math.pow(x1 - x0, 2) + math.pow(y1 - y0, 2)) / 5).ceil();
  return [
    for (var i = 0; i <= n; i++)
      _m(x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n),
  ];
}

/// Arco de circunferencia (grados matemáticos: 0 = este, 90 = norte).
List<LatLng> _arc(double cx, double cy, double r, double from, double to) {
  final n = ((to - from).abs() / 10).ceil();
  return [
    for (var i = 0; i <= n; i++)
      _m(
        cx + r * math.cos((from + (to - from) * i / n) * math.pi / 180),
        cy + r * math.sin((from + (to - from) * i / n) * math.pi / 180),
      ),
  ];
}

List<TurnKind> _kinds(RouteGuide g) => [for (final m in g.maneuvers) m.kind];

void main() {
  test('A right-angle corner is «gira a la derecha» at 300 m', () {
    final g = RouteGuide([..._line(0, 0, 0, 300), ..._line(0, 300, 300, 300)]);
    expect(_kinds(g), [TurnKind.right, TurnKind.arrive]);
    expect(g.maneuvers.first.atM, closeTo(300, 15));
    expect(g.totalM, closeTo(600, 5));
    expect(g.maneuvers.first.text, 'Gira a la derecha');
  });

  test('Straight road: only the arrival', () {
    final g = RouteGuide(_line(0, 0, 0, 2000));
    expect(_kinds(g), [TurnKind.arrive]);
  });

  test('GPS jitter while stopped does not invent turns', () {
    final r = math.Random(1);
    final pts = <LatLng>[
      ..._line(0, 0, 0, 200),
      // Parado en un semáforo: el GPS baila 3 m.
      for (var i = 0; i < 30; i++)
        _m(r.nextDouble() * 6 - 3, 200 + r.nextDouble() * 6 - 3),
      ..._line(0, 200, 0, 500),
    ];
    expect(_kinds(RouteGuide(pts)), [TurnKind.arrive]);
  });

  test('Roundabout going straight on', () {
    // Llega hacia el norte, entra girando a la derecha, rodea por la
    // izquierda (como en España) y sale por el norte.
    final g = RouteGuide([
      ..._line(0, 0, 0, 85),
      ..._arc(0, 100, 15, -90, 90),
      ..._line(0, 115, 0, 400),
    ]);
    expect(_kinds(g), [TurnKind.roundabout, TurnKind.arrive]);
    expect(g.maneuvers.first.text, 'En la rotonda, sigue recto');
    expect(g.maneuvers.first.atM, closeTo(85, 25));
  });

  test('Roundabout taking the left exit', () {
    final g = RouteGuide([
      ..._line(0, 0, 0, 85),
      ..._arc(0, 100, 15, -90, 180),
      ..._line(-15, 100, -400, 100),
    ]);
    expect(_kinds(g), [TurnKind.roundabout, TurnKind.arrive]);
    expect(g.maneuvers.first.text, 'En la rotonda, sal a la izquierda');
  });

  test('A hairpin is a sharp bend, not a roundabout nor a U-turn', () {
    final g = RouteGuide([
      ..._line(0, 0, 0, 300),
      ..._arc(-15, 300, 15, 0, 180),
      ..._line(-30, 300, -30, 0),
    ]);
    expect(_kinds(g), [TurnKind.sharpLeft, TurnKind.arrive]);
  });

  test('Turning back on the same road is a U-turn', () {
    final g = RouteGuide([..._line(0, 0, 0, 300), ..._line(0, 300, 2, 0)]);
    expect(_kinds(g), [TurnKind.uTurn, TurnKind.arrive]);
  });

  test('Locates the rider on the route and the next turn', () {
    final g = RouteGuide([..._line(0, 0, 0, 300), ..._line(0, 300, 300, 300)]);
    // 20 m a la derecha de la carretera, a 120 m del principio.
    final f = g.locate(_m(20, 120));
    expect(f.alongM, closeTo(120, 3));
    expect(f.offM, closeTo(20, 2));
    expect(f.bearing, closeTo(0, 2));
    final next = g.nextManeuver(f.alongM);
    expect(next.kind, TurnKind.right);
    expect(next.atM - f.alongM, closeTo(180, 15));
    // Pasado el giro, lo siguiente es la llegada.
    final f2 = g.locate(_m(150, 302), near: f.index);
    expect(f2.alongM, closeTo(450, 5));
    expect(f2.bearing, closeTo(90, 2));
    expect(g.nextManeuver(f2.alongM).kind, TurnKind.arrive);
  });

  test('On an out-and-back route it keeps the way you are going', () {
    // Ida hacia el norte y vuelta por la misma carretera.
    final g = RouteGuide([..._line(0, 0, 0, 1000), ..._line(0, 1000, 0, 0)]);
    var f = g.locate(_m(0, 100));
    expect(f.alongM, closeTo(100, 3));
    // Avanzando: 400 m, 800 m, la vuelta, y de nuevo a 600 m del inicio…
    for (final y in [400.0, 800.0, 990.0]) {
      f = g.locate(_m(0, y), near: f.index);
    }
    f = g.locate(_m(1, 980), near: f.index);
    f = g.locate(_m(1, 600), near: f.index);
    // …ya de vuelta: 1.400 m recorridos, no 600.
    expect(f.alongM, closeTo(1400, 15));
  });

  test('Distance texts', () {
    expect(distanceText(23), '25 m');
    expect(distanceText(340), '350 m');
    expect(distanceText(1240), '1,2 km');
    expect(distanceText(15400), '15 km');
    expect(distanceSpoken(340), '350 metros');
    expect(distanceSpoken(2000), '2 kilómetros');
    expect(distanceSpoken(1500), '1,5 kilómetros');
  });
}
