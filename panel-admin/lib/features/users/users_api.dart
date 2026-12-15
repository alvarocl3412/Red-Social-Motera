import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../apps/app_registry.dart';
import '../../core/secrets.dart';

class PanelApiException implements Exception {
  const PanelApiException(this.message, {this.needsKey = false});
  final String message;
  final bool needsKey;
  @override
  String toString() => message;
}

class DayCount {
  const DayCount(this.day, this.count);
  final DateTime day;
  final int count;
}

class DailySnapshot {
  const DailySnapshot(this.day, this.total, this.active1d, this.active15d);
  final DateTime day;
  final int total;
  final int active1d;
  final int active15d;
}

class UserStats {
  const UserStats({
    required this.total,
    required this.active,
    required this.active24h,
    required this.online,
    required this.newToday,
    required this.newWeek,
    required this.newMonth,
    required this.usersBefore,
    required this.signups,
    required this.daily,
    required this.onlineMinutes,
    required this.activeDays,
  });

  factory UserStats.fromJson(Map<String, dynamic> j) {
    DateTime day(Object? s) => DateTime.parse('$s');
    final n = (j['new_users'] as Map).cast<String, dynamic>();
    final c = (j['criteria'] as Map?)?.cast<String, dynamic>() ?? const {};
    return UserStats(
      total: (j['total'] as num).toInt(),
      active: (j['active'] as num).toInt(),
      active24h: (j['active_24h'] as num?)?.toInt() ?? 0,
      online: (j['online'] as num).toInt(),
      newToday: (n['today'] as num).toInt(),
      newWeek: (n['week'] as num).toInt(),
      newMonth: (n['month'] as num).toInt(),
      usersBefore: (j['users_before_signups'] as num?)?.toInt() ?? 0,
      signups: [
        for (final r in (j['signups_by_day'] as List? ?? const []))
          DayCount(day((r as Map)['day']), (r['n'] as num).toInt()),
      ],
      daily: [
        for (final r in (j['daily'] as List? ?? const []))
          DailySnapshot(
            day((r as Map)['day']),
            (r['total_users'] as num).toInt(),
            (r['active_1d'] as num).toInt(),
            (r['active_15d'] as num).toInt(),
          ),
      ],
      onlineMinutes: (c['online_minutes'] as num?)?.toInt() ?? 5,
      activeDays: (c['active_days'] as num?)?.toInt() ?? 15,
    );
  }

  final int total;
  final int active;
  final int active24h;
  final int online;
  final int newToday;
  final int newWeek;
  final int newMonth;

  /// Usuarios que ya había antes del primer día de [signups].
  final int usersBefore;
  final List<DayCount> signups;
  final List<DailySnapshot> daily;
  final int onlineMinutes;
  final int activeDays;

  /// Total acumulado día a día (para la gráfica de crecimiento).
  List<DayCount> get growth {
    var acc = usersBefore;
    return [
      for (final s in signups) DayCount(s.day, acc += s.count),
    ];
  }
}

class ActivityStats {
  const ActivityStats(this.items);
  factory ActivityStats.fromJson(Map<String, dynamic> j) => ActivityStats({
    for (final e in j.entries)
      e.key: (
        ((e.value as Map)['total'] as num).toInt(),
        ((e.value as Map)['week'] as num).toInt(),
      ),
  });

  /// Por tipo de contenido: (total, últimos 7 días).
  final Map<String, (int, int)> items;
}

/// Solo para pruebas en local (junto con PANEL_API_URL).
const _devKey = String.fromEnvironment('PANEL_DEV_KEY');

/// Lee las estadísticas de la API propia de la app.
class UsersApi {
  UsersApi(this.app);
  final ManagedApp app;

  Future<Map<String, dynamic>> _get(String path) async {
    final key =
        await Secrets.read(Secrets.panelKey(app.id)) ??
        (_devKey.isEmpty ? null : _devKey);
    if (key == null) {
      throw const PanelApiException(
        'Falta la clave del panel. Ponla en Ajustes.',
        needsKey: true,
      );
    }
    final http.Response r;
    try {
      r = await http
          .get(
            Uri.parse('${app.apiBaseUrl}$path'),
            headers: {'Authorization': 'Bearer $key'},
          )
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      throw PanelApiException('No hay conexión con la API ($e).');
    }
    if (r.statusCode == 401) {
      throw const PanelApiException(
        'La clave del panel no es correcta. Revísala en Ajustes.',
        needsKey: true,
      );
    }
    if (r.statusCode == 404) {
      throw const PanelApiException(
        'La API aún no tiene el panel activado (falta desplegarla o poner '
        'ADMIN_PANEL_KEY en Cloudflare).',
      );
    }
    if (r.statusCode != 200) {
      throw PanelApiException('La API respondió ${r.statusCode}.');
    }
    return (jsonDecode(r.body) as Map).cast<String, dynamic>();
  }

  Future<UserStats> users() async =>
      UserStats.fromJson(await _get('/admin/v1/stats/users'));

  Future<ActivityStats> activity() async =>
      ActivityStats.fromJson(await _get('/admin/v1/stats/activity'));
}
