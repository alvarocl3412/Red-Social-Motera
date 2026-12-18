import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rodada/data/demo.dart';
import 'package:rodada/theme/app_theme.dart';
import 'package:rodada/widgets/post_card.dart';

const _long =
    'Hoy ha tocado día de limpieza de la moto, con espuma por todas partes, '
    'cadena engrasada, llantas como nuevas y una vuelta corta para secarla '
    'antes de guardarla en el garaje hasta el fin de semana que viene.';

DemoPost _post({String? text = _long, int comments = 3}) => DemoPost(
  id: 'p1',
  author: 'Álvaro',
  username: 'alvaro',
  place: 'Torrelavega',
  ago: 'hace 7 min',
  image: 'assets/none.jpg',
  text: text,
  likes: 0,
  comments: comments,
);

void main() {
  testWidgets('Instagram style: tap does nothing, double tap likes, «más»', (
    tester,
  ) async {
    var opened = 0;
    final likes = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 360,
              child: PostCard(
                post: _post(),
                onOpen: () => opened++,
                onLike: (l) async {
                  likes.add(l);
                  return null;
                },
              ),
            ),
          ),
        ),
      ),
    );

    // Tocar la foto no abre la publicación.
    final photo = find.byType(AspectRatio);
    await tester.tap(photo);
    await tester.pump(const Duration(milliseconds: 400));
    expect(opened, 0);

    // Doble toque = «me gusta».
    await tester.tap(photo);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(photo);
    await tester.pumpAndSettle();
    expect(likes, [true]);
    expect(find.text('1 me gusta'), findsOneWidget);

    // Texto largo: 2 líneas con «… más», que lo despliega ahí mismo.
    expect(find.text('… más'), findsOneWidget);
    await tester.ensureVisible(find.text('… más'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('… más'));
    await tester.pump();
    expect(find.text('… más'), findsNothing);

    // «Ver los 3 comentarios» abre los comentarios.
    await tester.ensureVisible(find.text('Ver los 3 comentarios'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver los 3 comentarios'));
    expect(opened, 1);
    expect(find.text('hace 7 min'), findsOneWidget);
  });

  testWidgets('Short text: no «más» and no comments link', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: Scaffold(
          body: SingleChildScrollView(
            child: PostCard(post: _post(text: 'Hola', comments: 0)),
          ),
        ),
      ),
    );
    expect(find.text('… más'), findsNothing);
    expect(find.textContaining('comentario'), findsNothing);
    expect(find.textContaining('me gusta'), findsNothing);
  });
}
