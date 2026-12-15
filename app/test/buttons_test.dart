import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rodada/data/demo.dart';
import 'package:rodada/data/garage_service.dart';
import 'package:rodada/data/media_actions.dart';
import 'package:rodada/data/messages_service.dart';
import 'package:rodada/data/posts_service.dart';
import 'package:rodada/data/routes_service.dart';
import 'package:rodada/data/uploads.dart';
import 'package:rodada/data/users_service.dart';
import 'package:rodada/data/auth_service.dart' show LoginFailure;
import 'package:rodada/screens/auth/recover_password_screen.dart';
import 'package:rodada/screens/messages/conversation_screen.dart';
import 'package:rodada/screens/posts/post_detail_screen.dart';
import 'package:rodada/screens/profile/edit_bike_screen.dart';
import 'package:rodada/screens/profile/edit_profile_screen.dart';
import 'package:rodada/screens/routes/route_detail_screen.dart';
import 'package:rodada/screens/settings/settings_screen.dart';
import 'package:rodada/theme/app_theme.dart';
import 'package:rodada/widgets/meetup_card.dart';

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

// PNG de 1×1 válido (Image.memory lo tiene que poder pintar).
final _jpeg = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

UserProfile _me() => UserProfile.fromJson(const {
  'id': 'me',
  'username': 'yo',
  'display_name': 'Yo',
  'relationship': {'is_me': true, 'can_see_content': true},
});

