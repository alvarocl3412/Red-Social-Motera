import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rodada/data/ads_service.dart';
import 'package:rodada/data/media_actions.dart';

import 'fakes.dart';

import 'package:rodada/data/posts_service.dart';
import 'package:rodada/data/routes_service.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:rodada/screens/routes/discover_view.dart';
import 'package:rodada/screens/routes/generator_view.dart';
import 'package:rodada/screens/routes/route_detail_screen.dart';
import 'package:rodada/theme/app_theme.dart';

Widget _app(Widget child) => MaterialApp(
  theme: AppTheme.dark(useGoogleFonts: false),
  home: Scaffold(body: child),
);

PublicRoute _route(String id, String title, {String author = 'Lucía Martín'}) =>
    PublicRoute.fromJson({
      'id': id,
      'title': title,
      'author': {'id': 'u-$id', 'username': 'lucia', 'display_name': author},
      'origin': {'name': 'Potes', 'lat': 43.15, 'lng': -4.62},
      'destination': {'name': 'Riaño', 'lat': 42.97, 'lng': -5.0},
      'waypoints': [],
      'distance_km': 86.4,
      'duration_min': 130,
      'track_url': null,
      'tags': ['curves', 'mountain_pass'],
      'rating': {'average': 4.5, 'count': 2, 'mine': null},
      'source': 'recorded',
      'visibility': 'public',
      'created_at': 1796900000,
    });

void main() {
  setUp(installFakeApi);

  testWidgets('Descubrir lists the public routes from the API', (tester) async {
    final queries = <RouteQuery>[];
    RoutesApi.search = (q, {cursor}) async {
      queries.add(q);
      return Paged([_route('r1', 'Puertos de Liébana')], null);
    };
    await tester.pumpWidget(_app(const DiscoverView()));
    await tester.pumpAndSettle();
    expect(find.text('Puertos de Liébana ›'), findsOneWidget);
    expect(find.text('Potes → Riaño · de Lucía Martín'), findsOneWidget);
    expect(find.text('86 km · 2 h 10'), findsOneWidget);
    expect(find.text('Curvas'), findsWidgets);
    expect(queries.single.tags, isEmpty);

    await tester.tap(find.text('Puertos').first);
    await tester.pumpAndSettle();
    expect(queries.last.tags, ['mountain_pass']);
  });

  testWidgets('Without routes it says so', (tester) async {
    await tester.pumpWidget(_app(const DiscoverView()));
    await tester.pumpAndSettle();
    expect(find.text('No hay rutas'), findsOneWidget);
  });

  testWidgets('Route detail lets me rate it with motorbikes', (tester) async {
    int? sent;
    RoutesApi.rate = (id, v) async {
      sent = v;
      return RouteRatingInfo(average: 4.7, count: 3, mine: v);
    };
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: RouteDetailScreen(route: _route('r1', 'Puertos de Liébana')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Valora esta ruta'), findsOneWidget);
    expect(find.text('4,5'), findsOneWidget);
    final five = find.bySemanticsLabel('5 de 5').first;
    await tester.ensureVisible(five);
    await tester.pumpAndSettle();
    await tester.tap(five);
    await tester.pumpAndSettle();
    expect(sent, 5);
    expect(find.text('4,7'), findsOneWidget);
  });

  testWidgets('Generator asks the API for a loop from my location', (
    tester,
  ) async {
    GenerateRequest? asked;
    RoutesApi.generate = (r) async {
      asked = r;
      return const GeneratedRoute(
        distanceM: 151200,
        durationS: 9000,
        points: [
          ll.LatLng(43.35, -4.05),
          ll.LatLng(43.2, -4.3),
          ll.LatLng(43.35, -4.05),
        ],
      );
    };
    await tester.pumpWidget(_app(const GeneratorView()));
    await tester.pumpAndSettle();
    expect(find.text('Mi ubicación · Torrelavega'), findsOneWidget);
    await tester.tap(find.text('Generar ruta'));
    await tester.pumpAndSettle();
    expect(asked?.isLoop, isTrue);
    expect(asked?.roundTripKm, 150);
    expect(find.text('Vuelta por Torrelavega'), findsOneWidget);
    expect(find.text('151'), findsOneWidget);
    expect(find.text('2 h 30'), findsOneWidget);
  });

  testWidgets('Generator needs the whole video before asking the API', (
    tester,
  ) async {
    var calls = 0;
    RoutesApi.generate = (r) async {
      calls++;
      return const GeneratedRoute(
        distanceM: 151200,
        durationS: 9000,
        points: [ll.LatLng(43.35, -4.05), ll.LatLng(43.2, -4.3)],
      );
    };
    var ad = AdResult.skipped;
    var shown = 0;
    Ads.showRewarded = () async {
      shown++;
      return ad;
    };
    await tester.pumpWidget(_app(const GeneratorView()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Generar ruta'));
    await tester.pumpAndSettle();
    expect(shown, 1);
    expect(calls, 0);
    expect(
      find.text('Mira el vídeo entero para generar la ruta.'),
      findsOneWidget,
    );
    ad = AdResult.rewarded;
    ScaffoldMessenger.of(
      tester.element(find.byType(GeneratorView)),
    ).removeCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Generar ruta'));
    await tester.pumpAndSettle();
    expect(shown, 2);
    expect(calls, 1);
    expect(find.text('Vuelta por Torrelavega'), findsOneWidget);
    Ads.showRewarded = () async => AdResult.unavailable;
  });

  testWidgets('Generator explains an unknown destination', (tester) async {
    await tester.pumpWidget(_app(const GeneratorView()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('De A a B'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Sitio raro');
    await tester.tap(find.text('Generar ruta'));
    await tester.pumpAndSettle();
    expect(find.text('No encuentro «Sitio raro».'), findsOneWidget);
  });

  testWidgets('Someone else\'s route is shared with its Google Maps link', (
    tester,
  ) async {
    RoutesApi.get = (id) async => _route('r1', 'Puertos de Liébana');
    RoutesApi.googleMapsLink = (id) async => 'https://maps.google.com/x';
    String? shared;
    MediaActions.share = (items, {text}) async => shared = text;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: RouteDetailScreen(route: _route('r1', 'Puertos de Liébana')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Más opciones'));
    await tester.pumpAndSettle();
    expect(find.text('Copiar enlace'), findsNothing);
    await tester.tap(find.text('Compartir'));
    await tester.pumpAndSettle();
    expect(shared, contains('Puertos de Liébana · 86 km'));
    expect(shared, contains('la ruta de Lucía Martín'));
    expect(shared, endsWith('https://maps.google.com/x'));
  });
}
