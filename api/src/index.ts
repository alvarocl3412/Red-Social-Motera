import { measureStorage } from './lib/storage-cap'
import { closeExpiredMeetups } from './lib/meetup-close'
import { swaggerUI } from '@hono/swagger-ui'
import type { AppEnv, Bindings } from './env'
import { ApiError, fromDbError } from './lib/errors'
import { newRouter } from './lib/router'
import { adminOnly, appCheck, currentUser, firebaseAuth, ipRateLimit, securityHeaders } from './middleware/security'
import account from './routes/account'
import adminPanel, { snapshotUsers } from './routes/admin-panel'
import clubs from './routes/clubs'
import garage from './routes/garage'
import meetups from './routes/meetups'
import messages from './routes/messages'
import moderation from './routes/moderation'
import motoRoutes from './routes/moto-routes'
import notifications from './routes/notifications'
import posts from './routes/posts'
import rides from './routes/rides'
import live from './routes/live'
import share from './routes/share'
import stories from './routes/stories'
import uploads, { registerDevMedia, registerMediaProxy } from './routes/uploads'
import users from './routes/users'

const app = newRouter()

// ---------- Seguridad (en este orden) ----------
app.use('*', securityHeaders)
app.use('/v1/*', appCheck) // 2. App Check
app.use('/v1/*', ipRateLimit) // 3a. límite por IP
app.use('/v1/*', firebaseAuth) // 4. token de Firebase
app.use('/v1/*', currentUser) // 5. usuario registrado y no baneado + 3b. límite por usuario
app.use('/v1/admin/*', adminOnly)

// Swagger solo si SWAGGER_ENABLED=true (en producción, detrás de Cloudflare Access)
const swaggerGuard = async (c: any, next: () => Promise<void>) => {
  if (c.env.SWAGGER_ENABLED !== 'true') return c.notFound()
  await next()
}
app.use('/docs', swaggerGuard)
app.use('/openapi.json', swaggerGuard)

// ---------- Endpoints ----------
// Las rutas fijas (/search, /generate, /feed…) van antes que las de {id}
for (const router of [account, users, garage, uploads, posts, motoRoutes, meetups, notifications, moderation, rides, stories, messages, clubs]) {
  app.route('/', router)
}
registerDevMedia(app)
// Fotos a través de la API (fuera de /v1: el enlace ya va firmado)
registerMediaProxy(app)
// Ubicación en directo (WebSocket) de las quedadas
app.route('/', live)
// Enlaces para compartir (fuera de /v1: sin token ni App Check)
app.route('/', share)
// Panel de administración de escritorio (fuera de /v1: clave propia)
app.route('/', adminPanel)

// ---------- Swagger ----------
app.openAPIRegistry.registerComponent('securitySchemes', 'Bearer', {
  type: 'http',
  scheme: 'bearer',
  bearerFormat: 'JWT',
  description:
    'Token de Firebase Authentication (login con Google). En local, con DEV_AUTH=true, vale "dev:<uid>" (por ejemplo dev:alvaro).',
})

app.doc31('/openapi.json', (c) => ({
  openapi: '3.1.0',
  info: {
    title: 'MotoVerse API',
    version: '0.1.0',
    description:
      'API de MotoVerse, la red social motera.\n\n' +
      '**Autenticación**: cabecera `Authorization: Bearer <token de Firebase>` y, en producción, `X-Firebase-AppCheck: <token>`.\n\n' +
      '**Primer uso**: tras iniciar sesión con Google, llama a `POST /v1/auth/register`.\n\n' +
      '**Errores**: siempre `{ "error": { "code", "message", "details" } }`.\n\n' +
      '**Paginación**: `limit` y `cursor`; la respuesta trae `next_cursor` (null al final).\n\n' +
      '**Búsquedas**: `POST /v1/<recurso>/search` con los filtros en el cuerpo.\n\n' +
      '**Fechas**: segundos Unix.',
  },
  servers: [{ url: new URL(c.req.url).origin }],
}))

