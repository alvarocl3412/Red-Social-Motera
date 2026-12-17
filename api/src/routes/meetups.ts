import { createRoute, z } from '@hono/zod-openapi'
import { canSeeMeetup, canSeeRoute, clubRole, likePattern } from '../lib/access'
import { checkAchievements } from '../lib/achievements'
import { badRequest, conflict, forbidden, notFound } from '../lib/errors'
import { now, uuidv7 } from '../lib/ids'
import { notify } from '../lib/notify'
import { decodeCursor, encodeCursor, page } from '../lib/pagination'
import { AUTHOR_COLS, pickAuthor, userSummary } from '../lib/present'
import { newRouter } from '../lib/router'
import type { Row } from '../lib/types'
import { auth, body, errors, Id, IdParam, json, Lat, Lng, noContent, PageBody, PageQuery, Paginated, Timestamp, UserSummary } from '../schemas/common'
import { Comment, CommentBody } from '../schemas/posts'
import { CLOSE_MARGIN_S, DEFAULT_DURATION_S, IN_PROGRESS_SQL, LIVE_AFTER_S, LIVE_BEFORE_S, closesAt, liveState } from '../live/window'
import { CHECKIN_RADIUS_M, closeMeetup, distanceM } from '../lib/meetup-close'

const app = newRouter()

const Meetup = z
  .object({
    id: Id,
    organizer: UserSummary,
    title: z.string().openapi({ example: 'Ruta de los pantanos' }),
    description: z.string().nullable(),
    starts_at: Timestamp,
    meeting_point: z.object({
      name: z.string(),
      city: z.string().nullable().openapi({ example: 'Collado Villalba' }),
      province: z.string().nullable().openapi({ example: 'Madrid' }),
      lat: z.number(),
      lng: z.number(),
    }),
    route_id: Id.nullable(),
    club_id: Id.nullable(),
    visibility: z.enum(['followers', 'public']),
    max_attendees: z.number().nullable(),
    status: z.enum(['scheduled', 'cancelled']),
    going_count: z.number(),
    my_response: z.enum(['going', 'not_going', 'maybe']).nullable(),
    live_state: z.enum(['not_started', 'in_progress', 'finished']).openapi({
      description: 'in_progress: el organizador la ha iniciado y aún no la ha finalizado (se puede compartir la ubicación en directo)',
    }),
    started_at: Timestamp.nullable(),
    ended_at: Timestamp.nullable(),
    duration_min: z.number().nullable().openapi({ description: 'Duración estimada en minutos (null = la de la ruta o 4 h)' }),
    closes_at: Timestamp.nullable().openapi({ description: 'Si está iniciada: cuándo se cerrará sola (duración estimada + 2 h)' }),
    closed_at: Timestamp.nullable().openapi({ description: 'Cerrada: asistencias contadas y logros repartidos' }),
    checked_in: z.boolean().openapi({ description: 'He hecho check-in con GPS en la salida (cuento como asistente)' }),
    checked_in_count: z.number().openapi({ description: 'Cuántos han hecho check-in' }),
    distance_km: z.number().nullable().openapi({ description: 'Distancia desde la ubicación actual del móvil (lat/lng enviados). null si no se mandó ubicación' }),
    created_at: Timestamp,
  })
  .openapi('Meetup')

const MeetupBody = z
  .object({
    title: z.string().trim().min(1).max(100),
    description: z.string().max(2000).nullish(),
    starts_at: Timestamp,
    meeting_point_name: z.string().trim().min(1).max(150).openapi({ example: 'Plaza de la Estación' }),
    meeting_point_city: z.string().trim().min(1).max(100).openapi({ example: 'Collado Villalba', description: 'Municipio de salida' }),
    meeting_point_province: z.string().trim().min(1).max(100).nullish().openapi({ example: 'Madrid' }),
    meeting_point_lat: Lat,
    meeting_point_lng: Lng,
    route_id: Id.nullish(),
    club_id: Id.nullish(),
    visibility: z.enum(['followers', 'public']).default('public'),
    max_attendees: z.number().int().positive().max(1000).nullish(),
    duration_min: z.number().int().min(30).max(1440).nullish().openapi({ description: 'Duración estimada (minutos). Sin ella: la de la ruta o 4 h' }),
  })
  .openapi('MeetupBody')

const MeetupPatch = z
  .object({
    title: z.string().trim().min(1).max(100).optional(),
    description: z.string().max(2000).nullable().optional(),
    starts_at: Timestamp.optional(),
    meeting_point_name: z.string().trim().min(1).max(150).optional(),
    meeting_point_city: z.string().trim().min(1).max(100).optional(),
    meeting_point_province: z.string().trim().min(1).max(100).nullable().optional(),
    meeting_point_lat: Lat.optional(),
    meeting_point_lng: Lng.optional(),
    route_id: Id.nullable().optional(),
    visibility: z.enum(['followers', 'public']).optional(),
    max_attendees: z.number().int().positive().max(1000).nullable().optional(),
    duration_min: z.number().int().min(30).max(1440).nullable().optional(),
  })
  .openapi('MeetupPatch')

