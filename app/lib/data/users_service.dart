import 'dart:convert';

import 'api_client.dart';
import 'feed_service.dart' show parseApiDate;
import 'posts_service.dart' show Paged;

/// Motero en listas (búsqueda, solicitudes).
class UserSummary {
  const UserSummary({
    required this.id,
    required this.username,
    required this.name,
    this.isPrivate = false,
    this.avatarUrl,
  });

  factory UserSummary.fromJson(Map<String, dynamic> j) => UserSummary(
    id: '${j['id']}',
    username: '${j['username'] ?? ''}',
    name: '${j['display_name'] ?? j['username'] ?? 'Motero'}',
    avatarUrl: j['avatar_url'] as String?,
    isPrivate: j['is_private'] == true,
  );

  final String id;
  final String username;
  final String name;

  /// Foto de perfil (URL firmada) o null.
  final String? avatarUrl;
  final bool isPrivate;
}

/// Solicitud para seguirme.
class FollowRequest {
  const FollowRequest(this.user, this.at);
  final UserSummary user;
  final DateTime at;
}

/// Perfil público de un motero (GET /v1/users/{id}).
class UserProfile {
  const UserProfile({
    required this.id,
    required this.username,
    required this.name,
    required this.isPrivate,
    required this.followers,
    required this.following,
    required this.posts,
    required this.km,
    required this.tags,
    required this.followState,
    required this.followsMe,
    required this.canSeeContent,
    required this.isMe,
    this.bio,
    this.province,
    this.provinceId,
    this.location,
    this.tagSlugs = const [],
    this.avatarUrl,
  });

  factory UserProfile.fromJson(Map<String, dynamic> j) {
    final rel = (j['relationship'] as Map?) ?? const {};
    return UserProfile(
      id: '${j['id']}',
      username: '${j['username'] ?? ''}',
      name: '${j['display_name'] ?? j['username'] ?? 'Motero'}',
      avatarUrl: j['avatar_url'] as String?,
      bio: (j['bio'] as String?)?.trim().isEmpty ?? true
          ? null
          : j['bio'] as String,
      province: (j['province'] as Map?)?['name'] as String?,
      provinceId: ((j['province'] as Map?)?['id'] as num?)?.toInt(),
      location: j['location_name'] as String?,
      isPrivate: j['is_private'] == true,
      followers: (j['followers_count'] as num?)?.toInt() ?? 0,
      following: (j['following_count'] as num?)?.toInt() ?? 0,
      posts: (j['posts_count'] as num?)?.toInt() ?? 0,
      km: (j['total_km'] as num?)?.toDouble() ?? 0,
      tags: [
        for (final t in (j['tags'] as List? ?? const []))
          '${(t as Map)['name']}',
      ],
      tagSlugs: [
        for (final t in (j['tags'] as List? ?? const []))
          '${(t as Map)['slug']}',
      ],
      followState: '${rel['following'] ?? 'none'}',
      followsMe: rel['follows_me'] == true,
      canSeeContent: rel['can_see_content'] == true,
      isMe: rel['is_me'] == true,
    );
  }

  final String id;
  final String username;
  final String name;

  /// Foto de perfil (URL firmada) o null.
  final String? avatarUrl;
  final String? bio;
  final String? province;
  final int? provinceId;
  final List<String> tagSlugs;
  final String? location;
  final bool isPrivate;
  final int followers;
  final int following;
  final int posts;
  final double km;
  final List<String> tags;

  /// accepted | pending | none: si yo le sigo.
  final String followState;
  final bool followsMe;
  final bool canSeeContent;
  final bool isMe;
}

/// Llamadas de usuarios. Cada una es una variable para que los tests puedan
/// sustituirla.
class UsersApi {
  UsersApi._();

  static Future<UserProfile> Function(String id) get = (id) async =>
      UserProfile.fromJson(await ApiClient.instance.get('/v1/users/$id'));

  /// Seguir. Devuelve accepted (cuenta pública) o pending (privada).
  static Future<String> Function(String id) follow = (id) async {
    final j = await ApiClient.instance.post('/v1/users/$id/follow', {});
    return '${j['status']}';
  };

  /// Mi perfil completo.
  static Future<UserProfile> Function() me = () async =>
      UserProfile.fromJson(await ApiClient.instance.getMe());

  /// Editar mi perfil: solo los campos que cambian.
  static Future<UserProfile> Function(Map<String, Object?> changes) updateMe =
      (changes) async => UserProfile.fromJson(
        await ApiClient.instance.patch('/v1/me', changes),
      );

  /// Sustituir mis etiquetas (por slug).
  static Future<void> Function(Set<String> slugs) setTags = (slugs) async {
    final api = ApiClient.instance;
    final tags = await api.get('/v1/tags');
    final ids = [
      for (final t in (tags['items'] as List? ?? const []))
        if (t is Map && slugs.contains(t['slug'])) t['id'],
    ];
    await api.put('/v1/me/tags', {'tag_ids': ids});
  };

  /// Busca por nombre visible o por usuario. La API exige que se cumplan
  /// todos los campos enviados, así que se hacen las dos búsquedas y se
  /// juntan sin repetir. El cursor guarda el de cada una.
  static Future<Paged<UserSummary>> Function(String text, {String? cursor})
  search = (text, {cursor}) async {
    final q = text.trim().replaceAll('@', '');
    final c = cursor == null
        ? const <String, dynamic>{'n': '', 'u': ''}
        : jsonDecode(cursor) as Map<String, dynamic>;
    Future<Map<String, dynamic>?> one(String field, Object? cur) async {
      if (cur == null) return null; // esa búsqueda ya terminó
      return ApiClient.instance.post('/v1/users/search', {
        field: q,
        'limit': 20,
        if (cur != '') 'cursor': cur,
      });
    }

    final r = await Future.wait([one('name', c['n']), one('username', c['u'])]);
    final seen = <String>{};
    final items = <UserSummary>[];
    for (final page in r) {
      for (final j in (page?['items'] as List? ?? const [])) {
        final u = UserSummary.fromJson(j as Map<String, dynamic>);
        if (seen.add(u.id)) items.add(u);
      }
    }
    final n = r[0]?['next_cursor'];
    final u = r[1]?['next_cursor'];
    return Paged(
      items,
      n == null && u == null ? null : jsonEncode({'n': n, 'u': u}),
    );
  };

  static Future<Paged<FollowRequest>> Function({String? cursor})
  followRequests = ({cursor}) async {
    final j = await ApiClient.instance.get(
      '/v1/me/follow-requests${cursor == null ? '' : '?cursor=${Uri.encodeQueryComponent(cursor)}'}',
    );
    return Paged([
      for (final r in (j['items'] as List? ?? const []))
        FollowRequest(
          UserSummary.fromJson((r as Map)['user'] as Map<String, dynamic>),
          parseApiDate(r['created_at']),
        ),
    ], j['next_cursor'] as String?);
  };

  static Future<void> Function(String userId) acceptRequest = (userId) =>
      ApiClient.instance.post('/v1/me/follow-requests/$userId', {});

  static Future<void> Function(String userId) rejectRequest = (userId) =>
      ApiClient.instance.delete('/v1/me/follow-requests/$userId');

  /// Dejar de seguir o cancelar la solicitud.
  static Future<void> Function(String id) unfollow = (id) =>
      ApiClient.instance.delete('/v1/users/$id/follow');
}

/// 12480 → «12.480».
String thousands(num n) {
  final t = n.round().abs().toString();
  final b = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < t.length; i++) {
    if (i > 0 && (t.length - i) % 3 == 0) b.write('.');
    b.write(t[i]);
  }
  return b.toString();
}
