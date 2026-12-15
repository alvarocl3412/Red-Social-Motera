import { Hono } from 'hono'
import type { AppEnv, Bindings } from '../env'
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
