import 'api_client.dart';
import 'posts_service.dart' show Paged;
import 'users_service.dart';

/// Ajustes de la cuenta guardados en la API. Cada llamada es una variable
/// para que los tests puedan sustituirla.
class SettingsApi {
  SettingsApi._();

  /// Claves de GET/PATCH /v1/me/notification-settings.
  static const notifKeys = [
    'push_enabled',
    'notify_follows',
    'notify_likes',
    'notify_comments',
    'notify_meetups',
    'notify_messages',
    'notify_achievements',
  ];

  static Map<String, bool> _flags(Map<String, dynamic> j) => {
    for (final k in notifKeys) k: j[k] == true,
  };

  static Future<Map<String, bool>> Function() notifications = () async =>
      _flags(await ApiClient.instance.get('/v1/me/notification-settings'));

  /// Cambia una (o varias) y devuelve cómo quedan todas.
  static Future<Map<String, bool>> Function(Map<String, bool> changes)
  setNotifications = (changes) async => _flags(
    await ApiClient.instance.patch('/v1/me/notification-settings', changes),
  );

  static Future<bool> Function() isPrivate = () async =>
      (await UsersApi.me()).isPrivate;

  static Future<void> Function(bool private) setPrivate = (private) =>
      UsersApi.updateMe({'is_private': private});

  static Future<Paged<UserSummary>> Function({String? cursor})
  blocked = ({cursor}) async {
    final j = await ApiClient.instance.get(
      '/v1/me/blocks${cursor == null ? '' : '?cursor=${Uri.encodeQueryComponent(cursor)}'}',
    );
    return Paged([
      for (final u in (j['items'] as List? ?? const []))
        UserSummary.fromJson(u as Map<String, dynamic>),
    ], j['next_cursor'] as String?);
  };

  static Future<void> Function(String userId) unblock = (userId) =>
      ApiClient.instance.delete('/v1/users/$userId/block');

  /// Cuántas solicitudes de seguimiento tengo (primera página).
  static Future<int> Function() pendingRequests = () async =>
      (await UsersApi.followRequests()).items.length;
}
