import 'package:latlong2/latlong.dart';

import 'api_client.dart';
import 'session.dart';
import 'feed_service.dart' show contentChanged, parseApiDate;
import 'gpx.dart';
import 'posts_service.dart' show Paged;
import 'rides_service.dart' show RidesApi;
import 'stories_service.dart' show StoryAuthor;

/// Enlace de Google Maps que sigue el recorrido entero: salida, hasta
/// [maxStops] puntos del trazado repartidos por distancia y llegada.
/// Solo con salida y llegada Google elige su propio camino (el más rápido),
/// que casi nunca es el de la ruta. La app de Google Maps admite 9 paradas.
Uri googleMapsUrl(List<LatLng> track, {int maxStops = 9}) {
  final pts = <LatLng>[];
  for (final p in track) {
    if (pts.isEmpty || pts.last != p) pts.add(p);
  }
  String ll(LatLng p) =>
      '${p.latitude.toStringAsFixed(5)},${p.longitude.toStringAsFixed(5)}';
  final stops = <LatLng>[];
  if (pts.length > 2 && maxStops > 0) {
    const d = Distance();
    final acc = <double>[0];
    for (var i = 1; i < pts.length; i++) {
      acc.add(acc.last + d.distance(pts[i - 1], pts[i]));
    }
    final total = acc.last;
    final n = maxStops.clamp(0, pts.length - 2);
    var j = 1;
    for (var k = 1; k <= n && total > 0; k++) {
      final target = total * k / (n + 1);
      while (j < pts.length - 2 && acc[j] < target) {
        j++;
      }
      if (stops.isEmpty || stops.last != pts[j]) stops.add(pts[j]);
      j++;
      if (j > pts.length - 2) break;
    }
  }
  return Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    if (pts.isNotEmpty) 'origin': ll(pts.first),
    if (pts.isNotEmpty) 'destination': ll(pts.last),
    if (stops.isNotEmpty) 'waypoints': stops.map(ll).join('|'),
    'travelmode': 'driving',
  });
}

/// Punto de una ruta (salida, llegada o paso).
class RoutePoint {
  const RoutePoint(this.lat, this.lng, [this.name]);

  factory RoutePoint.fromJson(Map<String, dynamic> j) => RoutePoint(
    (j['lat'] as num).toDouble(),
    (j['lng'] as num).toDouble(),
    j['name'] as String?,
  );

  final double lat;
  final double lng;
  final String? name;

  LatLng get latLng => LatLng(lat, lng);
}

/// Valoración de 1 a 5 motos.
class RouteRatingInfo {
  const RouteRatingInfo({this.average, this.count = 0, this.mine});

  factory RouteRatingInfo.fromJson(Map<String, dynamic>? j) => RouteRatingInfo(
    average: (j?['average'] as num?)?.toDouble(),
    count: (j?['count'] as num?)?.toInt() ?? 0,
    mine: (j?['mine'] as num?)?.toInt(),
  );

  final double? average;
  final int count;
  final int? mine;
}

/// Etiquetas de la API → texto de los chips.
const routeTagNames = {
  'curves': 'Curvas',
  'mountain_pass': 'Puertos',
  'offroad': 'Off-road',
};

/// Ruta publicada (Descubrir y detalle).
class PublicRoute {
  const PublicRoute({
    required this.id,
    required this.title,
    required this.author,
    required this.origin,
    required this.destination,
    required this.createdAt,
    this.description,
    this.waypoints = const [],
    this.distanceKm,
    this.durationMin,
    this.trackUrl,
    this.tags = const [],
    this.rating = const RouteRatingInfo(),
    this.source = 'manual',
    this.visibility = 'public',
    this.distanceFromMeKm,
  });

