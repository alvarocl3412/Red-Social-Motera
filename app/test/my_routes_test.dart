import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'fakes.dart';

import 'package:rodada/data/rides_service.dart';
import 'package:rodada/data/routes_service.dart';
import 'package:rodada/screens/routes/route_detail_screen.dart';
import 'package:rodada/screens/routes/my_routes_view.dart';
import 'package:rodada/screens/routes/recorded_ride_screen.dart';
import 'package:rodada/theme/app_theme.dart';

final _now = DateTime.now();
int _s(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

final _ride = SavedRideInfo.fromJson({
  'id': 'r1',
  'distance_km': 42.5,
  'duration_min': 65,
  'started_at': _s(_now.subtract(const Duration(days: 1))),
  'ended_at': _s(_now.subtract(const Duration(days: 1, minutes: -70))),
  'track_url': 'https://x/track',
  'motorcycle': {'id': 'b1', 'brand': 'Yamaha', 'model': 'MT-07'},
  'stops': [
    {'kind': 'food', 'lat': 43.35, 'lng': -4.04, 'started_at': _s(_now)},
  ],
});

final _trip = SavedTrip.fromJson({
  'id': 't1',
  'title': 'Picos 2026',
  'status': 'closed',
  'distance_km': 300.0,
  'duration_min': 400,
  'created_at': _s(_now),
  'stages': [
    {
      'ride_id': 'r2',
      'day_number': 1,
      'distance_km': 150.0,
      'duration_min': 200,
      'started_at': _s(_now),
      'stops': 1,
    },
    {
      'ride_id': 'r3',
      'day_number': 2,
      'distance_km': 150.0,
      'duration_min': 200,
      'started_at': _s(_now),
      'stops': 0,
    },
  ],
});

Widget _app(Widget child) => MaterialApp(
  theme: AppTheme.dark(useGoogleFonts: false),
  home: Scaffold(body: child),
);

void main() {
  setUp(installFakeApi);

  testWidgets('Without saved rides it explains how to get one', (tester) async {
    await tester.pumpWidget(_app(const MyRoutesView()));
    await tester.pumpAndSettle();
    expect(find.text('Aún no tienes rutas'), findsOneWidget);
  });

  testWidgets('Lists saved rides and trips from the API, with filters', (
    tester,
  ) async {
    MyRidesApi.rides = () async => [_ride];
    MyRidesApi.trips = () async => [_trip];
    await tester.pumpWidget(_app(const MyRoutesView()));
    await tester.pumpAndSettle();

    expect(find.text('Picos 2026'), findsOneWidget);
    expect(find.textContaining('Ruta del'), findsOneWidget);
    expect(find.text('42,5 km · 1 h 05'), findsOneWidget);
    expect(find.text('VIAJE · 2 DÍAS'), findsOneWidget);

    await tester.tap(find.text('Viajes'));
    await tester.pumpAndSettle();
    expect(find.text('Picos 2026'), findsOneWidget);
    expect(find.textContaining('Ruta del'), findsNothing);

    await tester.tap(find.text('Publicadas'));
    await tester.pumpAndSettle();
    expect(find.text('Nada en este filtro'), findsOneWidget);
  });

  testWidgets('A published trip shows up in «Publicadas»', (tester) async {
    // Etapas del viaje publicadas enteras: las dos con la misma ruta.
    SavedRideInfo stage(String id) => SavedRideInfo.fromJson({
      'id': id,
      'distance_km': 150.0,
      'duration_min': 200,
      'started_at': _s(_now),
      'ended_at': _s(_now),
      'trip_id': 't1',
      'route_id': 'ruta1',
    });
    MyRidesApi.rides = () async => [stage('r2'), stage('r3')];
    MyRidesApi.trips = () async => [_trip];
    await tester.pumpWidget(_app(const MyRoutesView()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Publicadas'));
    await tester.pumpAndSettle();
    expect(find.text('Picos 2026'), findsOneWidget);
    expect(find.textContaining('Publicada ·'), findsOneWidget);
  });

  testWidgets('A saved ride opens with its track and can be deleted', (
    tester,
  ) async {
    MyRidesApi.ride = (id) async => _ride;
    MyRidesApi.track = (url) async => [
      [const LatLng(43.35, -4.05), const LatLng(43.36, -4.04)],
    ];
    String? deleted;
    MyRidesApi.deleteRide = (id) async => deleted = id;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => RecordedRideScreen.ride(_ride),
                ),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('42,5'), findsOneWidget);
    expect(find.textContaining('Yamaha MT-07'), findsOneWidget);
    expect(find.byIcon(Icons.local_cafe), findsOneWidget);

    await tester.tap(find.byTooltip('Borrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Borrar'));
    await tester.pumpAndSettle();
    expect(deleted, 'r1');
    expect(find.byType(RecordedRideScreen), findsNothing);
  });

  testWidgets('Routes saved from the generator show as GENERADA', (
    tester,
  ) async {
    PublicRoute route(String id, String title, String source) =>
        PublicRoute.fromJson({
          'id': id,
          'title': title,
          'author': {'id': 'me', 'username': 'yo', 'display_name': 'Yo'},
          'origin': {'name': 'Suances', 'lat': 43.43, 'lng': -4.04},
          'destination': {'name': 'Suances', 'lat': 43.43, 'lng': -4.04},
          'waypoints': [],
          'distance_km': 126.0,
          'duration_min': 184,
          'track_url': null,
          'tags': [],
          'rating': {'average': null, 'count': 0, 'mine': null},
          'source': source,
          'visibility': 'private',
          'created_at': _s(_now),
        });
    var mine = [
      route('g1', 'Vuelta por Suances', 'generated'),
      // Publicada desde un recorrido: ya sale como el recorrido.
      route('p1', 'Recorrido publicado', 'recorded'),
    ];
    MyRidesApi.rides = () async => [_ride];
    RoutesApi.mine = () async => mine;
    String? deleted;
    RoutesApi.get = (id) async => mine.firstWhere((r) => r.id == id);
    RoutesApi.delete = (id) async => deleted = id;
    await tester.pumpWidget(_app(const MyRoutesView()));
    await tester.pumpAndSettle();

    expect(find.text('Vuelta por Suances'), findsOneWidget);
    expect(find.text('Recorrido publicado'), findsNothing);
    expect(find.text('GENERADA'), findsOneWidget);
    expect(find.text('126 km · 3 h 04'), findsOneWidget);
    expect(find.textContaining('Privada'), findsOneWidget);

    await tester.ensureVisible(find.text('Generadas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Generadas'));
    await tester.pumpAndSettle();
    expect(find.text('Vuelta por Suances'), findsOneWidget);
    expect(find.textContaining('Ruta del'), findsNothing);

    await tester.tap(find.text('Vuelta por Suances'));
    await tester.pumpAndSettle();
    expect(find.byType(RouteDetailScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Borrar ruta'));
    await tester.pumpAndSettle();
    mine = [];
    await tester.tap(find.text('Borrar').last);
    await tester.pumpAndSettle();
    expect(deleted, 'g1');
    expect(find.byType(RouteDetailScreen), findsNothing);
    expect(find.text('Vuelta por Suances'), findsNothing);
  });
}
