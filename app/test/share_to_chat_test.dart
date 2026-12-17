import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rodada/data/demo.dart';
import 'package:rodada/data/posts_service.dart';
import 'package:rodada/data/users_service.dart';
import 'package:rodada/screens/posts/shared_post_preview.dart';
import 'package:rodada/theme/app_theme.dart';
import 'package:rodada/widgets/chat.dart';
import 'package:rodada/widgets/post_card.dart';
import 'package:rodada/widgets/send_post_sheet.dart';

const _id = '01a28421-b6de-7661-b03b-c15e401e80e5';

const _post = DemoPost(
  id: _id,
  author: 'Álvaro',
  username: 'alvaro',
  place: '',
  ago: '1 h',
  image: null,
  text: 'Día de limpieza',
  likes: 0,
  comments: 0,
);

void main() {
  test('Only a bare MotoVerse post link is a shared post', () {
    expect(sharedPostId('https://rodada-api.pages.dev/p/$_id'), _id);
    expect(sharedPostId(' https://rodada-api.pages.dev/p/$_id\n'), _id);
    expect(sharedPostId('mira https://rodada-api.pages.dev/p/$_id'), isNull);
    expect(sharedPostId('https://rodada-api.pages.dev/r/$_id'), isNull);
    expect(sharedPostId('hola'), isNull);
  });

  testWidgets('A post is sent by chat to a follower', (tester) async {
    final queries = <String>[];
    ShareToChat.contacts = (q) async {
      queries.add(q);
      return const [
        UserSummary(id: 'u1', username: 'lucia', name: 'Lucía'),
        UserSummary(id: 'u2', username: 'pablo', name: 'Pablo'),
      ];
    };
    final sent = <(String, String)>[];
    ShareToChat.send = (to, postId) async => sent.add((to.id, postId));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: const Scaffold(
          body: SingleChildScrollView(child: PostCard(post: _post)),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Enviar por chat'));
    await tester.pumpAndSettle();
    expect(find.text('Enviar a…'), findsOneWidget);
    expect(find.text('Lucía'), findsOneWidget);
    await tester.tap(find.text('Enviar').first);
    await tester.pumpAndSettle();
    expect(sent, [('u1', _id)]);
    expect(find.text('Enviado'), findsOneWidget);
  });

  testWidgets('A shared post shows as a card in the chat', (tester) async {
    PostsApi.get = (id) async => _post;
    final link = 'https://rodada-api.pages.dev/p/$_id';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: Scaffold(
          body: ChatBubble(
            text: '',
            time: '10:00',
            attachment: SharedPostPreview(postId: sharedPostId(link)!),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Álvaro'), findsOneWidget);
    expect(find.text('Día de limpieza'), findsOneWidget);
    expect(find.text(link), findsNothing);
  });
}
