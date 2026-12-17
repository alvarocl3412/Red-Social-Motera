import 'api_client.dart';
import 'feed_service.dart' show monthsShort, parseApiDate;
import 'users_service.dart' show thousands;

/// Un logro con su estado para un motero.
class Achievement {
  const Achievement(
    this.badge,
    this.name,
    this.description, {
    this.code = '',
    this.gotOn,
    this.progress,
    this.percent = 0,
  });

  final String code;
  final String badge;
  final String name;
  final String description;

  /// Fecha en la que se consiguió, o null si aún no.
  final String? gotOn;
  final String? progress;
  final double percent;

  bool get earned => gotOn != null;
}

class AchievementGroup {
  const AchievementGroup(this.title, this.items);
  final String title;
  final List<Achievement> items;

  int get earned => items.where((a) => a.earned).length;
}

/// Grupo y distintivo de cada código de logro de la base de datos.
const _layout = <String, (String group, String badge)>{
  'first_100km': ('Kilómetros', '100'),
  'km_1000': ('Kilómetros', '1K'),
  'km_5000': ('Kilómetros', '5K'),
  'km_10000': ('Kilómetros', '10K'),
  'km_25000': ('Kilómetros', '25K'),
  'km_40075': ('Kilómetros', '40K'),
  'km_50000': ('Kilómetros', '50K'),
  'km_100000': ('Kilómetros', '100K'),
  'first_shared_route': ('Rutas', '↗'),
  'long_ride_300': ('Rutas', '300'),
  'early_bird': ('Rutas', '☀'),
  'night_rider': ('Rutas', '☾'),
  'multi_day_trip': ('Rutas', '2D'),
  'top_rated_route': ('Rutas', '4★'),
  'first_meetup': ('Quedadas', '1'),
  'meetups_5': ('Quedadas', '5'),
  'meetups_25': ('Quedadas', '25'),
  'first_meetup_organized': ('Quedadas', 'ORG'),
  'first_post': ('Social', '1ª'),
  'followers_100': ('Social', '100'),
  'club_founder': ('Club', '★'),
};
const _groupOrder = ['Kilómetros', 'Rutas', 'Quedadas', 'Social', 'Club'];

/// Límite numérico de los logros que se pueden medir con datos del perfil.
const _kmLimits = {
  'first_100km': 100,
  'km_1000': 1000,
  'km_5000': 5000,
  'km_10000': 10000,
  'km_25000': 25000,
  'km_40075': 40075,
  'km_50000': 50000,
  'km_100000': 100000,
};
const _meetupLimits = {'first_meetup': 1, 'meetups_5': 5, 'meetups_25': 25};

/// Los logros de km cuentan los km totales del perfil (todo lo que has
/// hecho con MotoVerse), así que se explican con esas mismas palabras.
String _kmText(int km, {required bool earned}) {
  final n = thousands(km);
  final extra = km == 40075 ? ', lo que mide el ecuador' : '';
  return earned
      ? 'Has hecho $n km en total$extra'
      : 'Llega a $n km totales$extra';
}

String _date(DateTime d) => '${d.day} ${monthsShort[d.month - 1]} ${d.year}';

/// Lo que se sabe del motero para calcular el progreso de los logros que
/// aún no tiene.
typedef AchievementStats = ({num km, int followers, int meetupsAttended});

/// Junta el catálogo de logros con los conseguidos y los ordena en grupos.
List<AchievementGroup> buildAchievementGroups({
  required List<Map<String, dynamic>> all,
  required Map<String, DateTime> unlocked,
  required AchievementStats stats,
}) {
  final groups = <String, List<Achievement>>{};
  for (final a in all) {
    final code = '${a['code']}';
    final (group, badge) = _layout[code] ?? ('Otros', '★');
    final at = unlocked[code];
    String? progress;
    var percent = 0.0;
    if (at == null) {
      num? have;
      num? need;
      if (_kmLimits.containsKey(code)) {
        have = stats.km;
        need = _kmLimits[code];
      } else if (_meetupLimits.containsKey(code)) {
        have = stats.meetupsAttended;
        need = _meetupLimits[code];
      } else if (code == 'followers_100') {
        have = stats.followers;
        need = 100;
      }
      if (have != null && need != null) {
        final h = have.clamp(0, need);
        progress = '${thousands(h.round())} / ${thousands(need)}';
        percent = (h / need).toDouble();
      } else {
        progress = 'Sin conseguir';
      }
    }
    (groups[group] ??= []).add(
      Achievement(
        badge,
        '${a['name'] ?? code}',
        _kmLimits.containsKey(code)
            ? _kmText(_kmLimits[code]!, earned: at != null)
            : '${a['description'] ?? ''}',
        code: code,
        gotOn: at == null ? null : _date(at),
        progress: progress,
        percent: percent,
      ),
    );
  }
  final names = [
    ..._groupOrder.where(groups.containsKey),
    ...groups.keys.where((g) => !_groupOrder.contains(g)),
  ];
  return [for (final g in names) AchievementGroup(g, groups[g]!)];
}