  factory PublicRoute.fromJson(Map<String, dynamic> j) => PublicRoute(
    id: '${j['id']}',
    title: '${j['title'] ?? 'Ruta'}',
    description: j['description'] as String?,
    author: StoryAuthor.fromJson((j['author'] as Map).cast<String, dynamic>()),
    origin: RoutePoint.fromJson((j['origin'] as Map).cast()),
    destination: RoutePoint.fromJson((j['destination'] as Map).cast()),
    waypoints: [
      for (final w in (j['waypoints'] as List? ?? const []))
        RoutePoint.fromJson((w as Map).cast()),
    ],
    distanceKm: (j['distance_km'] as num?)?.toDouble(),
    durationMin: (j['duration_min'] as num?)?.toInt(),
    trackUrl: j['track_url'] as String?,
    tags: [for (final t in (j['tags'] as List? ?? const [])) '$t'],
    rating: RouteRatingInfo.fromJson((j['rating'] as Map?)?.cast()),
    source: '${j['source'] ?? 'manual'}',
    visibility: '${j['visibility'] ?? 'public'}',
    distanceFromMeKm: (j['distance_from_me_km'] as num?)?.toDouble(),
    createdAt: parseApiDate(j['created_at']),
  );

  final String id;
  final String title;
  final String? description;
  final StoryAuthor author;
  final RoutePoint origin;
  final RoutePoint destination;
  final List<RoutePoint> waypoints;
  final double? distanceKm;
  final int? durationMin;
  final String? trackUrl;
  final List<String> tags;
  final RouteRatingInfo rating;
  final String source;
  final String visibility;
  final double? distanceFromMeKm;
  final DateTime createdAt;

  /// Salida → pasos → llegada (cuando no hay trazado grabado).
  List<LatLng> get straightLine => [
    origin.latLng,
    for (final w in waypoints) w.latLng,
    destination.latLng,
  ];

  /// «Salida → Llegada» con los nombres que haya.
  String get placesText {
    final a = origin.name;
    final b = destination.name;
    if (a != null && b != null && a != b) return '$a → $b';
    return a ?? b ?? '';
  }
}

/// Filtros de Descubrir.
class RouteQuery {
  const RouteQuery({
    this.text,
    this.near,
    this.minKm,
    this.tags = const [],
    this.sort = 'recent',
  });

  final String? text;
  final LatLng? near;
  final double? minKm;
  final List<String> tags;

  /// recent · rating · distance (esta necesita [near]).
  final String sort;

  Map<String, Object?> toJson({String? cursor}) => {
    if (text != null && text!.trim().isNotEmpty) 'text': text!.trim(),
    if (near != null) ...{
      'lat': near!.latitude,
      'lng': near!.longitude,
      'radius_km': 100,
    },
    if (minKm != null) 'min_km': minKm,
    if (tags.isNotEmpty) 'tags': tags,
    'sort': sort == 'distance' && near == null ? 'recent' : sort,
    'limit': 20,
    if (cursor != null) 'cursor': cursor,
  };
}

/// Ruta propuesta por el generador (todavía sin guardar).
class GeneratedRoute {
  const GeneratedRoute({
    required this.distanceM,
    required this.durationS,
    required this.points,
  });

  factory GeneratedRoute.fromJson(Map<String, dynamic> j) => GeneratedRoute(
    distanceM: (j['distance_m'] as num).toInt(),
    durationS: (j['duration_s'] as num).toInt(),
    points: [
      for (final c in (j['coordinates'] as List))
        LatLng(((c as List)[1] as num).toDouble(), (c[0] as num).toDouble()),
    ],
  );

  final int distanceM;
  final int durationS;
  final List<LatLng> points;
}

/// Qué pedir al generador.
class GenerateRequest {
  const GenerateRequest({
    required this.origin,
    this.destination,
    this.waypoints = const [],
    this.roundTripKm,
    this.seed = 0,
    this.avoidHighways = true,
    this.avoidTolls = true,
  });

  final RoutePoint origin;

  /// Null = ruta circular de [roundTripKm].
  final RoutePoint? destination;
  final List<RoutePoint> waypoints;
  final int? roundTripKm;
  final int seed;
  final bool avoidHighways;
  final bool avoidTolls;

  bool get isLoop => destination == null;

  Map<String, Object?> toJson() => {
    'mode': isLoop ? 'round_trip' : 'a_to_b',
    'origin': _p(origin),
    if (destination != null) 'destination': _p(destination!),
    'waypoints': [for (final w in waypoints) _p(w)],
    if (isLoop) 'round_trip_km': roundTripKm,
    'seed': seed,
    'avoid_highways': avoidHighways,
    'avoid_tolls': avoidTolls,
  };
}

Map<String, Object?> _p(RoutePoint p) => {
  if (p.name != null) 'name': p.name,
  'lat': p.lat,
  'lng': p.lng,
};