const GpsBody = z
  .object({
    lat: Lat,
    lng: Lng,
    accuracy_m: z.number().min(0).max(100000).optional().openapi({ description: 'Precisión del GPS en metros' }),
  })
  .openapi('GpsBody')

/** Precisión mínima del GPS para iniciar o hacer check-in. */
const MAX_ACCURACY_M = 150

/** Comprueba que [g] está a menos de 500 m del punto de salida de [m]; devuelve la distancia en metros. */
function nearMeetingPoint(m: Row, g: { lat: number; lng: number; accuracy_m?: number }, who: 'start' | 'checkin') {
  if (g.accuracy_m !== undefined && g.accuracy_m > MAX_ACCURACY_M) {
    throw badRequest('GPS_INACCURATE', 'El GPS no es lo bastante preciso. Espera unos segundos al aire libre y vuelve a probar.')
  }
  const d = Math.round(distanceM(g.lat, g.lng, m.meeting_point_lat, m.meeting_point_lng))
  if (d > CHECKIN_RADIUS_M) {
    throw badRequest(
      'TOO_FAR',
      who === 'start'
        ? `Tienes que estar en el punto de salida para iniciar la quedada (estás a ${d >= 1000 ? `${(d / 1000).toFixed(1).replace('.', ',')} km` : `${d} m`}; máximo ${CHECKIN_RADIUS_M} m).`
        : `Tienes que estar en el punto de salida para hacer check-in (estás a ${d >= 1000 ? `${(d / 1000).toFixed(1).replace('.', ',')} km` : `${d} m`}; máximo ${CHECKIN_RADIUS_M} m).`,
    )
  }
  return d
}

const MeetupSearchBody = z
  .object({
    title: z.string().trim().min(1).max(100).optional(),
    city: z.string().trim().min(1).max(100).optional().openapi({ description: 'Municipio de salida (coincidencia parcial)' }),
    lat: Lat.optional(),
    lng: Lng.optional(),
    radius_km: z.number().min(1).max(500).default(50),
    sort: z.enum(['date', 'distance']).default('date').openapi({
      description: 'date = de la más próxima en el tiempo; distance = de la más cercana a la más lejana (exige lat y lng del móvil)',
    }),
    from: Timestamp.optional().openapi({ description: 'Por defecto, ahora' }),
    to: Timestamp.optional(),
    club_id: Id.optional(),
    ...PageBody,
  })
  .refine((b) => (b.lat === undefined) === (b.lng === undefined), { message: 'lat y lng van juntos', path: ['lat'] })
  .refine((b) => b.sort !== 'distance' || b.lat !== undefined, { message: 'Para ordenar por distancia manda lat y lng de la ubicación actual', path: ['sort'] })
  .openapi('MeetupSearchBody')

const MEETUP_SELECT = `SELECT m.*, ${AUTHOR_COLS('a')} FROM meetups m JOIN users a ON a.id = m.organizer_id`

export function haversineKm(lat1: number, lng1: number, lat2: number, lng2: number) {
  const R = 6371
  const toRad = (d: number) => (d * Math.PI) / 180
  const dLat = toRad(lat2 - lat1)
  const dLng = toRad(lng2 - lng1)
  const s = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2
  return 2 * R * Math.asin(Math.sqrt(s))
}

async function presentMeetups(c: any, rows: Row[], viewerId: string, near?: { lat: number; lng: number }) {
  if (!rows.length) return []
  const ids = rows.map((r) => r.id)
  const mine = await c.env.DB.prepare(
    `SELECT meetup_id, response FROM meetup_attendees WHERE user_id = ? AND meetup_id IN (${ids.map(() => '?').join(',')})`,
  )
    .bind(viewerId, ...ids)
    .all()
  const resp = new Map((mine.results as Row[]).map((r) => [r.meetup_id, r.response]))
  const ci = await c.env.DB.prepare(
    `SELECT meetup_id, count(*) AS n, max(user_id = ?) AS mine FROM meetup_checkins
     WHERE meetup_id IN (${ids.map(() => '?').join(',')}) GROUP BY meetup_id`,
  )
    .bind(viewerId, ...ids)
    .all()
  const checks = new Map((ci.results as Row[]).map((r) => [r.meetup_id, r]))
  return Promise.all(
    rows.map(async (m) => ({
      id: m.id,
      organizer: (await userSummary(c, pickAuthor(m)))!,
      title: m.title,
      description: m.description,
      starts_at: m.starts_at,
      meeting_point: {
        name: m.meeting_point_name,
        city: m.meeting_point_city ?? null,
        province: m.meeting_point_province ?? null,
        lat: m.meeting_point_lat,
        lng: m.meeting_point_lng,
      },
      route_id: m.route_id,
      club_id: m.club_id ?? null,
      visibility: m.visibility,
      max_attendees: m.max_attendees,
      status: m.status,
      going_count: m.going_count,
      my_response: resp.get(m.id) ?? null,
      live_state: m.status === 'cancelled' ? 'not_started' : liveState(m as any),
      started_at: m.started_at ?? null,
      ended_at: m.ended_at ?? null,
      duration_min: m.duration_min ?? null,
      closes_at: m.started_at ? closesAt(m as any) : null,
      closed_at: m.closed_at ?? null,
      checked_in: !!checks.get(m.id)?.mine,
      checked_in_count: checks.get(m.id)?.n ?? 0,
      distance_km: near ? Math.round(haversineKm(near.lat, near.lng, m.meeting_point_lat, m.meeting_point_lng) * 10) / 10 : null,
      created_at: m.created_at,
    })),
  )
}

