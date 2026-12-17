import 'package:url_launcher/url_launcher.dart';
import 'meetup_calendar.dart';

import 'api_client.dart';
import 'demo.dart';
import 'feed_service.dart';
import 'location_service.dart';
import 'posts_service.dart' show Paged;

/// Alguien apuntado a una quedada.
class Attendee {
  const Attendee({
    required this.id,
    required this.name,
    required this.username,
    required this.isPrivate,
    required this.maybe,
    this.bike,
    this.avatarUrl,
  });

  factory Attendee.fromJson(Map<String, dynamic> j) {
    final u = (j['user'] as Map?) ?? const {};
    final moto = j['main_motorcycle'] as Map?;
    return Attendee(
      id: '${u['id']}',
      name: '${u['display_name'] ?? u['username'] ?? 'Motero'}',
      avatarUrl: u['avatar_url'] as String?,
      username: '${u['username'] ?? ''}',
      isPrivate: u['is_private'] == true,
      maybe: j['response'] == 'maybe',
      bike: moto == null ? null : '${moto['brand']} ${moto['model']}',
    );
  }

  final String id;
  final String name;

  /// Foto de perfil (URL firmada) o null.
  final String? avatarUrl;
  final String username;
  final bool isPrivate;
  final bool maybe;
  final String? bike;
}

/// Datos de una quedada nueva (o de los cambios al editarla).
class MeetupDraft {
  const MeetupDraft({
    required this.title,
    required this.startsAt,
    required this.placeName,
    required this.city,
    required this.lat,
    required this.lng,
    this.province,
    this.description,
    this.isPublic = true,
    this.maxAttendees,
    this.clubId,
    this.durationMin,
  });

  final String title;
  final DateTime startsAt;
  final String placeName;
  final String city;
  final String? province;
  final double lat;
  final double lng;
  final String? description;
  final bool isPublic;
  final int? maxAttendees;
  final String? clubId;

  /// Duración aproximada en minutos (la quedada se cierra sola 2 h después).
  final int? durationMin;

  Map<String, dynamic> toJson() => {
    'title': title,
    'starts_at': startsAt.millisecondsSinceEpoch ~/ 1000,
    'meeting_point_name': placeName,
    'meeting_point_city': city,
    if (province != null && province!.isNotEmpty)
      'meeting_point_province': province,
    'meeting_point_lat': lat,
    'meeting_point_lng': lng,
    if (description != null && description!.isNotEmpty)
      'description': description,
    'visibility': isPublic ? 'public' : 'followers',
    if (maxAttendees != null) 'max_attendees': maxAttendees,
    if (clubId != null) 'club_id': clubId,
    if (durationMin != null) 'duration_min': durationMin,
  };
}

/// Llamadas de quedadas. Cada una es una variable para que los tests puedan
/// sustituirla.
class MeetupsApi {
  MeetupsApi._();

  /// POST /v1/meetups/search. Con [near] ordena por distancia (radio [radiusKm]).
  static Future<Paged<DemoMeetup>> Function({
    LatLng? near,
    double radiusKm,
    String? text,
    String? clubId,
    String? cursor,
  })
  search = ({near, radiusKm = 50, text, clubId, cursor}) async {
    final j = await ApiClient.instance.post('/v1/meetups/search', {
      'limit': 20,
      if (cursor != null) 'cursor': cursor,
      if (near != null) ...{
        'lat': near.lat,
        'lng': near.lng,
        'radius_km': radiusKm,
        'sort': 'distance',
      },
      if (text != null && text.trim().isNotEmpty) 'title': text.trim(),
      if (clubId != null) 'club_id': clubId,
    });
    return _page(j);
  };

  /// GET /v1/me/meetups: a las que voy (o quizá) u organizo.
  static Future<Paged<DemoMeetup>> Function({bool past, String? cursor}) mine =
      ({past = false, cursor}) async {
        final q = [
          'when=${past ? 'past' : 'upcoming'}',
          'limit=20',
          if (cursor != null) 'cursor=${Uri.encodeQueryComponent(cursor)}',
        ].join('&');
        return _page(await ApiClient.instance.get('/v1/me/meetups?$q'));
      };

