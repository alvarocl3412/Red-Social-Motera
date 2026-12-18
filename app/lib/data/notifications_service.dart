import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'feed_service.dart' show parseApiDate;
import 'posts_service.dart' show Paged;
import 'users_service.dart';

/// Aviso de la campana (GET /v1/me/notifications).
class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.read,
    required this.at,
    this.actor,
    this.targetType,
    this.targetId,
    this.achievementName,
  });

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
    id: '${j['id']}',
    type: '${j['type']}',
    actor: j['actor'] is Map
        ? UserSummary.fromJson(j['actor'] as Map<String, dynamic>)
        : null,
    targetType: j['target_type'] as String?,
    targetId: j['target_id'] as String?,
    achievementName: j['achievement_name'] as String?,
    read: j['read'] == true,
    at: parseApiDate(j['created_at']),
  );

  final String id;

  /// follow, follow_request, follow_accepted, like, comment, meetup_update,
  /// meetup_cancelled, message, club_message, achievement.
  final String type;
  final UserSummary? actor;
  final String? targetType;
  final String? targetId;

  /// Nombre del logro, en las de tipo achievement.
  final String? achievementName;
  final bool read;
  final DateTime at;

  /// Frase que sigue al nombre de quien lo hizo.
  String get text => switch (type) {
    'follow' => 'ha empezado a seguirte.',
    'follow_request' => 'quiere seguirte.',
    'follow_accepted' => 'ha aceptado tu solicitud para seguirle.',
    'like' => 'le ha gustado tu publicación.',
    'comment' => 'ha comentado tu publicación.',
    'meetup_update' => 'ha cambiado una quedada a la que te apuntaste.',
    'meetup_cancelled' => 'ha cancelado una quedada a la que te apuntaste.',
    'message' => 'te ha enviado un mensaje.',
    'club_message' => 'ha escrito en el chat del club.',
    'achievement' =>
      achievementName == null
          ? 'Has conseguido un logro nuevo.'
          : 'Has conseguido el logro «$achievementName».',
    _ => 'tiene novedades para ti.',
  };
}

/// Contadores del globo rojo: avisos y conversaciones sin leer.
class Unread {
  Unread._();

  static final counts = ValueNotifier<({int notifications, int conversations})>(
    (notifications: 0, conversations: 0),
  );

  /// Vuelve a pedirlos a la API; si falla se quedan como estaban.
  static Future<void> refresh() async {
    try {
      counts.value = await NotificationsApi.unread();
    } catch (_) {}
  }
}

class NotificationsApi {
  NotificationsApi._();

  static Future<Paged<AppNotification>> Function({String? cursor})
  list = ({cursor}) async {
    final j = await ApiClient.instance.get(
      '/v1/me/notifications${cursor == null ? '' : '?cursor=${Uri.encodeQueryComponent(cursor)}'}',
    );
    return Paged([
      for (final n in (j['items'] as List? ?? const []))
        AppNotification.fromJson(n as Map<String, dynamic>),
    ], j['next_cursor'] as String?);
  };

  static Future<({int notifications, int conversations})> Function() unread =
      () async {
        final j = await ApiClient.instance.get(
          '/v1/me/notifications/unread-count',
        );
        return (
          notifications: (j['notifications'] as num?)?.toInt() ?? 0,
          conversations: (j['conversations'] as num?)?.toInt() ?? 0,
        );
      };

  /// Marca todas como leídas.
  static Future<void> Function() markAllRead = () =>
      ApiClient.instance.post('/v1/me/notifications/read', {});

  /// Borra una notificación de la campana.
  static Future<void> Function(String id) delete = (id) =>
      ApiClient.instance.delete('/v1/me/notifications/$id');
}
