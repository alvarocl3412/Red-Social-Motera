import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rodada/data/notifications_service.dart';

import 'package:rodada/data/achievements.dart';
import 'package:rodada/data/api_client.dart';
import 'package:rodada/data/garage_service.dart';
import 'package:rodada/screens/profile/edit_bike_screen.dart';
import 'package:rodada/screens/profile/profile_screen.dart';
import 'package:rodada/theme/app_theme.dart';

import 'fakes.dart';

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view
    ..physicalSize = const Size(390 * 3, 844 * 3)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(useGoogleFonts: false),
      home: Scaffold(body: home),
    ),
  );
  await tester.pumpAndSettle();
}

Motorcycle _mt07({bool main = true}) => Motorcycle.fromJson({
  'id': 'm1',
  'user_id': 'me',
  'brand': 'Yamaha',
  'model': 'MT-07',
  'year': 2021,
  'displacement_cc': 689,
  'is_main': main,
  'odometer_km': 18300,
  'total_km': 6240.4,
  'photos': [],
  'created_at': 1640995200, // 2022
});

void main() {
  setUp(installFakeApi);

  testWidgets('Profile shows the garage from the API', (tester) async {
    GarageApi.list = (id) async => [_mt07()];
    await _pump(tester, const ProfileScreen());

    expect(find.text('Yamaha MT-07'), findsOneWidget);
    expect(find.text('Principal'), findsOneWidget);
    expect(find.text('18.300 km'), findsOneWidget);
    expect(find.text('1 moto · 18.300 km'), findsOneWidget);
  });

  testWidgets('Adding a bike sends brand, model and odometer', (tester) async {
    Map<String, Object?>? sent;
    GarageApi.create = (data) async {
      sent = data;
      return _mt07();
    };
    await _pump(tester, const EditBikeScreen());

    await tester.tap(find.text('Guardar'));
    await tester.pump();
    expect(find.text('Escribe la marca y el modelo.'), findsOneWidget);
    expect(sent, isNull);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Honda');
    await tester.enterText(fields.at(1), 'CB500X');
    await tester.enterText(fields.at(2), '2017');
    await tester.enterText(fields.at(4), '41020');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(sent, {
      'brand': 'Honda',
      'model': 'CB500X',
      'year': 2017,
      'displacement_cc': null,
      'is_main': false,
      'odometer_km': 41020,
    });
  });

  testWidgets('Editing a bike only sends what changed', (tester) async {
    Map<String, Object?>? sent;
    GarageApi.update = (id, changes) async {
      sent = changes;
      return _mt07();
    };
    await _pump(tester, EditBikeScreen(bike: _mt07()));

    expect(find.text('+ 6.240 km'), findsOneWidget); // grabados con MotoVerse
    await tester.enterText(find.byType(TextField).at(4), '19000');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(sent, {'odometer_km': 19000});
  });

  testWidgets('Removing a bike asks first and calls the API', (tester) async {
    String? deleted;
    GarageApi.delete = (id) async => deleted = id;
    await _pump(tester, EditBikeScreen(bike: _mt07()));

    await tester.scrollUntilVisible(
      find.text('Quitar del garaje'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quitar del garaje'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quitar'));
    await tester.pumpAndSettle();
    expect(deleted, 'm1');
  });

  testWidgets('Garage errors show the API message', (tester) async {
    GarageApi.update = (id, changes) async =>
        throw const ApiException(400, 'X', 'Ese modelo no vale.');
    await _pump(tester, EditBikeScreen(bike: _mt07()));
    await tester.enterText(find.byType(TextField).at(1), 'MT-09');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Ese modelo no vale.'), findsOneWidget);
  });

  test('Achievements are grouped with dates and progress', () {
    final groups = buildAchievementGroups(
      all: const [
        {'code': 'first_100km', 'name': 'Primeros 100 km', 'description': ''},
        {'code': 'km_1000', 'name': '1.000 km', 'description': ''},
        {'code': 'meetups_5', 'name': '5 quedadas', 'description': ''},
        {'code': 'night_rider', 'name': 'Nocturno', 'description': ''},
      ],
      unlocked: {'first_100km': DateTime(2022, 3, 3)},
      stats: (km: 480, followers: 3, meetupsAttended: 3),
    );
    expect(groups.map((g) => g.title), ['Kilómetros', 'Rutas', 'Quedadas']);
    final km = groups[0].items;
    expect(km[0].gotOn, '3 mar 2022');
    expect(km[1].progress, '480 / 1.000');
    expect(km[1].percent, closeTo(.48, .001));
    expect(groups[1].items.single.progress, 'Sin conseguir');
    expect(groups[2].items.single.progress, '3 / 5');
    // Los de km hablan de km totales, como el perfil.
    expect(km[0].description, 'Has hecho 100 km en total');
    expect(km[1].description, 'Llega a 1.000 km totales');
  });

  test('An achievement notice says which achievement it is', () {
    AppNotification n(String? name) => AppNotification.fromJson({
      'id': 'n1',
      'type': 'achievement',
      'achievement_name': name,
      'read': false,
      'created_at': 0,
    });
    expect(
      n('Primeros 100 km').text,
      'Has conseguido el logro «Primeros 100 km».',
    );
    expect(n(null).text, 'Has conseguido un logro nuevo.');
  });

  testWidgets('Profile Logros tab lists achievements from the API', (
    tester,
  ) async {
    AchievementsApi.forUser = (id, {required km, required followers}) async =>
        const [
          AchievementGroup('Kilómetros', [
            Achievement(
              '100',
              'Primeros 100 km',
              'Graba 100 km',
              gotOn: '3 mar 2022',
            ),
            Achievement(
              '1K',
              '1.000 km',
              'Llega a 1.000 km',
              progress: '480 / 1.000',
              percent: .48,
            ),
          ]),
        ];
    await _pump(tester, const ProfileScreen());
    await tester.tap(find.text('Logros'));
    await tester.pumpAndSettle();
    expect(find.text('1 de 2 conseguidos'), findsOneWidget);
    expect(find.text('✓ 3 mar 2022'), findsOneWidget);
  });
}
