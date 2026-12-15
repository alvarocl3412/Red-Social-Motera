import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

import 'package:rodada/data/feed_service.dart' show contentChanged;
import 'package:rodada/data/rides_service.dart';
import 'package:rodada/screens/routes/my_routes_view.dart';
import 'package:rodada/theme/app_theme.dart';
import 'package:rodada/widgets/tab_shown.dart';

void main() {
  setUp(installFakeApi);

  testWidgets('«Mis rutas» vuelve a pedir la API al entrar en la pestaña y '
      'cuando se guarda algo', (tester) async {
    var calls = 0;
    MyRidesApi.rides = () async {
      calls++;
      return [];
    };
    final signal = ShownSignal();
    addTearDown(signal.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: Scaffold(
          body: TabShown(signal: signal, child: const MyRoutesView()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, 1);

    signal.fire(); // vuelvo a la pestaña
    await tester.pumpAndSettle();
    expect(calls, 2);

    contentChanged.value++; // se ha guardado o publicado una ruta
    await tester.pumpAndSettle();
    expect(calls, 3);
  });
}
