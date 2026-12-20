import 'dart:convert';

import 'package:http/http.dart' as http;

import 'media_route.dart';
import 'package:latlong2/latlong.dart';

import 'api_client.dart';
import 'feed_service.dart' show contentChanged, parseApiDate;
import 'ride_recorder.dart';

/// Resultado de guardar una grabación.
class SavedRide {
  const SavedRide({required this.rideIds, required this.newAchievements});

  /// Un recorrido por día (etapa).
  final List<String> rideIds;
  final List<String> newAchievements;
}

int _secs(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// Guarda recorridos grabados con GPS en la API.
class RidesApi {
  /// Guarda la grabación: un recorrido por día. Si hay más de un día crea
  /// un viaje y lo cierra al final. [motorcycleId] null = sin moto.
  static Future<SavedRide> Function(
    RideRecorder ride, {
    required String? motorcycleId,
    required String title,
  })
  save = _save;

  /// Publica un recorrido guardado como ruta (salida y llegada = primer y
  /// último punto grabado). Devuelve el id de la ruta creada.
  static Future<String?> Function(
    String rideId, {
    required RideRecorder ride,
    required String title,
    required String visibility,
    required List<String> tags,
    int? rating,
  })
  publish = _publish;

  /// Sube el trazado GPS (GeoJSON) y devuelve su clave.
  static Future<String> Function(List<List<List<double>>> lines) uploadTrack =
      _uploadTrack;
}

Future<String> _uploadTrack(List<List<List<double>>> lines) async {
  final bytes = utf8.encode(
    jsonEncode({'type': 'MultiLineString', 'coordinates': lines}),
  );
  final ticket = await ApiClient.instance.post('/v1/uploads', {
    'purpose': 'track',
    'content_type': 'application/json',
    'size_bytes': bytes.length,
  });
  final headers = <String, String>{
    for (final e in ((ticket['headers'] as Map?) ?? {}).entries)
      '${e.key}': '${e.value}',
  };
  headers.putIfAbsent('Content-Type', () => 'application/json');
  final http.Response res;
  try {
    res = await http
        .put(
          Uri.parse('${ticket['upload_url']}'),
          headers: headers,
          body: bytes,
        )
        .timeout(const Duration(seconds: 30));
  } catch (_) {
    throw const ApiException(0, 'NETWORK', 'No se pudo subir el trazado.');
  }
  if (res.statusCode < 200 || res.statusCode >= 300) {
    throw ApiException(
      res.statusCode,
      'UPLOAD_FAILED',
      'No se pudo subir el trazado (${res.statusCode}).',
    );
  }
  return '${ticket['key']}';
}

Future<SavedRide> _save(
  RideRecorder ride, {
  required String? motorcycleId,
  required String title,
}) async {
  final api = ApiClient.instance;
  String? tripId;
  if (ride.days > 1) {
    final trip = await api.post('/v1/trips', {'title': title});
    tripId = '${trip['id']}';
  }
  final ids = <String>[];
  final fresh = <String>{};
  for (var d = 1; d <= ride.days; d++) {
    final lines = [
      for (final s in ride.daySegments(d))
        if (s.points.length > 1)
          [
            for (final p in s.points) [p.longitude, p.latitude],
          ],
    ];
    final start = ride.dayStarts[d - 1];
    final end = ride.dayEnds[d - 1] ?? ride.endedAt ?? DateTime.now();
    final secs = ride.dayMovingTime(d).inSeconds;
    final meters = (ride.dayKm(d) * 1000).round();
    final key = await RidesApi.uploadTrack(lines);
    final res = await api.post('/v1/rides', {
      'motorcycle_id': motorcycleId,
      'distance_m': meters,
      'duration_s': secs,
      if (secs > 60) 'avg_speed_kmh': meters / 1000 / (secs / 3600),
      'started_at': _secs(start),
      'ended_at': _secs(end),
      'track_key': key,
      if (tripId != null) 'trip_id': tripId,
      'stops': [
        for (final s in ride.stops)
          if (s.type == StopType.pause &&
              !s.startedAt.isBefore(start) &&
              !s.startedAt.isAfter(end))
            {
              'kind': 'food',
              'lat': s.point.latitude,
              'lng': s.point.longitude,
              'started_at': _secs(s.startedAt),
              'ended_at': s.endedAt == null ? null : _secs(s.endedAt!),
            },
      ],
    });
    ids.add('${(res['ride'] as Map?)?['id']}');
    fresh.addAll([
      for (final a in (res['new_achievements'] as List?) ?? []) '$a',
    ]);
  }
  if (tripId != null) {
    final res = await api.patch('/v1/trips/$tripId', {'status': 'closed'});
    fresh.addAll([
      for (final a in (res['new_achievements'] as List?) ?? []) '$a',
    ]);
  }
  contentChanged.value++;
  return SavedRide(rideIds: ids, newAchievements: fresh.toList());
}

Future<String?> _publish(
  String rideId, {
  required RideRecorder ride,
  required String title,
  required String visibility,
  required List<String> tags,
  int? rating,
}) async {
  final points = [for (final s in ride.segments) ...s.points];
  if (points.isEmpty) {
    throw const ApiException(0, 'NO_TRACK', 'La ruta no tiene puntos GPS.');
  }
  Map<String, double> at(LatLng p) => {'lat': p.latitude, 'lng': p.longitude};
  // Viaje de varios días: se publica entero, con el trazado de todas las
  // etapas (la API suma sus km y su tiempo).
  final String? tripTrack = ride.days > 1
      ? await RidesApi.uploadTrack([
          for (final s in ride.segments)
            if (s.points.length > 1)
              [
                for (final p in s.points) [p.longitude, p.latitude],
              ],
        ])
      : null;
  final route = await ApiClient.instance.post('/v1/rides/$rideId/publish', {
    'title': title,
    'visibility': visibility,
    'origin': at(points.first),
    'destination': at(points.last),
    'tags': tags,
    if (rating != null) 'rating': rating,
    if (tripTrack != null) 'track_key': tripTrack,
  });
  contentChanged.value++;
  return route['id'] as String?;
}

// ---------------------------------------------------------------------------
// Mis recorridos y viajes (lo guardado en la base de datos)
// ---------------------------------------------------------------------------

/// Un recorrido grabado y guardado (un día de ruta).
class SavedRideInfo {
  const SavedRideInfo({
    required this.id,
    required this.distanceKm,
    required this.durationMin,
    required this.startedAt,
    required this.endedAt,
    this.avgSpeedKmh,
    this.maxSpeedKmh,
    this.trackUrl,
    this.tripId,
    this.dayNumber,
    this.routeId,
    this.bikeName,
    this.stops = const [],
  });

  factory SavedRideInfo.fromJson(Map<String, dynamic> j) {
    final moto = j['motorcycle'];
    return SavedRideInfo(
      id: '${j['id']}',
      distanceKm: (j['distance_km'] as num?)?.toDouble() ?? 0,
      durationMin: (j['duration_min'] as num?)?.toInt() ?? 0,
      avgSpeedKmh: (j['avg_speed_kmh'] as num?)?.toDouble(),
      maxSpeedKmh: (j['max_speed_kmh'] as num?)?.toDouble(),
      startedAt: parseApiDate(j['started_at']),
      endedAt: parseApiDate(j['ended_at']),
      trackUrl: j['track_url'] as String?,
      tripId: j['trip_id'] as String?,
      dayNumber: (j['day_number'] as num?)?.toInt(),
      routeId: j['route_id'] as String?,
      bikeName: moto is Map ? '${moto['brand']} ${moto['model']}'.trim() : null,
      stops: [
        for (final s in (j['stops'] as List?) ?? const [])
          if (s is Map)
            RideStopMark(
              StopType.pause,
              LatLng(
                (s['lat'] as num).toDouble(),
                (s['lng'] as num).toDouble(),
              ),
              parseApiDate(s['started_at']),
            ),
      ],
    );
  }

  final String id;
  final double distanceKm;
  final int durationMin;
  final double? avgSpeedKmh;
  final double? maxSpeedKmh;
  final DateTime startedAt;
  final DateTime endedAt;
  final String? trackUrl;
  final String? tripId;
  final int? dayNumber;

  /// Ruta publicada a partir de este recorrido (null = sin publicar).
  final String? routeId;
  final String? bikeName;
  final List<RideStopMark> stops;
}

/// Una etapa de un viaje.
class TripStage {
  const TripStage({
    required this.rideId,
    required this.day,
    required this.distanceKm,
    required this.durationMin,
    required this.startedAt,
    required this.stops,
  });

  final String rideId;
  final int day;
  final double distanceKm;
  final int durationMin;
  final DateTime startedAt;
  final int stops;
}

/// Un viaje de varios días.
class SavedTrip {
  const SavedTrip({
    required this.id,
    required this.title,
    required this.open,
    required this.distanceKm,
    required this.durationMin,
    required this.stages,
    required this.createdAt,
  });

  factory SavedTrip.fromJson(Map<String, dynamic> j) => SavedTrip(
    id: '${j['id']}',
    title: '${j['title'] ?? 'Viaje'}',
    open: j['status'] == 'open',
    distanceKm: (j['distance_km'] as num?)?.toDouble() ?? 0,
    durationMin: (j['duration_min'] as num?)?.toInt() ?? 0,
    createdAt: parseApiDate(j['created_at']),
    stages: [
      for (final s in (j['stages'] as List?) ?? const [])
        if (s is Map)
          TripStage(
            rideId: '${s['ride_id']}',
            day: (s['day_number'] as num?)?.toInt() ?? 1,
            distanceKm: (s['distance_km'] as num?)?.toDouble() ?? 0,
            durationMin: (s['duration_min'] as num?)?.toInt() ?? 0,
            startedAt: parseApiDate(s['started_at']),
            stops: (s['stops'] as num?)?.toInt() ?? 0,
          ),
    ],
  );

  final String id;
  final String title;
  final bool open;
  final double distanceKm;
  final int durationMin;
  final List<TripStage> stages;
  final DateTime createdAt;

  int get days => stages.length;
}

/// Lecturas de «Mis rutas».
class MyRidesApi {
  /// Mis recorridos, del más reciente al más antiguo (hasta 100).
  static Future<List<SavedRideInfo>> Function() rides = () async {
    final out = <SavedRideInfo>[];
    String? cursor;
    do {
      final q = cursor == null ? '' : '&cursor=${Uri.encodeComponent(cursor)}';
      final page = await ApiClient.instance.get('/v1/me/rides?limit=50$q');
      out.addAll([
        for (final r in (page['items'] as List?) ?? const [])
          SavedRideInfo.fromJson(r as Map<String, dynamic>),
      ]);
      cursor = page['next_cursor'] as String?;
    } while (cursor != null && out.length < 100);
    return out;
  };

  /// Mis viajes (el abierto primero).
  static Future<List<SavedTrip>> Function() trips = () async {
    final page = await ApiClient.instance.get('/v1/me/trips?limit=50');
    return [
      for (final t in (page['items'] as List?) ?? const [])
        SavedTrip.fromJson(t as Map<String, dynamic>),
    ];
  };

  /// Un recorrido con su enlace al trazado.
  static Future<SavedRideInfo> Function(String id) ride = (id) async =>
      SavedRideInfo.fromJson(await ApiClient.instance.get('/v1/rides/$id'));

  /// Descarga el trazado GeoJSON y lo convierte en tramos de puntos.
  static Future<List<List<LatLng>>> Function(String url) track = _track;

  /// Borra un recorrido (resta sus km).
  static Future<void> Function(String id) deleteRide = (id) async {
    await ApiClient.instance.delete('/v1/rides/$id');
    contentChanged.value++;
  };

  /// Borra un viaje (sus etapas quedan como recorridos sueltos).
  static Future<void> Function(String id) deleteTrip = (id) async {
    await ApiClient.instance.delete('/v1/trips/$id');
    contentChanged.value++;
  };
}

Future<List<List<LatLng>>> _track(String url) async {
  final http.Response res;
  try {
    res = http.Response.bytes(
      await MediaRoute.download(url, total: const Duration(seconds: 20)),
      200,
    );
  } catch (_) {
    throw const ApiException(0, 'NETWORK', 'No se pudo cargar el trazado.');
  }
  if (res.statusCode != 200) {
    throw ApiException(
      res.statusCode,
      'TRACK',
      'No se pudo cargar el trazado.',
    );
  }
  final data = jsonDecode(utf8.decode(res.bodyBytes));
  List<LatLng> line(Object? coords) => [
    for (final c in (coords as List?) ?? const [])
      if (c is List && c.length >= 2)
        LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
  ];
  if (data is Map && data['type'] == 'MultiLineString') {
    return [
      for (final l in (data['coordinates'] as List?) ?? const []) line(l),
    ];
  }
  if (data is Map && data['type'] == 'LineString') {
    return [line(data['coordinates'])];
  }
  return const [];
}
