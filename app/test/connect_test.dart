import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rodada/data/clubs_service.dart';
import 'package:rodada/data/demo.dart';
import 'package:rodada/data/location_service.dart';
import 'package:rodada/data/meetup_calendar.dart';
import 'package:rodada/data/meetups_service.dart';
import 'package:rodada/data/posts_service.dart';
import 'package:rodada/data/users_service.dart';
import 'package:rodada/screens/clubs/club_screen.dart';
import 'package:rodada/screens/meetups/meetup_detail_screen.dart';
import 'package:rodada/screens/meetups/meetups_screen.dart';
import 'package:rodada/screens/posts/post_detail_screen.dart';
import 'package:rodada/screens/profile/other_profile_screen.dart';
import 'package:rodada/theme/app_theme.dart';

import 'fakes.dart';

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view
    ..physicalSize = const Size(390 * 3, 844 * 3)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(theme: AppTheme.dark(useGoogleFonts: false), home: home),
  );
  await tester.pumpAndSettle();
}

DemoMeetup _meetup({
  String? response,
  String organizer = 'otro',
  double? lat,
  double? lng,
}) => DemoMeetup(
  lat: lat,
  lng: lng,
  id: 'm1',
  title: 'Ruta por la costa',
  day: 12,
  month: 'dic',
  when: 'Sáb 9:00',
  place: 'Paseo de Pereda',
  city: 'Santander, Cantabria',
  km: 0,
  going: 3,
  organizer: 'Ana',
  organizerId: organizer,
  myResponse: response,
  startsAt: DateTime(2026, 12, 12, 9),
  distanceKm: 4,
);