/// Llamadas de logros. Cada una es una variable para que los tests puedan
/// sustituirla.
class AchievementsApi {
  AchievementsApi._();

  /// Todos los logros de un motero, conseguidos o no, con su progreso.
  /// [km] y [followers] vienen del perfil que ya está cargado.
  static Future<List<AchievementGroup>> Function(
    String userId, {
    required num km,
    required int followers,
  })
  forUser = (userId, {required km, required followers}) async {
    final api = ApiClient.instance;
    final r = await Future.wait([
      api.get('/v1/achievements'),
      api.get('/v1/users/$userId/achievements'),
      api.get('/v1/users/$userId/stats').catchError((_) => <String, dynamic>{}),
    ]);
    return buildAchievementGroups(
      all: [
        for (final a in (r[0]['items'] as List? ?? const []))
          a as Map<String, dynamic>,
      ],
      unlocked: {
        for (final a in (r[1]['items'] as List? ?? const []))
          '${(a as Map)['code']}': parseApiDate(a['unlocked_at']),
      },
      stats: (
        km: km,
        followers: followers,
        meetupsAttended: (r[2]['meetups_attended'] as num?)?.toInt() ?? 0,
      ),
    );
  };
}

/// Un logro conseguido, para la pantalla «¡Logro conseguido!».
class UnlockedAchievement {
  const UnlockedAchievement({
    required this.code,
    required this.name,
    required this.description,
    required this.badge,
    required this.group,
    required this.unlockedAt,
    required this.earnedCount,
    required this.total,
    this.next,
  });

  final String code;
  final String name;
  final String description;
  final String badge;
  final String group;
  final DateTime unlockedAt;

  /// Cuántos logros tengo de [total].
  final int earnedCount;
  final int total;

  /// El siguiente logro del mismo grupo que aún no tengo.
  final String? next;

  bool get isKm => _kmLimits.containsKey(code);
}

/// Junta el logro [achievementId] (o el último conseguido si es null) con
/// el catálogo y mis logros.
UnlockedAchievement? pickUnlocked({
  required List<Map<String, dynamic>> all,
  required List<Map<String, dynamic>> mine,
  String? achievementId,
}) {
  if (mine.isEmpty) return null;
  final got = {for (final a in mine) '${a['code']}': a};
  final picked = achievementId == null
      ? (mine.toList()..sort(
              (a, b) => parseApiDate(
                b['unlocked_at'],
              ).compareTo(parseApiDate(a['unlocked_at'])),
            ))
            .first
      : mine.where((a) => '${a['id']}' == achievementId).firstOrNull;
  if (picked == null) return null;
  final code = '${picked['code']}';
  final (group, badge) = _layout[code] ?? ('Otros', '★');
  String? next;
  for (final a in all) {
    final c = '${a['code']}';
    if (got.containsKey(c)) continue;
    if ((_layout[c]?.$1 ?? 'Otros') == group) {
      next = '${a['name'] ?? c}';
      break;
    }
  }
  return UnlockedAchievement(
    code: code,
    name: '${picked['name'] ?? code}',
    description: '${picked['description'] ?? ''}',
    badge: badge,
    group: group,
    unlockedAt: parseApiDate(picked['unlocked_at']),
    earnedCount: got.length,
    total: all.isEmpty ? got.length : all.length,
    next: next,
  );
}

/// Pide el catálogo y mis logros y elige el del aviso.
Future<UnlockedAchievement?> Function(String userId, String? achievementId)
loadUnlockedAchievement = (userId, achievementId) async {
  final api = ApiClient.instance;
  final r = await Future.wait([
    api.get('/v1/achievements'),
    api.get('/v1/users/$userId/achievements'),
  ]);
  List<Map<String, dynamic>> items(Map<String, dynamic> j) => [
    for (final a in (j['items'] as List? ?? const []))
      a as Map<String, dynamic>,
  ];
  return pickUnlocked(
    all: items(r[0]),
    mine: items(r[1]),
    achievementId: achievementId,
  );
};
