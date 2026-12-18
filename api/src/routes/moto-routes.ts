import { createRoute, z } from '@hono/zod-openapi'
import { canSeeRoute, likePattern, loadVisibleUser } from '../lib/access'
import { checkAchievements } from '../lib/achievements'
import { ApiError, badRequest, notFound } from '../lib/errors'
import { uuidv7 } from '../lib/ids'
import { assertOwnMedia } from '../lib/media'
import { decodeCursor, encodeCursor, page } from '../lib/pagination'
import { AUTHOR_COLS, pickAuthor, url, userSummary } from '../lib/present'
import { newRouter } from '../lib/router'
import type { Bindings } from '../env'
import type { Row } from '../lib/types'
import { auth, body, errors, Id, IdParam, json, Lat, Lng, MediaKey, noContent, PageQuery, Paginated, Timestamp, UserSummary } from '../schemas/common'

const app = newRouter()

const Point = z.object({ name: z.string().max(100).nullish(), lat: Lat, lng: Lng }).openapi('Point')

const RouteRating = z
  .object({
    average: z.number().nullable().openapi({ description: 'Media de 1 a 5 con un decimal (null si nadie ha votado)', example: 4.4 }),
    count: z.number().int().openapi({ description: 'Número de votos', example: 86 }),
    mine: z.number().int().min(1).max(5).nullable().openapi({ description: 'Mi voto (null si no he votado)' }),
  })
  .openapi('RouteRating')

const RatingBody = z.object({ rating: z.number().int().min(1).max(5).openapi({ description: 'Número de motos, de 1 a 5', example: 4 }) }).openapi('RatingBody')

function ratingOf(r: Row, mine: number | null) {
  const count = Number(r.rating_count ?? 0)
  return { average: count ? Math.round((Number(r.rating_sum) / count) * 10) / 10 : null, count, mine }
}

async function myRating(c: any, routeId: string): Promise<number | null> {
  const me = c.get('user')
  if (!me) return null
  const x = await c.env.DB.prepare('SELECT rating FROM route_ratings WHERE route_id = ? AND user_id = ?').bind(routeId, me.id).first()
  return (x?.rating as number) ?? null
}

export const RouteTagSlug = z.enum(['curves', 'mountain_pass', 'offroad']).openapi('RouteTag', { description: 'curves = Curvas, mountain_pass = Puertos, offroad = Off-road' })
const RouteTags = z.array(RouteTagSlug).max(3)

async function routeTagsOf(db: D1Database, routeId: string): Promise<string[]> {
  const r = await db.prepare('SELECT tag FROM route_tags WHERE route_id = ? ORDER BY tag').bind(routeId).all<{ tag: string }>()
  return r.results.map((x) => x.tag)
}

/** Sustituye las etiquetas de una ruta (sin repetidas) */
export function setRouteTagsStmts(db: D1Database, routeId: string, tags: string[]) {
  return [
    db.prepare('DELETE FROM route_tags WHERE route_id = ?').bind(routeId),
    ...[...new Set(tags)].map((t) => db.prepare('INSERT INTO route_tags (route_id, tag) VALUES (?, ?)').bind(routeId, t)),
  ]
}

export const Route = z
  .object({
    id: Id,
    author: UserSummary,
    motorcycle_id: Id.nullable(),
    title: z.string().openapi({ example: 'Sierra de Gredos por la N-502' }),
    description: z.string().nullable(),
    visibility: z.enum(['private', 'followers', 'public']),
    source: z.enum(['manual', 'recorded', 'generated']),
    origin: Point,
    destination: Point,
    waypoints: z.array(Point),
    distance_km: z.number().nullable(),
    duration_min: z.number().nullable(),
    track_url: z.string().nullable(),
    tags: RouteTags.openapi({ description: 'Etiquetas de la ruta (Curvas, Puertos, Off-road)' }),
    rating: RouteRating,
    created_at: Timestamp,
  })
  .openapi('Route')

