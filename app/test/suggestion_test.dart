import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rodada/screens/settings/suggestion_screen.dart';
import 'package:rodada/theme/app_theme.dart';

void main() {
  testWidgets('Enviar sugerencia manda el tipo y el texto', (tester) async {
    String? kind;
    String? body;
    final old = SuggestionScreen.send;
    SuggestionScreen.send = (k, b) async {
      kind = k;
      body = b;
    };
    addTearDown(() => SuggestionScreen.send = old);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SuggestionScreen(),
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

    // Texto demasiado corto: no se envía
    await tester.tap(find.text('Enviar'));
    await tester.pump();
    expect(body, isNull);

    await tester.tap(find.text('Algo falla'));
    await tester.enterText(
      find.byType(TextField),
      'El mapa no carga en Ajustes',
    );
    await tester.tap(find.text('Enviar'));
    await tester.pumpAndSettle();

    expect(kind, 'bug');
    expect(body, 'El mapa no carga en Ajustes');
    expect(find.byType(SuggestionScreen), findsNothing); // vuelve atrás
  });
}
