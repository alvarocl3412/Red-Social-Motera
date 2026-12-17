import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rodada/data/achievements.dart';
import 'package:rodada/data/session.dart';
import 'package:rodada/screens/profile/achievement_unlocked_screen.dart';
import 'package:rodada/theme/app_theme.dart';

final _all = [
  {
    'id': 1,
    'code': 'first_100km',
    'name': 'Primeros 100 km',
    'description': 'Has grabado tus primeros 100 km',
  },
  {
    'id': 2,
    'code': 'km_1000',
    'name': '1.000 km',
    'description': 'Llevas 1.000 km grabados',
  },
  {
    'id': 4,
    'code': 'first_shared_route',
    'name': 'Primera ruta compartida',
    'description': 'Has publicado tu primera ruta',
  },
  {
    'id': 5,
    'code': 'long_ride_300',
    'name': 'Ruta de más de 300 km',
    'description': 'Una sola ruta de más de 300 km',
  },
];
final _mine = [
  {..._all[0], 'unlocked_at': 1797511810},
  {..._all[2], 'unlocked_at': 1797511811},
];

void main() {
  test('Each notification opens its own achievement', () {
    final a = pickUnlocked(all: _all, mine: _mine, achievementId: '1')!;
    expect(a.name, 'Primeros 100 km');
    expect(a.badge, '100');
    expect(a.isKm, isTrue);
    expect(a.next, '1.000 km');
    expect(a.earnedCount, 2);
    expect(a.total, 4);
    final b = pickUnlocked(all: _all, mine: _mine, achievementId: '4')!;
    expect(b.name, 'Primera ruta compartida');
    expect(b.next, 'Ruta de más de 300 km');
  });

  testWidgets('The screen shows the real achievement, not 1.000 km', (
    tester,
  ) async {
    Session.set(Me.fromJson({'id': 'me', 'username': 'alvaro'}));
    loadUnlockedAchievement = (uid, id) async =>
        pickUnlocked(all: _all, mine: _mine, achievementId: id);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(useGoogleFonts: false),
        home: const AchievementUnlockedScreen(achievementId: '1'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Primeros 100 km'), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
    expect(find.text('Mil kilómetros'), findsNothing);
    expect(find.textContaining('2 de 4 logros'), findsOneWidget);
  });
}
