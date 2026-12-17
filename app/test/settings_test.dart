import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rodada/data/posts_service.dart';
import 'package:rodada/data/settings_service.dart';
import 'package:rodada/data/users_service.dart';
import 'package:rodada/screens/settings/settings_screen.dart';
import 'package:rodada/theme/app_theme.dart';

import 'fakes.dart';

void main() {
  setUp(installFakeApi);

  testWidgets('Settings load from the API and save each switch', (
    tester,
  ) async {
    var saved = <String, bool>{
      for (final k in SettingsApi.notifKeys) k: k != 'notify_achievements',
    };
    final sent = <Map<String, bool>>[];
    SettingsApi.notifications = () async => saved;
    SettingsApi.setNotifications = (c) async {
      sent.add(c);
      return saved = {...saved, ...c};
    };
    bool? privateSent;
    SettingsApi.isPrivate = () async => true;
    SettingsApi.setPrivate = (v) async => privateSent = v;
    final unblocked = <String>[];
    SettingsApi.blocked = ({cursor}) async => const Paged([
      UserSummary(id: 'u9', username: 'spam_motos', name: 'Spam'),
    ], null);
    SettingsApi.unblock = (id) async => unblocked.add(id);
    SettingsApi.pendingRequests = () async => 2;

    await tester.binding.setSurfaceSize(const Size(400, 1600));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: const SettingsScreen(),
      ),
    );
    await tester.pumpAndSettle();

    // Lo guardado llega a los interruptores.
    Switch sw(String title) => tester.widget<Switch>(
      find.descendant(
        of: find.ancestor(of: find.text(title), matching: find.byType(Row)),
        matching: find.byType(Switch),
      ),
    );
    expect(sw('Logros').value, isFalse);
    expect(sw('Cuenta privada').value, isTrue);
    expect(find.text('2'), findsOneWidget);

    // Activar logros lo guarda en la API.
    await tester.tap(find.text('Logros'));
    await tester.pumpAndSettle();
    expect(sent, [
      {'notify_achievements': true},
    ]);
    expect(sw('Logros').value, isTrue);

    await tester.tap(find.text('Cuenta privada'));
    await tester.pumpAndSettle();
    expect(privateSent, isFalse);

    // Bloqueados reales.
    await tester.tap(find.text('Usuarios bloqueados'));
    await tester.pumpAndSettle();
    expect(find.text('@spam_motos'), findsOneWidget);
    await tester.tap(find.text('Desbloquear'));
    await tester.pumpAndSettle();
    expect(unblocked, ['u9']);
    expect(find.text('@spam_motos'), findsNothing);
    await tester.binding.setSurfaceSize(null);
  });
}
