import { Hono } from 'hono'
import type { AppEnv, Bindings } from '../env'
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
