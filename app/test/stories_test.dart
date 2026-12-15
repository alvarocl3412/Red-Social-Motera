import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'fakes.dart';

import 'package:rodada/data/stories_service.dart';
import 'package:rodada/screens/home/feed_screen.dart';
import 'package:rodada/screens/stories/create_story_screen.dart';
import 'package:rodada/screens/stories/story_editor_screen.dart';
import 'package:rodada/screens/stories/story_screen.dart';
import 'package:rodada/theme/app_theme.dart';

Widget _app(Widget child) =>
    MaterialApp(theme: AppTheme.dark(useGoogleFonts: false), home: child);

StoryGroup _group(String userId, String name, {bool seen = false}) =>
    StoryGroup.fromJson({
      'user': {
        'id': userId,
        'username': name.toLowerCase(),
        'display_name': name,
      },
      'all_seen': seen,
      'stories': [
        {
          'id': 's-$userId',
          'media_type': 'image',
          'media_url': null,
          'view_count': userId == 'me' ? 3 : null,
          'seen': seen,
          'place_name': 'Potes',
          'created_at': DateTime.now().millisecondsSinceEpoch ~/ 1000 - 600,
          'expires_at': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
        },
      ],
    });

late String _photo;

void main() {
  setUpAll(() {
    final dir = Directory.systemTemp.createTempSync('rodada_story');
    _photo = '${dir.path}/foto.png';
    File(
      _photo,
    ).writeAsBytesSync(img.encodePng(img.Image(width: 9, height: 16)));
  });
  setUp(installFakeApi);

  testWidgets('The home bar shows the stories of people I follow', (
    tester,
  ) async {
    StoriesApi.feed = () async => [_group('u2', 'Lucía Martín')];
    await tester.pumpWidget(_app(const Scaffold(body: FeedScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Tu historia'), findsOneWidget);
    expect(find.text('Lucía'), findsOneWidget);
  });

  testWidgets('Without a camera it still offers the gallery', (tester) async {
    await tester.pumpWidget(_app(const CreateStoryScreen()));
    await tester.pumpAndSettle();
    expect(find.text('No se encuentra ninguna cámara.'), findsOneWidget);
    expect(find.byTooltip('Galería'), findsOneWidget);
  });

  testWidgets('Editor: add a text, then undo it', (tester) async {
    await tester.pumpWidget(
      _app(StoryEditorScreen(media: StoryMedia(path: _photo, isVideo: false))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Añadir texto'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Rumbo a Potes');
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();
    expect(find.text('Rumbo a Potes'), findsOneWidget);

    await tester.tap(find.byTooltip('Deshacer'));
    await tester.pumpAndSettle();
    expect(find.text('Rumbo a Potes'), findsNothing);
  });

  testWidgets('Editor: stickers with my data and motorbike ones', (
    tester,
  ) async {
    StoryEditorScreen.mainBike = () async => 'Yamaha MT-07';
    await tester.pumpWidget(
      _app(StoryEditorScreen(media: StoryMedia(path: _photo, isVideo: false))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Pegatinas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Parada café'));
    await tester.pumpAndSettle();
    expect(find.text('PARADA CAFÉ'), findsOneWidget);

    await tester.tap(find.byTooltip('Pegatinas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mi moto'));
    await tester.pumpAndSettle();
    expect(find.text('YAMAHA MT-07'), findsOneWidget);
  });

  testWidgets('My story shows its views and can be deleted', (tester) async {
    String? deleted;
    StoriesApi.delete = (id) async => deleted = id;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => StoryScreen(groups: [_group('me', 'Yo')]),
                ),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('3 vistas'), findsOneWidget);
    expect(find.text('Potes'), findsOneWidget);

    await tester.tap(find.byTooltip('Opciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Borrar historia'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Borrar').last);
    await tester.pumpAndSettle();
    expect(deleted, 's-me');
    expect(find.byType(StoryScreen), findsNothing);
  });

  testWidgets('Viewing someone else\'s story marks it as seen', (tester) async {
    final seen = <String>[];
    StoriesApi.markSeen = (id) async => seen.add(id);
    final g = _group('u2', 'Lucía Martín');
    await tester.pumpWidget(_app(StoryScreen(groups: [g])));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(seen, ['s-u2']);
    expect(g.allSeen, isTrue);
    expect(find.byTooltip('Opciones'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('Video stories carry their effects layer and colour filter', () {
    final s = StoryItem.fromJson({
      'id': 'v1',
      'media_type': 'video',
      'media_url': 'https://x/v.mp4',
      'overlay_url': 'https://x/capa.png',
      'filter': 'montana',
      'duration_s': 8,
      'created_at': 0,
      'expires_at': 0,
    });
    expect(s.isVideo, isTrue);
    expect(s.overlayUrl, 'https://x/capa.png');
    expect(StoryFilter.bySlug(s.filter)?.name, 'Montaña');
    expect(StoryFilter.bySlug(null), isNull);
    expect(storyFilters.map((f) => f.slug), [
      'normal',
      'asfalto',
      'atardecer',
      'montana',
      'vintage',
      'intenso',
    ]);
  });
}
