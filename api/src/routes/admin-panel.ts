import { Hono } from 'hono'
import type { AppEnv, Bindings } from '../env'
import { uuidv7 } from '../lib/ids'
import { mediaUrl } from '../lib/media'
import { googleAccessToken } from '../lib/notify'
import { ipRateLimit } from '../middleware/security'

/**
 * Panel de administración de escritorio (Windows). Va fuera de /v1 porque el
 * panel no es la app móvil y no puede pasar App Check: se entra con la clave
 * ADMIN_PANEL_KEY (secreto del Worker). Sin esa clave configurada, no existe.
 *
 * Criterios:
 * - En línea: han usado la app en los últimos 5 minutos.
 * - Activos: la han usado en los últimos 15 días.
 * - Los días van en hora UTC.
 */
const app = new Hono<AppEnv>()

const ONLINE_S = 5 * 60
const ACTIVE_S = 15 * 86400

/** Compara sin dar pistas por el tiempo que tarda */
async function sameKey(a: string, b: string) {
  const enc = new TextEncoder()
  const [x, y] = await Promise.all([crypto.subtle.digest('SHA-256', enc.encode(a)), crypto.subtle.digest('SHA-256', enc.encode(b))])
  const u = new Uint8Array(x)
  const v = new Uint8Array(y)
  let diff = 0
  for (let i = 0; i < u.length; i++) diff |= u[i] ^ v[i]
  return diff === 0
}

app.use('/admin/*', ipRateLimit)
app.use('/admin/*', async (c, next) => {
  const key = c.env.ADMIN_PANEL_KEY
  if (!key) return c.json({ error: { code: 'NOT_FOUND', message: 'Esta ruta no existe.' } }, 404)
  const m = /^Bearer (.+)$/.exec(c.req.header('Authorization') ?? '')
  if (!m || !(await sameKey(m[1].trim(), key))) {
    return c.json({ error: { code: 'UNAUTHORIZED', message: 'Clave del panel incorrecta.' } }, 401)
  }
  await next()
})

app.get('/admin/v1/ping', (c) => c.json({ ok: true, app: 'rodada' }))

app.get('/admin/v1/stats/users', async (c) => {
  const db = c.env.DB
  const now = Math.floor(Date.now() / 1000)
  const today = Math.floor(now / 86400) * 86400
  const weekStart = today - ((new Date(today * 1000).getUTCDay() + 6) % 7) * 86400 // lunes
  const d = new Date(today * 1000)
  const monthStart = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), 1) / 1000

  const [summary, signups, history] = await db.batch([
    db
      .prepare(
        `SELECT COUNT(*) AS total,
                COALESCE(SUM(last_active_at >= ?1 - ${ACTIVE_S}), 0) AS active,
                COALESCE(SUM(last_active_at >= ?1 - 86400), 0) AS active_24h,
                COALESCE(SUM(last_active_at >= ?1 - ${ONLINE_S}), 0) AS online,
                COALESCE(SUM(created_at >= ?2), 0) AS new_today,
                COALESCE(SUM(created_at >= ?3), 0) AS new_week,
                COALESCE(SUM(created_at >= ?4), 0) AS new_month
           FROM users`,
      )
      .bind(now, today, weekStart, monthStart),
    // Altas por día del último año (para la gráfica de crecimiento)
    db
      .prepare(
        `SELECT date(created_at, 'unixepoch') AS day, COUNT(*) AS n
           FROM users WHERE created_at >= ?1 GROUP BY day ORDER BY day`,
      )
      .bind(today - 365 * 86400),
    db.prepare('SELECT day, total_users, active_1d, active_15d, new_users FROM stats_daily ORDER BY day DESC LIMIT 400'),
  ])
  const s = (summary.results[0] ?? {}) as Record<string, number>
  const before = await db.prepare('SELECT COUNT(*) AS n FROM users WHERE created_at < ?').bind(today - 365 * 86400).first<{ n: number }>()

  return c.json({
    generated_at: now,
    criteria: { online_minutes: ONLINE_S / 60, active_days: ACTIVE_S / 86400, timezone: 'UTC' },
    total: s.total ?? 0,
    active: s.active ?? 0,
    active_24h: s.active_24h ?? 0,
    online: s.online ?? 0,
    new_users: { today: s.new_today ?? 0, week: s.new_week ?? 0, month: s.new_month ?? 0 },
    users_before_signups: before?.n ?? 0,
    signups_by_day: signups.results,
    daily: (history.results as Record<string, unknown>[]).reverse(),
  })
})

app.get('/admin/v1/stats/activity', async (c) => {
  const db = c.env.DB
  const now = Math.floor(Date.now() / 1000)
  const week = now - 7 * 86400
  const count = (table: string) =>
    db.prepare(`SELECT COUNT(*) AS total, COALESCE(SUM(created_at >= ?1), 0) AS week FROM ${table}`).bind(week)
  const res = await db.batch([count('posts'), count('rides'), count('routes'), count('meetups'), count('stories'), count('messages')])
  const names = ['posts', 'rides', 'routes', 'meetups', 'stories', 'messages']
  return c.json(Object.fromEntries(names.map((n, i) => [n, res[i].results[0]])))
})

/**
 * Resumen de un mes (UTC) para la pestaña Informes del panel. ?month=AAAA-MM
 * Los totales «al final del mes» cuentan lo que existe hoy creado antes del
 * fin de mes (lo borrado después ya no cuenta).
 */
