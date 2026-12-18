import 'package:flutter/foundation.dart';
import 'meetup_calendar.dart';
import 'meetups_service.dart' show MeetupsApi;

import 'api_client.dart';
import 'demo.dart';
import 'location_service.dart';

/// Sube cada vez que creo o borro una publicación o quedada, para que las
/// listas se recarguen.
final contentChanged = ValueNotifier<int>(0);

/// Un elemento del inicio: una publicación o una quedada cercana.
sealed class FeedEntry {
  const FeedEntry();
}

class FeedPost extends FeedEntry {
  const FeedPost(this.post);
  final DemoPost post;
}

class FeedMeetup extends FeedEntry {
  const FeedMeetup(this.meetup, {required this.going});
  final DemoMeetup meetup;

  /// Si ya me he apuntado.
  final bool going;
}

class FeedPage {
  const FeedPage(this.items, this.nextCursor);
  final List<FeedEntry> items;
  final String? nextCursor;
}

typedef FeedLoader = Future<FeedPage> Function({String? cursor, LatLng? near});

/// GET /v1/feed (sin rutas publicadas): primero publicaciones mías y de quien sigo, luego de otros
/// moteros. En la primera página, si se manda la ubicación, la API intercala
/// hasta 3 quedadas públicas a menos de 50 km.
Future<FeedPage> loadFeed({String? cursor, LatLng? near}) async {
  final params = <String>[
    'limit=10',
    if (cursor != null) 'cursor=${Uri.encodeQueryComponent(cursor)}',
    if (near != null) ...['lat=${near.lat}', 'lng=${near.lng}'],
  ];
  final json = await ApiClient.instance.get('/v1/feed?${params.join('&')}');
  final items = <FeedEntry>[];
  for (final raw in (json['items'] as List? ?? const [])) {
    if (raw is! Map<String, dynamic>) continue;
    if (raw['kind'] == 'post' && raw['post'] is Map<String, dynamic>) {
      // Las rutas publicadas no salen en el inicio, solo fotos y quedadas.
      if ((raw['post'] as Map)['route_id'] != null) continue;
      items.add(FeedPost(postFromJson(raw['post'] as Map<String, dynamic>)));
    } else if (raw['kind'] == 'meetup' &&
        raw['meetup'] is Map<String, dynamic>) {
      final m = raw['meetup'] as Map<String, dynamic>;
      items.add(
        FeedMeetup(meetupFromJson(m), going: m['my_response'] == 'going'),
      );
    }
  }
  return FeedPage(items, json['next_cursor'] as String?);
}

/// Da o quita «me gusta» y devuelve el número real de «me gusta» que tiene
/// la publicación en el servidor. Así, si ya lo había dado desde otro móvil,
/// la tarjeta no suma uno de más.
Future<int?> setPostLike(String postId, bool like) async {
  final j = like
      ? await ApiClient.instance.post('/v1/posts/$postId/like', const {})
      : await ApiClient.instance.delete('/v1/posts/$postId/like');
  return (j['like_count'] as num?)?.toInt();
}

Future<CalendarResult> setMeetupGoing(String meetupId, bool going) async =>
    (await MeetupsApi.setAttendance(
      meetupId,
      going ? 'going' : 'not_going',
    )).$2;

// ---------------------------------------------------------------------------
// JSON de la API → modelos que ya usan las tarjetas
// ---------------------------------------------------------------------------

DemoPost postFromJson(Map<String, dynamic> j) {
  final author = (j['author'] as Map?) ?? const {};
  final photos = [...(j['photos'] as List? ?? const [])]
    ..sort(
      (a, b) => ((a as Map)['position'] as num? ?? 0).compareTo(
        (b as Map)['position'] as num? ?? 0,
      ),
    );
  final place = (j['place'] as Map?)?['name'] as String?;
  final urls = [
    for (final ph in photos) (ph as Map)['url'],
  ].whereType<String>().toList();
  return DemoPost(
    id: j['id'] as String?,
    authorId: author['id'] as String?,
    photos: urls,
    routeId: j['route_id'] as String?,
    author: '${author['display_name'] ?? author['username'] ?? 'Motero'}',
    avatarUrl: author['avatar_url'] as String?,
    username: '${author['username'] ?? ''}',
    place: place ?? '@${author['username'] ?? ''}',
    ago: timeAgo(parseApiDate(j['created_at'])),
    image: urls.isEmpty ? null : urls.first,
    likes: (j['like_count'] as num?)?.toInt() ?? 0,
    comments: (j['comment_count'] as num?)?.toInt() ?? 0,
    likedByMe: j['liked_by_me'] == true,
    text: (j['body'] as String?)?.trim().isEmpty ?? true
        ? null
        : j['body'] as String,
  );
}

DemoMeetup meetupFromJson(Map<String, dynamic> j) {
  final start = parseApiDate(j['starts_at']);
  final point = (j['meeting_point'] as Map?) ?? const {};
  final organizer = (j['organizer'] as Map?) ?? const {};
  final city = point['city'] as String?;
  final province = point['province'] as String?;
  return DemoMeetup(
    id: '${j['id']}',
    title: '${j['title'] ?? 'Quedada'}',
    day: start.day,
    month: monthsShort[start.month - 1],
    when:
        '${weekdaysShort[start.weekday - 1]} ${start.hour}:${start.minute.toString().padLeft(2, '0')}',
    place: '${point['name'] ?? ''}',
    city: [
      city,
      if (province != null && province != city) province,
    ].whereType<String>().join(', '),
    km: 0,
    going: (j['going_count'] as num?)?.toInt() ?? 0,
    organizer: organizer['display_name'] as String?,
    distanceKm: (j['distance_km'] as num?)?.toDouble(),
    hasRoute: j['route_id'] != null,
    description: (j['description'] as String?)?.trim().isEmpty ?? true
        ? null
        : j['description'] as String,
    startsAt: start,
    lat: (point['lat'] as num?)?.toDouble(),
    lng: (point['lng'] as num?)?.toDouble(),
    organizerId: organizer['id'] as String?,
    cancelled: j['status'] == 'cancelled',
    maxAttendees: (j['max_attendees'] as num?)?.toInt(),
    myResponse: j['my_response'] as String?,
    isPublic: j['visibility'] != 'followers',
    clubId: j['club_id'] as String?,
    routeId: j['route_id'] as String?,
    liveState: '${j['live_state'] ?? 'not_started'}',
    checkedIn: j['checked_in'] == true,
    checkedInCount: (j['checked_in_count'] as num?)?.toInt() ?? 0,
    closed: j['closed_at'] != null,
  );
}

const monthsShort = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];
const weekdaysShort = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

/// La API manda segundos Unix (o, por si acaso, una fecha ISO).
DateTime parseApiDate(Object? v) {
  if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt() * 1000);
  if (v is String) return DateTime.tryParse(v)?.toLocal() ?? DateTime.now();
  return DateTime.now();
}

String timeAgo(DateTime t, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return 'ahora';
  if (d.inMinutes < 60) return 'hace ${d.inMinutes} min';
  if (d.inHours < 24) return 'hace ${d.inHours} h';
  if (d.inDays < 7) return 'hace ${d.inDays} d';
  return '${t.day} ${monthsShort[t.month - 1]}';
}
