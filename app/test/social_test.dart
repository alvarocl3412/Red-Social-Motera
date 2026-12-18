import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rodada/data/api_client.dart';
import 'package:rodada/data/messages_service.dart';
import 'package:rodada/data/notifications_service.dart';
import 'package:rodada/data/posts_service.dart';
import 'package:rodada/data/users_service.dart';
import 'package:rodada/screens/messages/conversation_screen.dart';
import 'package:rodada/screens/notifications/notifications_screen.dart';
import 'package:rodada/screens/profile/edit_profile_screen.dart';
import 'package:rodada/screens/search/search_users_screen.dart';
import 'package:rodada/screens/settings/follow_requests_screen.dart';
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

const _ana = UserSummary(id: 'u2', username: 'ana_trail', name: 'Ana');

UserProfile _me({String username = 'yo'}) => UserProfile.fromJson({
  'id': 'me',
  'username': username,
  'display_name': 'Yo',
  'bio': 'Curvas',
  'is_private': false,
  'province': {'id': 39, 'name': 'Cantabria'},
  'tags': [],
  'relationship': {'is_me': true, 'can_see_content': true},
});

void main() {
  setUp(installFakeApi);

  testWidgets('User search asks the API by name or username', (tester) async {
    String? asked;
    UsersApi.search = (text, {cursor}) async {
      asked = text;
      return const Paged([_ana], null);
    };
    await _pump(tester, const SearchUsersScreen());

    expect(find.text('Busca moteros'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '@ana');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(asked, 'ana');
    expect(find.text('@ana_trail'), findsOneWidget);
  });

  testWidgets('Follow requests can be accepted', (tester) async {
    UsersApi.followRequests = ({cursor}) async =>
        Paged([FollowRequest(_ana, DateTime.now())], null);
    String? accepted;
    UsersApi.acceptRequest = (id) async => accepted = id;
    await _pump(tester, const FollowRequestsScreen());

    await tester.tap(find.text('Aceptar'));
    await tester.pumpAndSettle();
    expect(accepted, 'u2');
    expect(find.text('✓ Ahora te sigue'), findsOneWidget);
  });

  testWidgets('Notifications are shown and marked as read', (tester) async {
    NotificationsApi.list = ({cursor}) async => Paged([
      AppNotification(
        id: 'n1',
        type: 'like',
        actor: _ana,
        targetType: 'post',
        targetId: 'p1',
        read: false,
        at: DateTime.now(),
      ),
    ], null);
    var marked = false;
    NotificationsApi.markAllRead = () async => marked = true;
    await _pump(tester, const NotificationsScreen());

    expect(find.textContaining('le ha gustado tu publicación'), findsOneWidget);
    expect(marked, isTrue);
  });

  testWidgets('A notification can be removed by swiping or with «Eliminar»', (
    tester,
  ) async {
    AppNotification n(String id, String type) => AppNotification(
      id: id,
      type: type,
      actor: _ana,
      read: true,
      at: DateTime.now(),
    );
    NotificationsApi.list = ({cursor}) async =>
        Paged([n('n1', 'like'), n('n2', 'comment')], null);
    final deleted = <String>[];
    NotificationsApi.delete = (id) async => deleted.add(id);
    await _pump(tester, const NotificationsScreen());

    // Deslizar hacia la izquierda.
    await tester.drag(
      find.textContaining('le ha gustado tu publicación'),
      const Offset(-600, 0),
    );
    await tester.pumpAndSettle();
    expect(deleted, ['n1']);
    expect(find.textContaining('le ha gustado tu publicación'), findsNothing);

    // Mantener pulsado → «Eliminar notificación».
    await tester.longPress(find.textContaining('ha comentado tu publicación'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar notificación'));
    await tester.pumpAndSettle();
    expect(deleted, ['n1', 'n2']);
    expect(find.textContaining('ha comentado tu publicación'), findsNothing);
  });

  testWidgets('Edit profile sends only what changed; taken username is shown', (
    tester,
  ) async {
    Map<String, Object?>? sent;
    UsersApi.updateMe = (changes) async {
      sent = changes;
      throw const ApiException(409, 'USERNAME_TAKEN', 'En uso');
    };
    await _pump(tester, EditProfileScreen(profile: _me()));

    await tester.enterText(find.byType(TextField).at(1), 'otro_nombre');
    await tester.pump();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(sent, {'username': 'otro_nombre'});
    expect(find.text('Ese usuario ya existe'), findsOneWidget);
  });

  testWidgets('Private chat opens the conversation and sends', (tester) async {
    ConversationScreen.pollEvery = const Duration(hours: 1);
    MessagesApi.open = (id) async =>
        const Conversation(id: 'c1', other: _ana, unread: false);
    MessagesApi.messages = (id, {cursor}) async => const Paged([], null);
    MessagesApi.markRead = (id) async {};
    String? sent;
    MessagesApi.send = (id, text) async {
      sent = text;
      return DirectMessage(
        id: 'm1',
        senderId: 'me',
        at: DateTime.now(),
        text: text,
      );
    };
    await _pump(tester, const ConversationScreen(user: _ana));

    expect(find.text('Aún no habéis hablado'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Hola Ana');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(sent, 'Hola Ana');
    expect(find.text('Hola Ana'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