app.get('/admin/v1/stats/month', async (c) => {
  const m = /^(\d{4})-(\d{2})$/.exec(c.req.query('month') ?? '')
  if (!m || Number(m[2]) < 1 || Number(m[2]) > 12) return c.json(err('BAD_MONTH', 'Mes con formato AAAA-MM.'), 400)
  const y = Number(m[1])
  const mo = Number(m[2]) - 1
  const start = Date.UTC(y, mo, 1) / 1000
  const end = Date.UTC(y, mo + 1, 1) / 1000 // exclusivo
  const db = c.env.DB
  const created = (table: string, extra = '') =>
    db
      .prepare(
        `SELECT COALESCE(SUM(created_at >= ?1 AND created_at < ?2), 0) AS month,
                COALESCE(SUM(created_at < ?2), 0) AS total
           FROM ${table} ${extra ? `WHERE ${extra}` : ''}`,
      )
      .bind(start, end)
  const names = [
    'users', 'posts', 'routes', 'generated_routes', 'rides', 'meetups', 'stories', 'messages',
    'comments', 'likes', 'follows', 'reports', 'suggestions',
  ] as const
  const res = await db.batch([
    created('users'),
    created('posts'),
    created('routes'),
    created('routes', "source = 'generated'"),
    created('rides'),
    created('meetups'),
    created('stories'),
    created('messages'),
    created('post_comments'),
    created('post_likes'),
    created('follows', "status = 'accepted'"),
    created('reports'),
    created('suggestions'),
    db
      .prepare('SELECT COALESCE(SUM(distance_m), 0) AS m, COALESCE(SUM(duration_s), 0) AS s FROM rides WHERE created_at >= ?1 AND created_at < ?2')
      .bind(start, end),
    db
      .prepare(
        `SELECT COUNT(*) AS days, COALESCE(AVG(active_1d), 0) AS avg_1d, COALESCE(MAX(active_1d), 0) AS max_1d,
                (SELECT active_15d FROM stats_daily WHERE day < ?2 ORDER BY day DESC LIMIT 1) AS active_15d_end
           FROM stats_daily WHERE day >= ?1 AND day < ?2`,
      )
      .bind(new Date(start * 1000).toISOString().slice(0, 10), new Date(end * 1000).toISOString().slice(0, 10)),
  ])
  const counts = Object.fromEntries(names.map((n, i) => [n, res[i].results[0]]))
  const ride = res[names.length].results[0] as { m: number; s: number }
  const act = res[names.length + 1].results[0] as Record<string, number | null>
  const now = Math.floor(Date.now() / 1000)
  return c.json({
    month: `${m[1]}-${m[2]}`,
    complete: now >= end,
    from: start,
    to: end,
    counts,
    ride_km: Math.round(ride.m / 100) / 10,
    ride_hours: Math.round(ride.s / 360) / 10,
    activity: {
      days_with_data: act.days ?? 0,
      avg_daily_active: Math.round((act.avg_1d ?? 0) * 10) / 10,
      max_daily_active: act.max_1d ?? 0,
      active_15d_end: act.active_15d_end ?? null,
    },
  })
})

/** Inicio de hoy, de la semana (lunes) y del mes, en UTC */
function periods(now: number) {
  const today = Math.floor(now / 86400) * 86400
  const weekStart = today - ((new Date(today * 1000).getUTCDay() + 6) % 7) * 86400
  const d = new Date(today * 1000)
  const monthStart = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), 1) / 1000
  return { today, weekStart, monthStart }
}

type FirebaseInfo = { email?: string; verified?: boolean; provider?: string; lastLogin?: number; disabled?: boolean }

/** Correo y forma de entrar de cada cuenta, leídos de Firebase Authentication */
async function firebaseInfo(env: Bindings, uids: string[]): Promise<Map<string, FirebaseInfo> | null> {
  if (!env.FCM_SERVICE_ACCOUNT || uids.length === 0) return null
  const sa = JSON.parse(env.FCM_SERVICE_ACCOUNT) as { client_email: string; private_key: string; project_id?: string }
  const project = sa.project_id ?? env.FIREBASE_PROJECT_ID
  try {
    const token = await googleAccessToken(sa, 'https://www.googleapis.com/auth/cloud-platform')
    const res = await fetch(`https://identitytoolkit.googleapis.com/v1/projects/${project}/accounts:lookup`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ localId: uids }),
    })
    if (!res.ok) {
      console.error('firebase_lookup', res.status, (await res.text()).slice(0, 300))
      return null
    }
    const data = (await res.json()) as {
      users?: {
        localId: string
        email?: string
        emailVerified?: boolean
        disabled?: boolean
        lastLoginAt?: string
        providerUserInfo?: { providerId: string }[]
      }[]
    }
    const out = new Map<string, FirebaseInfo>()
    for (const u of data.users ?? []) {
      out.set(u.localId, {
        email: u.email,
        verified: u.emailVerified,
        provider: u.providerUserInfo?.[0]?.providerId,
        lastLogin: u.lastLoginAt ? Math.floor(Number(u.lastLoginAt) / 1000) : undefined,
        disabled: u.disabled,
      })
    }
    return out
  } catch (e) {
    console.error('firebase_lookup', e)
    return null
  }
}

const SEGMENTS: Record<string, string> = {
  all: '?1 > 0 AND ?2 > 0 AND ?3 > 0 AND ?4 > 0',
  active: `u.last_active_at >= ?1 - ${ACTIVE_S}`,
  active_24h: 'u.last_active_at >= ?1 - 86400',
  online: `u.last_active_at >= ?1 - ${ONLINE_S}`,
  today: 'u.created_at >= ?2',
  week: 'u.created_at >= ?3',
  month: 'u.created_at >= ?4',
}

/**
 * Lista de usuarios de un grupo (los de cada tarjeta del panel), con su
 * correo. ?segment=all|active|active_24h|online|today|week|month, ?q= busca
 * por nombre o usuario, ?limit (máx. 100) y ?offset para paginar.
 */