void main() {
  setUp(installFakeApi);

  testWidgets('Meetups tab searches near the phone, 50 km by default', (
    tester,
  ) async {
    LatLng? sentNear;
    double? sentRadius;
    MeetupsScreen.location = () async =>
        const LocationResult.ok(LatLng(43.46, -3.80));
    MeetupsApi.search = ({near, radiusKm = 50, text, clubId, cursor}) async {
      sentNear = near;
      sentRadius = radiusKm;
      return Paged([_meetup()], null);
    };
    await _pump(tester, const Scaffold(body: MeetupsScreen()));

    expect(sentNear?.lat, 43.46);
    expect(sentRadius, 50);
    expect(find.textContaining('Ruta por la costa'), findsOneWidget);

    await tester.tap(find.text('100 km'));
    await tester.pumpAndSettle();
    expect(sentRadius, 100);
  });

  testWidgets('Meetups map: one pin per meetup, tap shows its card', (
    tester,
  ) async {
    double? sentRadius;
    String? joined;
    MeetupsScreen.location = () async =>
        const LocationResult.ok(LatLng(43.35, -4.05));
    MeetupsApi.search = ({near, radiusKm = 50, text, clubId, cursor}) async {
      sentRadius = radiusKm;
      return Paged([
        _meetup(lat: 43.46, lng: -3.80),
        DemoMeetup(
          id: 'm2',
          title: 'Sin punto en el mapa',
          day: 14,
          month: 'dic',
          when: 'Dom 10:00',
          place: 'Plaza',
          city: 'Suances',
          km: 0,
          going: 1,
        ),
      ], null);
    };
    MeetupsApi.respond = (id, response) async {
      joined = response;
      return _meetup(response: response);
    };
    await _pump(tester, const Scaffold(body: MeetupsScreen()));
    await tester.tap(find.byTooltip('Ver en mapa'));
    await tester.pumpAndSettle();

    expect(find.text('1 quedada a menos de 50 km'), findsOneWidget);
    expect(find.byKey(const ValueKey('pin-m1')), findsOneWidget);
    expect(find.text('Ver quedada ›'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('pin-m1')));
    await tester.pumpAndSettle();
    expect(find.text('Ver quedada ›'), findsOneWidget);
    expect(find.text('Santander, Cantabria · a 4 km'), findsOneWidget);

    await tester.tap(find.text('Apuntarme'));
    await tester.pumpAndSettle();
    expect(joined, 'going');
    expect(find.text('✓ Apuntado'), findsOneWidget);

    await tester.tap(find.text('100 km'));
    await tester.pumpAndSettle();
    expect(sentRadius, 100);

    // Volver a la lista.
    await tester.tap(find.byTooltip('Ver en lista'));
    await tester.pumpAndSettle();
    expect(find.text('Ver quedada ›'), findsNothing);
    expect(find.textContaining('Sin punto en el mapa'), findsOneWidget);
  });

  testWidgets('Meetup detail: join and see the new state', (tester) async {
    MeetupsApi.get = (id) async => _meetup();
    String? sent;
    MeetupsApi.respond = (id, response) async {
      sent = response;
      return _meetup(response: response);
    };
    await _pump(tester, MeetupDetailScreen(meetupId: 'm1', initial: _meetup()));

    await tester.tap(find.text('Apuntarme'));
    await tester.pumpAndSettle();
    expect(sent, 'going');
    expect(find.text('✓ Apuntado'), findsOneWidget);
  });

  testWidgets('My own meetup can be cancelled, not joined', (tester) async {
    MeetupsApi.get = (id) async => _meetup(response: 'going', organizer: 'me');
    var cancelled = false;
    MeetupsApi.cancel = (id) async => cancelled = true;
    await _pump(tester, const MeetupDetailScreen(meetupId: 'm1'));

    expect(find.text('Apuntarme'), findsNothing);
    await tester.tap(find.text('Cancelar quedada'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar quedada').last);
    await tester.pumpAndSettle();
    expect(cancelled, isTrue);
  });

  testWidgets('Club: join a public club', (tester) async {
    var joined = false;
    ClubsApi.get = (id) async => Club(
      id: 'c1',
      name: 'Moteros de Cantabria',
      memberCount: joined ? 2 : 1,
      role: joined ? 'member' : null,
      status: joined ? 'active' : null,
    );
    ClubsApi.posts = (id, {cursor}) async => const Paged([], null);
    ClubsApi.join = (id) async {
      joined = true;
      return 'active';
    };
    await _pump(tester, const ClubScreen(clubId: 'c1'));

    expect(find.text('Unirme al club'), findsOneWidget);
    await tester.tap(find.text('Unirme al club'));
    await tester.pumpAndSettle();
    expect(joined, isTrue);
    expect(find.text('✓ Miembro'), findsOneWidget);
    expect(find.text('El muro está vacío'), findsOneWidget);
  });

  testWidgets('Profile: follow a public account', (tester) async {
    UsersApi.get = (id) async => UserProfile.fromJson({
      'id': 'u2',
      'username': 'ana_trail',
      'display_name': 'Ana',
      'is_private': false,
      'followers_count': 4,
      'following_count': 2,
      'posts_count': 0,
      'total_km': 1234.5,
      'tags': [],
      'relationship': {
        'is_me': false,
        'following': 'none',
        'follows_me': false,
        'can_see_content': true,
      },
    });
    PostsApi.byUser = (id, {cursor}) async => const Paged([], null);
    String? followed;
    UsersApi.follow = (id) async {
      followed = id;
      return 'accepted';
    };
    await _pump(tester, const OtherProfileScreen(userId: 'u2'));

    expect(find.text('1.235'), findsOneWidget);
    await tester.tap(find.text('Seguir'));
    await tester.pumpAndSettle();
    expect(followed, 'u2');
    expect(find.text('Siguiendo'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
  });

  testWidgets('Post detail: comments are loaded and sent to the API', (
    tester,
  ) async {
    const post = DemoPost(
      id: 'p1',
      authorId: 'u2',
      author: 'Ana',
      username: 'ana_trail',
      place: 'Santander',
      ago: 'hace 1 h',
      image: null,
      likes: 2,
      comments: 0,
      text: 'Hola',
    );
    PostsApi.get = (id) async => post;
    String? sent;
    PostsApi.addComment = (id, text) async {
      sent = text;
      return PostComment(
        id: 'c1',
        authorId: 'me',
        author: 'Yo',
        username: 'yo',
        text: text,
        ago: 'ahora',
      );
    };
    await _pump(tester, const PostDetailScreen(postId: 'p1'));

    expect(
      find.text('Aún no hay comentarios. ¡Sé el primero!'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), '¡Qué ruta!');
    await tester.tap(find.text('Publicar'));
    await tester.pumpAndSettle();
    expect(sent, '¡Qué ruta!');
    expect(find.textContaining('¡Qué ruta!'), findsOneWidget);
  });

  testWidgets('Joining adds the meetup to the calendar, leaving removes it', (
    tester,
  ) async {
    MeetupsApi.get = (id) async => _meetup();
    MeetupsApi.respond = (id, response) async => _meetup(response: response);
    DemoMeetup? added;
    final removed = <String>[];
    MeetupCalendar.addEvent = (m, old) async {
      added = m;
      return 'cal1|ev1';
    };
    MeetupCalendar.removeEvent = (ref) async => removed.add(ref);
    await _pump(tester, MeetupDetailScreen(meetupId: 'm1', initial: _meetup()));

    await tester.tap(find.text('Apuntarme'));
    await tester.pumpAndSettle();
    expect(added?.title, 'Ruta por la costa');
    expect(added?.startsAt, DateTime(2026, 12, 12, 9));
    expect(
      find.text('¡Apuntado! Nos vemos allí. Añadida a tu calendario.'),
      findsOneWidget,
    );

    ScaffoldMessenger.of(
      tester.element(find.text('✓ Apuntado')),
    ).removeCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.tap(find.text('✓ Apuntado'));
    await tester.pumpAndSettle();
    expect(removed, ['cal1|ev1']);
    expect(
      find.text('Ya no estás apuntado. Quitada de tu calendario.'),
      findsOneWidget,
    );
  });

  testWidgets('Without calendar permission you still join', (tester) async {
    MeetupsApi.get = (id) async => _meetup();
    MeetupsApi.respond = (id, response) async => _meetup(response: response);
    MeetupCalendar.addEvent = (m, old) async => null;
    await _pump(tester, MeetupDetailScreen(meetupId: 'm1', initial: _meetup()));
    await tester.tap(find.text('Apuntarme'));
    await tester.pumpAndSettle();
    expect(find.text('✓ Apuntado'), findsOneWidget);
    expect(
      find.textContaining('Sin permiso para el calendario'),
      findsOneWidget,
    );
  });
}
