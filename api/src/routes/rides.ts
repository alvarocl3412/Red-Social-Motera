import { createRoute, z } from '@hono/zod-openapi'
import { loadVisibleUser } from '../lib/access'
import { checkAchievements } from '../lib/achievements'
import { badRequest, conflict, forbidden, notFound } from '../lib/errors'
import { assertOwnMedia } from '../lib/media'
import { uuidv7 } from '../lib/ids'
import { decodeCursor, page } from '../lib/pagination'
import { url } from '../lib/present'
import { newRouter } from '../lib/router'
import type { Row } from '../lib/types'
import { auth, body, errors, Id, IdParam, json, Lat, Lng, MediaKey, noContent, PageQuery, Paginated, Timestamp } from '../schemas/common'
import { insertRoute, Route, RouteTagSlug } from './moto-routes'
import { presentRoute } from './moto-routes'
import { AUTHOR_COLS } from '../lib/present'

const app = newRouter()

async function assertMyMoto(db: D1Database, userId: string, motoId: string) {
  if (!(await db.prepare('SELECT 1 FROM motorcycles WHERE id = ? AND user_id = ?').bind(motoId, userId).first()))
    throw badRequest('INVALID_MOTORCYCLE', 'Esa moto no está en tu garaje.')
}

const Ride = z
  .object({
    id: Id,
    motorcycle_id: Id.nullable(),
    motorcycle: z
      .object({ id: Id, brand: z.string(), model: z.string() })
      .nullable()
      .openapi({ description: 'Moto del garaje con la que se hizo el recorrido' }),
    route_id: Id.nullable().openapi({ description: 'Ruta publicada a partir de este recorrido' }),
    distance_km: z.number(),
    duration_min: z.number(),
    avg_speed_kmh: z.number().nullable(),
    max_speed_kmh: z.number().nullable(),
    started_at: Timestamp,
    ended_at: Timestamp,
    track_url: z.string().nullable(),
    trip_id: Id.nullable().openapi({ description: 'Viaje de varios días al que pertenece esta etapa' }),
    day_number: z.number().nullable().openapi({ description: 'Día del viaje (1, 2, 3…)' }),
    stops: z.array(z.lazy(() => RideStop)),
    created_at: Timestamp,
  })
  .openapi('Ride')

const STOP_KINDS = ['food', 'fuel', 'photo', 'rest'] as const
const RideStop = z
  .object({
    kind: z.enum(STOP_KINDS).openapi({ description: 'food = café o comida, fuel = gasolina, photo = foto o mirador, rest = descanso' }),
    lat: Lat,
    lng: Lng,
    started_at: Timestamp,
    ended_at: Timestamp.nullable(),
  })
  .openapi('RideStop')

const RideBody = z
  .object({
    motorcycle_id: Id.nullish().openapi({
      description: 'Moto del garaje. Si no se manda, se usa la moto Principal; null = sin moto.',
    }),
    distance_m: z.number().int().min(0).max(3_000_000),
    duration_s: z.number().int().min(0).max(7 * 86400),
    avg_speed_kmh: z.number().min(0).max(400).nullish(),
    max_speed_kmh: z.number().min(0).max(400).nullish(),
    started_at: Timestamp,
    ended_at: Timestamp,
    track_key: MediaKey.openapi({ description: 'Trazado GPS subido con /v1/uploads (purpose track)' }),
    trip_id: Id.nullish().openapi({ description: 'Viaje abierto al que se añade como etapa del día siguiente (POST /v1/trips para crearlo)' }),
    stops: z
      .array(RideStop.extend({ ended_at: Timestamp.nullish() }))
      .max(50)
      .default([])
      .openapi({ description: 'Paradas marcadas con «Descansar». «Fin del día» no es parada: cierra la etapa.' }),
  })
  .refine((b) => b.ended_at >= b.started_at, { message: 'ended_at debe ser posterior a started_at', path: ['ended_at'] })
  .refine((b) => b.stops.every((s) => s.started_at >= b.started_at - 60 && s.started_at <= b.ended_at + 60 && (s.ended_at == null || s.ended_at >= s.started_at)), {
    message: 'Las paradas tienen que estar dentro del recorrido',
    path: ['stops'],
  })
  .openapi('RideBody')

