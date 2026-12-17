import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

import 'package:rodada/data/api_client.dart';
import 'package:rodada/data/garage_service.dart';
import 'package:rodada/data/location_service.dart' show LocationProblem;
import 'package:rodada/data/ride_draft.dart';
import 'package:rodada/data/ride_recorder.dart';
import 'package:rodada/data/rides_service.dart';
import 'package:rodada/screens/record/record_screen.dart';
import 'package:rodada/screens/record/ride_summary_screen.dart';
import 'package:rodada/theme/app_theme.dart';

/// Punto a ~111 m * i al norte de Santander.
GpsFix fix(int i) => GpsFix(43.46 + i * .001, -3.80);

Widget _app(Widget home) =>
    MaterialApp(theme: AppTheme.dark(useGoogleFonts: false), home: home);

void main() {
  setUp(installFakeApi);

  group('RideRecorder', () {
    late StreamController<GpsFix> gps;
    late RideRecorder rec;

    setUp(() {
      gps = StreamController<GpsFix>();
      rec = RideRecorder(positions: () => gps.stream);
    });

    Future<void> send(int i) async {
      gps.add(fix(i));
      await Future<void>.delayed(Duration.zero);
    }

    test('only counts kilometres while recording', () async {
      rec.watch();
      await send(0);
      await send(1);
      expect(rec.km, 0); // aún sin «Iniciar»
      expect(rec.current, isNotNull);

      rec.start();
      await send(2);
      await send(3);
      expect(rec.km, closeTo(.222, .01));
      expect(rec.segments.single.points, hasLength(3));

      rec.pause();
      expect(rec.state, RecorderState.paused);
      expect(rec.stops.single.type, StopType.pause);
      await send(10); // se mueve en la pausa: no suma
      expect(rec.km, closeTo(.222, .01));

      rec.resume();
      expect(rec.segments, hasLength(2));
      expect(rec.segments.last.day, 1);
      expect(rec.stops.single.endedAt, isNotNull);
    });

    test(
      'sleeping closes the day and the next one gets another colour',
      () async {
        rec.start();
        await send(0);
        await send(1);
        rec.sleep();
        expect(rec.state, RecorderState.sleeping);
        expect(rec.stops.single.type, StopType.sleep);
        expect(rec.dayEnds.first, isNotNull);

        rec.startNewDay();
        expect(rec.day, 2);
        expect(rec.state, RecorderState.recording);
        await send(2);
        expect(rec.segments.last.day, 2);
        expect(dayColor(2), isNot(dayColor(1)));
        expect(rec.dayKm(1), closeTo(.111, .01));
        expect(rec.dayKm(2), closeTo(.111, .01));

        expect(rec.finish(), isTrue);
        expect(rec.endedAt, isNotNull);
      },
    );

    test('survives closing the app: saved and restored as it was', () async {
      rec.start();
      await send(0);
      await send(1);
      rec.pause();
      rec.resume();
      await send(2);
      final saved =
          jsonDecode(jsonEncode(rec.toJson())) as Map<String, dynamic>;

      final gps2 = StreamController<GpsFix>();
      final back = RideRecorder.fromJson(saved, positions: () => gps2.stream);
      expect(back.state, RecorderState.recording);
      expect(back.km, closeTo(rec.km, .001));
      expect(back.stops.single.type, StopType.pause);
      expect(back.startedAt, rec.startedAt);
      // Sigue grabando: lo hecho con la app cerrada suma en línea recta, en
      // un tramo nuevo.
      back.watch();
      gps2.add(fix(12));
      await Future<void>.delayed(Duration.zero);
      expect(back.km, closeTo(1.33, .02));
      expect(back.segments.last.points, hasLength(1));
      gps2.add(fix(13));
      await Future<void>.delayed(Duration.zero);
      expect(back.km, closeTo(1.44, .02));
      back.dispose();
    });

    test('ignores inaccurate fixes and GPS jumps', () async {
      rec.start();
      await send(0);
      gps.add(const GpsFix(43.47, -3.80, accuracy: 80));
      await Future<void>.delayed(Duration.zero);
      expect(rec.km, 0);
      gps.add(const GpsFix(44.0, -3.80)); // 60 km de golpe
      await Future<void>.delayed(Duration.zero);
      expect(rec.km, 0);
      expect(rec.segments, hasLength(2));
    });
  });

  group('RecordScreen', () {
    late StreamController<GpsFix> gps;

    setUp(() {
      gps = StreamController<GpsFix>.broadcast();
      RecordScreen.positions = () => gps.stream;
    });

    Future<void> send(WidgetTester tester, int i) async {
      gps.add(fix(i));
      await tester.pump();
    }

    testWidgets('Iniciar, Pausar, Dormir, día nuevo y Finalizar', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(390 * 3, 844 * 3)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      GarageApi.list = (_) async => [
        Motorcycle.fromJson(const {
          'id': 'b1',
          'brand': 'Yamaha',
          'model': 'MT-07',
          'is_main': true,
          'odometer_km': 18300,
        }),
      ];

      await tester.pumpWidget(_app(const RecordScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Iniciar'), findsOneWidget);
      expect(find.text('Pausar'), findsNothing);
      expect(find.text('Yamaha MT-07'), findsOneWidget);

      await tester.tap(find.text('Iniciar'));
      await tester.pump();
      expect(find.text('Pausar'), findsOneWidget);
      expect(find.text('Dormir'), findsOneWidget);
      expect(find.text('Finalizar'), findsOneWidget);
      expect(find.text('Grabando'), findsOneWidget);

      for (var i = 0; i <= 9; i++) {
        await send(tester, i);
      }
      expect(find.text('1,0'), findsOneWidget); // ~1 km

      await tester.tap(find.text('Pausar'));
      await tester.pump();
      expect(find.text('Reanudar'), findsOneWidget);
      expect(find.text('Finalizar'), findsOneWidget);
      expect(find.text('Dormir'), findsNothing);
      expect(find.byIcon(Icons.local_cafe), findsOneWidget);

      await tester.tap(find.text('Reanudar'));
      await tester.pump();
      await tester.tap(find.text('Dormir'));
      await tester.pump();
      expect(find.text('Iniciar día nuevo'), findsOneWidget);
      expect(find.byIcon(Icons.hotel), findsOneWidget);

      await tester.tap(find.text('Iniciar día nuevo'));
      await tester.pump();
      expect(find.text('Día 2'), findsOneWidget);
      expect(find.text('Pausar'), findsOneWidget);
      await send(tester, 10);
      await send(tester, 11);

      await tester.tap(find.text('Finalizar'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Finalizar'));
      await tester.pumpAndSettle();
      expect(find.byType(RideSummaryScreen), findsOneWidget);
      expect(find.text('1,2 km', findRichText: true), findsOneWidget);
      expect(find.text('2 días', findRichText: true), findsOneWidget);
    });

    testWidgets('Recording is saved and comes back after closing the app', (
      tester,
    ) async {
      Map<String, dynamic>? stored;
      RideDraft.save = (d) async => stored = d;
      RideDraft.clear = () async => stored = null;
      await tester.pumpWidget(_app(const RecordScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Iniciar'));
      await tester.pump();
      for (var i = 0; i <= 9; i++) {
        await send(tester, i);
      }
      await tester.tap(find.text('Pausar'));
      await tester.pump();
      expect(stored?['ride']['state'], 'paused');

      // Se cierra la app y se vuelve a abrir.
      final draft = jsonDecode(jsonEncode(stored)) as Map<String, dynamic>;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(RecordScreen(draft: draft)));
      await tester.pumpAndSettle();
      expect(find.text('Reanudar'), findsOneWidget);
      expect(find.text('1,0'), findsOneWidget);

      // Salir sin guardar la borra.
      final state = tester.state<NavigatorState>(find.byType(Navigator));
      state.maybePop();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Salir'));
      await tester.pumpAndSettle();
      expect(stored, isNull);
    });

    testWidgets('Without GPS permission it explains and offers to retry', (
      tester,
    ) async {
      RecordScreen.permission = () async => LocationProblem.denied;
      await tester.pumpWidget(_app(const RecordScreen()));
      await tester.pumpAndSettle();
      expect(
        find.text('MotoVerse necesita tu ubicación para grabar.'),
        findsOneWidget,
      );
      expect(find.text('Reintentar GPS'), findsOneWidget);
    });
  });

  group('RideSummaryScreen', () {
    Future<RideRecorder> recorded() async {
      final gps = StreamController<GpsFix>();
      final rec = RideRecorder(positions: () => gps.stream)..start();
      for (var i = 0; i < 5; i++) {
        gps.add(fix(i));
        await Future<void>.delayed(Duration.zero);
      }
      rec.finish();
      return rec;
    }

    testWidgets('Guardar sends the ride with the chosen bike', (tester) async {
      final rec = await tester.runAsync(recorded);
      String? bikeSent;
      RidesApi.save = (ride, {required motorcycleId, required title}) async {
        bikeSent = motorcycleId;
        return const SavedRide(rideIds: ['r1'], newAchievements: []);
      };
      final bike = Motorcycle.fromJson(const {
        'id': 'b1',
        'brand': 'Yamaha',
        'model': 'MT-07',
      });
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => RideSummaryScreen(ride: rec!, bike: bike),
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
      expect(find.text('0,4 km', findRichText: true), findsOneWidget);
      expect(find.text('Yamaha MT-07'), findsOneWidget);

      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(bikeSent, 'b1');
      expect(find.byType(RideSummaryScreen), findsNothing);
      expect(find.textContaining('Ruta guardada'), findsOneWidget);
    });

    testWidgets('Explains when the server cannot store tracks yet', (
      tester,
    ) async {
      final rec = await tester.runAsync(recorded);
      RidesApi.save = (ride, {required motorcycleId, required title}) async =>
          throw const ApiException(503, 'MEDIA_DISABLED', 'x');
      await tester.pumpWidget(_app(RideSummaryScreen(ride: rec!)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Todavía no se pueden guardar rutas'),
        findsOneWidget,
      );
      expect(find.byType(RideSummaryScreen), findsOneWidget);
    });
  });
}