  static Future<DemoMeetup> Function(String id) get = (id) async =>
      meetupFromJson(await ApiClient.instance.get('/v1/meetups/$id'));

  /// going | not_going | maybe. Devuelve la quedada actualizada.
  static Future<DemoMeetup> Function(String id, String response) respond =
      (id, response) async => meetupFromJson(
        await ApiClient.instance.put('/v1/meetups/$id/attendance', {
          'response': response,
        }),
      );

  /// Me apunto o me desapunto, y pongo o quito el evento del calendario
  /// del móvil.
  static Future<(DemoMeetup, CalendarResult)> setAttendance(
    String id,
    String response,
  ) async {
    final m = await respond(id, response);
    final r = await MeetupCalendar.sync(m);
    // «Me apunté», el inicio y el perfil tienen que enterarse.
    contentChanged.value++;
    return (m, r);
  }

  static Future<Paged<Attendee>> Function(String id, {String? cursor})
  attendees = (id, {cursor}) async {
    final q = cursor == null
        ? ''
        : '&cursor=${Uri.encodeQueryComponent(cursor)}';
    final j = await ApiClient.instance.get(
      '/v1/meetups/$id/attendees?limit=50$q',
    );
    return Paged([
      for (final a in (j['items'] as List? ?? const []))
        Attendee.fromJson(a as Map<String, dynamic>),
    ], j['next_cursor'] as String?);
  };

  static Future<DemoMeetup> Function(MeetupDraft draft) create = (d) async {
    final m = meetupFromJson(
      await ApiClient.instance.post('/v1/meetups', d.toJson()),
    );
    contentChanged.value++;
    return m;
  };

  /// Organizador: inicia la quedada desde el punto de salida (a menos de
  /// 500 m, con el GPS). Los apuntados ya pueden hacer check-in y compartir
  /// su ubicación en directo, y les llega un aviso.
  static Future<DemoMeetup> Function(String id, double lat, double lng) start =
      (id, lat, lng) async {
        final m = meetupFromJson(
          await ApiClient.instance.post('/v1/meetups/$id/start', {
            'lat': lat,
            'lng': lng,
          }),
        );
        contentChanged.value++;
        return m;
      };

  /// Apuntado: «Estoy en la salida». Con el GPS a menos de 500 m del punto
  /// de salida y la quedada iniciada. Solo cuentan como asistentes (y para
  /// los logros) los que hacen check-in.
  static Future<DemoMeetup> Function(String id, double lat, double lng)
  checkIn = (id, lat, lng) async {
    final m = meetupFromJson(
      await ApiClient.instance.post('/v1/meetups/$id/checkin', {
        'lat': lat,
        'lng': lng,
      }),
    );
    contentChanged.value++;
    return m;
  };

  /// Organizador: finaliza la quedada (todos dejan de compartir).
  static Future<DemoMeetup> Function(String id) finish = (id) async {
    final m = meetupFromJson(
      await ApiClient.instance.post('/v1/meetups/$id/finish', const {}),
    );
    contentChanged.value++;
    return m;
  };

  /// Cancela mi quedada (avisa a los apuntados).
  static Future<void> Function(String id) cancel = (id) async {
    await ApiClient.instance.delete('/v1/meetups/$id');
    await MeetupCalendar.forget(id);
    contentChanged.value++;
  };

  static Paged<DemoMeetup> _page(Map<String, dynamic> j) => Paged([
    for (final m in (j['items'] as List? ?? const []))
      meetupFromJson(m as Map<String, dynamic>),
  ], j['next_cursor'] as String?);
}

/// Abre la app de mapas con indicaciones hasta el punto de encuentro.
Future<bool> openDirections(DemoMeetup m) {
  final dest = m.lat != null && m.lng != null
      ? '${m.lat},${m.lng}'
      : Uri.encodeQueryComponent('${m.place}, ${m.city}');
  return launchUrl(
    Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=$dest&travelmode=driving',
    ),
    mode: LaunchMode.externalApplication,
  );
}
