import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

import 'package:rodada/data/demo.dart';
import 'package:rodada/data/feed_service.dart';
import 'package:rodada/data/location_service.dart';
import 'package:rodada/screens/home/feed_screen.dart';
import 'package:rodada/theme/app_theme.dart';
import 'package:rodada/widgets/meetup_card.dart';
import 'package:rodada/widgets/post_card.dart';

Future<void> _pump(WidgetTester tester) async {
  tester.view
    ..physicalSize = const Size(390 * 3, 844 * 3)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(useGoogleFonts: false),
      home: const Scaffold(body: FeedScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

DemoPost _post(String id, String author) => DemoPost(
  id: id,
  author: author,
  username: author.toLowerCase(),
  place: 'Madrid',
  ago: 'hace 1 h',
  image: null,
  likes: 3,
  comments: 1,
  text: 'Publicación de $author',
);

void main() {
  setUp(installFakeApi);

  test('Maps the API JSON of a post and a meetup', () {
    final post = postFromJson({
      'id': 'p1',
      'author': {'username': 'lucia_m', 'display_name': 'Lucía'},
      'body': 'Hola',
      'photos': [],
      'place': null,
      'like_count': 4,
      'comment_count': 2,
      'liked_by_me': true,
      'created_at': DateTime.now().millisecondsSinceEpoch ~/ 1000 - 7200,
    });
    expect(post.author, 'Lucía');
    expect(post.image, isNull);
    expect(post.likedByMe, isTrue);
    expect(post.ago, 'hace 2 h');

    final meetup = meetupFromJson({
      'id': 'm1',
      'title': 'Ruta de los pantanos',
      'starts_at': DateTime(2026, 12, 12, 9, 30).millisecondsSinceEpoch ~/ 1000,
      'meeting_point': {
        'name': 'Plaza',
        'city': 'Collado Villalba',
        'province': 'Madrid',
      },
      'organizer': {'display_name': 'Ana'},
      'going_count': 5,
      'distance_km': 12.4,
      'route_id': null,
    });
    expect(meetup.day, 12);
    expect(meetup.month, 'dic');
    expect(meetup.when, 'Sáb 9:30');
    expect(meetup.city, 'Collado Villalba, Madrid');
    expect(meetup.distanceKm, 12.4);
    expect(meetup.hasRoute, isFalse);
  });

  testWidgets('Sends the phone location and shows posts and nearby meetups', (
    tester,
  ) async {
    LatLng? sentNear;
    FeedScreen.location = () async =>
        const LocationResult.ok(LatLng(40.42, -3.70));
    FeedScreen.loader = ({cursor, near}) async {
      sentNear = near;
      return FeedPage([
        FeedPost(_post('p1', 'Lucía')),
        const FeedMeetup(
          DemoMeetup(
            id: 'm1',
            title: 'Ruta de los pantanos',
            day: 12,
            month: 'dic',
            when: 'Sáb 9:30',
            place: 'Plaza',
            city: 'Madrid',
            km: 0,
            going: 5,
            distanceKm: 12,
          ),
          going: false,
        ),
      ], null);
    };
    await _pump(tester);

    expect(sentNear?.lat, 40.42);
    expect(find.byType(PostCard), findsOneWidget);
    expect(find.byType(MeetupCard), findsOneWidget);
    expect(find.textContaining('a 12 km'), findsOneWidget);
    expect(find.textContaining('Da permiso de ubicación'), findsNothing);
    // Las quedadas van arriba, antes de las publicaciones, aunque la API
    // las mande mezcladas.
    expect(find.text('Quedadas cerca de ti'), findsOneWidget);
    final meetupY = tester.getTopLeft(find.byType(MeetupCard)).dy;
    final postY = tester.getTopLeft(find.byType(PostCard)).dy;
    expect(meetupY, lessThan(postY));
  });

  testWidgets('Without nearby meetups the section is hidden', (tester) async {
    FeedScreen.location = () async =>
        const LocationResult.ok(LatLng(40.42, -3.70));
    FeedScreen.loader = ({cursor, near}) async =>
        FeedPage([FeedPost(_post('p1', 'Lucía'))], null);
    await _pump(tester);
    expect(find.byType(PostCard), findsOneWidget);
    expect(find.text('Quedadas cerca de ti'), findsNothing);
  });

  testWidgets('Without location: no meetups and a notice; empty state', (
    tester,
  ) async {
    LatLng? sentNear = const LatLng(0, 0);
    FeedScreen.location = () async =>
        const LocationResult.fail(LocationProblem.denied);
    FeedScreen.loader = ({cursor, near}) async {
      sentNear = near;
      return const FeedPage([], null);
    };
    await _pump(tester);

    expect(sentNear, isNull);
    expect(find.textContaining('Da permiso de ubicación'), findsOneWidget);
    expect(find.text('Aún no hay nada por aquí'), findsOneWidget);
  });

  testWidgets('Loads the next page when scrolling to the end', (tester) async {
    final cursors = <String?>[];
    FeedScreen.location = () async =>
        const LocationResult.fail(LocationProblem.denied);
    FeedScreen.loader = ({cursor, near}) async {
      cursors.add(cursor);
      if (cursor == null) {
        return FeedPage([
          for (var i = 0; i < 4; i++) FeedPost(_post('a$i', 'Autor$i')),
        ], 'next');
      }
      return FeedPage([FeedPost(_post('b0', 'Último'))], null);
    };
    await _pump(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
    await tester.pumpAndSettle();

    expect(cursors, [null, 'next']);
    expect(find.text('Ya lo has visto todo'), findsOneWidget);
  });
}