app.get('/admin/v1/users', async (c) => {
  const db = c.env.DB
  const segment = c.req.query('segment') ?? 'all'
  const where = SEGMENTS[segment]
  if (!where) return c.json({ error: { code: 'BAD_SEGMENT', message: 'Grupo de usuarios desconocido.' } }, 400)
  const q = (c.req.query('q') ?? '').trim().slice(0, 50)
  const limit = Math.min(Math.max(Number(c.req.query('limit')) || 50, 1), 100)
  const offset = Math.max(Number(c.req.query('offset')) || 0, 0)
  const now = Math.floor(Date.now() / 1000)
  const p = periods(now)
  // Siempre se pasan los 5 parámetros (D1 no admite parámetros sin usar)
  const search = `AND (?5 = '%%' OR u.username LIKE ?5 OR u.display_name LIKE ?5)`
  const binds = [now, p.today, p.weekStart, p.monthStart, `%${q.replace(/[%_]/g, '')}%`]
  const order = segment === 'today' || segment === 'week' || segment === 'month' ? 'u.created_at DESC' : 'u.last_active_at DESC NULLS LAST, u.created_at DESC'

  const [count, rows] = await db.batch([
    db.prepare(`SELECT COUNT(*) AS n FROM users u WHERE ${where} ${search}`).bind(...binds),
    db
      .prepare(
        `SELECT u.id, u.firebase_uid, u.username, u.display_name, u.bio, u.is_private, u.is_admin,
                u.ban_count, u.banned_until, u.birth_date, u.followers_count, u.following_count,
                u.posts_count, u.total_distance_m, u.meetups_attended_count, u.created_at,
                u.last_active_at, pr.name AS province,
                (SELECT COUNT(*) FROM rides r WHERE r.user_id = u.id) AS rides_count
           FROM users u LEFT JOIN provinces pr ON pr.id = u.province_id
          WHERE ${where} ${search}
          ORDER BY ${order}
          LIMIT ${limit} OFFSET ${offset}`,
      )
      .bind(...binds),
  ])
  const list = rows.results as (Record<string, unknown> & { firebase_uid: string })[]
  const fb = await firebaseInfo(c.env, list.map((r) => r.firebase_uid))
  return c.json({
    segment,
    total: (count.results[0] as { n: number }).n,
    limit,
    offset,
    emails_available: fb !== null,
    users: list.map(({ firebase_uid, ...r }) => {
      const f = fb?.get(firebase_uid)
      return {
        ...r,
        email: f?.email ?? null,
        email_verified: f?.verified ?? null,
        sign_in: f?.provider ?? null,
        last_login_at: f?.lastLogin ?? null,
        disabled: f?.disabled ?? false,
      }
    }),
  })
})

// ---------- Administrador: contenido, denuncias, suspensiones y sugerencias ----------

const err = (code: string, message: string) => ({ error: { code, message } })
const pageArgs = (c: { req: { query: (k: string) => string | undefined } }) => ({
  q: (c.req.query('q') ?? '').trim().slice(0, 50).replace(/[%_]/g, ''),
  limit: Math.min(Math.max(Number(c.req.query('limit')) || 50, 1), 100),
  offset: Math.max(Number(c.req.query('offset')) || 0, 0),
})

/** Contadores para el menú: denuncias abiertas y sugerencias sin leer */
app.get('/admin/v1/counts', async (c) => {
  const r = await c.env.DB.prepare(
    `SELECT (SELECT count(*) FROM reports WHERE status = 'open') AS open_reports,
            (SELECT count(*) FROM suggestions WHERE status = 'new') AS new_suggestions`,
  ).first<{ open_reports: number; new_suggestions: number }>()
  return c.json(r ?? { open_reports: 0, new_suggestions: 0 })
})

/** Cupo de openrouteservice (lo apunta el generador de rutas en cada llamada) */
app.get('/admin/v1/usage', async (c) => {
  const r = await c.env.DB.prepare("SELECT value FROM admin_settings WHERE key = 'ors_quota'").first<{ value: string }>()
  let ors: Record<string, unknown> | null = null
  try {
    ors = r ? JSON.parse(r.value) : null
  } catch {}
  const today = new Date().toISOString().slice(0, 10)
  if (ors && ors.day !== today) ors = { ...ors, calls: 0, remaining: null }
  return c.json({ ors, ors_configured: Boolean(c.env.ORS_API_KEY) })
})

/** Cómo se lista cada tipo de contenido */
const CONTENT = {
  routes: {
    table: 'routes',
    owner: 'user_id',
    search: 't.title LIKE ?1 OR t.description LIKE ?1',
    cols: `t.title, t.description, t.visibility, t.source, t.origin_name, t.destination_name,
           t.distance_m, t.duration_s, t.rating_count, t.rating_sum`,
  },
  posts: {
    table: 'posts',
    owner: 'user_id',
    search: 't.body LIKE ?1 OR t.place_name LIKE ?1',
    cols: `t.body, t.place_name, t.like_count, t.comment_count,
           (SELECT count(*) FROM post_photos ph WHERE ph.post_id = t.id) AS photo_count,
           (SELECT ph.r2_key FROM post_photos ph WHERE ph.post_id = t.id ORDER BY ph.position LIMIT 1) AS photo_key`,
  },
  meetups: {
    table: 'meetups',
    owner: 'organizer_id',
    search: 't.title LIKE ?1 OR t.description LIKE ?1 OR t.meeting_point_name LIKE ?1',
    cols: `t.title, t.description, t.starts_at, t.meeting_point_name, t.meeting_point_city,
           t.meeting_point_province, t.visibility, t.status, t.going_count, t.max_attendees,
           t.started_at, t.ended_at`,
  },
} as const
const TYPE_OF: Record<string, string> = { routes: 'route', posts: 'post', meetups: 'meetup' }

