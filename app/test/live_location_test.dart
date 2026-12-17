import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rodada/data/demo.dart';
import 'package:rodada/data/live_location.dart';
import 'package:rodada/data/location_service.dart' show LatLng, LocationResult;
import 'package:rodada/data/meetups_service.dart';
import 'package:rodada/data/ride_recorder.dart' show GpsFix;
import 'package:rodada/screens/meetups/live_map_screen.dart';
import 'package:rodada/screens/meetups/meetup_detail_screen.dart';
import 'package:rodada/theme/app_theme.dart';
import 'package:rodada/widgets/ride_map.dart';

import 'fakes.dart';

/// Servidor falso: lo que llega y lo que se manda.
class FakeSocket implements LiveSocket {
  final incoming = StreamController<dynamic>();
  final sent = <Map<String, dynamic>>[];
  @override
  int? closeCode;
  bool closed = false;
  @override
  Stream<dynamic> get stream => incoming.stream;
  @override
  void send(String data) => sent.add(jsonDecode(data) as Map<String, dynamic>);
  @override
  Future<void> close([int? code]) async {
    closed = true;
    await incoming.close();
  }

  void push(Map<String, dynamic> m) => incoming.add(jsonEncode(m));

  /// El servidor corta la conexión.
  void drop([int? code]) {
    closeCode = code;
    incoming.close();
  }
}

Map<String, dynamic> _pos(String id, String name, double lat, {int? ts}) => {
  'user_id': id,
  'username': name.toLowerCase(),
  'display_name': name,
  'avatar_url': null,
  'lat': lat,
  'lng': -3.8,
  'speed': 60,
  'heading': null,
  'ts': ts ?? DateTime.now().millisecondsSinceEpoch,
};

Map<String, dynamic> _hello({
  List<Map<String, dynamic>> positions = const [],
}) => {
  'type': 'hello',
  'me': 'me',
  'until':
      DateTime.now().add(const Duration(hours: 8)).millisecondsSinceEpoch ~/
      1000,
  'positions': positions,
};

DemoMeetup _meetup({
  String? response,
  DateTime? startsAt,
  String organizer = 'otro',
  String live = 'not_started',
  bool checkedIn = false,
}) => DemoMeetup(
  id: 'm1',
  title: 'Ruta por la costa',
  day: 12,
  month: 'dic',
  when: 'Hoy 9:00',
  place: 'Paseo de Pereda',
  city: 'Santander',
  km: 0,
  going: 3,
  organizer: 'Ana',
  organizerId: organizer,
  myResponse: response,
  liveState: live,
  checkedIn: checkedIn,
  checkedInCount: checkedIn ? 2 : 1,
  startsAt: startsAt ?? DateTime.now().add(const Duration(minutes: 30)),
  lat: 43.46,
  lng: -3.8,
);

