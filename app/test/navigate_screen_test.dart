import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:rodada/data/ride_recorder.dart' show GpsFix;
import 'package:rodada/screens/routes/navigate_screen.dart';
import 'package:rodada/theme/app_theme.dart';
import 'package:rodada/widgets/ride_map.dart';

const _lat0 = 43.35, _lng0 = -4.05;
final _k = math.cos(_lat0 * math.pi / 180);
LatLng _m(double x, double y) =>
    LatLng(_lat0 + y / 111320, _lng0 + x / (111320 * _k));
GpsFix _at(double x, double y) {
  final p = _m(x, y);
  return GpsFix(p.latitude, p.longitude, speedKmh: 40);
}

List<LatLng> _line(double x0, double y0, double x1, double y1) {
  final n = (math.sqrt(math.pow(x1 - x0, 2) + math.pow(y1 - y0, 2)) / 5).ceil();
  return [
    for (var i = 0; i <= n; i++)
      _m(x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n),
  ];
}

void main() {
  late StreamController<GpsFix> gps;
  late List<String> said;

  setUp(() {
    RideMap.showTiles = false;
    gps = StreamController<GpsFix>();
    said = [];
    NavigateScreen.positions = () => gps.stream;
    NavigateScreen.permission = () async => null;
    NavigateScreen.speak = (t) async => said.add(t);
    NavigateScreen.keepAwake = (_) async {};
  });

  tearDown(() => gps.close());

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: NavigateScreen(
          name: 'Prueba',
          points: [..._line(0, 0, 0, 600), ..._line(0, 600, 400, 600)],
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> fix(WidgetTester tester, double x, double y) async {
    gps.add(_at(x, y));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('Guides to the turn with the banner and the voice', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Buscando GPS…'), findsOneWidget);
    expect(said.first, contains('Empezamos la ruta Prueba'));

    await fix(tester, 0, 50);
    expect(find.text('Gira a la derecha'), findsOneWidget);
    expect(find.text('550 m'), findsOneWidget);

    // A 300 m del giro todavía no avisa (a 40 km/h avisa a 250 m)…
    await fix(tester, 0, 300);
    expect(said.last, 'Ya estás en la ruta.');
    // …y a 220 m, sí.
    await fix(tester, 0, 380);
    expect(said.last, 'En 200 metros, gira a la derecha.');
    expect(find.text('200 m'), findsOneWidget);

    // Muy cerca: «Gira a la derecha.»
    await fix(tester, 0, 560);
    expect(said.last, 'Gira a la derecha.');

    // Pasado el giro: lo siguiente es llegar.
    await fix(tester, 100, 600);
    expect(find.text('Has llegado al final de la ruta'), findsOneWidget);

    // Llegada.
    await fix(tester, 395, 600);
    expect(find.text('¡Has llegado!'), findsOneWidget);
    expect(said.last, 'Has llegado al final de la ruta.');
  });

  testWidgets('Warns when you leave the route and when you come back', (
    tester,
  ) async {
    await pump(tester);
    await fix(tester, 0, 100);
    await fix(tester, 90, 150);
    expect(find.text('Fuera de ruta'), findsOneWidget);
    expect(said.last, contains('Te has salido de la ruta'));
    await fix(tester, 5, 200);
    expect(find.text('Fuera de ruta'), findsNothing);
    expect(said.last, 'Has vuelto a la ruta.');
  });

  testWidgets('Far from the route it sends you to it first', (tester) async {
    await pump(tester);
    await fix(tester, -500, 0);
    expect(find.text('Ve hasta la ruta (la línea naranja)'), findsOneWidget);
    expect(find.text('500 m'), findsOneWidget);
    await fix(tester, 0, 10);
    expect(said.last, 'Ya estás en la ruta.');
    expect(find.text('Gira a la derecha'), findsOneWidget);
  });
}