/**
 * Quedadas próximas en un radio alrededor de la ubicación actual del móvil, de la más cercana a la más lejana.
 * Se usa en el inicio (solo públicas, ~50 km) y en la búsqueda ordenada por distancia.
 */
export async function findNearbyMeetups(
  c: any,
  viewerId: string,
  near: { lat: number; lng: number },
  radiusKm: number,
  opts: { publicOnly?: boolean; extraWhere?: string[]; extraVals?: unknown[]; max?: number } = {},
): Promise<(Row & { _dist: number })[]> {
  const dLat = radiusKm / 111
  const dLng = radiusKm / (111 * Math.max(Math.cos((near.lat * Math.PI) / 180), 0.01))
  const where = [
    "m.status = 'scheduled'",
    'm.is_hidden = 0',
    `(m.starts_at >= ? OR ${IN_PROGRESS_SQL('?')})`,
    'm.meeting_point_lat BETWEEN ? AND ? AND m.meeting_point_lng BETWEEN ? AND ?',
    'NOT EXISTS (SELECT 1 FROM blocks WHERE (blocker_id = ? AND blocked_id = m.organizer_id) OR (blocker_id = m.organizer_id AND blocked_id = ?))',
    ...(opts.extraWhere ?? []),
  ]
  const vals: unknown[] = [now(), now(), near.lat - dLat, near.lat + dLat, near.lng - dLng, near.lng + dLng, viewerId, viewerId, ...(opts.extraVals ?? [])]
  if (opts.publicOnly) {
    where.push("m.visibility = 'public'", 'a.is_private = 0', '(m.club_id IS NULL OR NOT EXISTS (SELECT 1 FROM clubs cl WHERE cl.id = m.club_id AND cl.is_private = 1))')
  }
  const r = await c.env.DB.prepare(`${MEETUP_SELECT} WHERE ${where.join(' AND ')} ORDER BY m.starts_at LIMIT ?`)
    .bind(...vals, opts.max ?? 300)
    .all()
  const out: (Row & { _dist: number })[] = []
  for (const m of r.results as Row[]) {
    const d = haversineKm(near.lat, near.lng, m.meeting_point_lat, m.meeting_point_lng)
    if (d > radiusKm) continue
    if (!opts.publicOnly && !(await canSeeMeetup(c.env.DB, viewerId, m))) continue
    out.push({ ...m, _dist: d })
  }
  return out.sort((x, y) => x._dist - y._dist || x.starts_at - y.starts_at)
}

async function loadMeetup(c: any, id: string, viewerId: string) {
  const m = await c.env.DB.prepare(`${MEETUP_SELECT} WHERE m.id = ?`).bind(id).first()
  if (!m || !(await canSeeMeetup(c.env.DB, viewerId, m))) throw notFound()
  return m as Row
}

/** Avisa a todos los que van (o quizá) a una quedada */
async function notifyAttendees(c: any, meetupId: string, actorId: string, type: 'meetup_update' | 'meetup_cancelled', detail?: string) {
  const r = await c.env.DB.prepare("SELECT user_id FROM meetup_attendees WHERE meetup_id = ? AND response IN ('going', 'maybe')")
    .bind(meetupId)
    .all()
  for (const a of r.results as Row[]) await notify(c, { userId: a.user_id, actorId, type, targetType: 'meetup', targetId: meetupId, detail })
}

