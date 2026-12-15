import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'fakes.dart';

import 'package:rodada/data/gpx.dart';
import 'package:rodada/data/routes_service.dart';
import 'package:rodada/screens/routes/my_routes_view.dart';
import 'package:rodada/theme/app_theme.dart';

const _trk = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="Otra app" xmlns="http://www.topografix.com/GPX/1/1">
  <metadata><name>Puerto de Navacerrada</name></metadata>
  <trk><trkseg>
    <trkpt lat="40.7800" lon="-4.0100"><time>2026-05-01T10:00:00Z</time></trkpt>
    <trkpt lat="40.7900" lon="-4.0000"><time>2026-05-01T10:10:00Z</time></trkpt>
    <trkpt lat="40.8000" lon="-3.9900"><time>2026-05-01T10:30:00Z</time></trkpt>
  </trkseg></trk>
</gpx>''';

void main() {
  test('Lee un GPX con track, nombre y horas', () {
    final t = parseGpx(_trk);
    expect(t.name, 'Puerto de Navacerrada');
    expect(t.pointCount, 3);
    expect(t.durationS, 30 * 60);
    expect(t.distanceKm, closeTo(2.8, 0.2));
  });

  test('Sin track usa la ruta (rtept); un fichero raro da error claro', () {
    final t = parseGpx(
      '<gpx><rte><name>R</name><rtept lat="40" lon="-3"/>'
      '<rtept lat="41" lon="-4"/></rte></gpx>',
    );
    expect(t.name, 'R');
    expect(t.pointCount, 2);
    expect(() => parseGpx('no es xml'), throwsA(isA<GpxException>()));
    expect(() => parseGpx('<kml></kml>'), throwsA(isA<GpxException>()));
    expect(
      () => parseGpx(
        '<gpx><trk><trkseg><trkpt lat="99" lon="0"/></trkseg></trk></gpx>',
      ),
      throwsA(isA<GpxException>()),
    );
  });

  test('Exportar e importar devuelve el mismo trazado', () {
    final segs = [
      [const LatLng(43.1, -4.5), const LatLng(43.2, -4.6)],
      [const LatLng(43.3, -4.7), const LatLng(43.4, -4.8)],
    ];
    final back = parseGpx(buildGpx(name: 'Picos & <Europa>', segments: segs));
    expect(back.name, 'Picos & <Europa>');
    expect(back.segments.length, 2);
    expect(back.points.last.latitude, closeTo(43.4, 1e-6));
    // Sin trazado: salida y llegada como ruta.
    final rte = parseGpx(
      buildGpx(
        name: 'X',
        routePoints: [const LatLng(1, 1), const LatLng(2, 2)],
      ),
    );
    expect(rte.pointCount, 2);
    expect(gpxFileName('Ruta: Picos/Europa'), 'Ruta_PicosEuropa.gpx');
  });

  test(
    'Un trazado enorme se simplifica sin perder la salida ni la llegada',
    () {
      final pts = [
        for (var i = 0; i < 20000; i++)
          LatLng(40 + i * 0.00005, -3 + 0.001 * (i % 7)),
      ];
      final t = simplifyGpx(GpxTrack(segments: [pts]));
      expect(t.pointCount, lessThanOrEqualTo(gpxMaxPoints));
      expect(t.points.first, pts.first);
      expect(t.points.last, pts.last);
    },
  );

  testWidgets('«Importar GPX» guarda la ruta como mía', (tester) async {
    installFakeApi();
    pickGpxFile = () async =>
        (name: 'navacerrada.gpx', bytes: Uint8List.fromList(utf8.encode(_trk)));
    GpxTrack? saved;
    String? savedTitle;
    RoutesApi.saveImported = (t, {required title, required visibility}) async {
      saved = t;
      savedTitle = title;
      return 'nueva';
    };
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: const Scaffold(body: MyRoutesView()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Importar GPX'));
    await tester.pumpAndSettle();
    expect(find.text('Importar ruta'), findsOneWidget);
    expect(find.text('Puerto de Navacerrada'), findsOneWidget);
    await tester.tap(find.text('Importar'));
    await tester.pumpAndSettle();
    expect(savedTitle, 'Puerto de Navacerrada');
    expect(saved?.pointCount, 3);
    expect(find.text('Ruta importada'), findsOneWidget);
  });
}