app.get('/docs', swaggerUI({ url: '/openapi.json', persistAuthorization: true, title: 'MotoVerse API' }))

app.get('/', (c) => c.redirect(c.env.SWAGGER_ENABLED === 'true' ? '/docs' : '/v1/health'))

// ---------- Errores ----------
app.notFound((c) => c.json({ error: { code: 'NOT_FOUND', message: 'Esta ruta no existe.' } }, 404))

app.onError((err, c) => {
  const apiErr = err instanceof ApiError ? err : fromDbError(err)
  if (apiErr) {
    return c.json({ error: { code: apiErr.code, message: apiErr.message, ...(apiErr.details ? { details: apiErr.details } : {}) } }, apiErr.status)
  }
  const msg = err instanceof Error ? err.message : String(err)
  // Límite diario gratuito de D1 agotado
  if (/limit|quota|exceeded/i.test(msg) && /D1|SQLITE|rows/i.test(msg)) {
    return c.json({ error: { code: 'DAILY_QUOTA', message: 'La app ha llegado a su límite diario. Vuelve a intentarlo más tarde.' } }, 503)
  }
  console.error('unhandled_error', c.req.method, c.req.path, msg)
  return c.json({ error: { code: 'INTERNAL_ERROR', message: 'Algo ha fallado. Inténtalo de nuevo.' } }, 500)
})

// ---------- Limpieza diaria (cron) ----------
async function dailyCleanup(env: Bindings) {
  const db = env.DB
  const nowS = Math.floor(Date.now() / 1000)
  // Historias caducadas: borrar ficheros y filas (por tandas de 500)
  for (;;) {
    const r = await db.prepare('SELECT id, media_key, overlay_key FROM stories WHERE expires_at < ? LIMIT 500').bind(nowS).all<{ id: string; media_key: string; overlay_key: string | null }>()
    if (!r.results.length) break
    await env.MEDIA.delete(r.results.flatMap((s) => (s.overlay_key ? [s.media_key, s.overlay_key] : [s.media_key])))
    await db.prepare(`DELETE FROM stories WHERE id IN (${r.results.map(() => '?').join(',')})`).bind(...r.results.map((s) => s.id)).run()
    if (r.results.length < 500) break
  }
  await db.batch([
    db.prepare('DELETE FROM notifications WHERE created_at < ?').bind(nowS - 90 * 86400),
    db.prepare("DELETE FROM daily_usage WHERE day < date('now', '-7 days')"),
  ])
  // Mide el bucket para el tope de 9,5 GB (lo borrado deja de contar)
  if (env.MEDIA !== noMedia) await measureStorage(env)
}

// Sin bucket R2 (fotos aún no activadas): borrar y listar no hacen nada, subir da 503
const noMedia = {
  head: async () => null,
  get: async () => null,
  list: async () => ({ objects: [], truncated: false, delimitedPrefixes: [] }),
  delete: async () => {},
  put: async () => {
    throw new ApiError(503, 'MEDIA_DISABLED', 'La subida de fotos aún no está activada.')
  },
} as unknown as R2Bucket
const withMedia = (env: Bindings): Bindings => (env.MEDIA ? env : { ...env, MEDIA: noMedia })

const QUARTER_CRON = '*/15 * * * *'

export default {
  fetch: (req: Request, env: Bindings, ctx: ExecutionContext) => app.fetch(req, withMedia(env), ctx),
  scheduled: async (event: ScheduledController, env: Bindings, ctx: ExecutionContext) => {
    // Cada 15 min: cerrar las quedadas pasadas de su duración + 2 h (y dar sus logros)
    ctx.waitUntil(closeExpiredMeetups({ env: withMedia(env), executionCtx: ctx }).catch((e) => console.error('close_meetups', e)))
    if (event.cron === QUARTER_CRON) return
    ctx.waitUntil(dailyCleanup(withMedia(env)))
    ctx.waitUntil(snapshotUsers(env))
  },
} satisfies ExportedHandler<Bindings>

export type { AppEnv }
// Durable Object de la ubicación en directo
export { MeetupLive } from './live/meetup-live'