// ---------- Búsqueda ----------
app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/meetups/search',
    tags: ['Quedadas'],
    summary: 'Buscar quedadas por título, zona, fechas o club',
    description: 'Todos los filtros son opcionales. Por defecto devuelve las próximas quedadas, de la más cercana en el tiempo a la más lejana.',
    security: auth,
    request: { body: body(MeetupSearchBody) },
    responses: { 200: json(Paginated(Meetup, 'MeetupPage'), 'Quedadas'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const db = c.env.DB
    if (b.sort === 'distance') {
      // Ordenado por cercanía a la ubicación actual del móvil; se pagina por posición
      const extraWhere: string[] = []
      const extraVals: unknown[] = []
      if (b.to) { extraWhere.push('m.starts_at <= ?'); extraVals.push(b.to) }
      if (b.from) { extraWhere.push('m.starts_at >= ?'); extraVals.push(b.from) }
      if (b.title) { extraWhere.push("m.title LIKE ? ESCAPE '\\'"); extraVals.push(likePattern(b.title)) }
      if (b.city) { extraWhere.push("m.meeting_point_city LIKE ? ESCAPE '\\'"); extraVals.push(likePattern(b.city)) }
      if (b.club_id) { extraWhere.push('m.club_id = ?'); extraVals.push(b.club_id) }
      const near = { lat: b.lat!, lng: b.lng! }
      const all = await findNearbyMeetups(c, me.id, near, b.radius_km, { extraWhere, extraVals })
      const off = decodeCursor<{ o: number }>(b.cursor)?.o ?? 0
      const slice = all.slice(off, off + b.limit)
      const next_cursor = off + b.limit < all.length ? encodeCursor({ o: off + b.limit }) : null
      return c.json({ items: (await presentMeetups(c, slice, me.id, near)) as any[], next_cursor }, 200)
    }
    const cur = decodeCursor<{ t: number; id: string }>(b.cursor)
    // Sin fecha «desde»: las próximas y las que están en curso
    const where = ["m.status = 'scheduled'", 'm.is_hidden = 0', b.from ? 'm.starts_at >= ?' : `(m.starts_at >= ? OR ${IN_PROGRESS_SQL('?')})`]
    const vals: unknown[] = b.from ? [b.from] : [now(), now()]
    if (b.to) {
      where.push('m.starts_at <= ?')
      vals.push(b.to)
    }
    if (b.title) {
      where.push("m.title LIKE ? ESCAPE '\\'")
      vals.push(likePattern(b.title))
    }
    if (b.city) {
      where.push("m.meeting_point_city LIKE ? ESCAPE '\\'")
      vals.push(likePattern(b.city))
    }
    if (b.club_id) {
      where.push('m.club_id = ?')
      vals.push(b.club_id)
    }
    if (b.lat !== undefined && b.lng !== undefined) {
      // Caja aproximada en SQL; la distancia exacta se filtra después
      const dLat = b.radius_km / 111
      const dLng = b.radius_km / (111 * Math.max(Math.cos((b.lat * Math.PI) / 180), 0.01))
      where.push('m.meeting_point_lat BETWEEN ? AND ? AND m.meeting_point_lng BETWEEN ? AND ?')
      vals.push(b.lat - dLat, b.lat + dLat, b.lng - dLng, b.lng + dLng)
    }
    where.push(
      'NOT EXISTS (SELECT 1 FROM blocks WHERE (blocker_id = ? AND blocked_id = m.organizer_id) OR (blocker_id = m.organizer_id AND blocked_id = ?))',
    )
    vals.push(me.id, me.id)
    if (cur) {
      where.push('(m.starts_at > ? OR (m.starts_at = ? AND m.id > ?))')
      vals.push(cur.t, cur.t, cur.id)
    }
    // Se piden más filas porque algunas se descartan por permisos o distancia
    const fetchN = b.limit * 3
    const r = await db.prepare(`${MEETUP_SELECT} WHERE ${where.join(' AND ')} ORDER BY m.starts_at, m.id LIMIT ?`)
      .bind(...vals, fetchN)
      .all<Row>()
    const items: Row[] = []
    let lastScanned: Row | null = null
    for (const m of r.results) {
      lastScanned = m
      const far = b.lat !== undefined && haversineKm(b.lat, b.lng!, m.meeting_point_lat, m.meeting_point_lng) > b.radius_km
      if (!far && (await canSeeMeetup(db, me.id, m))) items.push(m)
      if (items.length === b.limit) break
    }
    const exhausted = r.results.length < fetchN && lastScanned === r.results[r.results.length - 1]
    const next_cursor = !lastScanned || exhausted ? null : encodeCursor({ t: lastScanned.starts_at, id: lastScanned.id })
    const near = b.lat !== undefined ? { lat: b.lat, lng: b.lng! } : undefined
    return c.json({ items: (await presentMeetups(c, items, me.id, near)) as any[], next_cursor }, 200)
  },
)

// ---------- Mis quedadas ----------
app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/me/meetups',
    tags: ['Quedadas'],
    summary: 'Quedadas a las que voy (o quizá) u organizo: próximas o pasadas',
    description: 'upcoming = de la más próxima en el tiempo a la más lejana; past = de la más reciente a la más antigua. Incluye las canceladas.',
    security: auth,
    request: {
      query: PageQuery.extend({
        when: z.enum(['upcoming', 'past']).default('upcoming').openapi({ param: { name: 'when', in: 'query' } }),
      }),
    },
    responses: { 200: json(Paginated(Meetup, 'MyMeetupPage'), 'Mis quedadas'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const q = c.req.valid('query')
    const past = q.when === 'past'
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `${MEETUP_SELECT}
       JOIN meetup_attendees ma ON ma.meetup_id = m.id AND ma.user_id = ?1 AND ma.response IN ('going', 'maybe')
       WHERE m.is_hidden = 0 AND ${past ? `m.starts_at < ?2 AND NOT ${IN_PROGRESS_SQL('?2')}` : `(m.starts_at >= ?2 OR ${IN_PROGRESS_SQL('?2')})`}
         AND (?3 IS NULL OR ${past ? 'm.starts_at < ?3 OR (m.starts_at = ?3 AND m.id < ?4)' : 'm.starts_at > ?3 OR (m.starts_at = ?3 AND m.id > ?4)'})
       ORDER BY m.starts_at ${past ? 'DESC' : 'ASC'}, m.id ${past ? 'DESC' : 'ASC'} LIMIT ?5`,
    )
      .bind(me.id, now(), cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.starts_at, id: row.id }))
    return c.json({ items: (await presentMeetups(c, p.items, me.id)) as any[], next_cursor: p.next_cursor }, 200)
  },
)

