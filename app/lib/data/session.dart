import 'api_client.dart';

/// Mi perfil (GET /v1/me), guardado tras la primera petición.
class Me {
  const Me({
    required this.id,
    required this.username,
    required this.name,
    this.avatarUrl,
    this.isAdmin = false,
  });

  factory Me.fromJson(Map<String, dynamic> j) => Me(
    id: '${j['id']}',
    username: '${j['username'] ?? ''}',
    name: '${j['display_name'] ?? j['username'] ?? ''}',
    avatarUrl: j['avatar_url'] as String?,
    isAdmin: j['is_admin'] == true,
  );

  final String id;
  final String username;
  final String name;

  /// Foto de perfil (URL firmada) o null.
  final String? avatarUrl;

  /// Administrador de MotoVerse: ve el panel de moderación.
  final bool isAdmin;
}

class Session {
  Session._();

  static Me? _me;
  static Future<Me>? _loading;

  /// Los tests lo sustituyen para no llamar a la API.
  static Future<Me> Function() loader = () async =>
      Me.fromJson(await ApiClient.instance.getMe());

  /// Mi perfil; null si aún no se ha cargado.
  static Me? get cached => _me;

  static Future<Me> me() {
    final me = _me;
    if (me != null) return Future.value(me);
    return _loading ??= loader()
        .then((m) => _me = m)
        .whenComplete(() => _loading = null);
  }

  /// Al cerrar sesión o cambiar de cuenta.
  static void clear() {
    _me = null;
    _loading = null;
  }

  /// Fijar el usuario a mano (tests).
  static void set(Me? me) => _me = me;
}
