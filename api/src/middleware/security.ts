import { createMiddleware } from 'hono/factory'
import type { AppEnv } from '../env'
import { ApiError, forbidden, unauthorized } from '../lib/errors'
import { verifyAppCheckToken, verifyIdToken } from '../lib/firebase'
import type { UserRow } from '../lib/types'

const PUBLIC_PATHS = new Set(['/v1/health'])
const NO_PROFILE_PATHS = new Set(['/v1/health', '/v1/auth/register', '/v1/provinces', '/v1/tags'])

/** Rutas que crean contenido: límite más estricto (10 por minuto por usuario) */
const WRITE_LIMITED = [
  /^\/v1\/posts$/,
  /^\/v1\/posts\/[^/]+\/comments$/,
  /^\/v1\/meetups$/,
  /^\/v1\/meetups\/[^/]+\/comments$/,
  /^\/v1\/stories$/,
  /^\/v1\/conversations(\/[^/]+\/messages)?$/,
  /^\/v1\/reports$/,
  /^\/v1\/clubs$/,
  /^\/v1\/routes\/generate$/,
]

const clientIp = (c: { req: { header: (n: string) => string | undefined } }) =>
  c.req.header('CF-Connecting-IP') ?? 'local'

/** 2. Firebase App Check: solo la app oficial puede llamar a la API */
export const appCheck = createMiddleware<AppEnv>(async (c, next) => {
  if (PUBLIC_PATHS.has(c.req.path) || c.env.APP_CHECK_REQUIRED !== 'true') return next()
  const token = c.req.header('X-Firebase-AppCheck')
  if (!token) throw unauthorized('Falta el token de App Check.')
  await verifyAppCheckToken(token, c.env)
  await next()
})

/** 3a. Límite de peticiones por IP (antes de verificar nada caro) */
export const ipRateLimit = createMiddleware<AppEnv>(async (c, next) => {
  if (c.env.RL_IP && c.env.RATE_LIMIT_ENABLED !== 'false') {
    const { success } = await c.env.RL_IP.limit({ key: `ip:${clientIp(c)}` })
    if (!success) throw new ApiError(429, 'RATE_LIMITED', 'Demasiadas peticiones. Espera un minuto.')
  }
  await next()
})

/** 4. Token de Firebase (login con Google) */
export const firebaseAuth = createMiddleware<AppEnv>(async (c, next) => {
  if (PUBLIC_PATHS.has(c.req.path)) return next()
  const header = c.req.header('Authorization') ?? ''
  const match = /^Bearer (.+)$/.exec(header)
  if (!match) throw unauthorized()
  const identity = await verifyIdToken(match[1].trim(), c.env)
  c.set('firebaseUid', identity.uid)
  await next()
})

/** 5. Usuario registrado y no baneado. 3b. Límite por usuario. */
export const currentUser = createMiddleware<AppEnv>(async (c, next) => {
  if (NO_PROFILE_PATHS.has(c.req.path)) return next()
  const uid = c.get('firebaseUid')
  const user = await c.env.DB.prepare('SELECT * FROM users WHERE firebase_uid = ?').bind(uid).first<UserRow>()
  if (!user) {
    const deleted = await c.env.DB.prepare('SELECT 1 FROM deleted_banned_accounts WHERE firebase_uid = ?').bind(uid).first()
    if (deleted) throw forbidden('ACCOUNT_DELETED', 'Esta cuenta fue eliminada por incumplir las normas.')
    throw forbidden('NOT_REGISTERED', 'Completa tu registro con POST /v1/auth/register.')
  }
  const nowS = Math.floor(Date.now() / 1000)
  if (user.banned_until && user.banned_until > nowS) {
    const until = new Date(user.banned_until * 1000).toLocaleDateString('es-ES', { timeZone: 'Europe/Madrid' })
    throw forbidden('USER_BANNED', `Tu cuenta está suspendida hasta el ${until}.`, {
      banned_until: user.banned_until,
      ban_number: user.ban_count,
    })
  }
  c.set('user', user)

  // Última actividad, para el panel de administración. Como mucho una
  // escritura cada 2 minutos por persona, y sin hacer esperar a la respuesta.
  if (!user.last_active_at || nowS - user.last_active_at >= 120) {
    const write = c.env.DB.prepare('UPDATE users SET last_active_at = ? WHERE id = ?').bind(nowS, user.id).run().catch(() => {})
    try {
      c.executionCtx.waitUntil(write)
    } catch {
      await write // sin contexto de ejecución (tests)
    }
  }

  if (c.env.RL_USER && c.env.RATE_LIMIT_ENABLED !== 'false') {
    const { success } = await c.env.RL_USER.limit({ key: `u:${user.id}` })
    if (!success) throw new ApiError(429, 'RATE_LIMITED', 'Demasiadas peticiones. Espera un minuto.')
  }
  if (c.env.RL_WRITE && c.env.RATE_LIMIT_ENABLED !== 'false' && c.req.method === 'POST' && WRITE_LIMITED.some((r) => r.test(c.req.path))) {
    const { success } = await c.env.RL_WRITE.limit({ key: `w:${user.id}` })
    if (!success) throw new ApiError(429, 'RATE_LIMITED', 'Estás publicando muy rápido. Espera un minuto.')
  }
  await next()
})

/** Solo administradores (users.is_admin = 1) */
export const adminOnly = createMiddleware<AppEnv>(async (c, next) => {
  if (!c.get('user')?.is_admin) throw forbidden('ADMIN_ONLY', 'Solo para administradores.')
  await next()
})

/** Cabeceras de seguridad en todas las respuestas */
export const securityHeaders = createMiddleware<AppEnv>(async (c, next) => {
  await next()
  // WebSocket aceptado (ubicación en directo): la respuesta 101 no se toca
  if (c.res.status === 101) return
  c.header('X-Content-Type-Options', 'nosniff')
  c.header('X-Frame-Options', 'DENY')
  c.header('Referrer-Policy', 'no-referrer')
  c.header('Strict-Transport-Security', 'max-age=31536000; includeSubDomains')
  if (!c.req.path.startsWith('/docs')) {
    // Las páginas de compartir (/r, /p, /m) ponen las suyas
    if (!c.res.headers.has('Cache-Control')) c.header('Cache-Control', 'no-store')
    if (!c.res.headers.has('Content-Security-Policy')) c.header('Content-Security-Policy', "default-src 'none'; frame-ancestors 'none'")
  }
})