void main() {
  late List<FakeSocket> sockets;
  late StreamController<GpsFix> gps;

  setUp(() {
    MeetupDetailScreen.locate = () async =>
        const LocationResult.ok(LatLng(43.4601, -3.8001));
    installFakeApi();
    RideMap.showTiles = false;
    sockets = [];
    gps = StreamController<GpsFix>.broadcast();
    LiveMeetup.connect = (id) async {
      final s = FakeSocket();
      sockets.add(s);
      return s;
    };
    LiveMeetup.positions = () => gps.stream;
    LiveMeetup.sendEvery = const Duration(seconds: 10);
    LiveMapScreen.permission = () async => null;
  });
  tearDown(LiveMeetup.resetForTests);

  test('El directo solo existe el día de la quedada', () {
    final start = DateTime(2026, 12, 20, 9);
    expect(liveWindowOpen(start, now: DateTime(2026, 12, 20, 6)), isFalse);
    expect(liveWindowOpen(start, now: DateTime(2026, 12, 20, 7, 30)), isTrue);
    expect(liveWindowOpen(start, now: DateTime(2026, 12, 20, 20)), isTrue);
    expect(liveWindowOpen(start, now: DateTime(2026, 12, 20, 21, 30)), isFalse);
    expect(liveWindowOpen(null), isFalse);
    final now = DateTime(2026, 12, 20, 9, 0, 40);
    expect(liveAgo(DateTime(2026, 12, 20, 9), now: now), 'hace 40 s');
    expect(liveAgo(DateTime(2026, 12, 20, 8, 57), now: now), 'hace 3 min');
  });

  testWidgets(
    'Ve al grupo, comparte (sin pasarse de envíos) y deja de compartir',
    (tester) async {
      final live = LiveMeetup.open('m1', 'Ruta');
      await tester.pump();
      final s = sockets.single;
      s.push(_hello(positions: [_pos('ana', 'Ana', 43.4)]));
      await tester.pump();
      expect(live.status, LiveStatus.live);
      expect(live.others.keys, ['ana']);

      s.push({'type': 'pos', ..._pos('bea', 'Bea', 43.5)});
      s.push({
        'type': 'pos',
        ..._pos('me', 'Yo', 43.5),
      }); // yo no salgo en «otros»
      s.push({'type': 'gone', 'user_id': 'ana'});
      await tester.pump();
      expect(live.others.keys, ['bea']);

      live.startSharing();
      expect(LiveMeetup.active.value, live);
      gps.add(const GpsFix(43.1, -3.9, speedKmh: 50));
      gps.add(const GpsFix(43.2, -3.9));
      await tester.pump();
      final sentPos = s.sent.where((m) => m['type'] == 'pos').toList();
      expect(sentPos.length, 1, reason: 'una posición cada 10 s como mucho');
      expect(sentPos.first['lat'], 43.1);
      expect(live.myPoint?.latitude, 43.2);

      live.stopSharing();
      expect(s.sent.last['type'], 'stop');
      expect(LiveMeetup.active.value, isNull);
      live.close();
      expect(s.closed, isTrue);
    },
  );

  testWidgets('Si se corta, vuelve a conectar y manda dónde estoy', (
    tester,
  ) async {
    final live = LiveMeetup.open('m1', 'Ruta');
    await tester.pump();
    sockets.single.push(_hello());
    await tester.pump();
    live.startSharing();
    gps.add(const GpsFix(43.1, -3.9));
    await tester.pump();
    sockets.single.drop();
    await tester.pump();
    expect(live.status, LiveStatus.offline);
    await tester.pump(const Duration(seconds: 3));
    expect(sockets.length, 2);
    sockets[1].push(_hello());
    await tester.pump();
    expect(live.status, LiveStatus.live);
    expect(sockets[1].sent.single['type'], 'pos');

    // Fin de la quedada: deja de compartir y no reconecta.
    sockets[1].drop(4001);
    await tester.pump(const Duration(seconds: 70));
    expect(live.status, LiveStatus.ended);
    expect(live.sharing, isFalse);
    expect(sockets.length, 2);
    live.close();
  });

  testWidgets('Detalle: el organizador inicia y finaliza; los demás esperan', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390 * 3, 1400 * 3)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    Future<void> pump(DemoMeetup m) async {
      MeetupsApi.get = (id) async => m;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(useGoogleFonts: false),
          home: MeetupDetailScreen(
            key: UniqueKey(),
            meetupId: 'm1',
            initial: m,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // No apuntado, o dentro de 3 días: nada.
    await pump(_meetup());
    expect(find.textContaining('Ubicación en directo'), findsNothing);
    await pump(
      _meetup(
        response: 'going',
        startsAt: DateTime.now().add(const Duration(days: 3)),
      ),
    );
    expect(find.textContaining('Ubicación en directo'), findsNothing);

    // Apuntado, el día, sin iniciar: espera al organizador.
    await pump(_meetup(response: 'going'));
    expect(
      find.text('Disponible cuando el organizador inicie la quedada'),
      findsOneWidget,
    );
    expect(find.text('Iniciar quedada'), findsNothing);

    // En curso: ya puede ver el mapa.
    await pump(_meetup(response: 'going', live: 'in_progress'));
    expect(find.text('Quedada en curso'), findsOneWidget);
    expect(find.text('Ver mapa ›'), findsOneWidget);
    expect(find.text('Finalizar quedada'), findsNothing);

    // Check-in con el GPS en la salida.
    (String, double, double)? checked;
    MeetupsApi.checkIn = (id, lat, lng) async {
      checked = (id, lat, lng);
      return _meetup(response: 'going', live: 'in_progress', checkedIn: true);
    };
    await tester.tap(find.text('Estoy en la salida'));
    await tester.pumpAndSettle();
    expect(checked, ('m1', 43.4601, -3.8001));
    expect(find.text('Check-in hecho: cuentas como asistente'), findsOneWidget);
    expect(find.text('Estoy en la salida'), findsNothing);

    // Organizador: inicia…
    String? started;
    MeetupsApi.start = (id, lat, lng) async {
      started = id;
      return _meetup(response: 'going', organizer: 'me', live: 'in_progress');
    };
    await pump(_meetup(response: 'going', organizer: 'me'));
    await tester.tap(find.text('Iniciar quedada').last);
    await tester.pumpAndSettle();
    expect(started, 'm1');
    expect(
      find.text('Estoy en la salida'),
      findsNothing,
    ); // el organizador ya cuenta
    expect(find.text('Quedada en curso'), findsOneWidget);

    // …y finaliza (con confirmación).
    String? finished;
    MeetupsApi.finish = (id) async {
      finished = id;
      return _meetup(response: 'going', organizer: 'me', live: 'finished');
    };
    await tester.tap(find.text('Finalizar quedada'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finalizar'));
    await tester.pumpAndSettle();
    expect(finished, 'm1');
    expect(find.text('Quedada terminada'), findsOneWidget);
    // Cerrada: ya no se puede volver a iniciar.
    expect(find.text('Iniciar quedada'), findsNothing);
  });

  testWidgets('Mapa en directo: ver al grupo y compartir tras avisar', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: const LiveMapScreen(meetupId: 'm1', title: 'Ruta por la costa'),
      ),
    );
    await tester.pump();
    sockets.single.push(_hello(positions: [_pos('ana', 'Ana', 43.4)]));
    await tester.pump();
    await tester.pump();
    expect(find.text('1 motero compartiendo'), findsOneWidget);
    expect(find.textContaining('Ana · '), findsOneWidget);

    await tester.tap(find.text('Compartir mi ubicación'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Solo la ven los que van'), findsOneWidget);
    await tester.tap(find.text('Compartir'));
    await tester.pumpAndSettle();
    expect(LiveMeetup.active.value?.sharing, isTrue);
    expect(find.text('Dejar de compartir'), findsOneWidget);

    // Salir de la pantalla no corta: se sigue compartiendo.
    await tester.pumpWidget(const SizedBox());
    expect(LiveMeetup.active.value?.sharing, isTrue);
    expect(sockets.single.closed, isFalse);
    LiveMeetup.resetForTests();
  });
}
