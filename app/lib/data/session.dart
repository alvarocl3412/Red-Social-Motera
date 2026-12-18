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

  /// Sube cada vez que se cierra sesión o se cambia de cuenta. Una carga que
  /// empezó antes ya no vale: si termina tarde, no puede volver a dejar
  /// guardada la cuenta anterior.
  static int _generation = 0;

  static Future<Me> me() {
    final me = _me;
    if (me != null) return Future.value(me);
    final loading = _loading;
    if (loading != null) return loading;
    final gen = _generation;
    late final Future<Me> f;
    f = loader()
        .then((m) {
          if (gen == _generation) _me = m;
          return m;
        })
        .whenComplete(() {
          if (identical(_loading, f)) _loading = null;
        });
    return _loading = f;
  }

  /// Al cerrar sesión o cambiar de cuenta.
  static void clear() {
    _generation++;
    _me = null;
    _loading = null;
  }

  /// Fijar el usuario a mano (tests).
  static void set(Me? me) => _me = me;
}
