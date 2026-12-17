// Example content shown until the app is connected to the API.

class DemoMeetup {
  const DemoMeetup({
    required this.id,
    required this.title,
    required this.day,
    required this.month,
    required this.when,
    required this.place,
    required this.city,
    required this.km,
    required this.going,
    this.organizer,
    this.organizerNote,
    this.distanceKm,
    this.hasRoute = true,
    this.clubOnly = false,
    this.description,
    this.startsAt,
    this.lat,
    this.lng,
    this.organizerId,
    this.cancelled = false,
    this.maxAttendees,
    this.myResponse,
    this.isPublic = true,
    this.clubId,
    this.routeId,
    this.liveState = 'not_started',
    this.checkedIn = false,
    this.checkedInCount = 0,
    this.closed = false,
  });

  /// He hecho check-in con GPS en la salida (cuento como asistente).
  final bool checkedIn;

  /// Cuántos han hecho check-in.
  final int checkedInCount;

  /// Cerrada: asistencias contadas y logros repartidos.
  final bool closed;

  /// not_started | in_progress (el organizador la ha iniciado) | finished.
  final String liveState;
  bool get inProgress => liveState == 'in_progress' && !cancelled;
  bool get finished => liveState == 'finished';

  final String? description;
  final DateTime? startsAt;
  final double? lat;
  final double? lng;
  final String? organizerId;
  final bool cancelled;
  final int? maxAttendees;

  /// going | maybe | not_going | null (sin responder).
  final String? myResponse;
  final bool isPublic;
  final String? clubId;
  final String? routeId;

  final String id;
  final String title;
  final int day;
  final String month;
  final String when;
  final String place;
  final String city;
  final int km;
  final int going;
  final String? organizer;
  final String? organizerNote;
  final double? distanceKm;
  final bool hasRoute;
  final bool clubOnly;
}

class DemoPost {
  const DemoPost({
    required this.author,
    required this.username,
    required this.place,
    required this.ago,
    required this.image,
    required this.likes,
    required this.comments,
    this.text,
    this.routeKm,
    this.id,
    this.likedByMe = false,
    this.authorId,
    this.photos = const [],
    this.routeId,
    this.avatarUrl,
  });

  /// Foto de perfil del autor (URL) o null.
  final String? avatarUrl;

  /// Id de la API (null en los datos de ejemplo).
  final String? id;

  /// Id del autor en la API.
  final String? authorId;

  /// URLs de todas las fotos (la primera es [image]).
  final List<String> photos;
  final String? routeId;

  /// Si ya le he dado a «me gusta» (el número [likes] ya lo incluye).
  final bool likedByMe;

  final String author;
  final String username;
  final String place;
  final String ago;

  /// Ruta de un asset, URL de una foto o null (sin foto disponible).
  final String? image;
  final int likes;
  final int comments;
  final String? text;
  final int? routeKm;
}

const demoStories = [
  'javi_r1',
  'motoclub_sur',
  'ana.trail',
  'dani_gs',
  'lucia_m',
  'pablo_mt',
];

const demoFeedMeetup = DemoMeetup(
  id: 'm1',
  title: 'Ruta de los embalses',
  day: 14,
  month: 'dic',
  when: 'Sáb 9:30',
  place: 'Plaza de la Estación',
  city: 'Torrelavega (Cantabria)',
  km: 180,
  going: 23,
  organizer: 'Moto Club Sur',
  organizerNote: 'tu club',
);

const demoPosts = [
  DemoPost(
    author: 'Lucía Martín',
    username: 'lucia_m',
    place: 'Puerto de San Glorio, León',
    ago: 'hace 2 h',
    image: 'assets/images/post_puerto.jpg',
    likes: 84,
    comments: 12,
    text:
        'Por fin crucé San Glorio en moto. Curvas sin fin y ni un coche en todo el puerto.',
    routeKm: 148,
  ),
  DemoPost(
    author: 'Dani García',
    username: 'dani_gs',
    place: 'Carretera de la costa · Comillas',
    ago: 'ayer',
    image: 'assets/images/post_carretera.jpg',
    likes: 41,
    comments: 5,
    text: 'Atardecer volviendo por la costa. La mejor hora para rodar.',
  ),
];

