import 'package:flutter/widgets.dart' show StringCharacters;

import 'api_client.dart';
import 'demo.dart';
import 'feed_service.dart';
import 'posts_service.dart' show Paged;

/// Un club de la API.
class Club {
  const Club({
    required this.id,
    required this.name,
    required this.memberCount,
    this.description,
    this.logoUrl,
    this.isPrivate = false,
    this.role,
    this.status,
    this.chatUnread,
  });

  factory Club.fromJson(Map<String, dynamic> j) {
    final m = j['my_membership'] as Map?;
    return Club(
      id: '${j['id']}',
      name: '${j['name'] ?? 'Club'}',
      description: (j['description'] as String?)?.trim().isEmpty ?? true
          ? null
          : j['description'] as String,
      logoUrl: j['logo_url'] as String?,
      isPrivate: j['is_private'] == true,
      memberCount: (j['member_count'] as num?)?.toInt() ?? 0,
      role: m?['role'] as String?,
      status: m?['status'] as String?,
      chatUnread: (j['chat_unread'] as num?)?.toInt(),
    );
  }

  final String id;
  final String name;
  final String? description;
  final String? logoUrl;
  final bool isPrivate;
  final int memberCount;

  /// president | admin | member (null si no soy miembro).
  final String? role;

  /// active | pending | invited (null si no soy miembro).
  final String? status;
  final int? chatUnread;

  bool get isMember => status == 'active';
  bool get isPresident => isMember && role == 'president';
  bool get canManage => isMember && (role == 'president' || role == 'admin');

  /// Iniciales para el logo cuando no hay foto.
  String get initials {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.length > 2);
    final letters = (words.isEmpty ? [name] : words)
        .take(2)
        .map((w) => w.characters.first.toUpperCase());
    return letters.join();
  }
}

/// Un miembro del club.
class ClubMember {
  const ClubMember({
    required this.id,
    required this.name,
    required this.username,
    required this.role,
    this.avatarUrl,
  });

  factory ClubMember.fromJson(Map<String, dynamic> j) {
    final u = (j['user'] as Map?) ?? const {};
    return ClubMember(
      id: '${u['id']}',
      name: '${u['display_name'] ?? u['username'] ?? 'Motero'}',
      avatarUrl: u['avatar_url'] as String?,
      username: '${u['username'] ?? ''}',
      role: '${j['role'] ?? 'member'}',
    );
  }

  final String id;
  final String name;

  /// Foto de perfil (URL firmada) o null.
  final String? avatarUrl;
  final String username;
  final String role;

  String? get roleLabel => switch (role) {
    'president' => 'PRESIDENTE',
    'admin' => 'ADMIN',
    _ => null,
  };
}

/// Un mensaje del chat del club.
class ClubMessage {
  const ClubMessage({
    required this.id,
    required this.senderId,
    required this.sender,
    required this.text,
    required this.at,
    this.imageUrl,
  });

  factory ClubMessage.fromJson(Map<String, dynamic> j) {
    final s = (j['sender'] as Map?) ?? const {};
    return ClubMessage(
      id: '${j['id']}',
      senderId: '${s['id'] ?? ''}',
      sender: '${s['display_name'] ?? s['username'] ?? 'Motero'}',
      text: (j['body'] as String?) ?? '',
      at: parseApiDate(j['created_at']),
      imageUrl: j['image_url'] as String?,
    );
  }

  final String id;
  final String senderId;
  final String sender;
  final String text;
  final DateTime at;
  final String? imageUrl;
}

/// Llamadas de clubes. Cada una es una variable para que los tests puedan
/// sustituirla.
class ClubsApi {
  ClubsApi._();

  /// Mis clubes: el activo y las solicitudes o invitaciones pendientes.
  static Future<List<Club>> Function() mine = () async {
    final j = await ApiClient.instance.get('/v1/me/clubs');
    return [
      for (final c in (j['items'] as List? ?? const []))
        Club.fromJson(c as Map<String, dynamic>),
    ];
  };

  static Future<Paged<Club>> Function(String text, {String? cursor}) search =
      (text, {cursor}) async {
        final j = await ApiClient.instance.post('/v1/clubs/search', {
          'name': text.trim(),
          'limit': 20,
          if (cursor != null) 'cursor': cursor,
        });
        return Paged([
          for (final c in (j['items'] as List? ?? const []))
            Club.fromJson(c as Map<String, dynamic>),
        ], j['next_cursor'] as String?);
      };