/** Rutas, publicaciones o quedadas, de la más nueva a la más antigua. ?q, ?hidden=1|0 */
app.get('/admin/v1/content/:kind', async (c) => {
  const kind = c.req.param('kind') as keyof typeof CONTENT
  const k = CONTENT[kind]
  if (!k) return c.json(err('BAD_KIND', 'Tipo de contenido desconocido.'), 400)
  const { q, limit, offset } = pageArgs(c)
  const hidden = c.req.query('hidden')
  const where = `(?1 = '%%' OR ${k.search} OR u.username LIKE ?1 OR u.display_name LIKE ?1)
                 AND (?2 = '' OR t.is_hidden = CAST(?2 AS INTEGER))`
  const binds = [`%${q}%`, hidden === '1' || hidden === '0' ? hidden : '']
  const db = c.env.DB
  const [count, rows] = await db.batch([
    db.prepare(`SELECT count(*) AS n FROM ${k.table} t LEFT JOIN users u ON u.id = t.${k.owner} WHERE ${where}`).bind(...binds),
    db
      .prepare(
        `SELECT t.id, t.is_hidden, t.created_at, ${k.cols},
                u.id AS author_id, u.username AS author_username, u.display_name AS author_name,
                (SELECT count(*) FROM reports r WHERE r.target_type = ?3 AND r.target_id = t.id AND r.status = 'open') AS open_reports
           FROM ${k.table} t LEFT JOIN users u ON u.id = t.${k.owner}
          WHERE ${where}
          ORDER BY t.created_at DESC
          LIMIT ${limit} OFFSET ${offset}`,
      )
      .bind(...binds, TYPE_OF[kind]),
  ])
  const origin = new URL(c.req.url).origin
  const items = await Promise.all(
    (rows.results as Record<string, unknown>[]).map(async ({ photo_key, ...r }) =>
      kind === 'posts' ? { ...r, photo_url: await mediaUrl(c.env, origin, photo_key as string | null) } : r,
    ),
  )
  return c.json({ total: (count.results[0] as { n: number }).n, items })
})

/** Ocultar o volver a mostrar un contenido (también comentarios, mensajes, clubes…) */
const HIDE_TABLE: Record<string, string> = {
  route: 'routes', routes: 'routes', post: 'posts', posts: 'posts', meetup: 'meetups', meetups: 'meetups',
  post_comment: 'post_comments', meetup_comment: 'meetup_comments', story: 'stories', message: 'messages', club: 'clubs',
}
app.post('/admin/v1/content/:kind/:id/visibility', async (c) => {
  const table = HIDE_TABLE[c.req.param('kind')]
  if (!table) return c.json(err('BAD_KIND', 'Tipo de contenido desconocido.'), 400)
  const b = await c.req.json<{ hidden?: boolean }>().catch(() => ({}) as { hidden?: boolean })
  const r = await c.env.DB.prepare(`UPDATE ${table} SET is_hidden = ? WHERE id = ?`).bind(b.hidden ? 1 : 0, c.req.param('id')).run()
  if (!r.meta.changes) return c.json(err('NOT_FOUND', 'No existe.'), 404)
  return c.json({ ok: true, hidden: !!b.hidden })
})

/** Texto corto y autor del contenido denunciado */
const PREVIEW: Record<string, { sql: string }> = {
  user: { sql: "SELECT id AS owner_id, display_name || ' (@' || username || ')' AS text, 0 AS is_hidden FROM users WHERE id = ?" },
  post: { sql: 'SELECT user_id AS owner_id, coalesce(body, place_name, \'(solo fotos)\') AS text, is_hidden FROM posts WHERE id = ?' },
  post_comment: { sql: 'SELECT user_id AS owner_id, body AS text, is_hidden FROM post_comments WHERE id = ?' },
  route: { sql: 'SELECT user_id AS owner_id, title AS text, is_hidden FROM routes WHERE id = ?' },
  meetup: { sql: 'SELECT organizer_id AS owner_id, title AS text, is_hidden FROM meetups WHERE id = ?' },
  meetup_comment: { sql: 'SELECT user_id AS owner_id, body AS text, is_hidden FROM meetup_comments WHERE id = ?' },
  story: { sql: "SELECT user_id AS owner_id, coalesce(place_name, '(historia)') AS text, is_hidden FROM stories WHERE id = ?" },
  message: { sql: "SELECT sender_id AS owner_id, coalesce(body, '(imagen)') AS text, is_hidden FROM messages WHERE id = ?" },
  club: { sql: "SELECT (SELECT user_id FROM club_members WHERE club_id = clubs.id AND role = 'president') AS owner_id, name AS text, is_hidden FROM clubs WHERE id = ?" },
}

