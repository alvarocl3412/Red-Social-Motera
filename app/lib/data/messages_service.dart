import 'api_client.dart';
import 'feed_service.dart' show parseApiDate;
import 'posts_service.dart' show Paged;
import 'users_service.dart';

/// Chat privado con otra persona.
class Conversation {
  const Conversation({
    required this.id,
    required this.other,
    required this.unread,
    this.lastAt,
    this.preview,
  });

  factory Conversation.fromJson(Map<String, dynamic> j) => Conversation(
    id: '${j['id']}',
    other: UserSummary.fromJson(j['other_user'] as Map<String, dynamic>),
    lastAt: j['last_message_at'] == null
        ? null
        : parseApiDate(j['last_message_at']),
    preview: j['last_message_preview'] as String?,
    unread: j['unread'] == true,
  );

  final String id;
  final UserSummary other;
  final DateTime? lastAt;
  final String? preview;
  final bool unread;
}

class DirectMessage {
  const DirectMessage({
    required this.id,
    required this.senderId,
    required this.at,
    this.text,
    this.imageUrl,
  });

  factory DirectMessage.fromJson(Map<String, dynamic> j) => DirectMessage(
    id: '${j['id']}',
    senderId: '${j['sender_id']}',
    text: j['body'] as String?,
    imageUrl: j['image_url'] as String?,
    at: parseApiDate(j['created_at']),
  );

  final String id;
  final String senderId;
  final String? text;
  final String? imageUrl;
  final DateTime at;
}

String _q(String? cursor) =>
    cursor == null ? '' : '?cursor=${Uri.encodeQueryComponent(cursor)}';

/// Mensajes privados. Cada llamada es una variable para los tests.
class MessagesApi {
  MessagesApi._();

  static Future<Paged<Conversation>> Function({String? cursor}) list =
      ({cursor}) async {
        final j = await ApiClient.instance.get(
          '/v1/conversations${_q(cursor)}',
        );
        return Paged([
          for (final c in (j['items'] as List? ?? const []))
            Conversation.fromJson(c as Map<String, dynamic>),
        ], j['next_cursor'] as String?);
      };

  /// Abre el chat con alguien (o devuelve el que ya existe).
  static Future<Conversation> Function(String userId) open = (userId) async =>
      Conversation.fromJson(
        await ApiClient.instance.post('/v1/conversations', {'user_id': userId}),
      );

  /// Del más nuevo al más antiguo.
  static Future<Paged<DirectMessage>> Function(String id, {String? cursor})
  messages = (id, {cursor}) async {
    final j = await ApiClient.instance.get(
      '/v1/conversations/$id/messages${_q(cursor)}',
    );
    return Paged([
      for (final m in (j['items'] as List? ?? const []))
        DirectMessage.fromJson(m as Map<String, dynamic>),
    ], j['next_cursor'] as String?);
  };

  static Future<DirectMessage> Function(String id, String text) send =
      (id, text) async => DirectMessage.fromJson(
        await ApiClient.instance.post('/v1/conversations/$id/messages', {
          'body': text,
        }),
      );

  /// Envía una foto ya subida (purpose message_image).
  static Future<DirectMessage> Function(String id, String imageKey) sendPhoto =
      (id, key) async => DirectMessage.fromJson(
        await ApiClient.instance.post('/v1/conversations/$id/messages', {
          'image_key': key,
        }),
      );

  static Future<void> Function(String id) markRead = (id) =>
      ApiClient.instance.post('/v1/conversations/$id/read', {});
}
