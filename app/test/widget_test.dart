import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

import 'package:rodada/data/auth_service.dart';
import 'package:rodada/main.dart';
import 'package:rodada/screens/auth/sign_up_profile_screen.dart';
import 'package:rodada/screens/main_shell.dart';
import 'package:rodada/screens/intro_screen.dart';
import 'package:rodada/screens/login_screen.dart';
import 'package:rodada/theme/app_theme.dart';

Widget _app() => RodadaApp(theme: AppTheme.dark(useGoogleFonts: false));

Future<void> _openLogin(WidgetTester tester) async {
  // Phone-sized screen, like the 390x844 design frame.
  tester.view
    ..physicalSize = const Size(390 * 3, 844 * 3)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(_app());
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 200)),
  );
  await tester.pump();
  await tester.pump(IntroScreen.duration);
  await tester.pumpAndSettle();
}

void main() {
  // Las pantallas no llaman a la API ni al GPS en los tests.
  setUp(installFakeApi);

  testWidgets('Intro shows the brand and moves on to login after 5 s', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    expect(find.byType(IntroScreen), findsOneWidget);
    expect(find.text('MOTOVERSE'), findsOneWidget);
    expect(find.text('La red social de los moteros'), findsOneWidget);

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    await tester.pump(IntroScreen.duration);
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('Inicia sesión'), findsOneWidget);
  });

  testWidgets('With a session already open the intro goes into the app', (
    tester,
  ) async {
    IntroScreen.resume = () async => true;
    await tester.pumpWidget(_app());
    await tester.tap(find.byType(IntroScreen));
    await tester.pumpAndSettle();
    expect(find.byType(MainShell), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);
  });

  testWidgets('Tapping the intro skips straight to login', (tester) async {
    await tester.pumpWidget(_app());
    await tester.tap(find.byType(IntroScreen));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('Login validates the fields before continuing', (tester) async {
    await _openLogin(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Iniciar sesión'));
    await tester.pump();
    expect(find.text('Escribe tu correo electrónico'), findsOneWidget);
    expect(find.text('Escribe tu contraseña'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), 'no-es-correo');
    await tester.tap(find.widgetWithText(FilledButton, 'Iniciar sesión'));
    await tester.pump();
    expect(find.text('Ese correo no parece válido'), findsOneWidget);

    LoginScreen.signIn = (_, _) async => LoginOutcome.ok;
    addTearDown(() => LoginScreen.signIn = signInWithEmail);
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'motero@rodada.app',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'secreta123');
    await tester.tap(find.widgetWithText(FilledButton, 'Iniciar sesión'));
    await tester.pumpAndSettle();
    expect(find.byType(MainShell), findsOneWidget);
  });

  testWidgets('Login marks the fields in red when the account does not exist', (
    tester,
  ) async {
    await _openLogin(tester);
    LoginScreen.signIn = (_, _) async => LoginOutcome.badCredentials;
    addTearDown(() => LoginScreen.signIn = signInWithEmail);

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'nadie@rodada.app',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'mala');
    await tester.tap(find.widgetWithText(FilledButton, 'Iniciar sesión'));
    await tester.pumpAndSettle();
    expect(find.text('Correo o contraseña incorrectos'), findsOneWidget);
    expect(find.byType(MainShell), findsNothing);

    // Al volver a escribir desaparece el aviso.
    await tester.enterText(find.byType(TextFormField).at(1), 'otra');
    await tester.pump();
    expect(find.text('Correo o contraseña incorrectos'), findsNothing);
  });

  testWidgets(
    'Google sign-in: cancelling shows nothing, a new account goes to the profile form',
    (tester) async {
      await _openLogin(tester);
      addTearDown(() {
        LoginScreen.googleSignIn = signInWithGoogle;
        LoginScreen.googleDisplayName = () => currentDisplayName;
      });

      LoginScreen.googleSignIn = () async => LoginOutcome.cancelled;
      await tester.tap(find.text('Continuar con Google'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byType(LoginScreen), findsOneWidget);

      LoginScreen.googleSignIn = () async => LoginOutcome.notRegistered;
      LoginScreen.googleDisplayName = () => 'Lucía Motera';
      await tester.tap(find.text('Continuar con Google'));
      await tester.pumpAndSettle();
      expect(find.byType(SignUpProfileScreen), findsOneWidget);
      expect(find.text('Lucía Motera'), findsOneWidget);
    },
  );

  testWidgets('Password visibility can be toggled', (tester) async {
    await _openLogin(tester);

    expect(find.byTooltip('Mostrar contraseña'), findsOneWidget);
    await tester.tap(find.byTooltip('Mostrar contraseña'));
    await tester.pump();
    expect(find.byTooltip('Ocultar contraseña'), findsOneWidget);
  });
}