const demoMeetups = [
  DemoMeetup(
    id: 'm1',
    title: 'Ruta de los embalses',
    day: 14,
    month: 'dic',
    when: 'Sáb 9:30',
    place: 'Plaza de la Estación',
    city: 'Torrelavega',
    km: 180,
    going: 23,
    organizer: 'Moto Club Sur',
    distanceKm: 2,
  ),
  DemoMeetup(
    id: 'm2',
    title: 'Subida a Alto Campoo',
    day: 15,
    month: 'dic',
    when: 'Dom 10:00',
    place: 'Gasolinera Repsol',
    city: 'Reinosa',
    km: 95,
    going: 11,
    organizer: 'Ana Trail',
    distanceKm: 38,
  ),
  DemoMeetup(
    id: 'm3',
    title: 'Café y curvas por Liébana',
    day: 21,
    month: 'dic',
    when: 'Sáb 9:00',
    place: 'Puente de Potes',
    city: 'Potes',
    km: 140,
    going: 17,
    organizer: 'Javi R1',
    distanceKm: 74,
    hasRoute: false,
  ),
];

// ---------- Routes ----------

enum RouteKind { trip, recorded, generated, saved }

class DemoRoute {
  const DemoRoute({
    required this.kind,
    required this.name,
    required this.when,
    required this.meta,
    required this.km,
    required this.time,
    required this.paths,
    this.days = 0,
  });

  final RouteKind kind;
  final String name;
  final String when;
  final String meta;
  final int km;
  final String time;

  /// Thumbnail lines in a 76x76 box.
  final List<String> paths;
  final int days;
}

const demoMyRoutes = [
  DemoRoute(
    kind: RouteKind.trip,
    name: 'Picos de Europa',
    when: '12 – 14 dic',
    meta: 'Ténéré 700 · 7 paradas · Privado',
    km: 486,
    time: '9 h 40',
    days: 3,
    paths: [
      'M66 64 C 58 56, 48 48, 38 40',
      'M38 40 C 30 30, 22 20, 10 22',
      'M10 22 C 18 44, 40 58, 66 64',
    ],
  ),
  DemoRoute(
    kind: RouteKind.recorded,
    name: 'Vuelta por la sierra',
    when: 'Hoy',
    meta: 'Ténéré 700 · 2 paradas · Pública',
    km: 187,
    time: '3 h 42',
    paths: ['M14 60 C 10 40, 20 20, 38 16 S 64 22, 62 40 S 40 64, 14 60'],
  ),
  DemoRoute(
    kind: RouteKind.generated,
    name: 'Torrelavega → Puerto de Palombera',
    when: '12 dic',
    meta: 'De A a B · sin autopistas',
    km: 64,
    time: '1 h 15',
    paths: ['M10 64 C 20 50, 30 52, 36 40 S 52 24, 66 10'],
  ),
  DemoRoute(
    kind: RouteKind.saved,
    name: 'Puertos de Liébana',
    when: '10 dic',
    meta: 'De marta_gomez',
    km: 186,
    time: '3 h 40',
    paths: ['M12 20 C 30 10, 40 30, 50 24 S 70 40, 60 60 S 30 66, 20 50'],
  ),
  DemoRoute(
    kind: RouteKind.recorded,
    name: 'Ruta de los embalses',
    when: '7 dic',
    meta: 'Ténéré 700 · 3 paradas · Privada',
    km: 180,
    time: '3 h 30',
    paths: ['M16 62 C 30 56, 24 40, 40 36 S 50 14, 64 14'],
  ),
  DemoRoute(
    kind: RouteKind.generated,
    name: 'Circular de 150 km',
    when: '2 dic',
    meta: 'Circular · sin peajes',
    km: 153,
    time: '2 h 53',
    paths: ['M38 62 C 16 60, 10 36, 24 22 S 58 12, 64 34 S 56 62, 38 62'],
  ),
];