/** Denuncias. ?status=open|dismissed|removed (por defecto, abiertas; las más nuevas primero) */
app.get('/admin/v1/reports', async (c) => {
  const status = c.req.query('status') ?? 'open'
  if (!['open', 'dismissed', 'removed'].includes(status)) return c.json(err('BAD_STATUS', 'Estado desconocido.'), 400)
  const { limit, offset } = pageArgs(c)
  const db = c.env.DB
  const [count, rows] = await db.batch([
    db.prepare('SELECT count(*) AS n FROM reports WHERE status = ?').bind(status),
    db
      .prepare(
        `SELECT r.id, r.target_type, r.target_id, r.reason, r.details, r.status, r.created_at, r.resolved_at,
                u.id AS reporter_id, u.username AS reporter_username, u.display_name AS reporter_name,
                (SELECT count(*) FROM reports r2 WHERE r2.target_type = r.target_type AND r2.target_id = r.target_id) AS reports_on_target
           FROM reports r LEFT JOIN users u ON u.id = r.reporter_id
          WHERE r.status = ?
          ORDER BY r.created_at DESC
          LIMIT ${limit} OFFSET ${offset}`,
      )
      .bind(status),
  ])
  const items = await Promise.all(
    (rows.results as Record<string, any>[]).map(async (r) => {
      const p = PREVIEW[r.target_type]
      const t = p ? await db.prepare(p.sql).bind(r.target_id).first<{ owner_id: string | null; text: string; is_hidden: number }>() : null
      const owner = t?.owner_id
        ? await db.prepare('SELECT id, username, display_name, ban_count, banned_until, is_admin FROM users WHERE id = ?').bind(t.owner_id).first()
        : null
      return { ...r, target_text: t ? String(t.text).slice(0, 300) : null, target_exists: !!t, target_hidden: !!t?.is_hidden, owner }
    }),
  )
  return c.json({ total: (count.results[0] as { n: number }).n, items })
})

/** Cerrar una denuncia: dismiss (descartar) o remove (ocultar el contenido) */
app.post('/admin/v1/reports/:id/resolve', async (c) => {
  const b = await c.req.json<{ action?: string }>().catch(() => ({}) as { action?: string })
  if (b.action !== 'dismiss' && b.action !== 'remove') return c.json(err('BAD_ACTION', 'Acción desconocida.'), 400)
  const db = c.env.DB
  const rep = await db.prepare('SELECT * FROM reports WHERE id = ?').bind(c.req.param('id')).first<Record<string, any>>()
  if (!rep) return c.json(err('NOT_FOUND', 'Esa denuncia no existe.'), 404)
  const status = b.action === 'remove' ? 'removed' : 'dismissed'
  const stmts = []
  if (b.action === 'remove' && rep.target_type !== 'user') {
    const table = HIDE_TABLE[rep.target_type]
    if (table) stmts.push(db.prepare(`UPDATE ${table} SET is_hidden = 1 WHERE id = ?`).bind(rep.target_id))
  }
  stmts.push(
    db
      .prepare("UPDATE reports SET status = ?, resolved_at = ? WHERE target_type = ? AND target_id = ? AND (status = 'open' OR id = ?)")
      .bind(status, Math.floor(Date.now() / 1000), rep.target_type, rep.target_id, rep.id),
  )
  const res = await db.batch(stmts)
  return c.json({ status, closed_reports: res[res.length - 1].meta.changes })
})

/**
 * Suspender a un usuario: la 1.ª vez 15 días y la 2.ª, 30. La tercera borra la
 * cuenta para siempre: eso solo se hace desde la app, con más avisos.
 */
app.post('/admin/v1/users/:id/ban', async (c) => {
  const b = await c.req.json<{ reason?: string; report_id?: string }>().catch(() => ({}) as { reason?: string; report_id?: string })
  const reason = (b.reason ?? '').trim().slice(0, 500)
  if (!reason) return c.json(err('NO_REASON', 'Escribe el motivo.'), 400)
  const db = c.env.DB
  const u = await db.prepare('SELECT id, ban_count, is_admin FROM users WHERE id = ?').bind(c.req.param('id')).first<{ id: string; ban_count: number; is_admin: number }>()
  if (!u) return c.json(err('NOT_FOUND', 'Ese usuario no existe.'), 404)
  if (u.is_admin) return c.json(err('ADMIN_BAN', 'No se puede suspender a un administrador.'), 400)
  if (u.ban_count >= 2) {
    return c.json(err('THIRD_BAN', 'Ya tiene 2 suspensiones: la siguiente borra la cuenta. Hazlo desde la app (panel de moderación).'), 400)
  }
  const n = u.ban_count + 1
  const start = Math.floor(Date.now() / 1000)
  const end = start + (n === 1 ? 15 : 30) * 86400
  await db.batch([
    db
      .prepare('INSERT INTO user_bans (id, user_id, ban_number, reason, report_id, created_by, starts_at, ends_at) VALUES (?, ?, ?, ?, ?, NULL, ?, ?)')
      .bind(uuidv7(), u.id, n, reason, b.report_id ?? null, start, end),
    db.prepare('DELETE FROM devices WHERE user_id = ?').bind(u.id),
  ])
  return c.json({ ban_number: n, ends_at: end })
})

/** Quitar la última suspensión (por error) */
app.delete('/admin/v1/users/:id/ban', async (c) => {
  const db = c.env.DB
  const last = await db
    .prepare('SELECT id FROM user_bans WHERE user_id = ? ORDER BY ban_number DESC LIMIT 1')
    .bind(c.req.param('id'))
    .first<{ id: string }>()
  if (!last) return c.json(err('NOT_FOUND', 'Este usuario no tiene suspensiones.'), 404)
  await db.prepare('DELETE FROM user_bans WHERE id = ?').bind(last.id).run()
  const u = await db.prepare('SELECT ban_count, banned_until FROM users WHERE id = ?').bind(c.req.param('id')).first()
  return c.json(u ?? {})
})