  static Future<Club> Function(String id) get = (id) async =>
      Club.fromJson(await ApiClient.instance.get('/v1/clubs/$id'));

  static Future<Club> Function({
    required String name,
    String? description,
    bool isPrivate,
  })
  create = ({required name, description, isPrivate = false}) async =>
      Club.fromJson(
        await ApiClient.instance.post('/v1/clubs', {
          'name': name,
          if (description != null && description.isNotEmpty)
            'description': description,
          'is_private': isPrivate,
        }),
      );

  /// Unirme o pedir entrar. Devuelve active o pending.
  static Future<String> Function(String id) join = (id) async {
    final j = await ApiClient.instance.post('/v1/clubs/$id/membership', {});
    return '${j['status']}';
  };

  /// Salir, cancelar mi solicitud o rechazar una invitación.
  static Future<void> Function(String id) leave = (id) =>
      ApiClient.instance.delete('/v1/clubs/$id/membership');

  /// Miembros (active) o, para los cargos, solicitudes (pending).
  static Future<Paged<ClubMember>> Function(
    String id, {
    String? cursor,
    String status,
  })
  members = (id, {cursor, status = 'active'}) async {
    final q = cursor == null
        ? ''
        : '&cursor=${Uri.encodeQueryComponent(cursor)}';
    final j = await ApiClient.instance.get(
      '/v1/clubs/$id/members?limit=50&status=$status$q',
    );
    return Paged([
      for (final m in (j['items'] as List? ?? const []))
        ClubMember.fromJson(m as Map<String, dynamic>),
    ], j['next_cursor'] as String?);
  };

  /// Aceptar una solicitud para entrar.
  static Future<void> Function(String id, String userId) accept =
      (id, userId) => ApiClient.instance.patch(
        '/v1/clubs/$id/members/$userId',
        {'status': 'active'},
      );

  /// Rechazar una solicitud o echar a un miembro.
  static Future<void> Function(String id, String userId) removeMember =
      (id, userId) =>
          ApiClient.instance.delete('/v1/clubs/$id/members/$userId');

  static Future<Paged<DemoPost>> Function(String id, {String? cursor}) posts =
      (id, {cursor}) async {
        final q = cursor == null
            ? ''
            : '&cursor=${Uri.encodeQueryComponent(cursor)}';
        final j = await ApiClient.instance.get(
          '/v1/clubs/$id/posts?limit=10$q',
        );
        return Paged([
          for (final p in (j['items'] as List? ?? const []))
            postFromJson(p as Map<String, dynamic>),
        ], j['next_cursor'] as String?);
      };

  static Future<Paged<DemoMeetup>> Function(String id, {String? cursor})
  meetups = (id, {cursor}) async {
    final q = cursor == null
        ? ''
        : '&cursor=${Uri.encodeQueryComponent(cursor)}';
    final j = await ApiClient.instance.get('/v1/clubs/$id/meetups?limit=20$q');
    return Paged([
      for (final m in (j['items'] as List? ?? const []))
        meetupFromJson(m as Map<String, dynamic>),
    ], j['next_cursor'] as String?);
  };

  /// Mensajes del más nuevo al más antiguo.
  static Future<Paged<ClubMessage>> Function(String id, {String? cursor})
  messages = (id, {cursor}) async {
    final q = cursor == null
        ? ''
        : '&cursor=${Uri.encodeQueryComponent(cursor)}';
    final j = await ApiClient.instance.get(
      '/v1/clubs/$id/chat/messages?limit=40$q',
    );
    return Paged([
      for (final m in (j['items'] as List? ?? const []))
        ClubMessage.fromJson(m as Map<String, dynamic>),
    ], j['next_cursor'] as String?);
  };

  static Future<ClubMessage> Function(String id, String text) send =
      (id, text) async => ClubMessage.fromJson(
        await ApiClient.instance.post('/v1/clubs/$id/chat/messages', {
          'body': text,
        }),
      );

  /// Envía al chat del club una foto ya subida (purpose message_image).
  static Future<ClubMessage> Function(String id, String imageKey) sendPhoto =
      (id, key) async => ClubMessage.fromJson(
        await ApiClient.instance.post('/v1/clubs/$id/chat/messages', {
          'image_key': key,
        }),
      );

  static Future<void> Function(String id) markRead = (id) =>
      ApiClient.instance.post('/v1/clubs/$id/chat/read', {});
}