class DemoPublicRoute {
  const DemoPublicRoute({
    required this.name,
    required this.place,
    required this.by,
    required this.km,
    required this.time,
    required this.kind,
    required this.rating,
    required this.votes,
    required this.saves,
    required this.path,
  });

  final String name;
  final String place;
  final String by;
  final int km;
  final String time;
  final String kind;
  final double rating;
  final int votes;
  final int saves;

  /// Line in a 360x120 box.
  final String path;
}

const demoPublicRoutes = [
  DemoPublicRoute(
    name: 'Los tres puertos de Liébana',
    place: 'Potes',
    by: 'lucia_m',
    km: 142,
    time: '2 h 50',
    kind: 'Puertos',
    rating: 4.7,
    votes: 128,
    saves: 312,
    path:
        'M20 96 C 60 90, 70 40, 110 36 S 170 80, 210 62 S 260 18, 300 24 S 340 60, 336 92',
  ),
  DemoPublicRoute(
    name: 'Curvas del embalse del Ebro',
    place: 'Arija',
    by: 'motoclub_sur',
    km: 96,
    time: '1 h 55',
    kind: 'Curvas',
    rating: 4.4,
    votes: 86,
    saves: 187,
    path:
        'M24 40 C 60 20, 80 90, 120 80 S 160 30, 200 44 S 240 100, 280 86 S 320 40, 340 50',
  ),
  DemoPublicRoute(
    name: 'Pistas del Escudo',
    place: 'Puerto del Escudo',
    by: 'dani_trail',
    km: 74,
    time: '2 h 20',
    kind: 'Off-road',
    rating: 3.9,
    votes: 41,
    saves: 95,
    path:
        'M30 100 C 50 70, 90 80, 110 50 S 150 20, 190 40 S 230 90, 270 70 S 310 30, 330 20',
  ),
  DemoPublicRoute(
    name: 'Vuelta a los valles pasiegos',
    place: 'Vega de Pas',
    by: 'sara_rides',
    km: 168,
    time: '3 h 10',
    kind: 'Curvas',
    rating: 4.2,
    votes: 57,
    saves: 143,
    path:
        'M40 60 C 40 20, 120 14, 160 30 S 260 20, 300 50 S 280 104, 200 100 S 60 106, 40 60',
  ),
];

// ---------- Meetups tab ----------

const demoNearMeetups = [
  DemoMeetup(
    id: 'q1',
    title: 'Vuelta a la bahía',
    day: 13,
    month: 'dic',
    when: 'Sáb 10:00',
    place: 'Paseo de Pereda',
    city: 'Santander (Cantabria)',
    km: 140,
    going: 18,
    distanceKm: 22,
    organizer: 'Marta Gómez',
  ),
  DemoMeetup(
    id: 'q2',
    title: 'Ruta de los embalses',
    day: 14,
    month: 'dic',
    when: 'Sáb 9:30',
    place: 'Plaza de la Estación',
    city: 'Collado Villalba (Madrid)',
    km: 180,
    going: 23,
    distanceKm: 302,
  ),
  DemoMeetup(
    id: 'q3',
    title: 'Churros y curvas',
    day: 15,
    month: 'dic',
    when: 'Dom 10:00',
    place: 'Plaza Mayor',
    city: 'Chinchón (Madrid)',
    km: 95,
    going: 41,
    distanceKm: 360,
    hasRoute: false,
  ),
  DemoMeetup(
    id: 'q4',
    title: 'Quedada Moto Club Sur',
    day: 20,
    month: 'dic',
    when: 'Sáb 9:00',
    place: 'Área de servicio de la A-4',
    city: 'Aranjuez (Madrid)',
    km: 210,
    going: 15,
    distanceKm: 371,
    organizer: 'Moto Club Sur',
    organizerNote: 'solo club',
    clubOnly: true,
  ),
];

