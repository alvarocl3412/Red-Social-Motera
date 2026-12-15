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
    return [for (final s in signups) DayCount(s.day, acc += s.count)];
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

/// Grupos de usuarios (uno por tarjeta del panel).
enum UserSegment {
  all('all', 'Usuarios totales'),
  active('active', 'Usuarios activos'),
  active24h('active_24h', 'Activos en 24 h'),
  online('online', 'En línea ahora'),
  today('today', 'Nuevos hoy'),
  week('week', 'Nuevos esta semana'),
  month('month', 'Nuevos este mes');

  const UserSegment(this.api, this.title);
  final String api;
  final String title;
}

DateTime? _ts(Object? v) => v == null
    ? null
    : DateTime.fromMillisecondsSinceEpoch((v as num).toInt() * 1000);

class AdminUser {
  AdminUser(this.j);
  final Map<String, dynamic> j;

  String get id => '${j['id']}';
  String get username => '${j['username']}';
  String get name => '${j['display_name']}';
  String? get email => j['email'] as String?;
  bool? get emailVerified => j['email_verified'] as bool?;
  String? get bio => j['bio'] as String?;
  String? get province => j['province'] as String?;
  bool get isPrivate => j['is_private'] == 1;
  bool get isAdmin => j['is_admin'] == 1;
  bool get disabled => j['disabled'] == true;
  int get banCount => (j['ban_count'] as num?)?.toInt() ?? 0;
  DateTime? get bannedUntil => _ts(j['banned_until']);
  DateTime? get createdAt => _ts(j['created_at']);
  DateTime? get lastActive => _ts(j['last_active_at']);
  DateTime? get lastLogin => _ts(j['last_login_at']);
  int get followers => (j['followers_count'] as num?)?.toInt() ?? 0;
  int get following => (j['following_count'] as num?)?.toInt() ?? 0;
  int get posts => (j['posts_count'] as num?)?.toInt() ?? 0;
  int get rides => (j['rides_count'] as num?)?.toInt() ?? 0;
  int get meetups => (j['meetups_attended_count'] as num?)?.toInt() ?? 0;
  double get km => ((j['total_distance_m'] as num?) ?? 0) / 1000;

  /// Cómo entra: Google, correo y contraseña…
  String? get signIn => switch (j['sign_in']) {
    'google.com' => 'Google',
    'password' => 'Correo y contraseña',
    'apple.com' => 'Apple',
    null => null,
    final other => '$other',
  };

  int? get age {
    final b = DateTime.tryParse('${j['birth_date']}');
    if (b == null) return null;
    final n = DateTime.now();
    var a = n.year - b.year;
    if (n.month < b.month || (n.month == b.month && n.day < b.day)) a--;
    return a;
  }
}

class UserPage {
  const UserPage(this.total, this.users, this.emailsAvailable);
  final int total;
  final List<AdminUser> users;
  final bool emailsAvailable;
}

/// Solo para pruebas en local (junto con PANEL_API_URL).
const _devKey = String.fromEnvironment('PANEL_DEV_KEY');

/// Lee las estadísticas de la API propia de la app.
class UsersApi {
  UsersApi(this.app);
  final ManagedApp app;

  Future<Map<String, dynamic>> _get(String path) => request('GET', path);

  /// Llamada a la API del panel con la clave de este PC.
  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Object? body,
  }) async {
    // En pruebas (--dart-define=PANEL_DEV_KEY) manda la clave de desarrollo.
    final key = _devKey.isNotEmpty
        ? _devKey
        : await Secrets.read(Secrets.panelKey(app.id));
    if (key == null) {
      throw const PanelApiException(
        'Falta la clave del panel. Ponla en Ajustes.',
        needsKey: true,
      );
    }
    final http.Response r;
    try {
      final req = http.Request(method, Uri.parse('${app.apiBaseUrl}$path'))
        ..headers['Authorization'] = 'Bearer $key';
      if (body != null) {
        req.headers['Content-Type'] = 'application/json';
        req.body = jsonEncode(body);
      }
      r = await http.Response.fromStream(
        await req.send().timeout(const Duration(seconds: 20)),
      );
    } catch (e) {
      throw PanelApiException('No hay conexión con la API ($e).');
    }
    if (r.statusCode == 401) {
      throw const PanelApiException(
        'La clave del panel no es correcta. Revísala en Ajustes.',
        needsKey: true,
      );
    }
    Map<String, dynamic>? j;
    try {
      j = (jsonDecode(utf8.decode(r.bodyBytes)) as Map).cast<String, dynamic>();
    } catch (_) {}
    if (r.statusCode == 404 &&
        j?['error']?['code'] == 'NOT_FOUND' &&
        '${j?['error']?['message']}'.contains('ruta')) {
      throw const PanelApiException(
        'La API aún no tiene el panel activado (falta desplegarla o poner '
        'ADMIN_PANEL_KEY en Cloudflare).',
      );
    }
    if (r.statusCode < 200 || r.statusCode >= 300) {
      final msg = j?['error']?['message'];
      throw PanelApiException(
        msg is String ? msg : 'La API respondió ${r.statusCode}.',
      );
    }
    return j ?? const {};
  }

  Future<UserStats> users() async =>
      UserStats.fromJson(await _get('/admin/v1/stats/users'));

  Future<UserPage> list(
    UserSegment segment, {
    String query = '',
    int offset = 0,
    int limit = 50,
  }) async {
    final qs = Uri(
      queryParameters: {
        'segment': segment.api,
        if (query.isNotEmpty) 'q': query,
        'offset': '$offset',
        'limit': '$limit',
      },
    ).query;
    final j = await _get('/admin/v1/users?$qs');
    return UserPage((j['total'] as num).toInt(), [
      for (final u in (j['users'] as List))
        AdminUser((u as Map).cast<String, dynamic>()),
    ], j['emails_available'] == true);
  }

  Future<ActivityStats> activity() async =>
      ActivityStats.fromJson(await _get('/admin/v1/stats/activity'));
}