/** Sugerencias de los usuarios. ?status=new|read|done|all */
app.get('/admin/v1/suggestions', async (c) => {
  const status = c.req.query('status') ?? 'all'
  if (!['new', 'read', 'done', 'all'].includes(status)) return c.json(err('BAD_STATUS', 'Estado desconocido.'), 400)
  const { limit, offset } = pageArgs(c)
  const db = c.env.DB
  const [count, rows] = await db.batch([
    db.prepare("SELECT count(*) AS n FROM suggestions WHERE ?1 = 'all' OR status = ?1").bind(status),
    db
      .prepare(
        `SELECT s.id, s.category, s.body, s.app_version, s.status, s.created_at, s.read_at,
                u.id AS user_id, u.username, u.display_name
           FROM suggestions s LEFT JOIN users u ON u.id = s.user_id
          WHERE ?1 = 'all' OR s.status = ?1
          ORDER BY s.created_at DESC
          LIMIT ${limit} OFFSET ${offset}`,
      )
      .bind(status),
  ])
  return c.json({ total: (count.results[0] as { n: number }).n, items: rows.results })
})

app.post('/admin/v1/suggestions/:id/status', async (c) => {
  const b = await c.req.json<{ status?: string }>().catch(() => ({}) as { status?: string })
  if (!['new', 'read', 'done'].includes(b.status ?? '')) return c.json(err('BAD_STATUS', 'Estado desconocido.'), 400)
  const r = await c.env.DB.prepare(
    "UPDATE suggestions SET status = ?1, read_at = CASE WHEN ?1 = 'new' THEN NULL ELSE coalesce(read_at, unixepoch()) END WHERE id = ?2",
  )
    .bind(b.status, c.req.param('id'))
    .run()
  if (!r.meta.changes) return c.json(err('NOT_FOUND', 'No existe.'), 404)
  return c.json({ ok: true })
})

// ---------- Ficha completa y borrado de contenido ----------

/** Todos los datos de una ruta, publicación o quedada, con lo relacionado */
app.get('/admin/v1/content/:kind/:id', async (c) => {
  const kind = c.req.param('kind') as keyof typeof CONTENT
  const k = CONTENT[kind]
  if (!k) return c.json(err('BAD_KIND', 'Tipo de contenido desconocido.'), 400)
  const id = c.req.param('id')
  const db = c.env.DB
  const row = await db
    .prepare(
      `SELECT t.*, u.username AS author_username, u.display_name AS author_name
         FROM ${k.table} t LEFT JOIN users u ON u.id = t.${k.owner} WHERE t.id = ?`,
    )
    .bind(id)
    .first<Record<string, unknown>>()
  if (!row) return c.json(err('NOT_FOUND', 'No existe.'), 404)
  const one = (sql: string) => db.prepare(sql).bind(id)
  const extra: Record<string, unknown> = {}
  if (kind === 'posts') {
    const [photos, comments, moto, route, club] = await db.batch([
      one('SELECT r2_key, width, height FROM post_photos WHERE post_id = ? ORDER BY position'),
      one(`SELECT pc.body, pc.created_at, pc.is_hidden, u.username FROM post_comments pc LEFT JOIN users u ON u.id = pc.user_id
            WHERE pc.post_id = ? ORDER BY pc.created_at DESC LIMIT 20`),
      one("SELECT brand || ' ' || model AS name FROM motorcycles WHERE id = (SELECT motorcycle_id FROM posts WHERE id = ?)"),
      one('SELECT title FROM routes WHERE id = (SELECT route_id FROM posts WHERE id = ?)'),
      one('SELECT name FROM clubs WHERE id = (SELECT club_id FROM posts WHERE id = ?)'),
    ])
    const origin = new URL(c.req.url).origin
    extra.photos = await Promise.all(
      (photos.results as { r2_key: string }[]).map(async (p) => ({ ...p, url: await mediaUrl(c.env, origin, p.r2_key) })),
    )
    extra.comments = comments.results
    extra.motorcycle = (moto.results[0] as { name?: string } | undefined)?.name ?? null
    extra.route_title = (route.results[0] as { title?: string } | undefined)?.title ?? null
    extra.club = (club.results[0] as { name?: string } | undefined)?.name ?? null
  } else if (kind === 'routes') {
    const [moto, posts, meetups, tags] = await db.batch([
      one("SELECT brand || ' ' || model AS name FROM motorcycles WHERE id = (SELECT motorcycle_id FROM routes WHERE id = ?)"),
      one('SELECT count(*) AS n FROM posts WHERE route_id = ?'),
      one('SELECT count(*) AS n FROM meetups WHERE route_id = ?'),
      one("SELECT group_concat(tag, ', ') AS tags FROM route_tags WHERE route_id = ?"),
    ])
    extra.motorcycle = (moto.results[0] as { name?: string } | undefined)?.name ?? null
    extra.used_in_posts = (posts.results[0] as { n: number }).n
    extra.used_in_meetups = (meetups.results[0] as { n: number }).n
    extra.tags = (tags.results[0] as { tags?: string } | undefined)?.tags ?? null
  } else {
    const [attendees, comments, route, club] = await db.batch([
      one(`SELECT u.username, u.display_name, a.response FROM meetup_attendees a JOIN users u ON u.id = a.user_id
            WHERE a.meetup_id = ? ORDER BY a.updated_at LIMIT 100`),
      one(`SELECT mc.body, mc.created_at, mc.is_hidden, u.username FROM meetup_comments mc LEFT JOIN users u ON u.id = mc.user_id
            WHERE mc.meetup_id = ? ORDER BY mc.created_at DESC LIMIT 20`),
      one('SELECT title FROM routes WHERE id = (SELECT route_id FROM meetups WHERE id = ?)'),
      one('SELECT name FROM clubs WHERE id = (SELECT club_id FROM meetups WHERE id = ?)'),
    ])
    extra.attendees = attendees.results
    extra.comments = comments.results
    extra.route_title = (route.results[0] as { title?: string } | undefined)?.title ?? null
    extra.club = (club.results[0] as { name?: string } | undefined)?.name ?? null
  }
  return c.json({ item: row, ...extra })
})