const demoJoinedMeetups = [
  DemoMeetup(
    id: 'q1',
    title: 'Vuelta a la bahía',
    day: 13,
    month: 'dic',
    when: 'Sáb 10:00',
    place: 'Paseo de Pereda',
    city: 'Santander (Cantabria)',
    km: 140,
    going: 18,
    distanceKm: 22,
  ),
  DemoMeetup(
    id: 'q5',
    title: 'Puertos de Liébana',
    day: 20,
    month: 'dic',
    when: 'Sáb 9:00',
    place: 'Gasolinera de Unquera',
    city: 'Val de San Vicente (Cantabria)',
    km: 190,
    going: 12,
    distanceKm: 48,
  ),
];

/// Past meetups: (day, month, title, info).
const demoPastMeetups = [
  (29, 'nov', 'Ruta del Besaya', 'Fuiste · 26 motos · 165 km'),
  (16, 'nov', 'Desayuno en Comillas', 'Fuiste · 14 motos · 80 km'),
];

const demoClubMeetups = [
  DemoMeetup(
    id: 'c1',
    title: 'Comida de Navidad del club',
    day: 20,
    month: 'dic',
    when: 'Sáb 11:00',
    place: 'Plaza Baldomero Iglesias',
    city: 'Torrelavega (Cantabria)',
    km: 60,
    going: 34,
    distanceKm: 1,
    organizer: 'Moteros de Cantabria',
    organizerNote: 'solo miembros',
    clubOnly: true,
    hasRoute: false,
  ),
  DemoMeetup(
    id: 'c2',
    title: 'Pistas del Saja',
    day: 21,
    month: 'dic',
    when: 'Dom 9:30',
    place: 'Bar La Venta',
    city: 'Cabezón de la Sal (Cantabria)',
    km: 110,
    going: 9,
    distanceKm: 17,
    organizer: 'Moteros de Cantabria',
    organizerNote: 'solo miembros',
    clubOnly: true,
  ),
];

class DemoPerson {
  const DemoPerson(
    this.name,
    this.user,
    this.bike, {
    this.color,
    this.badge,
    this.following = false,
    this.isPrivate = false,
    this.me = false,
  });
  final String name;
  final String user;
  final String bike;
  final int? color;
  final String? badge;
  final bool following;
  final bool isPrivate;
  final bool me;
}

const demoGoing = [
  DemoPerson(
    'Marta Gómez',
    'marta_rider',
    'Triumph Street Triple',
    color: 0xFFFF7A2F,
    badge: 'ORGANIZA',
    following: true,
  ),
  DemoPerson('Tú', 'alvaro', 'Yamaha MT-07', me: true),
  DemoPerson('Javier Ruiz', 'javiruiz', 'BMW R 1250 GS', color: 0xFF7FB2FF),
  DemoPerson(
    'Lucía Fernández',
    'lu_curvas',
    'Kawasaki Z650',
    color: 0xFF8EE3B5,
    following: true,
  ),
  DemoPerson(
    'Pablo Sainz',
    'psainz',
    'Honda CB650R',
    color: 0xFFE3C98E,
    isPrivate: true,
  ),
  DemoPerson(
    'Nacho Revilla',
    'nachorev',
    'Triumph Tiger 900',
    color: 0xFFFFB27F,
  ),
  DemoPerson('Iñigo Cobo', 'inicobo', 'Ducati Monster', color: 0xFFC9A3FF),
  DemoPerson('Sara Díaz', 'saradiaz', 'KTM 390 Duke', color: 0xFF8ED8E3),
];

const demoMaybe = [
  DemoPerson(
    'Rubén Toca',
    'rubentoca',
    'Suzuki V-Strom 650',
    color: 0xFF7FB2FF,
  ),
  DemoPerson(
    'Elena Prieto',
    'eprieto',
    'Royal Enfield Himalayan',
    color: 0xFF8EE3B5,
    isPrivate: true,
  ),
  DemoPerson(
    'Dani Revuelta',
    'drevuelta',
    'Yamaha Tracer 9',
    color: 0xFFE3C98E,
    following: true,
  ),
];