const RouteBody = z
  .object({
    title: z.string().trim().min(1).max(100),
    description: z.string().max(2000).nullish(),
    visibility: z.enum(['private', 'followers', 'public']).default('public'),
    source: z.enum(['manual', 'generated']).default('manual'),
    motorcycle_id: Id.nullish(),
    origin: Point,
    destination: Point,
    waypoints: z.array(Point).max(25).default([]),
    distance_m: z.number().int().min(0).nullish(),
    duration_s: z.number().int().min(0).nullish(),
    track_key: MediaKey.nullish().openapi({ description: 'Trazado completo subido con /v1/uploads (purpose track)' }),
    tags: RouteTags.default([]),
  })
  .openapi('RouteBody')

const RoutePatch = z
  .object({
    title: z.string().trim().min(1).max(100).optional(),
    description: z.string().max(2000).nullable().optional(),
    visibility: z.enum(['private', 'followers', 'public']).optional(),
    motorcycle_id: Id.nullable().optional(),
    tags: RouteTags.optional().openapi({ description: 'Sustituye todas las etiquetas; [] las quita' }),
  })
  .openapi('RoutePatch')

export async function presentRoute(c: any, r: Row) {
  return {
    id: r.id,
    author: (await userSummary(c, pickAuthor(r)))!,
    motorcycle_id: r.motorcycle_id,
    title: r.title,
    description: r.description,
    visibility: r.visibility,
    source: r.source,
    origin: { name: r.origin_name, lat: r.origin_lat, lng: r.origin_lng },
    destination: { name: r.destination_name, lat: r.destination_lat, lng: r.destination_lng },
    waypoints: JSON.parse(r.waypoints_json || '[]'),
    distance_km: r.distance_m == null ? null : Math.round(r.distance_m / 100) / 10,
    duration_min: r.duration_s == null ? null : Math.round(r.duration_s / 60),
    track_url: await url(c, r.track_key),
    tags: (await routeTagsOf(c.env.DB, r.id)) as any,
    rating: ratingOf(r, await myRating(c, r.id)),
    created_at: r.created_at,
  }
}

const ROUTE_SELECT = `SELECT r.*, ${AUTHOR_COLS('a')} FROM routes r JOIN users a ON a.id = r.user_id`

async function loadRoute(c: any, id: string, viewerId: string) {
  const r = await c.env.DB.prepare(`${ROUTE_SELECT} WHERE r.id = ?`).bind(id).first()
  if (!r || !(await canSeeRoute(c.env.DB, viewerId, r))) throw notFound()
  return r as Row
}