class RoutesApi {
  RoutesApi._();

  /// Descubrir: rutas públicas de todos (y «solo seguidores» de quien sigo).
  static Future<Paged<PublicRoute>> Function(RouteQuery q, {String? cursor})
  search = (q, {cursor}) async {
    final res = await ApiClient.instance.post(
      '/v1/routes/search',
      q.toJson(cursor: cursor),
    );
    return Paged([
      for (final r in (res['items'] as List? ?? const []))
        PublicRoute.fromJson((r as Map).cast<String, dynamic>()),
    ], res['next_cursor'] as String?);
  };

  /// Mis rutas guardadas (todas las visibilidades), hasta 150.
  static Future<List<PublicRoute>> Function() mine = () async {
    final me = Session.cached?.id ?? (await Session.me()).id;
    final out = <PublicRoute>[];
    String? cursor;
    do {
      final res = await ApiClient.instance.get(
        '/v1/users/$me/routes?limit=50'
        '${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}',
      );
      out.addAll([
        for (final r in (res['items'] as List? ?? const []))
          PublicRoute.fromJson((r as Map).cast<String, dynamic>()),
      ]);
      cursor = res['next_cursor'] as String?;
    } while (cursor != null && out.length < 150);
    return out;
  };

  static Future<void> Function(String id) delete = (id) async {
    await ApiClient.instance.delete('/v1/routes/$id');
    contentChanged.value++;
  };

  static Future<PublicRoute> Function(String id) get = (id) async =>
      PublicRoute.fromJson(await ApiClient.instance.get('/v1/routes/$id'));

  /// Mi voto (1 a 5 motos) o null para quitarlo.
  static Future<RouteRatingInfo> Function(String id, int? rating) rate =
      (id, rating) async => RouteRatingInfo.fromJson(
        rating == null
            ? await ApiClient.instance.delete('/v1/routes/$id/rating')
            : await ApiClient.instance.put('/v1/routes/$id/rating', {
                'rating': rating,
              }),
      );

  /// Genera una ruta con openrouteservice (no la guarda).
  static Future<GeneratedRoute> Function(GenerateRequest r) generate =
      (r) async => GeneratedRoute.fromJson(
        await ApiClient.instance.post('/v1/routes/generate', r.toJson()),
      );

  /// Guarda un GPX importado como ruta mía (source «manual»: la marca la
  /// app como «Importada»). Devuelve su id.
  static Future<String> Function(
    GpxTrack track, {
    required String title,
    required String visibility,
  })
  saveImported = (t, {required title, required visibility}) async {
    final key = await RidesApi.uploadTrack([
      for (final s in t.segments)
        [
          for (final p in s) [p.longitude, p.latitude],
        ],
    ]);
    final pts = t.points;
    Map<String, double> at(LatLng p) => {'lat': p.latitude, 'lng': p.longitude};
    final res = await ApiClient.instance.post('/v1/routes', {
      'title': title,
      'source': 'manual',
      'visibility': visibility,
      'origin': at(pts.first),
      'destination': at(pts.last),
      'distance_m': (t.distanceKm * 1000).round(),
      if (t.durationS != null) 'duration_s': t.durationS,
      'track_key': key,
    });
    contentChanged.value++;
    return '${res['id']}';
  };

  /// Guarda la ruta generada (con su trazado) y devuelve su id.
  static Future<String> Function(
    GenerateRequest req,
    GeneratedRoute route, {
    required String title,
    required String visibility,
  })
  saveGenerated = (req, route, {required title, required visibility}) async {
    final key = await RidesApi.uploadTrack([
      [
        for (final p in route.points) [p.longitude, p.latitude],
      ],
    ]);
    final last = route.points.last;
    final res = await ApiClient.instance.post('/v1/routes', {
      'title': title,
      'source': 'generated',
      'visibility': visibility,
      'origin': _p(req.origin),
      'destination': req.destination == null
          ? _p(RoutePoint(last.latitude, last.longitude, req.origin.name))
          : _p(req.destination!),
      'waypoints': [for (final w in req.waypoints) _p(w)],
      'distance_m': route.distanceM,
      'duration_s': route.durationS,
      'track_key': key,
    });
    contentChanged.value++;
    return '${res['id']}';
  };
}