// ---------- CRUD ----------
app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/meetups',
    tags: ['Quedadas'],
    summary: 'Crear una quedada',
    security: auth,
    request: { body: body(MeetupBody) },
    responses: { 201: json(Meetup, 'Quedada creada'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const db = c.env.DB
    if (b.starts_at < now()) throw badRequest('PAST_DATE', 'La quedada tiene que ser en el futuro.')
    if (b.route_id) {
      const route = await db.prepare('SELECT * FROM routes WHERE id = ?').bind(b.route_id).first<Row>()
      if (!route || !(await canSeeRoute(db, me.id, route))) throw badRequest('INVALID_ROUTE', 'Esa ruta no existe o no puedes verla.')
    }
    if (b.club_id && !(await clubRole(db, b.club_id, me.id))) throw forbidden('NOT_CLUB_MEMBER', 'No eres miembro de ese club.')
    const id = uuidv7()
    await db.batch([
      db
        .prepare(
          `INSERT INTO meetups (id, organizer_id, title, description, starts_at, meeting_point_name, meeting_point_city, meeting_point_province,
             meeting_point_lat, meeting_point_lng, route_id, club_id, visibility, max_attendees, duration_min, going_count)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1)`,
        )
        .bind(id, me.id, b.title, b.description ?? null, b.starts_at, b.meeting_point_name, b.meeting_point_city, b.meeting_point_province ?? null,
          b.meeting_point_lat, b.meeting_point_lng,
          b.route_id ?? null, b.club_id ?? null, b.visibility, b.max_attendees ?? null, b.duration_min ?? null),
      db.prepare("INSERT INTO meetup_attendees (meetup_id, user_id, response) VALUES (?, ?, 'going')").bind(id, me.id),
    ])
    await checkAchievements(c, me.id)
    const [m] = await presentMeetups(c, [await loadMeetup(c, id, me.id)], me.id)
    return c.json(m as any, 201)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/meetups/{id}',
    tags: ['Quedadas'],
    summary: 'Ver una quedada',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(Meetup, 'Quedada'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const [m] = await presentMeetups(c, [await loadMeetup(c, c.req.valid('param').id, me.id)], me.id)
    return c.json(m as any, 200)
  },
)

app.openapi(
  createRoute({
    method: 'patch',
    path: '/v1/meetups/{id}',
    tags: ['Quedadas'],
    summary: 'Editar mi quedada (avisa a los que van)',
    security: auth,
    request: { params: IdParam, body: body(MeetupPatch) },
    responses: { 200: json(Meetup, 'Quedada actualizada'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const b = c.req.valid('json')
    const db = c.env.DB
    const m = await loadMeetup(c, id, me.id)
    if (m.organizer_id !== me.id) throw notFound()
    if (m.status === 'cancelled') throw badRequest('CANCELLED', 'La quedada está cancelada.')
    const changesTime = b.starts_at !== undefined && b.starts_at !== m.starts_at
    const changesPlace = (
      ['meeting_point_name', 'meeting_point_city', 'meeting_point_province', 'meeting_point_lat', 'meeting_point_lng'] as const
    ).some((k) => b[k] !== undefined && b[k] !== m[k])
    if (m.started_at && (changesTime || changesPlace)) {
      throw badRequest('ALREADY_STARTED', 'La quedada ya está iniciada: no se puede cambiar la hora ni el lugar.')
    }
    if (m.closed_at) throw badRequest('ALREADY_CLOSED', 'La quedada ya ha terminado.')
    if (b.starts_at !== undefined && b.starts_at < now()) throw badRequest('PAST_DATE', 'La quedada tiene que ser en el futuro.')
    if (b.route_id) {
      const route = await db.prepare('SELECT * FROM routes WHERE id = ?').bind(b.route_id).first<Row>()
      if (!route || !(await canSeeRoute(db, me.id, route))) throw badRequest('INVALID_ROUTE', 'Esa ruta no existe o no puedes verla.')
    }
    const cols = (
      [
        'title', 'description', 'starts_at', 'meeting_point_name', 'meeting_point_city', 'meeting_point_province',
        'meeting_point_lat', 'meeting_point_lng', 'route_id', 'visibility', 'max_attendees', 'duration_min',
      ] as const
    ).filter((k) => b[k] !== undefined)
    if (!cols.length) throw badRequest('NOTHING_TO_UPDATE', 'No has enviado ningún cambio.')
    await db.prepare(`UPDATE meetups SET ${cols.map((k) => `${k} = ?`).join(', ')} WHERE id = ?`).bind(...cols.map((k) => b[k] ?? null), id).run()
    if (m.started_at && (b.duration_min !== undefined || b.route_id !== undefined)) {
      // Iniciada: la nueva duración mueve el cierre automático
      await db.prepare('UPDATE meetups SET closes_at = ? WHERE id = ?').bind(await computeClosesAt(c, { ...m, ...b }, m.started_at), id).run()
    }
    // Cambio de hora o lugar con menos de 2 h de margen: aviso de última hora
    const late = (changesTime || changesPlace) && Math.min(m.starts_at, b.starts_at ?? m.starts_at) - now() < 2 * 3600
    await notifyAttendees(
      c, id, me.id, 'meetup_update',
      late ? `Cambio de última hora en «${b.title ?? m.title}»: ${changesTime && changesPlace ? 'nueva hora y lugar' : changesTime ? 'nueva hora' : 'nuevo lugar de salida'}` : undefined,
    )
    const [fresh] = await presentMeetups(c, [await loadMeetup(c, id, me.id)], me.id)
    return c.json(fresh as any, 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/meetups/{id}',
    tags: ['Quedadas'],
    summary: 'Cancelar mi quedada (avisa a los que van)',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const m = await loadMeetup(c, id, me.id)
    if (m.organizer_id !== me.id) throw notFound()
    if (m.closed_at) throw badRequest('ALREADY_CLOSED', 'La quedada ya ha terminado: no se puede cancelar.')
    await c.env.DB.prepare("UPDATE meetups SET status = 'cancelled' WHERE id = ?").bind(id).run()
    // Iniciada: se corta el directo y se cierra sin contar asistencias ni dar logros
    if (m.started_at) await closeMeetup(c, id, { award: false })
    await notifyAttendees(c, id, me.id, 'meetup_cancelled')
    return c.body(null, 204)
  },
)

// ---------- En curso: iniciar y finalizar (organizador) ----------
/** Cierre automático: la hora (o el inicio, si fue más tarde) + la duración estimada + 2 h. */
async function computeClosesAt(c: any, m: Row, startedAt: number) {
  let dur = m.duration_min ? m.duration_min * 60 : null
  if (!dur && m.route_id) {
    const r = await c.env.DB.prepare('SELECT duration_s FROM routes WHERE id = ?').bind(m.route_id).first()
    dur = r?.duration_s || null
  }
  return Math.max(m.starts_at, startedAt) + (dur ?? DEFAULT_DURATION_S) + CLOSE_MARGIN_S
}

/** Cambiar de sitio más deprisa que esto entre dos inicios no es posible (m/s ≈ 120 km/h). */
const MAX_SPEED_MS = 120 / 3.6

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/meetups/{id}/start',
    tags: ['Quedadas'],
    summary: 'Iniciar la quedada (organizador): los apuntados ya pueden hacer check-in y compartir su ubicación en directo',
    description:
      'Desde 2 h antes de la hora y con el GPS a menos de 500 m del punto de salida (cuenta como check-in del organizador). ' +
      'No se puede tener otra quedada iniciada ni iniciar en sitios distintos en poco tiempo. Avisa con un push a los que van o quizá. ' +
      'Se cierra sola a la duración estimada + 2 h.',
    security: auth,
    request: { params: IdParam, body: body(GpsBody) },
    responses: { 200: json(Meetup, 'Quedada en curso'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const m = await loadMeetup(c, id, me.id)
    if (m.organizer_id !== me.id) throw forbidden('NOT_ORGANIZER', 'Solo el organizador puede iniciar la quedada.')
    if (m.status === 'cancelled') throw badRequest('CANCELLED', 'La quedada está cancelada.')
    if (m.closed_at) throw badRequest('ALREADY_CLOSED', 'La quedada ya ha terminado.')
    const g = c.req.valid('json')
    const db = c.env.DB
    const t = now()
    if (t < m.starts_at - LIVE_BEFORE_S) throw badRequest('TOO_EARLY', 'Podrás iniciarla desde 2 horas antes de la hora de salida.')
    if (t > m.starts_at + LIVE_AFTER_S) throw badRequest('TOO_LATE', 'Esta quedada ya pasó.')
    if (liveState(m as any) !== 'in_progress') {
      const dist = nearMeetingPoint(m, g, 'start')
      const other = await db
        .prepare(`SELECT 1 FROM meetups m WHERE m.organizer_id = ?1 AND m.id != ?2 AND m.status = 'scheduled' AND ${IN_PROGRESS_SQL('?3')}`)
        .bind(me.id, id, t)
        .first()
      if (other) throw conflict('ANOTHER_IN_PROGRESS', 'Ya tienes otra quedada iniciada. Finalízala antes de iniciar esta.')
      // Inicios en sitios distintos en poco tiempo (GPS falso)
      const prev = await db
        .prepare(
          `SELECT started_at, started_lat, started_lng FROM meetups
           WHERE organizer_id = ? AND id != ? AND started_at > ? AND started_lat IS NOT NULL ORDER BY started_at DESC LIMIT 1`,
        )
        .bind(me.id, id, t - 6 * 3600)
        .first<Row>()
      if (prev) {
        const d = distanceM(prev.started_lat, prev.started_lng, g.lat, g.lng)
        const dt = Math.max(t - prev.started_at, 1)
        if (d > 2000 && (dt < 1800 || d / dt > MAX_SPEED_MS)) {
          throw conflict('TOO_FAST', 'Has iniciado otra quedada en otro sitio hace muy poco. Espera un poco antes de iniciar esta.')
        }
      }
      await db.batch([
        db
          .prepare('UPDATE meetups SET started_at = ?, ended_at = NULL, started_lat = ?, started_lng = ?, closes_at = ? WHERE id = ?')
          .bind(t, g.lat, g.lng, await computeClosesAt(c, m, t), id),
        db
          .prepare('INSERT OR IGNORE INTO meetup_checkins (meetup_id, user_id, checked_in_at, lat, lng, distance_m) VALUES (?, ?, ?, ?, ?, ?)')
          .bind(id, me.id, t, g.lat, g.lng, dist),
      ])
      const r = await c.env.DB.prepare("SELECT user_id FROM meetup_attendees WHERE meetup_id = ? AND response IN ('going', 'maybe')").bind(id).all()
      for (const a of r.results as Row[]) {
        await notify(c, { userId: a.user_id, actorId: me.id, type: 'meetup_started', targetType: 'meetup', targetId: id })
      }
    }
    const [fresh] = await presentMeetups(c, [await loadMeetup(c, id, me.id)], me.id)
    return c.json(fresh as any, 200)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/meetups/{id}/finish',
    tags: ['Quedadas'],
    summary: 'Finalizar la quedada (organizador): se deja de compartir la ubicación, se cuentan los asistentes y se dan los logros',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(Meetup, 'Quedada terminada'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const m = await loadMeetup(c, id, me.id)
    if (m.organizer_id !== me.id) throw forbidden('NOT_ORGANIZER', 'Solo el organizador puede finalizar la quedada.')
    if (liveState(m as any) !== 'in_progress') throw badRequest('NOT_IN_PROGRESS', 'La quedada no está en curso.')
    // Cierra, cuenta asistencias y da los logros (una sola vez)
    await closeMeetup(c, id)
    const [fresh] = await presentMeetups(c, [await loadMeetup(c, id, me.id)], me.id)
    return c.json(fresh as any, 200)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/meetups/{id}/checkin',
    tags: ['Quedadas'],
    summary: 'Check-in: estoy en la salida (cuento como asistente)',
    description:
      'Solo con la quedada iniciada, estando apuntado (voy o quizá) y con el GPS a menos de 500 m del punto de salida. ' +
      'Al cerrarse la quedada solo cuentan como asistentes los que hicieron check-in; si además grabaste la ruta durante la quedada, ' +
      'tiene que ser de al menos la mitad del recorrido (o 10 km si la quedada no tiene ruta).',
    security: auth,
    request: { params: IdParam, body: body(GpsBody) },
    responses: { 200: json(Meetup, 'Quedada con mi check-in'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const g = c.req.valid('json')
    const db = c.env.DB
    const m = await loadMeetup(c, id, me.id)
    if (m.status === 'cancelled') throw badRequest('CANCELLED', 'La quedada está cancelada.')
    const state = liveState(m as any)
    if (state === 'not_started') throw badRequest('NOT_STARTED', 'El organizador aún no ha iniciado la quedada.')
    if (state === 'finished') throw badRequest('ALREADY_CLOSED', 'La quedada ya ha terminado.')
    const going = await db
      .prepare("SELECT 1 FROM meetup_attendees WHERE meetup_id = ? AND user_id = ? AND response IN ('going', 'maybe')")
      .bind(id, me.id)
      .first()
    if (!going) throw forbidden('NOT_ATTENDING', 'Apúntate a la quedada para hacer check-in.')
    const dist = nearMeetingPoint(m, g, 'checkin')
    await db
      .prepare('INSERT OR IGNORE INTO meetup_checkins (meetup_id, user_id, checked_in_at, lat, lng, distance_m) VALUES (?, ?, ?, ?, ?, ?)')
      .bind(id, me.id, now(), g.lat, g.lng, dist)
      .run()
    const [fresh] = await presentMeetups(c, [await loadMeetup(c, id, me.id)], me.id)
    return c.json(fresh as any, 200)
  },
)

// ---------- Asistencia ----------
app.openapi(
  createRoute({
    method: 'put',
    path: '/v1/meetups/{id}/attendance',
    tags: ['Quedadas'],
    summary: 'Voy, no voy o quizá',
    security: auth,
    request: {
      params: IdParam,
      body: body(z.object({ response: z.enum(['going', 'not_going', 'maybe']) }).openapi('AttendanceBody')),
    },
    responses: { 200: json(Meetup, 'Quedada con mi respuesta'), ...errors, 409: json(z.any(), 'Quedada completa') },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const { response } = c.req.valid('json')
    const db = c.env.DB
    const m = await loadMeetup(c, id, me.id)
    if (m.status === 'cancelled') throw badRequest('CANCELLED', 'La quedada está cancelada.')
    if (m.organizer_id === me.id && response !== 'going') throw badRequest('ORGANIZER', 'El organizador siempre va.')
    const prev = await db.prepare('SELECT response FROM meetup_attendees WHERE meetup_id = ? AND user_id = ?').bind(id, me.id).first<Row>()
    const wasGoing = prev?.response === 'going'
    const isGoing = response === 'going'
    if (isGoing && !wasGoing && m.max_attendees && m.going_count >= m.max_attendees) throw conflict('MEETUP_FULL', 'La quedada está completa.')
    const delta = (isGoing ? 1 : 0) - (wasGoing ? 1 : 0)
    await db.batch([
      db
        .prepare(
          `INSERT INTO meetup_attendees (meetup_id, user_id, response, updated_at) VALUES (?, ?, ?, ?)
           ON CONFLICT (meetup_id, user_id) DO UPDATE SET response = excluded.response, updated_at = excluded.updated_at`,
        )
        .bind(id, me.id, response, now()),
      db.prepare('UPDATE meetups SET going_count = max(going_count + ?, 0) WHERE id = ?').bind(delta, id),
    ])
    await checkAchievements(c, me.id)
    const [fresh] = await presentMeetups(c, [await loadMeetup(c, id, me.id)], me.id)
    return c.json(fresh as any, 200)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/meetups/{id}/attendees',
    tags: ['Quedadas'],
    summary: 'Quién va a la quedada',
    security: auth,
    request: { params: IdParam, query: PageQuery },
    responses: {
      200: json(
        Paginated(
          z.object({
            user: UserSummary,
            response: z.enum(['going', 'maybe']),
            main_motorcycle: z
              .object({ brand: z.string(), model: z.string() })
              .nullable()
              .openapi({ description: 'Moto Principal de su garaje (null si no tiene o si su cuenta es privada y no le sigues)' }),
          }),
          'AttendeePage',
        ),
        'Asistentes (van y quizá)',
      ),
      ...errors,
    },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const q = c.req.valid('query')
    await loadMeetup(c, id, me.id)
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `SELECT ${AUTHOR_COLS('u', 'u_')}, ma.response, ma.updated_at, mo.brand AS moto_brand, mo.model AS moto_model,
              (u.is_private = 0 OR u.id = ?5 OR EXISTS (SELECT 1 FROM follows f WHERE f.follower_id = ?5 AND f.following_id = u.id AND f.status = 'accepted')) AS moto_visible
       FROM meetup_attendees ma JOIN users u ON u.id = ma.user_id
       LEFT JOIN motorcycles mo ON mo.user_id = u.id AND mo.is_main = 1
       WHERE ma.meetup_id = ?1 AND ma.response IN ('going', 'maybe')
         AND (?2 IS NULL OR ma.updated_at > ?2 OR (ma.updated_at = ?2 AND u.id > ?3))
       ORDER BY ma.updated_at, u.id LIMIT ?4`,
    )
      .bind(id, cur?.t ?? null, cur?.id ?? '', q.limit + 1, me.id)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.updated_at, id: row.u_id }))
    const items = await Promise.all(
      p.items.map(async (a) => ({
        user: (await userSummary(c, pickAuthor(a, 'u_')))!,
        response: a.response,
        main_motorcycle: a.moto_brand && a.moto_visible ? { brand: a.moto_brand, model: a.moto_model } : null,
      })),
    )
    return c.json({ items, next_cursor: p.next_cursor }, 200)
  },
)

// ---------- Comentarios ----------
app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/meetups/{id}/comments',
    tags: ['Quedadas'],
    summary: 'Comentarios de la quedada',
    security: auth,
    request: { params: IdParam, query: PageQuery },
    responses: { 200: json(Paginated(Comment, 'MeetupCommentPage'), 'Comentarios'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const q = c.req.valid('query')
    await loadMeetup(c, id, me.id)
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `SELECT cm.id, cm.body, cm.created_at, ${AUTHOR_COLS('a')} FROM meetup_comments cm JOIN users a ON a.id = cm.user_id
       WHERE cm.meetup_id = ?1 AND cm.is_hidden = 0
         AND NOT EXISTS (SELECT 1 FROM blocks WHERE (blocker_id = ?2 AND blocked_id = cm.user_id) OR (blocker_id = cm.user_id AND blocked_id = ?2))
         AND (?3 IS NULL OR cm.created_at > ?3 OR (cm.created_at = ?3 AND cm.id > ?4))
       ORDER BY cm.created_at, cm.id LIMIT ?5`,
    )
      .bind(id, me.id, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.created_at, id: row.id }))
    const items = await Promise.all(
      p.items.map(async (cm) => ({ id: cm.id, author: (await userSummary(c, pickAuthor(cm)))!, body: cm.body, created_at: cm.created_at })),
    )
    return c.json({ items, next_cursor: p.next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/meetups/{id}/comments',
    tags: ['Quedadas'],
    summary: 'Comentar en la quedada',
    security: auth,
    request: { params: IdParam, body: body(CommentBody) },
    responses: { 201: json(Comment, 'Comentario creado'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    await loadMeetup(c, id, me.id)
    const cid = uuidv7()
    const text = c.req.valid('json').body
    await c.env.DB.prepare('INSERT INTO meetup_comments (id, meetup_id, user_id, body) VALUES (?, ?, ?, ?)').bind(cid, id, me.id, text).run()
    return c.json({ id: cid, author: (await userSummary(c, me))!, body: text, created_at: now() }, 201)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/meetup-comments/{id}',
    tags: ['Quedadas'],
    summary: 'Borrar un comentario de quedada (mío o en mi quedada)',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const cm = await c.env.DB.prepare(
      'SELECT cm.user_id, m.organizer_id FROM meetup_comments cm JOIN meetups m ON m.id = cm.meetup_id WHERE cm.id = ?',
    )
      .bind(id)
      .first<Row>()
    if (!cm || (cm.user_id !== me.id && cm.organizer_id !== me.id)) throw notFound()
    await c.env.DB.prepare('DELETE FROM meetup_comments WHERE id = ?').bind(id).run()
    return c.body(null, 204)
  },
)

export { presentMeetups, MEETUP_SELECT, Meetup }
export default app
