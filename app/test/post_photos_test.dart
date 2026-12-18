import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rodada/data/demo.dart';
import 'package:rodada/data/posts_service.dart';
import 'package:rodada/data/uploads.dart';
import 'package:rodada/screens/posts/create_post_screen.dart';
import 'package:rodada/theme/app_theme.dart';
import 'package:rodada/widgets/post_card.dart';

// PNG de 1x1 para las miniaturas.
final _png = Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

void main() {
  testWidgets('A post can carry several photos without text', (tester) async {
    Uploads.pickPhotos = ({limit = 10, maxSide = 1600}) async => [
      for (var i = 0; i < 3; i++) PickedPhoto(_png),
    ];
    final uploaded = <String>[];
    Uploads.upload = (purpose, bytes, {contentType = 'image/jpeg'}) async {
      expect(purpose, 'post_photo');
      uploaded.add('k${uploaded.length}');
      return uploaded.last;
    };
    List<String>? sentKeys;
    String? sentText;
    PostsApi.create =
        ({
          required text,
          photoKeys = const [],
          placeName,
          clubId,
          routeId,
        }) async {
          sentKeys = photoKeys;
          sentText = text;
          return const DemoPost(
            author: 'Yo',
            username: 'yo',
            place: '',
            ago: 'ahora',
            image: null,
            likes: 0,
            comments: 0,
          );
        };
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: const CreatePostScreen(),
      ),
    );
    await tester.tap(find.text('Añadir fotos (hasta 10)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elegir de la galería'));
    await tester.pumpAndSettle();
    expect(find.text('Portada'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).first, warnIfMissed: true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Publicar'));
    await tester.pumpAndSettle();
    expect(sentKeys, ['k0', 'k1']);
    expect(sentText, '');
  });

  testWidgets('A post with several photos shows 1/3 and swipes', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: const Scaffold(
          body: SingleChildScrollView(
            child: PostCard(
              post: DemoPost(
                author: 'Lucía',
                username: 'lucia',
                place: 'Potes',
                ago: '1 h',
                image: 'https://x/1.jpg',
                photos: [
                  'https://x/1.jpg',
                  'https://x/2.jpg',
                  'https://x/3.jpg',
                ],
                likes: 0,
                comments: 0,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('1/3'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('2/3'), findsOneWidget);
  });

  testWidgets('A like given elsewhere shows after reloading', (tester) async {
    DemoPost post(bool liked) => DemoPost(
      id: 'p1',
      author: 'Yo',
      username: 'yo',
      place: '',
      ago: '1 h',
      image: null,
      text: 'Hola',
      likes: liked ? 1 : 0,
      comments: 0,
      likedByMe: liked,
    );
    Widget app(bool liked) => MaterialApp(
      theme: AppTheme.dark(useGoogleFonts: false),
      home: Scaffold(
        body: PostCard(key: const ValueKey('p1'), post: post(liked)),
      ),
    );
    await tester.pumpWidget(app(false));
    expect(find.byIcon(Icons.two_wheeler_outlined), findsOneWidget);
    await tester.pumpWidget(app(true));
    expect(find.byIcon(Icons.two_wheeler_outlined), findsNothing);
    expect(find.text('1 me gusta'), findsOneWidget);
  });

  testWidgets('A like removed elsewhere goes away after reloading', (
    tester,
  ) async {
    Widget app() => MaterialApp(
      theme: AppTheme.dark(useGoogleFonts: false),
      home: Scaffold(
        body: PostCard(
          key: const ValueKey('p1'),
          // ignore: prefer_const_constructors
          post: DemoPost(
            id: 'p1',
            author: 'Yo',
            username: 'yo',
            place: '',
            ago: '1 h',
            image: null,
            text: 'Hola',
            likes: 0,
            comments: 0,
          ),
          onLike: (_) async => null,
        ),
      ),
    );
    await tester.pumpWidget(app());
    await tester.tap(find.byIcon(Icons.two_wheeler_outlined));
    await tester.pump();
    expect(find.text('1 me gusta'), findsOneWidget);
    // Lo quito en el perfil y el inicio recarga: llega igual que antes.
    await tester.pumpWidget(app());
    expect(find.byIcon(Icons.two_wheeler_outlined), findsOneWidget);
  });

  testWidgets('A like already given on another phone does not count twice', (
    tester,
  ) async {
    // En este móvil la lista es antigua: dice que no le he dado, pero el
    // único «me gusta» que tiene ya es mío (lo di en otro móvil).
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: Scaffold(
          body: PostCard(
            // ignore: prefer_const_constructors
            post: DemoPost(
              id: 'p1',
              author: 'Otro',
              username: 'otro',
              place: '',
              ago: '1 h',
              image: null,
              text: 'Hola',
              likes: 1,
              comments: 0,
            ),
            onLike: (_) async => 1, // el servidor sigue teniendo 1
          ),
        ),
      ),
    );
    expect(find.text('1 me gusta'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.two_wheeler_outlined));
    await tester.pump();
    await tester.pump();
    expect(find.text('1 me gusta'), findsOneWidget);
    expect(find.text('2 me gusta'), findsNothing);
  });
}