const presentRide = async (c: any, r: Row) => ({
  id: r.id,
  motorcycle_id: r.motorcycle_id,
  motorcycle: r.motorcycle_id
    ? await c.env.DB.prepare('SELECT id, brand, model FROM motorcycles WHERE id = ?').bind(r.motorcycle_id).first()
    : null,
  route_id: r.route_id,
  distance_km: Math.round(r.distance_m / 100) / 10,
  duration_min: Math.round(r.duration_s / 60),
  avg_speed_kmh: r.avg_speed_kmh,
  max_speed_kmh: r.max_speed_kmh,
  started_at: r.started_at,
  ended_at: r.ended_at,
  track_url: await url(c, r.track_key),
  trip_id: r.trip_id ?? null,
  day_number: r.day_number ?? null,
  stops: (
    await c.env.DB.prepare('SELECT kind, lat, lng, started_at, ended_at FROM ride_stops WHERE ride_id = ? ORDER BY started_at').bind(r.id).all()
  ).results,
  created_at: r.created_at,
})

async function myRide(db: D1Database, userId: string, id: string) {
  const r = await db.prepare('SELECT * FROM rides WHERE id = ? AND user_id = ?').bind(id, userId).first<Row>()
  if (!r) throw notFound()
  return r
}

// ---------- Grabador GPS ----------
app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/rides',
    tags: ['Grabador y kilómetros'],
    summary: 'Guardar un recorrido grabado con GPS',
    description: 'Suma los kilómetros al usuario y a la moto, y comprueba los logros. El recorrido es privado.',
    security: auth,
    request: { body: body(RideBody) },
    responses: { 201: json(z.object({ ride: Ride, new_achievements: z.array(z.string()) }), 'Recorrido guardado'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const db = c.env.DB
    let motoId: string | null
    if (b.motorcycle_id === undefined) {
      const main = await db.prepare('SELECT id FROM motorcycles WHERE user_id = ? AND is_main = 1').bind(me.id).first<{ id: string }>()
      motoId = main?.id ?? null
    } else {
      motoId = b.motorcycle_id
      if (motoId) await assertMyMoto(db, me.id, motoId)
    }
    await assertOwnMedia(c.env, me.id, b.track_key, ['track'])
    let day: number | null = null
    if (b.trip_id) {
      const t = await db
        .prepare('SELECT status, (SELECT coalesce(max(day_number), 0) FROM rides WHERE trip_id = trips.id) AS last_day FROM trips WHERE id = ? AND user_id = ?')
        .bind(b.trip_id, me.id)
        .first<{ status: string; last_day: number }>()
      if (!t) throw badRequest('INVALID_TRIP', 'Ese viaje no existe.')
      if (t.status !== 'open') throw conflict('TRIP_CLOSED', 'Ese viaje ya está terminado.')
      day = t.last_day + 1
    }
    const id = uuidv7()
    const stmts = [
      db
        .prepare(
          `INSERT INTO rides (id, user_id, motorcycle_id, distance_m, duration_s, avg_speed_kmh, max_speed_kmh, started_at, ended_at, track_key, trip_id, day_number)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        )
        .bind(id, me.id, motoId, b.distance_m, b.duration_s, b.avg_speed_kmh ?? null, b.max_speed_kmh ?? null, b.started_at, b.ended_at, b.track_key, b.trip_id ?? null, day),
      ...b.stops.map((st) =>
        db
          .prepare('INSERT INTO ride_stops (id, ride_id, kind, lat, lng, started_at, ended_at) VALUES (?, ?, ?, ?, ?, ?, ?)')
          .bind(uuidv7(), id, st.kind, st.lat, st.lng, st.started_at, st.ended_at ?? null),
      ),
      db.prepare('UPDATE users SET total_distance_m = total_distance_m + ? WHERE id = ?').bind(b.distance_m, me.id),
    ]
    if (motoId) stmts.push(db.prepare('UPDATE motorcycles SET total_distance_m = total_distance_m + ? WHERE id = ?').bind(b.distance_m, motoId))
    await db.batch(stmts)
    const fresh = await checkAchievements(c, me.id)
    return c.json({ ride: await presentRide(c, await myRide(db, me.id, id)), new_achievements: fresh }, 201)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/me/rides',
    tags: ['Grabador y kilómetros'],
    summary: 'Mis recorridos grabados',
    security: auth,
    request: { query: PageQuery },
    responses: { 200: json(Paginated(Ride, 'RidePage'), 'Recorridos, del más reciente al más antiguo'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const q = c.req.valid('query')
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `SELECT * FROM rides WHERE user_id = ?1 AND (?2 IS NULL OR started_at < ?2 OR (started_at = ?2 AND id < ?3))
       ORDER BY started_at DESC, id DESC LIMIT ?4`,
    )
      .bind(me.id, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.started_at, id: row.id }))
    return c.json({ items: await Promise.all(p.items.map((x) => presentRide(c, x))), next_cursor: p.next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/rides/{id}',
    tags: ['Grabador y kilómetros'],
    summary: 'Ver uno de mis recorridos (con el enlace al trazado)',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(Ride, 'Recorrido'), ...errors },
  }),
  async (c) => c.json(await presentRide(c, await myRide(c.env.DB, c.get('user').id, c.req.valid('param').id)), 200),
)

app.openapi(
  createRoute({
    method: 'patch',
    path: '/v1/rides/{id}',
    tags: ['Grabador y kilómetros'],
    summary: 'Cambiar la moto de uno de mis recorridos',
    description: 'Pasa los kilómetros del recorrido de la moto anterior a la nueva. null = sin moto.',
    security: auth,
    request: { params: IdParam, body: body(z.object({ motorcycle_id: Id.nullable() }).openapi('RidePatch')) },
    responses: { 200: json(Ride, 'Recorrido actualizado'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const db = c.env.DB
    const r = await myRide(db, me.id, c.req.valid('param').id)
    const { motorcycle_id: next } = c.req.valid('json')
    if (next) await assertMyMoto(db, me.id, next)
    if ((r.motorcycle_id ?? null) !== next) {
      const stmts = [db.prepare('UPDATE rides SET motorcycle_id = ? WHERE id = ?').bind(next, r.id)]
      if (r.motorcycle_id)
        stmts.push(db.prepare('UPDATE motorcycles SET total_distance_m = max(total_distance_m - ?, 0) WHERE id = ?').bind(r.distance_m, r.motorcycle_id))
      if (next) stmts.push(db.prepare('UPDATE motorcycles SET total_distance_m = total_distance_m + ? WHERE id = ?').bind(r.distance_m, next))
      await db.batch(stmts)
    }
    return c.json(await presentRide(c, await myRide(db, me.id, r.id)), 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/rides/{id}',
    tags: ['Grabador y kilómetros'],
    summary: 'Borrar un recorrido (resta sus kilómetros)',
    description: 'Los logros ya conseguidos no se pierden.',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const db = c.env.DB
    const r = await myRide(db, me.id, c.req.valid('param').id)
    const stmts = [
      db.prepare('DELETE FROM rides WHERE id = ?').bind(r.id),
      db.prepare('UPDATE users SET total_distance_m = max(total_distance_m - ?, 0) WHERE id = ?').bind(r.distance_m, me.id),
    ]
    if (r.motorcycle_id) stmts.push(db.prepare('UPDATE motorcycles SET total_distance_m = max(total_distance_m - ?, 0) WHERE id = ?').bind(r.distance_m, r.motorcycle_id))
    await db.batch(stmts)
    // Si una ruta publicada usa este trazado, la ruta lo conserva
    if (!(await db.prepare('SELECT 1 FROM routes WHERE track_key = ? LIMIT 1').bind(r.track_key).first()))
      await c.env.MEDIA.delete(r.track_key)
    return c.body(null, 204)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/rides/{id}/publish',
    tags: ['Grabador y kilómetros'],
    summary: 'Publicar un recorrido grabado como ruta',
    description:
      'Si el recorrido es una etapa de un viaje y se manda track_key (el trazado de todo el viaje, subido con /v1/uploads purpose track), se publica el viaje entero: la ruta suma los km y el tiempo de todas las etapas y todas quedan marcadas como publicadas.',
    security: auth,
    request: {
      params: IdParam,
      body: body(
        z
          .object({
            title: z.string().trim().min(1).max(100),
            description: z.string().max(2000).nullish(),
            visibility: z.enum(['private', 'followers', 'public']).default('public'),
            origin: z.object({ name: z.string().max(100).nullish(), lat: Lat, lng: Lng }),
            destination: z.object({ name: z.string().max(100).nullish(), lat: Lat, lng: Lng }),
            tags: z.array(RouteTagSlug).max(3).default([]).openapi({ description: 'Curvas, Puertos, Off-road' }),
            rating: z.number().int().min(1).max(5).nullish().openapi({ description: 'Mi valoración de 1 a 5 motos al terminar de grabar (cuenta en la media)' }),
            track_key: MediaKey.nullish().openapi({ description: 'Solo para viajes: trazado de todas las etapas. Sin él se publica solo esta etapa.' }),
          })
          .openapi('PublishRideBody'),
      ),
    },
    responses: { 201: json(Route, 'Ruta creada'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const db = c.env.DB
    const r = await myRide(db, me.id, c.req.valid('param').id)
    if (r.route_id) throw conflict('ALREADY_PUBLISHED', 'Este recorrido ya está publicado.')
    const b = c.req.valid('json')
    // Viaje entero: todas sus etapas, con el trazado completo que manda la app
    const wholeTrip = !!(r.trip_id && b.track_key)
    let distance = r.distance_m as number
    let duration = r.duration_s as number
    if (wholeTrip) {
      const st = await db
        .prepare('SELECT coalesce(sum(distance_m), 0) AS d, coalesce(sum(duration_s), 0) AS s, count(route_id) AS published FROM rides WHERE trip_id = ?')
        .bind(r.trip_id)
        .first<Row>()
      if (st!.published > 0) throw conflict('ALREADY_PUBLISHED', 'Este viaje ya está publicado.')
      distance = st!.d
      duration = st!.s
    }
    const routeId = await insertRoute(c, me.id, {
      title: b.title, description: b.description, visibility: b.visibility, origin: b.origin, destination: b.destination, tags: b.tags,
      source: 'recorded',
      motorcycle_id: r.motorcycle_id,
      waypoints: [],
      distance_m: distance,
      duration_s: duration,
      track_key: wholeTrip ? b.track_key! : r.track_key,
    })
    if (wholeTrip) await db.prepare('UPDATE rides SET route_id = ? WHERE trip_id = ?').bind(routeId, r.trip_id).run()
    else await db.prepare('UPDATE rides SET route_id = ? WHERE id = ?').bind(routeId, r.id).run()
    if (b.rating) await db.prepare('INSERT INTO route_ratings (route_id, user_id, rating) VALUES (?, ?, ?)').bind(routeId, me.id, b.rating).run()
    const route = await db.prepare(`SELECT r.*, ${AUTHOR_COLS('a')} FROM routes r JOIN users a ON a.id = r.user_id WHERE r.id = ?`).bind(routeId).first<Row>()
    return c.json((await presentRoute(c, route!)) as any, 201)
  },
)

// ---------- Viajes de varios días ----------
const Trip = z
  .object({
    id: Id,
    title: z.string(),
    status: z.enum(['open', 'closed']),
    days: z.number().openapi({ description: 'Etapas grabadas' }),
    distance_km: z.number(),
    duration_min: z.number(),
    stages: z.array(z.object({ ride_id: Id, day_number: z.number(), distance_km: z.number(), duration_min: z.number(), started_at: Timestamp, stops: z.number() })),
    created_at: Timestamp,
    closed_at: Timestamp.nullable(),
  })
  .openapi('Trip')

async function presentTrip(c: any, t: Row) {
  const r = await c.env.DB.prepare(
    `SELECT r.id, r.day_number, r.distance_m, r.duration_s, r.started_at, (SELECT count(*) FROM ride_stops s WHERE s.ride_id = r.id) AS stops
     FROM rides r WHERE r.trip_id = ? ORDER BY r.day_number`,
  )
    .bind(t.id)
    .all()
  const st = r.results as Row[]
  const dist = st.reduce((a, x) => a + x.distance_m, 0)
  const dur = st.reduce((a, x) => a + x.duration_s, 0)
  return {
    id: t.id,
    title: t.title,
    status: t.status,
    days: st.length,
    distance_km: Math.round(dist / 100) / 10,
    duration_min: Math.round(dur / 60),
    stages: st.map((x) => ({ ride_id: x.id, day_number: x.day_number, distance_km: Math.round(x.distance_m / 100) / 10, duration_min: Math.round(x.duration_s / 60), started_at: x.started_at, stops: x.stops })),
    created_at: t.created_at,
    closed_at: t.closed_at ?? null,
  }
}

async function myTrip(db: D1Database, userId: string, id: string) {
  const t = await db.prepare('SELECT * FROM trips WHERE id = ? AND user_id = ?').bind(id, userId).first<Row>()
  if (!t) throw notFound()
  return t
}

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/trips',
    tags: ['Grabador y kilómetros'],
    summary: 'Empezar un viaje de varios días',
    description: 'Después, cada etapa se guarda con POST /v1/rides indicando trip_id. Solo puede haber un viaje abierto a la vez.',
    security: auth,
    request: { body: body(z.object({ title: z.string().trim().min(1).max(100) }).openapi('TripBody')) },
    responses: { 201: json(Trip, 'Viaje creado'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const db = c.env.DB
    if (await db.prepare("SELECT 1 FROM trips WHERE user_id = ? AND status = 'open'").bind(me.id).first())
      throw conflict('TRIP_ALREADY_OPEN', 'Ya tienes un viaje sin terminar.')
    const id = uuidv7()
    await db.prepare('INSERT INTO trips (id, user_id, title) VALUES (?, ?, ?)').bind(id, me.id, c.req.valid('json').title).run()
    return c.json(await presentTrip(c, await myTrip(db, me.id, id)), 201)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/me/trips',
    tags: ['Grabador y kilómetros'],
    summary: 'Mis viajes (el abierto primero)',
    security: auth,
    request: { query: PageQuery },
    responses: { 200: json(Paginated(Trip, 'TripPage'), 'Viajes'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const q = c.req.valid('query')
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `SELECT * FROM trips WHERE user_id = ?1 AND (?2 IS NULL OR created_at < ?2 OR (created_at = ?2 AND id < ?3))
       ORDER BY created_at DESC, id DESC LIMIT ?4`,
    )
      .bind(me.id, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.created_at, id: row.id }))
    return c.json({ items: await Promise.all(p.items.map((t) => presentTrip(c, t))), next_cursor: p.next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/trips/{id}',
    tags: ['Grabador y kilómetros'],
    summary: 'Ver uno de mis viajes con sus etapas',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(Trip, 'Viaje'), ...errors },
  }),
  async (c) => c.json(await presentTrip(c, await myTrip(c.env.DB, c.get('user').id, c.req.valid('param').id)), 200),
)

app.openapi(
  createRoute({
    method: 'patch',
    path: '/v1/trips/{id}',
    tags: ['Grabador y kilómetros'],
    summary: 'Renombrar o terminar un viaje',
    description: 'status closed termina el viaje y comprueba el logro «Viaje de varios días» (2 etapas o más).',
    security: auth,
    request: {
      params: IdParam,
      body: body(
        z
          .object({ title: z.string().trim().min(1).max(100).optional(), status: z.literal('closed').optional() })
          .refine((b) => b.title || b.status, { message: 'Indica title o status', path: ['title'] })
          .openapi('TripPatch'),
      ),
    },
    responses: { 200: json(z.object({ trip: Trip, new_achievements: z.array(z.string()) }), 'Viaje actualizado'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const db = c.env.DB
    const t = await myTrip(db, me.id, c.req.valid('param').id)
    const b = c.req.valid('json')
    if (b.title) await db.prepare('UPDATE trips SET title = ? WHERE id = ?').bind(b.title, t.id).run()
    let fresh: string[] = []
    if (b.status === 'closed' && t.status === 'open') {
      await db.prepare("UPDATE trips SET status = 'closed', closed_at = unixepoch() WHERE id = ?").bind(t.id).run()
      fresh = await checkAchievements(c, me.id)
    }
    return c.json({ trip: await presentTrip(c, await myTrip(db, me.id, t.id)), new_achievements: fresh }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/trips/{id}',
    tags: ['Grabador y kilómetros'],
    summary: 'Borrar un viaje (sus etapas se conservan como recorridos sueltos)',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const db = c.env.DB
    const t = await myTrip(db, me.id, c.req.valid('param').id)
    await db.batch([
      db.prepare('UPDATE rides SET trip_id = NULL, day_number = NULL WHERE trip_id = ?').bind(t.id),
      db.prepare('DELETE FROM trips WHERE id = ?').bind(t.id),
    ])
    return c.body(null, 204)
  },
)

// ---------- Estadísticas ----------
app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/users/{id}/stats',
    tags: ['Grabador y kilómetros'],
    summary: 'Kilómetros totales, por moto y por año',
    security: auth,
    request: { params: IdParam },
    responses: {
      200: json(
        z
          .object({
            total_km: z.number(),
            rides_count: z.number(),
            meetups_attended: z.number(),
            by_motorcycle: z.array(z.object({ motorcycle_id: Id, brand: z.string(), model: z.string(), km: z.number() })),
            by_year: z.array(z.object({ year: z.number(), km: z.number(), rides: z.number() })),
          })
          .openapi('Stats'),
        'Estadísticas',
      ),
      ...errors,
    },
  }),
  async (c) => {
    const me = c.get('user')
    const { owner, rel } = await loadVisibleUser(c.env.DB, me.id, c.req.valid('param').id)
    if (!rel.canSeeContent) throw forbidden('PRIVATE_ACCOUNT', 'Esta cuenta es privada.')
    const db = c.env.DB
    const [motos, years, count] = await db.batch<Row>([
      db.prepare('SELECT id, brand, model, total_distance_m FROM motorcycles WHERE user_id = ? ORDER BY total_distance_m DESC').bind(owner.id),
      db
        .prepare(
          `SELECT CAST(strftime('%Y', started_at, 'unixepoch') AS INTEGER) AS year, sum(distance_m) AS m, count(*) AS n
           FROM rides WHERE user_id = ? GROUP BY year ORDER BY year DESC`,
        )
        .bind(owner.id),
      db.prepare('SELECT count(*) AS n FROM rides WHERE user_id = ?').bind(owner.id),
    ])
    const km = (m: number) => Math.round(m / 100) / 10
    return c.json(
      {
        total_km: km(owner.total_distance_m),
        rides_count: count.results[0]?.n ?? 0,
        meetups_attended: owner.meetups_attended_count ?? 0,
        by_motorcycle: motos.results.map((m) => ({ motorcycle_id: m.id, brand: m.brand, model: m.model, km: km(m.total_distance_m) })),
        by_year: years.results.map((y) => ({ year: y.year, km: km(y.m), rides: y.n })),
      },
      200,
    )
  },
)

// ---------- Logros ----------
const Achievement = z
  .object({ id: z.number(), code: z.string(), name: z.string(), description: z.string(), icon_url: z.string().nullable() })
  .openapi('Achievement')

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/achievements',
    tags: ['Logros'],
    summary: 'Todos los logros que se pueden conseguir',
    security: auth,
    responses: { 200: json(z.object({ items: z.array(Achievement) }), 'Logros'), ...errors },
  }),
  async (c) => {
    const r = await c.env.DB.prepare('SELECT * FROM achievements ORDER BY sort_order').all<Row>()
    const items = await Promise.all(
      r.results.map(async (a) => ({ id: a.id, code: a.code, name: a.name, description: a.description, icon_url: await url(c, a.icon_key) })),
    )
    return c.json({ items }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/users/{id}/achievements',
    tags: ['Logros'],
    summary: 'Logros conseguidos por un usuario',
    security: auth,
    request: { params: IdParam },
    responses: {
      200: json(z.object({ items: z.array(Achievement.extend({ unlocked_at: Timestamp })) }), 'Logros conseguidos'),
      ...errors,
    },
  }),
  async (c) => {
    const me = c.get('user')
    const { owner, rel } = await loadVisibleUser(c.env.DB, me.id, c.req.valid('param').id)
    if (!rel.canSeeContent) throw forbidden('PRIVATE_ACCOUNT', 'Esta cuenta es privada.')
    if (rel.isMe) await checkAchievements(c, me.id)
    const r = await c.env.DB.prepare(
      `SELECT a.*, ua.unlocked_at FROM user_achievements ua JOIN achievements a ON a.id = ua.achievement_id
       WHERE ua.user_id = ? ORDER BY ua.unlocked_at DESC`,
    )
      .bind(owner.id)
      .all<Row>()
    const items = await Promise.all(
      r.results.map(async (a) => ({
        id: a.id,
        code: a.code,
        name: a.name,
        description: a.description,
        icon_url: await url(c, a.icon_key),
        unlocked_at: a.unlocked_at,
      })),
    )
    return c.json({ items }, 200)
  },
)

export default app
