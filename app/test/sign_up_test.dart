import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

import 'package:rodada/data/auth_service.dart';
import 'package:rodada/screens/auth/sign_up_profile_screen.dart';
import 'package:rodada/screens/auth/sign_up_screen.dart';
import 'package:rodada/screens/auth/sign_up_style_screen.dart';
import 'package:rodada/screens/main_shell.dart';
import 'package:rodada/theme/app_theme.dart';

Future<void> _pump(WidgetTester tester, Widget screen) async {
  tester.view
    ..physicalSize = const Size(390 * 3, 844 * 3)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(theme: AppTheme.dark(useGoogleFonts: false), home: screen),
  );
  await tester.pumpAndSettle();
}

/// Rellena el paso 2 y pasa al paso 3.
Future<void> _fillProfile(
  WidgetTester tester, {
  String user = 'motero_1',
}) async {
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.at(0), 'Lucía');
  await tester.enterText(fields.at(1), user);
  await tester.enterText(fields.at(2), '12041995');
  await _tapVisible(tester, find.text('Elige tu provincia').first);
  await tester.scrollUntilVisible(
    find.text('Cantabria'),
    200,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.tap(find.text('Cantabria'));
  await tester.pumpAndSettle();
  await _tapVisible(tester, find.text('Siguiente'));
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _acceptAndCreate(WidgetTester tester) async {
  await _tapVisible(tester, find.textContaining('Acepto las'));
  await _tapVisible(tester, find.text('Crear cuenta'));
}

void main() {
  // Las pantallas no llaman a la API ni al GPS en los tests.
  setUp(installFakeApi);

  tearDown(() {
    SignUpScreen.createAccount = createEmailAccount;
    SignUpStyleScreen.register = registerProfile;
  });

  testWidgets('Step 1 marks the email in red when it already has an account', (
    tester,
  ) async {
    SignUpScreen.createAccount = (_, _) async => throw const SignUpFailure(
      'Ese correo ya tiene cuenta. Inicia sesión.',
      field: 'email',
    );
    await _pump(tester, const SignUpScreen());

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'ya@rodada.app');
    await tester.enterText(fields.at(1), 'Secreta123!');
    await tester.enterText(fields.at(2), 'Secreta123!');
    await _tapVisible(tester, find.text('Siguiente'));

    expect(
      find.text('Ese correo ya tiene cuenta. Inicia sesión.'),
      findsOneWidget,
    );
    expect(find.byType(SignUpProfileScreen), findsNothing);
  });

  testWidgets('Steps 2 and 3 send the profile to the API and open the app', (
    tester,
  ) async {
    SignUpProfile? sent;
    SignUpStyleScreen.register = (p) async => sent = p;
    await _pump(tester, const SignUpProfileScreen());

    await _fillProfile(tester);
    expect(find.byType(SignUpStyleScreen), findsOneWidget);
    await _acceptAndCreate(tester);

    expect(sent?.username, 'motero_1');
    expect(sent?.displayName, 'Lucía');
    expect(sent?.birthDateIso, '1995-04-12');
    expect(sent?.provinceId, 39);
    expect(find.byType(MainShell), findsOneWidget);
  });

  testWidgets('A taken username goes back to step 2 with the field in red', (
    tester,
  ) async {
    SignUpStyleScreen.register = (_) async => throw const SignUpFailure(
      'Ese nombre de usuario ya está cogido. Elige otro.',
      field: 'username',
    );
    await _pump(tester, const SignUpProfileScreen());

    await _fillProfile(tester, user: 'admin');
    await _acceptAndCreate(tester);

    expect(find.byType(SignUpStyleScreen), findsNothing);
    expect(find.text('Ese usuario ya está cogido'), findsOneWidget);
    expect(find.text('Ocupado'), findsOneWidget);
  });
}