/// Elige «Elegir de la galería» en la hoja de foto.
Future<void> _gallery(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.tap(find.text('Elegir de la galería'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    installFakeApi();
    Uploads.pickPhoto = ({required source, maxSide = 1600}) async =>
        PickedPhoto(_jpeg);
  });

  testWidgets('Edit profile uploads a new avatar and saves it', (tester) async {
    final uploads = <String>[];
    Uploads.upload = (purpose, bytes, {contentType = 'image/jpeg'}) async {
      uploads.add(purpose);
      return 'u/me/avatar/a.jpg';
    };
    Map<String, Object?>? sent;
    UsersApi.updateMe = (changes) async {
      sent = changes;
      return _me();
    };
    await _pump(tester, EditProfileScreen(profile: _me()));
    await tester.tap(find.text('Poner foto'));
    await _gallery(tester);
    expect(uploads, ['avatar']);
    expect(sent, {'avatar_key': 'u/me/avatar/a.jpg'});
  });

  testWidgets('Chat sends a photo', (tester) async {
    ConversationScreen.pollEvery = const Duration(hours: 1);
    const ana = UserSummary(id: 'u2', username: 'ana', name: 'Ana');
    MessagesApi.open = (id) async =>
        const Conversation(id: 'c1', other: ana, unread: false);
    MessagesApi.messages = (id, {cursor}) async => const Paged([], null);
    MessagesApi.markRead = (id) async {};
    Uploads.upload = (purpose, bytes, {contentType = 'image/jpeg'}) async {
      expect(purpose, 'message_image');
      return 'u/me/message_image/x.jpg';
    };
    String? key;
    MessagesApi.sendPhoto = (id, k) async {
      key = k;
      return DirectMessage(id: 'm1', senderId: 'me', at: DateTime.now());
    };
    await _pump(tester, const ConversationScreen(user: ana));
    await tester.tap(find.byTooltip('Enviar foto'));
    await _gallery(tester);
    expect(key, 'u/me/message_image/x.jpg');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Bike photo is uploaded when saving', (tester) async {
    final bike = Motorcycle.fromJson(const {
      'id': 'm1',
      'brand': 'Yamaha',
      'model': 'MT-07',
      'is_main': true,
      'odometer_km': 1000,
      'photos': [
        {'id': 'p0', 'url': 'https://x/old.jpg'},
      ],
      'created_at': 1640995200,
    });
    Uploads.upload = (purpose, bytes, {contentType = 'image/jpeg'}) async {
      expect(purpose, 'motorcycle_photo');
      return 'u/me/motorcycle_photo/new.jpg';
    };
    String? added;
    String? removed;
    GarageApi.addPhoto = (id, key) async {
      added = key;
      return bike;
    };
    GarageApi.deletePhoto = (id, photoId) async => removed = photoId;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: Scaffold(body: EditBikeScreen(bike: bike)),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Cambiar foto'));
    await _gallery(tester);
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(added, 'u/me/motorcycle_photo/new.jpg');
    expect(removed, 'p0');
  });

  testWidgets('Delete account asks for BORRAR and calls the API', (
    tester,
  ) async {
    var deleted = false;
    SettingsScreen.deleteAccount = () async => deleted = true;
    await _pump(tester, const SettingsScreen());
    await tester.scrollUntilVisible(find.text('Borrar mi cuenta'), 300);
    await tester.tap(find.text('Borrar mi cuenta'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'BORRAR');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Borrar mi cuenta'));
    await tester.pump();
    await tester.pump();
    expect(deleted, isTrue);
  });

  testWidgets('«Ver ruta» on a meetup opens the route', (tester) async {
    RoutesApi.get = (id) async => PublicRoute.fromJson({
      'id': id,
      'title': 'Costa',
      'author': {'id': 'u2', 'username': 'ana', 'display_name': 'Ana'},
      'origin': {'name': 'Suances', 'lat': 43.43, 'lng': -4.04},
      'destination': {'name': 'Comillas', 'lat': 43.38, 'lng': -4.29},
      'waypoints': [],
      'distance_km': 40,
      'duration_min': 50,
      'tags': [],
      'rating': {'average': null, 'count': 0, 'mine': null},
      'source': 'manual',
      'visibility': 'public',
      'created_at': 1796900000,
    });
    final m = DemoMeetup(
      id: 'q1',
      title: 'Quedada',
      day: 12,
      month: 'DIC',
      when: 'Sáb 9:00',
      place: 'Plaza',
      city: 'Suances',
      km: 5,
      going: 2,
      routeId: 'r1',
    );
    await _pump(
      tester,
      Scaffold(
        body: MeetupCard(meetup: m, onJoin: (_) async {}),
      ),
    );
    await tester.tap(find.text('Ver ruta'));
    await tester.pumpAndSettle();
    expect(find.byType(RouteDetailScreen), findsOneWidget);
  });

  testWidgets('My post can be saved to the gallery and shared', (tester) async {
    const post = DemoPost(
      id: 'p1',
      authorId: 'me',
      author: 'Yo',
      username: 'yo',
      place: 'Suances',
      ago: 'ahora',
      image: 'https://x/1.jpg',
      photos: ['https://x/1.jpg', 'https://x/2.jpg'],
      likes: 0,
      comments: 0,
      text: 'Vuelta por la costa',
    );
    PostsApi.get = (id) async => post;
    List<MediaItem>? saved;
    MediaActions.saveToGallery = (items) async {
      saved = items;
      return items.length;
    };
    String? sharedText;
    MediaActions.share = (items, {text}) async => sharedText = text;
    await _pump(tester, const PostDetailScreen(postId: 'p1', initial: post));
    await tester.tap(find.byTooltip('Más opciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar en la galería'));
    await tester.pumpAndSettle();
    expect(saved?.map((m) => m.url), ['https://x/1.jpg', 'https://x/2.jpg']);
    expect(find.text('2 archivos guardados en la galería'), findsOneWidget);

    await tester.tap(find.byTooltip('Más opciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compartir'));
    await tester.pumpAndSettle();
    // El texto de la publicación y su enlace para abrirla en MotoVerse.
    expect(
      sharedText,
      'Vuelta por la costa\n\nhttps://rodada-api.pages.dev/p/p1',
    );
  });

  testWidgets('Recover password really asks Firebase for the email', (
    tester,
  ) async {
    final sent = <String>[];
    RecoverPasswordScreen.sendReset = (email) async {
      if (sent.isEmpty) {
        sent.add('x');
        throw const LoginFailure('Demasiados intentos.');
      }
      sent.add(email);
    };
    await _pump(tester, const RecoverPasswordScreen());
    await tester.enterText(find.byType(TextField), 'ana@correo.com');
    await tester.pump();
    await tester.tap(find.text('Enviar enlace'));
    await tester.pumpAndSettle();
    expect(find.text('Demasiados intentos.'), findsOneWidget);
    expect(find.text('Revisa tu correo'), findsNothing);

    await tester.tap(find.text('Enviar enlace'));
    await tester.pumpAndSettle();
    expect(sent.last, 'ana@correo.com');
    expect(find.text('Revisa tu correo'), findsOneWidget);
  });
}