/** Borrar para siempre una ruta, publicación o quedada (con sus fotos y trazado) */
app.delete('/admin/v1/content/:kind/:id', async (c) => {
  const kind = c.req.param('kind')
  const id = c.req.param('id')
  const db = c.env.DB
  if (kind === 'posts') {
    const post = await db.prepare('SELECT user_id FROM posts WHERE id = ?').bind(id).first<{ user_id: string }>()
    if (!post) return c.json(err('NOT_FOUND', 'No existe.'), 404)
    const photos = await db.prepare('SELECT r2_key FROM post_photos WHERE post_id = ?').bind(id).all<{ r2_key: string }>()
    await db.batch([
      db.prepare('DELETE FROM posts WHERE id = ?').bind(id),
      db.prepare('UPDATE users SET posts_count = max(posts_count - 1, 0) WHERE id = ?').bind(post.user_id),
      db.prepare("DELETE FROM reports WHERE target_type = 'post' AND target_id = ?").bind(id),
    ])
    if (photos.results.length) await c.env.MEDIA.delete(photos.results.map((p) => p.r2_key))
  } else if (kind === 'routes') {
    const r = await db.prepare('SELECT track_key FROM routes WHERE id = ?').bind(id).first<{ track_key: string | null }>()
    if (!r) return c.json(err('NOT_FOUND', 'No existe.'), 404)
    await db.batch([
      db.prepare('DELETE FROM routes WHERE id = ?').bind(id),
      db.prepare("DELETE FROM reports WHERE target_type = 'route' AND target_id = ?").bind(id),
    ])
    // El trazado de un recorrido guardado (rides) es del recorrido: no se borra
    if (r.track_key && !(await db.prepare('SELECT 1 FROM rides WHERE track_key = ? LIMIT 1').bind(r.track_key).first()))
      await c.env.MEDIA.delete(r.track_key)
  } else if (kind === 'meetups') {
    const m = await db.prepare('SELECT started_at, ended_at FROM meetups WHERE id = ?').bind(id).first<{ started_at: number | null; ended_at: number | null }>()
    if (!m) return c.json(err('NOT_FOUND', 'No existe.'), 404)
    if (m.started_at && !m.ended_at) {
      // Cierra el directo: desconecta a los que lo siguen
      try {
        await c.env.MEETUP_LIVE.get(c.env.MEETUP_LIVE.idFromName(id)).fetch('https://live/end', { method: 'POST' })
      } catch (e) {
        console.error('live_end_failed', e)
      }
    }
    await db.batch([
      db.prepare('DELETE FROM meetups WHERE id = ?').bind(id),
      db.prepare("DELETE FROM reports WHERE target_type IN ('meetup') AND target_id = ?").bind(id),
    ])
  } else {
    return c.json(err('BAD_KIND', 'Tipo de contenido desconocido.'), 400)
  }
  return c.json({ ok: true })
})

// ---------- Eliminar un usuario ----------

/** Borra la cuenta en Firebase. true si se borró o ya no existía. */
async function deleteFirebaseUser(env: Bindings, uid: string): Promise<boolean> {
  if (!env.FCM_SERVICE_ACCOUNT) return false
  const sa = JSON.parse(env.FCM_SERVICE_ACCOUNT) as { client_email: string; private_key: string; project_id?: string }
  const project = sa.project_id ?? env.FIREBASE_PROJECT_ID
  try {
    const token = await googleAccessToken(sa, 'https://www.googleapis.com/auth/cloud-platform')
    const res = await fetch(`https://identitytoolkit.googleapis.com/v1/projects/${project}/accounts:delete`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ localId: uid }),
    })
    if (res.ok) return true
    const text = await res.text()
    if (text.includes('USER_NOT_FOUND')) return true
    console.error('firebase_delete', res.status, text.slice(0, 300))
    return false
  } catch (e) {
    console.error('firebase_delete', e)
    return false
  }
}

/**
 * Borra la cuenta y todo su contenido (publicaciones, rutas, quedadas, fotos…)
 * y su usuario de Firebase. Podrá volver a registrarse si quiere.
 */
app.delete('/admin/v1/users/:id', async (c) => {
  const db = c.env.DB
  const id = c.req.param('id')
  const u = await db.prepare('SELECT id, firebase_uid, is_admin FROM users WHERE id = ?').bind(id).first<{ id: string; firebase_uid: string; is_admin: number }>()
  if (!u) return c.json(err('NOT_FOUND', 'Ese usuario no existe.'), 404)
  if (u.is_admin) return c.json(err('ADMIN_DELETE', 'No se puede eliminar a un administrador desde el panel.'), 400)
  await db.batch([
    db
      .prepare(
        `UPDATE users SET followers_count = max(followers_count - 1, 0)
         WHERE id IN (SELECT following_id FROM follows WHERE follower_id = ? AND status = 'accepted')`,
      )
      .bind(id),
    db
      .prepare(
        `UPDATE users SET following_count = max(following_count - 1, 0)
         WHERE id IN (SELECT follower_id FROM follows WHERE following_id = ? AND status = 'accepted')`,
      )
      .bind(id),
    db.prepare("DELETE FROM reports WHERE target_type = 'user' AND target_id = ?").bind(id),
    db.prepare('DELETE FROM users WHERE id = ?').bind(id),
  ])
  const firebase = await deleteFirebaseUser(c.env, u.firebase_uid)
  const cleanup = (async () => {
    let cursor: string | undefined
    do {
      const list = await c.env.MEDIA.list({ prefix: `u/${id}/`, cursor })
      if (list.objects.length) await c.env.MEDIA.delete(list.objects.map((o) => o.key))
      cursor = list.truncated ? list.cursor : undefined
    } while (cursor)
  })().catch((e) => console.error('r2_cleanup_failed', e))
  try {
    c.executionCtx.waitUntil(cleanup)
  } catch {
    await cleanup
  }
  return c.json({ ok: true, firebase_deleted: firebase })
})

