import 'api_client.dart';
import 'demo.dart';
import 'feed_service.dart';

/// Un comentario de una publicación.
class PostComment {
  const PostComment({
    required this.id,
    required this.authorId,
    required this.author,
    required this.username,
    required this.text,
    required this.ago,
    this.avatarUrl,
  });

  factory PostComment.fromJson(Map<String, dynamic> j) {
    final a = (j['author'] as Map?) ?? const {};
    return PostComment(
      id: '${j['id']}',
      authorId: '${a['id'] ?? ''}',
      author: '${a['display_name'] ?? a['username'] ?? 'Motero'}',
      avatarUrl: a['avatar_url'] as String?,
      username: '${a['username'] ?? ''}',
      text: '${j['body'] ?? ''}',
      ago: timeAgo(parseApiDate(j['created_at'])),
    );
  }

  final String id;
  final String authorId;
  final String author;

  /// Foto de perfil (URL firmada) o null.
  final String? avatarUrl;
  final String username;
  final String text;
  final String ago;
}

/// Una página de resultados con su cursor.
class Paged<T> {
  const Paged(this.items, this.nextCursor);
  final List<T> items;
  final String? nextCursor;
}

/// Llamadas de publicaciones. Cada una es una variable para que los tests
/// puedan sustituirla.
class PostsApi {
  PostsApi._();

  static Future<DemoPost> Function(String id) get = (id) async =>
      postFromJson(await ApiClient.instance.get('/v1/posts/$id'));

  static Future<Paged<PostComment>> Function(String id, {String? cursor})
  comments = (id, {cursor}) async {
    final q = cursor == null
        ? ''
        : '&cursor=${Uri.encodeQueryComponent(cursor)}';
    final j = await ApiClient.instance.get('/v1/posts/$id/comments?limit=30$q');
    return Paged([
      for (final c in (j['items'] as List? ?? const []))
        PostComment.fromJson(c as Map<String, dynamic>),
    ], j['next_cursor'] as String?);
  };

  static Future<PostComment> Function(String id, String text) addComment =
      (id, text) async => PostComment.fromJson(
        await ApiClient.instance.post('/v1/posts/$id/comments', {'body': text}),
      );

  static Future<void> Function(String commentId) deleteComment = (id) =>
      ApiClient.instance.delete('/v1/comments/$id');

  static Future<void> Function(String id) delete = (id) =>
      ApiClient.instance.delete('/v1/posts/$id');

  static Future<void> Function(String id, bool like) like = setPostLike;

  /// Publicaciones de un usuario (perfil).
  static Future<Paged<DemoPost>> Function(String userId, {String? cursor})
  byUser = (userId, {cursor}) async {
    final q = cursor == null
        ? ''
        : '&cursor=${Uri.encodeQueryComponent(cursor)}';
    final j = await ApiClient.instance.get(
      '/v1/users/$userId/posts?limit=18$q',
    );
    return Paged([
      for (final p in (j['items'] as List? ?? const []))
        postFromJson(p as Map<String, dynamic>),
    ], j['next_cursor'] as String?);
  };

  /// Crea una publicación con texto y de 0 a 10 fotos ya subidas
  /// ([photoKeys], claves de R2 en orden).
  static Future<DemoPost> Function({
    required String text,
    List<String> photoKeys,
    String? placeName,
    String? clubId,
    String? routeId,
  })
  create =
      ({
        required text,
        photoKeys = const [],
        placeName,
        clubId,
        routeId,
      }) async => postFromJson(
        await ApiClient.instance.post('/v1/posts', {
          if (text.isNotEmpty) 'body': text,
          'photos': [
            for (final k in photoKeys) {'key': k},
          ],
          if (placeName != null && placeName.isNotEmpty)
            'place_name': placeName,
          if (clubId != null) 'club_id': clubId,
          if (routeId != null) 'route_id': routeId,
        }),
      );
}