/** Inserta una ruta; también lo usa "publicar ruta grabada" */
export async function insertRoute(c: any, userId: string, b: Omit<z.infer<typeof RouteBody>, 'source' | 'tags'> & { source: string; tags?: string[] }) {
  const db = c.env.DB as D1Database
  if (b.motorcycle_id && !(await db.prepare('SELECT 1 FROM motorcycles WHERE id = ? AND user_id = ?').bind(b.motorcycle_id, userId).first()))
    throw badRequest('INVALID_MOTORCYCLE', 'Esa moto no está en tu garaje.')
  if (b.track_key) await assertOwnMedia(c.env, userId, b.track_key, ['track'])
  const id = uuidv7()
  await db
    .prepare(
      `INSERT INTO routes (id, user_id, motorcycle_id, title, description, visibility, source,
         origin_name, origin_lat, origin_lng, destination_name, destination_lat, destination_lng,
         waypoints_json, distance_m, duration_s, track_key)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    )
    .bind(
      id, userId, b.motorcycle_id ?? null, b.title, b.description ?? null, b.visibility, b.source,
      b.origin.name ?? null, b.origin.lat, b.origin.lng, b.destination.name ?? null, b.destination.lat, b.destination.lng,
      JSON.stringify(b.waypoints.map((w) => ({ name: w.name ?? null, lat: w.lat, lng: w.lng }))),
      b.distance_m ?? null, b.duration_s ?? null, b.track_key ?? null,
    )
    .run()
  if (b.tags?.length) await db.batch(setRouteTagsStmts(db, id, b.tags))
  await checkAchievements(c, userId)
  return id
}

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/routes',
    tags: ['Rutas'],
    summary: 'Guardar una ruta (a mano o generada)',
    security: auth,
    request: { body: body(RouteBody) },
    responses: { 201: json(Route, 'Ruta guardada'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const id = await insertRoute(c, me.id, c.req.valid('json'))
    return c.json((await presentRoute(c, await loadRoute(c, id, me.id))) as any, 201)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/routes/{id}',
    tags: ['Rutas'],
    summary: 'Ver una ruta',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(Route, 'Ruta'), ...errors },
  }),
  async (c) => c.json((await presentRoute(c, await loadRoute(c, c.req.valid('param').id, c.get('user').id))) as any, 200),
)

const RouteSearchBody = z
  .object({
    text: z.string().trim().min(1).max(100).optional().openapi({ description: 'Busca en el nombre, la descripción y los lugares de salida, llegada y paradas', example: 'Liébana' }),
    lat: Lat.optional().openapi({ description: 'Ubicación actual del móvil (GPS)' }),
    lng: Lng.optional(),
    radius_km: z.number().min(1).max(500).default(100).openapi({ description: 'Con lat/lng: solo rutas que salen a menos de esta distancia' }),
    min_km: z.number().min(0).max(3000).optional(),
    max_km: z.number().min(0).max(3000).optional(),
    source: z.enum(['manual', 'recorded', 'generated']).optional(),
    tags: RouteTags.optional().openapi({ description: 'Solo rutas que tengan TODAS estas etiquetas (chips Curvas, Puertos, Off-road)', example: ['curves', 'mountain_pass'] }),
    sort: z.enum(['recent', 'rating', 'distance']).default('recent').openapi({ description: 'distance exige lat y lng' }),
    limit: z.number().int().min(1).max(50).default(20),
    cursor: z.string().max(500).optional(),
  })
  .refine((b) => (b.lat === undefined) === (b.lng === undefined), { message: 'lat y lng van juntos', path: ['lat'] })
  .refine((b) => b.sort !== 'distance' || b.lat !== undefined, { message: 'Para ordenar por distancia manda lat y lng', path: ['sort'] })
  .openapi('RouteSearchBody')

const RouteHit = Route.extend({ distance_from_me_km: z.number().nullable().openapi({ description: 'Distancia desde el móvil a la salida' }) }).openapi('RouteHit')

function kmBetween(lat1: number, lng1: number, lat2: number, lng2: number) {
  const toRad = (d: number) => (d * Math.PI) / 180
  const s = Math.sin(toRad(lat2 - lat1) / 2) ** 2 + Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(toRad(lng2 - lng1) / 2) ** 2
  return 2 * 6371 * Math.asin(Math.sqrt(s))
}

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/routes/search',
    tags: ['Rutas'],
    summary: 'Descubrir rutas de otros moteros',
    description:
      'Todas las rutas públicas (las mías también), y además las «solo seguidores» de la gente que sigo. ' +
      'Nunca las privadas ni las de usuarios bloqueados.',
    security: auth,
    request: { body: body(RouteSearchBody) },
    responses: { 200: json(Paginated(RouteHit, 'RouteHitPage'), 'Rutas encontradas'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const where = [
      'r.is_hidden = 0',
      `(
         (r.user_id = ? AND r.visibility = 'public')
         OR (r.visibility = 'public' AND a.is_private = 0)
         OR (r.visibility IN ('public', 'followers') AND EXISTS (SELECT 1 FROM follows f WHERE f.follower_id = ? AND f.following_id = r.user_id AND f.status = 'accepted'))
       )`,
      'NOT EXISTS (SELECT 1 FROM blocks WHERE (blocker_id = ? AND blocked_id = r.user_id) OR (blocker_id = r.user_id AND blocked_id = ?))',
    ]
    const vals: unknown[] = [me.id, me.id, me.id, me.id]
    if (b.text) {
      where.push("(r.title LIKE ? ESCAPE '\\' OR r.description LIKE ? ESCAPE '\\' OR r.origin_name LIKE ? ESCAPE '\\' OR r.destination_name LIKE ? ESCAPE '\\' OR r.waypoints_json LIKE ? ESCAPE '\\')")
      const pat = likePattern(b.text)
      vals.push(pat, pat, pat, pat, pat)
    }
    if (b.min_km !== undefined) { where.push('r.distance_m >= ?'); vals.push(b.min_km * 1000) }
    if (b.max_km !== undefined) { where.push('r.distance_m <= ?'); vals.push(b.max_km * 1000) }
    if (b.source) { where.push('r.source = ?'); vals.push(b.source) }
    for (const t of new Set(b.tags ?? [])) { where.push('EXISTS (SELECT 1 FROM route_tags rt WHERE rt.route_id = r.id AND rt.tag = ?)'); vals.push(t) }
    const near = b.lat !== undefined ? { lat: b.lat, lng: b.lng! } : null
    if (near) {
      const dLat = b.radius_km / 111
      const dLng = b.radius_km / (111 * Math.max(Math.cos((near.lat * Math.PI) / 180), 0.01))
      where.push('r.origin_lat BETWEEN ? AND ? AND r.origin_lng BETWEEN ? AND ?')
      vals.push(near.lat - dLat, near.lat + dLat, near.lng - dLng, near.lng + dLng)
    }
    const order =
      b.sort === 'rating'
        ? 'CASE WHEN r.rating_count = 0 THEN 0 ELSE CAST(r.rating_sum AS REAL) / r.rating_count END DESC, r.rating_count DESC, r.created_at DESC'
        : 'r.created_at DESC, r.id DESC'
    const off = decodeCursor<{ o: number }>(b.cursor)?.o ?? 0
    let rows: (Row & { _d: number | null })[]
    let next_cursor: string | null
    if (near) {
      // Con ubicación se filtra por distancia real; se leen como mucho 300 candidatas
      const r = await c.env.DB.prepare(`${ROUTE_SELECT} WHERE ${where.join(' AND ')} ORDER BY ${order} LIMIT 300`).bind(...vals).all<Row>()
      let all = r.results
        .map((x) => ({ ...x, _d: kmBetween(near.lat, near.lng, x.origin_lat, x.origin_lng) }))
        .filter((x) => x._d <= b.radius_km)
      if (b.sort === 'distance') all = all.sort((x, y) => x._d - y._d)
      rows = all.slice(off, off + b.limit)
      next_cursor = off + b.limit < all.length ? encodeCursor({ o: off + b.limit }) : null
    } else {
      const r = await c.env.DB.prepare(`${ROUTE_SELECT} WHERE ${where.join(' AND ')} ORDER BY ${order} LIMIT ? OFFSET ?`)
        .bind(...vals, b.limit + 1, off)
        .all<Row>()
      rows = r.results.slice(0, b.limit).map((x) => ({ ...x, _d: null }))
      next_cursor = r.results.length > b.limit ? encodeCursor({ o: off + b.limit }) : null
    }
    const items = await Promise.all(
      rows.map(async (x) => ({ ...(await presentRoute(c, x)), distance_from_me_km: x._d == null ? null : Math.round(x._d * 10) / 10 })),
    )
    return c.json({ items: items as any[], next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/users/{id}/routes',
    tags: ['Rutas'],
    summary: 'Rutas de un usuario (las que puedo ver)',
    security: auth,
    request: { params: IdParam, query: PageQuery },
    responses: { 200: json(Paginated(Route, 'RoutePage'), 'Rutas'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const q = c.req.valid('query')
    const { rel } = await loadVisibleUser(c.env.DB, me.id, id)
    // Qué visibilidades puede ver: yo todo; seguidor public+followers; resto public si la cuenta es pública
    const vis = rel.isMe ? ['private', 'followers', 'public'] : rel.isFollower ? ['followers', 'public'] : rel.canSeeContent ? ['public'] : []
    if (!vis.length) return c.json({ items: [], next_cursor: null }, 200)
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `${ROUTE_SELECT} WHERE r.user_id = ? AND r.visibility IN (${vis.map(() => '?').join(',')}) AND (r.is_hidden = 0 OR r.user_id = ?)
         AND (? IS NULL OR r.created_at < ? OR (r.created_at = ? AND r.id < ?))
       ORDER BY r.created_at DESC, r.id DESC LIMIT ?`,
    )
      .bind(id, ...vis, me.id, cur?.t ?? null, cur?.t ?? null, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.created_at, id: row.id }))
    return c.json({ items: (await Promise.all(p.items.map((x) => presentRoute(c, x)))) as any[], next_cursor: p.next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'patch',
    path: '/v1/routes/{id}',
    tags: ['Rutas'],
    summary: 'Editar mi ruta',
    security: auth,
    request: { params: IdParam, body: body(RoutePatch) },
    responses: { 200: json(Route, 'Ruta actualizada'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const b = c.req.valid('json')
    const r = await loadRoute(c, id, me.id)
    if (r.user_id !== me.id) throw notFound()
    if (b.motorcycle_id && !(await c.env.DB.prepare('SELECT 1 FROM motorcycles WHERE id = ? AND user_id = ?').bind(b.motorcycle_id, me.id).first()))
      throw badRequest('INVALID_MOTORCYCLE', 'Esa moto no está en tu garaje.')
    const cols = (['title', 'description', 'visibility', 'motorcycle_id'] as const).filter((k) => b[k] !== undefined)
    if (!cols.length && b.tags === undefined) throw badRequest('NOTHING_TO_UPDATE', 'No has enviado ningún cambio.')
    const db = c.env.DB
    const stmts = cols.length
      ? [db.prepare(`UPDATE routes SET ${cols.map((k) => `${k} = ?`).join(', ')} WHERE id = ?`).bind(...cols.map((k) => b[k] ?? null), id)]
      : []
    if (b.tags !== undefined) stmts.push(...setRouteTagsStmts(db, id, b.tags))
    await db.batch(stmts)
    // Pasar una ruta privada a pública o de seguidores cuenta como compartirla.
    if (b.visibility && b.visibility !== 'private') await checkAchievements(c, me.id)
    return c.json((await presentRoute(c, await loadRoute(c, id, me.id))) as any, 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/routes/{id}',
    tags: ['Rutas'],
    summary: 'Borrar mi ruta',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const r = await c.env.DB.prepare('SELECT user_id, track_key, source FROM routes WHERE id = ?').bind(id).first<Row>()
    if (!r || r.user_id !== me.id) throw notFound()
    await c.env.DB.prepare('DELETE FROM routes WHERE id = ?').bind(id).run()
    // Si el trazado es el de un recorrido guardado (rides), es suyo y no se
    // borra. El de un viaje entero publicado es solo de la ruta.
    if (r.track_key && !(await c.env.DB.prepare('SELECT 1 FROM rides WHERE track_key = ? LIMIT 1').bind(r.track_key).first()))
      await c.env.MEDIA.delete(r.track_key)
    return c.body(null, 204)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/routes/{id}/maps-links',
    tags: ['Rutas'],
    summary: 'Enlaces para abrir la ruta en Google Maps o Apple Maps',
    description: 'Google Maps admite hasta 9 paradas intermedias. Apple Maps solo origen y destino.',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(z.object({ google_maps: z.string(), apple_maps: z.string() }).openapi('MapsLinks'), 'Enlaces'), ...errors },
  }),
  async (c) => {
    const r = await loadRoute(c, c.req.valid('param').id, c.get('user').id)
    const ll = (lat: number, lng: number) => `${lat},${lng}`
    const wps = (JSON.parse(r.waypoints_json || '[]') as { lat: number; lng: number }[]).slice(0, 9)
    const g = new URL('https://www.google.com/maps/dir/')
    g.searchParams.set('api', '1')
    g.searchParams.set('origin', ll(r.origin_lat, r.origin_lng))
    g.searchParams.set('destination', ll(r.destination_lat, r.destination_lng))
    if (wps.length) g.searchParams.set('waypoints', wps.map((w) => ll(w.lat, w.lng)).join('|'))
    g.searchParams.set('travelmode', 'driving')
    const a = new URL('https://maps.apple.com/')
    a.searchParams.set('saddr', ll(r.origin_lat, r.origin_lng))
    a.searchParams.set('daddr', ll(r.destination_lat, r.destination_lng))
    a.searchParams.set('dirflg', 'd')
    return c.json({ google_maps: g.toString(), apple_maps: a.toString() }, 200)
  },
)

// ---------- Valoración de rutas (1 a 5 motos) ----------
app.openapi(
  createRoute({
    method: 'put',
    path: '/v1/routes/{id}/rating',
    tags: ['Rutas'],
    summary: 'Valorar una ruta (o cambiar mi voto)',
    description: 'Un voto por usuario y ruta. El autor también puede valorar su ruta y su voto cuenta en la media. La media se recalcula sola.',
    security: auth,
    request: { params: IdParam, body: body(RatingBody) },
    responses: { 200: json(RouteRating, 'Valoración actualizada'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const { rating } = c.req.valid('json')
    const r = await loadRoute(c, id, me.id)
    await c.env.DB.prepare(
      `INSERT INTO route_ratings (route_id, user_id, rating) VALUES (?, ?, ?)
       ON CONFLICT (route_id, user_id) DO UPDATE SET rating = excluded.rating, updated_at = unixepoch()`,
    )
      .bind(id, me.id, rating)
      .run()
    const t = await c.env.DB.prepare('SELECT rating_count, rating_sum FROM routes WHERE id = ?').bind(id).first<Row>()
    await checkAchievements(c, r.user_id as string)
    return c.json(ratingOf(t!, rating), 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/routes/{id}/rating',
    tags: ['Rutas'],
    summary: 'Quitar mi valoración de una ruta',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(RouteRating, 'Valoración quitada'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    await loadRoute(c, id, me.id)
    await c.env.DB.prepare('DELETE FROM route_ratings WHERE route_id = ? AND user_id = ?').bind(id, me.id).run()
    const t = await c.env.DB.prepare('SELECT rating_count, rating_sum FROM routes WHERE id = ?').bind(id).first<Row>()
    return c.json(ratingOf(t!, null), 200)
  },
)

// ---------- Generador de rutas (entrega 3) ----------
const GenerateBody = z
  .object({
    mode: z.enum(['a_to_b', 'round_trip']).openapi({ description: 'a_to_b: de origen a destino. round_trip: circular desde el origen' }),
    origin: Point,
    destination: Point.nullish(),
    waypoints: z.array(Point).max(10).default([]),
    round_trip_km: z.number().min(10).max(500).nullish().openapi({ description: 'Longitud aproximada de la ruta circular', example: 120 }),
    seed: z.number().int().min(0).max(90).default(0).openapi({ description: 'Cambia el número para otra ruta circular distinta' }),
    avoid_highways: z.boolean().default(true),
    avoid_tolls: z.boolean().default(true),
  })
  .refine((b) => (b.mode === 'a_to_b' ? Boolean(b.destination) : Boolean(b.round_trip_km)), {
    message: 'a_to_b necesita destination y round_trip necesita round_trip_km',
    path: ['mode'],
  })
  .openapi('GenerateRouteBody')

const GeneratedRoute = z
  .object({
    distance_m: z.number(),
    duration_s: z.number(),
    coordinates: z.array(z.tuple([z.number(), z.number()])).openapi({ description: '[lng, lat] de cada punto del trazado' }),
  })
  .openapi('GeneratedRoute')

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/routes/generate',
    tags: ['Rutas'],
    summary: 'Generar una ruta motera con openrouteservice',
    description:
      'Devuelve el trazado sin guardarlo. Para guardarlo: subir las coordenadas con /v1/uploads (purpose track) y llamar a POST /v1/routes con source generated. ' +
      'openrouteservice gratis permite unas 2.000 rutas al día en total.',
    security: auth,
    request: { body: body(GenerateBody) },
    responses: { 200: json(GeneratedRoute, 'Ruta propuesta'), ...errors, 503: json(z.any(), 'Servicio de rutas no disponible') },
  }),
  async (c) => {
    if (!c.env.ORS_API_KEY) throw new ApiError(503, 'ROUTING_UNAVAILABLE', 'El generador de rutas no está configurado.')
    const b = c.req.valid('json')
    const coords: [number, number][] = [[b.origin.lng, b.origin.lat], ...b.waypoints.map((w) => [w.lng, w.lat] as [number, number])]
    if (b.mode === 'a_to_b') coords.push([b.destination!.lng, b.destination!.lat])
    const avoid = [...(b.avoid_highways ? ['highways'] : []), ...(b.avoid_tolls ? ['tollways'] : [])]
    const options: Record<string, unknown> = {}
    if (avoid.length) options.avoid_features = avoid

    if (b.mode === 'a_to_b') {
      const f = await orsDirections(c.env, coords, options)
      return c.json(generated(f), 200)
    }

    // Circular: openrouteservice gratis solo hace vueltas de hasta 100 km y falla
    // si un punto cae en el mar. Montamos la vuelta nosotros: un círculo que pasa
    // por la salida (girado según seed), 8 puntos candidatos pegados a la
    // carretera con /snap (los del mar se descartan) y una ruta normal que los
    // une. Si la vuelta sale muy distinta de lo pedido se ajusta el tamaño.
    const target = b.round_trip_km! * 1000
    let radius = target / (2 * Math.PI) / 1.35
    let dir = ((b.seed * 137.5) % 360) * (Math.PI / 180)
    let best: any
    let lastError: unknown
    for (let attempt = 0; attempt < 3; attempt++) {
      const via = await snappedLoop(c.env.ORS_API_KEY, coords[0], radius, dir)
      if (via.length < 2) {
        // Casi todo el círculo en el mar: hacia el otro lado.
        dir += Math.PI
        continue
      }
      let f: any
      try {
        f = await orsDirections(c.env, [coords[0], ...via, coords[0]], options)
      } catch (e) {
        lastError = e
        dir += Math.PI / 2
        continue
      }
      const ratio = (f.properties.summary.distance as number) / target
      if (!best || Math.abs(ratio - 1) < Math.abs(best.properties.summary.distance / target - 1)) best = f
      if (Math.abs(ratio - 1) < 0.2) break
      radius /= ratio
    }
    if (!best) {
      if (lastError) throw lastError
      throw new ApiError(422, 'ROUTING_NO_ROAD', 'No encuentro carreteras para una vuelta desde aquí. Prueba otra distancia.')
    }
    return c.json(generated(best), 200)
  },
)

const generated = (f: any) => ({
  distance_m: Math.round(f.properties.summary.distance),
  duration_s: Math.round(f.properties.summary.duration),
  coordinates: f.geometry.coordinates,
})

/**
 * Puntos de paso de la vuelta: 8 candidatos en un círculo de [radius] metros que
 * pasa por la salida (centro en la dirección [dir]), pegados a la carretera más
 * cercana. Devuelve los que tienen carretera, en orden, sin el más cercano a la
 * salida en cada lado.
 */
async function snappedLoop(key: string, start: [number, number], radius: number, dir: number): Promise<[number, number][]> {
  const [lng, lat] = start
  const mLat = 111_320
  const mLng = 111_320 * Math.cos((lat * Math.PI) / 180)
  const cx = lng + (radius * Math.sin(dir)) / mLng
  const cy = lat + (radius * Math.cos(dir)) / mLat
  const candidates: [number, number][] = []
  for (let i = 1; i <= 7; i++) {
    const a = dir + Math.PI + (i * 2 * Math.PI) / 8
    candidates.push([cx + (radius * Math.sin(a)) / mLng, cy + (radius * Math.cos(a)) / mLat])
  }
  const res = await fetch('https://api.heigit.org/openrouteservice/v2/snap/driving-car', {
    method: 'POST',
    headers: { Authorization: key, 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify({ locations: candidates, radius: Math.min(5000, Math.max(1000, radius / 4)) }),
  })
  if (res.status === 429) throw new ApiError(429, 'ROUTING_QUOTA', 'Se ha agotado el cupo diario del generador de rutas.')
  if (!res.ok) {
    const text = (await res.text().catch(() => '')).slice(0, 300)
    console.log('openrouteservice snap', res.status, text)
    throw new ApiError(503, 'ROUTING_FAILED', 'No se ha podido generar la ruta.', { status: res.status, ors_message: text })
  }
  const data = (await res.json()) as { locations?: ({ location: [number, number] } | null)[] }
  return (data.locations ?? []).filter((l): l is { location: [number, number] } => Boolean(l?.location)).map((l) => l.location)
}

/**
 * Apunta cuántas rutas se han pedido hoy (día UTC) a openrouteservice y lo que
 * queda del cupo según sus cabeceras, para verlo en el panel. Nunca hace fallar
 * la generación.
 */
async function trackOrsQuota(env: Bindings, res: Response) {
  try {
    const day = new Date().toISOString().slice(0, 10)
    const prev = await env.DB.prepare("SELECT value FROM admin_settings WHERE key = 'ors_quota'").first<{ value: string }>()
    const q = prev ? (JSON.parse(prev.value) as Record<string, unknown>) : {}
    const num = (h: string) => {
      const v = res.headers.get(h)
      return v == null || v === '' || Number.isNaN(Number(v)) ? null : Number(v)
    }
    const next = {
      day,
      calls: (q.day === day ? Number(q.calls) || 0 : 0) + 1,
      limit: num('x-ratelimit-limit') ?? q.limit ?? null,
      remaining: num('x-ratelimit-remaining'),
      reset: num('x-ratelimit-reset'),
      at: Math.floor(Date.now() / 1000),
    }
    await env.DB.prepare("INSERT OR REPLACE INTO admin_settings (key, value, updated_at) VALUES ('ors_quota', ?, unixepoch())")
      .bind(JSON.stringify(next))
      .run()
  } catch (e) {
    console.log('ors quota', e)
  }
}

async function orsDirections(env: Bindings, coordinates: [number, number][], options: Record<string, unknown>): Promise<any> {
  const key = env.ORS_API_KEY!
  const res = await fetch('https://api.heigit.org/openrouteservice/v2/directions/driving-car/geojson', {
    method: 'POST',
    headers: { Authorization: key, 'Content-Type': 'application/json', Accept: 'application/geo+json' },
    body: JSON.stringify({
      coordinates,
      options,
      preference: 'recommended',
    }),
  })
  await trackOrsQuota(env, res)
  if (res.status === 429) throw new ApiError(429, 'ROUTING_QUOTA', 'Se ha agotado el cupo diario del generador de rutas.')
  if (!res.ok) {
    const text = (await res.text().catch(() => '')).slice(0, 500)
    let orsCode: unknown
    let orsMessage: unknown
    try {
      const e = JSON.parse(text)?.error
      orsCode = e?.code
      orsMessage = e?.message ?? e
    } catch {
      orsMessage = text
    }
    console.log('openrouteservice', res.status, text)
    if (orsCode === 2010) throw new ApiError(422, 'ROUTING_NO_ROAD', 'No hay carreteras cerca de alguno de los puntos.', { ors_message: orsMessage })
    throw new ApiError(503, 'ROUTING_FAILED', 'No se ha podido generar la ruta.', { status: res.status, ors_code: orsCode, ors_message: orsMessage })
  }
  const data = (await res.json()) as any
  const f = data.features?.[0]
  if (!f) throw new ApiError(503, 'ROUTING_FAILED', 'No se ha encontrado ninguna ruta.')
  return f
}

export { RouteBody }
export default app