// ---------- Avisos por correo (Resend) ----------

async function getSetting(db: D1Database, key: string) {
  return (await db.prepare('SELECT value FROM admin_settings WHERE key = ?').bind(key).first<{ value: string }>())?.value ?? null
}

/** Envía un correo con Resend si el panel lo tiene configurado. */
export async function sendAdminEmail(env: Bindings, subject: string, text: string): Promise<string | null> {
  const [to, key] = await Promise.all([getSetting(env.DB, 'email_to'), getSetting(env.DB, 'resend_key')])
  if (!to || !key) return 'Falta configurar el correo en el panel (Ajustes).'
  const from = (await getSetting(env.DB, 'email_from')) || 'MotoVerse <onboarding@resend.dev>'
  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ from, to: [to], subject, text }),
  })
  if (res.ok) return null
  const body = await res.text()
  console.error('resend', res.status, body.slice(0, 300))
  try {
    return `Resend respondió ${res.status}: ${(JSON.parse(body) as { message?: string }).message ?? body.slice(0, 200)}`
  } catch {
    return `Resend respondió ${res.status}.`
  }
}

app.get('/admin/v1/settings/email', async (c) => {
  const db = c.env.DB
  const [to, key, notify] = await Promise.all([getSetting(db, 'email_to'), getSetting(db, 'resend_key'), getSetting(db, 'email_suggestions')])
  return c.json({ email_to: to, has_key: !!key, suggestions: notify !== '0' })
})

app.put('/admin/v1/settings/email', async (c) => {
  const b = await c.req
    .json<{ email_to?: string | null; resend_key?: string | null; suggestions?: boolean }>()
    .catch(() => ({}) as { email_to?: string | null; resend_key?: string | null; suggestions?: boolean })
  const db = c.env.DB
  const stmts = []
  if (b.email_to !== undefined) {
    const to = (b.email_to ?? '').trim()
    if (to && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(to)) return c.json(err('BAD_EMAIL', 'Ese correo no parece válido.'), 400)
    stmts.push(
      to
        ? db.prepare('INSERT OR REPLACE INTO admin_settings (key, value) VALUES (?, ?)').bind('email_to', to)
        : db.prepare("DELETE FROM admin_settings WHERE key = 'email_to'"),
    )
  }
  if (b.resend_key !== undefined) {
    const k = (b.resend_key ?? '').trim()
    if (k && !k.startsWith('re_')) return c.json(err('BAD_KEY', 'La clave de Resend empieza por «re_».'), 400)
    stmts.push(
      k
        ? db.prepare('INSERT OR REPLACE INTO admin_settings (key, value) VALUES (?, ?)').bind('resend_key', k)
        : db.prepare("DELETE FROM admin_settings WHERE key = 'resend_key'"),
    )
  }
  if (b.suggestions !== undefined) {
    stmts.push(db.prepare('INSERT OR REPLACE INTO admin_settings (key, value) VALUES (?, ?)').bind('email_suggestions', b.suggestions ? '1' : '0'))
  }
  if (stmts.length) await db.batch(stmts)
  return c.json({ ok: true })
})

app.post('/admin/v1/settings/email/test', async (c) => {
  const e = await sendAdminEmail(c.env, 'MotoVerse · correo de prueba', 'Si lees esto, los avisos del panel de administración ya te llegan por correo.')
  if (e) return c.json(err('EMAIL_FAILED', e), 400)
  return c.json({ ok: true })
})

/** Aviso por correo de una sugerencia nueva (si está activado) */
export async function emailSuggestion(env: Bindings, s: { category: string; body: string; app_version?: string | null; user_id: string }) {
  if ((await getSetting(env.DB, 'email_suggestions')) === '0') return
  const u = await env.DB.prepare('SELECT username, display_name FROM users WHERE id = ?').bind(s.user_id).first<{ username: string; display_name: string }>()
  const label = s.category === 'bug' ? 'Fallo' : s.category === 'other' ? 'Otro' : 'Idea'
  const who = u ? `${u.display_name} (@${u.username})` : 'Usuario'
  const e = await sendAdminEmail(
    env,
    `MotoVerse · ${label}: ${s.body.replace(/\s+/g, ' ').slice(0, 60)}`,
    `${label} enviada por ${who}${s.app_version ? ` desde la app ${s.app_version}` : ''}:\n\n${s.body}\n\nPuedes verla y marcarla como leída en el panel → Administrador → Sugerencias.`,
  )
  if (e) console.error('suggestion_email', e)
}

export default app

/** Cron diario: guarda la foto de usuarios del día anterior (UTC). */
export async function snapshotUsers(env: Bindings) {
  const db = env.DB
  const end = Math.floor(Date.now() / 86400000) * 86400 // hoy a las 00:00 UTC
  const start = end - 86400
  const day = new Date(start * 1000).toISOString().slice(0, 10)
  await db
    .prepare(
      `INSERT OR REPLACE INTO stats_daily (day, total_users, active_1d, active_15d, new_users)
       SELECT ?1,
              COUNT(*),
              COALESCE(SUM(last_active_at >= ?2), 0),
              COALESCE(SUM(last_active_at >= ?3 - ${ACTIVE_S}), 0),
              COALESCE(SUM(created_at >= ?2), 0)
         FROM users WHERE created_at < ?3`,
    )
    .bind(day, start, end)
    .run()
}
