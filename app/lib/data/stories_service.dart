import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'feed_service.dart' show contentChanged, parseApiDate;

/// Autor de un grupo de historias.
class StoryAuthor {
  const StoryAuthor({
    required this.id,
    required this.username,
    required this.name,
    this.avatarUrl,
  });

  factory StoryAuthor.fromJson(Map<String, dynamic> j) => StoryAuthor(
    id: '${j['id']}',
    username: '${j['username'] ?? ''}',
    name: '${j['display_name'] ?? j['username'] ?? 'Motero'}',
    avatarUrl: j['avatar_url'] as String?,
  );

  final String id;
  final String username;
  final String name;
  final String? avatarUrl;
}

/// Una historia (foto o vídeo de hasta 15 s, dura 24 h).
class StoryItem {
  StoryItem({
    required this.id,
    required this.isVideo,
    required this.mediaUrl,
    required this.createdAt,
    this.overlayUrl,
    this.filter,
    required this.expiresAt,
    this.durationS,
    this.placeName,
    this.viewCount,
    this.seen = false,
  });

  factory StoryItem.fromJson(Map<String, dynamic> j) => StoryItem(
    id: '${j['id']}',
    isVideo: j['media_type'] == 'video',
    mediaUrl: j['media_url'] as String?,
    overlayUrl: j['overlay_url'] as String?,
    filter: j['filter'] as String?,
    durationS: (j['duration_s'] as num?)?.toInt(),
    placeName: j['place_name'] as String?,
    viewCount: (j['view_count'] as num?)?.toInt(),
    seen: j['seen'] == true,
    createdAt: parseApiDate(j['created_at']),
    expiresAt: parseApiDate(j['expires_at']),
  );

  final String id;
  final bool isVideo;
  final String? mediaUrl;
  final String? overlayUrl;
  final String? filter;
  final int? durationS;
  final String? placeName;

  /// Solo en mis historias.
  final int? viewCount;
  bool seen;
  final DateTime createdAt;
  final DateTime expiresAt;
}

/// Historias de una persona (la barra del inicio).
class StoryGroup {
  StoryGroup({required this.user, required this.stories});

  factory StoryGroup.fromJson(Map<String, dynamic> j) => StoryGroup(
    user: StoryAuthor.fromJson((j['user'] as Map).cast<String, dynamic>()),
    stories: [
      for (final s in (j['stories'] as List? ?? const []))
        StoryItem.fromJson((s as Map).cast<String, dynamic>()),
    ],
  );

  final StoryAuthor user;
  final List<StoryItem> stories;

  bool get allSeen => stories.every((s) => s.seen);
}

/// Quién ha visto mi historia.
class StoryViewer {
  const StoryViewer(this.user, this.viewedAt);
  final StoryAuthor user;
  final DateTime viewedAt;
}

/// Historia lista para subir.
class NewStory {
  const NewStory({
    required this.bytes,
    required this.isVideo,
    this.durationS,
    this.width,
    this.height,
    this.placeName,
    this.overlayPng,
    this.filter,
  });

  /// JPEG (fotos) o MP4 (vídeos).
  final Uint8List bytes;
  final bool isVideo;
  final int? durationS;
  final int? width;
  final int? height;
  final String? placeName;

  /// Vídeos: capa con texto, pegatinas y dibujo (PNG transparente).
  final Uint8List? overlayPng;

  /// Vídeos: filtro de color que aplica el visor.
  final String? filter;
}

/// Límite de la API para historias.
const storyMaxBytes = 20 * 1024 * 1024;
const storyMaxSeconds = 15;

class StoriesApi {
  StoriesApi._();

  /// Historias de quien sigo y las mías (últimas 24 h). Los tests lo cambian.
  static Future<List<StoryGroup>> Function() feed = () async {
    final res = await ApiClient.instance.get('/v1/stories/feed');
    return [
      for (final g in (res['items'] as List? ?? const []))
        StoryGroup.fromJson((g as Map).cast<String, dynamic>()),
    ];
  };

  /// Sube el fichero a R2 y crea la historia.
  static Future<void> Function(NewStory story) publish = _publish;

  static Future<void> Function(String id) markSeen = (id) =>
      ApiClient.instance.post('/v1/stories/$id/view', const {});

  static Future<List<StoryViewer>> Function(String id) viewers = (id) async {
    final res = await ApiClient.instance.get(
      '/v1/stories/$id/viewers?limit=50',
    );
    return [
      for (final v in (res['items'] as List? ?? const []))
        StoryViewer(
          StoryAuthor.fromJson(((v as Map)['user'] as Map).cast()),
          parseApiDate(v['viewed_at']),
        ),
    ];
  };

  static Future<void> Function(String id) delete = (id) async {
    await ApiClient.instance.delete('/v1/stories/$id');
    contentChanged.value++;
  };
}

Future<String> _upload(Uint8List bytes, String type) async {
  final ticket = await ApiClient.instance.post('/v1/uploads', {
    'purpose': 'story',
    'content_type': type,
    'size_bytes': bytes.length,
  });
  final headers = <String, String>{
    for (final e in ((ticket['headers'] as Map?) ?? {}).entries)
      '${e.key}': '${e.value}',
  };
  headers.putIfAbsent('Content-Type', () => type);
  final http.Response res;
  try {
    res = await http
        .put(
          Uri.parse('${ticket['upload_url']}'),
          headers: headers,
          body: bytes,
        )
        .timeout(const Duration(seconds: 120));
  } catch (_) {
    throw const ApiException(0, 'NETWORK', 'No se pudo subir la historia.');
  }
  if (res.statusCode < 200 || res.statusCode >= 300) {
    throw ApiException(
      res.statusCode,
      'UPLOAD_FAILED',
      'No se pudo subir la historia (${res.statusCode}).',
    );
  }
  return '${ticket['key']}';
}

Future<void> _publish(NewStory s) async {
  if (s.bytes.length > storyMaxBytes) {
    throw const ApiException(
      0,
      'TOO_BIG',
      'Ocupa demasiado (máximo 20 MB). Prueba con un vídeo más corto.',
    );
  }
  final key = await _upload(s.bytes, s.isVideo ? 'video/mp4' : 'image/jpeg');
  final overlay = s.overlayPng;
  final overlayKey = overlay == null
      ? null
      : await _upload(overlay, 'image/png');
  await ApiClient.instance.post('/v1/stories', {
    'media_type': s.isVideo ? 'video' : 'image',
    'media_key': key,
    if (overlayKey != null) 'overlay_key': overlayKey,
    if (s.filter != null) 'filter': s.filter,
    if (s.isVideo) 'duration_s': (s.durationS ?? 1).clamp(1, storyMaxSeconds),
    if (s.width != null) 'width': s.width,
    if (s.height != null) 'height': s.height,
    if (s.placeName != null && s.placeName!.trim().isNotEmpty)
      'place_name': s.placeName!.trim(),
  });
  contentChanged.value++;
}
