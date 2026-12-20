import { createRoute, z } from '@hono/zod-openapi'
import type { AppEnv } from '../env'
import { ApiError, badRequest } from '../lib/errors'
import { today, uuidv7 } from '../lib/ids'
import { extFor, keyPrefix, presignUpload, UPLOAD_PURPOSES, UPLOAD_URL_TTL_S, verifyMediaLink, verifyR2Link, type UploadPurpose } from '../lib/media'
import { newRouter } from '../lib/router'
import { reserveStorage } from '../lib/storage-cap'
import { auth, body, errors, json } from '../schemas/common'

const app = newRouter()

const DAILY_PHOTOS = 60
const DAILY_STORIES = 20

const UploadBody = z
  .object({
    purpose: z.enum(Object.keys(UPLOAD_PURPOSES) as [UploadPurpose, ...UploadPurpose[]]).openapi({ example: 'post_photo' }),
    content_type: z.string().openapi({ example: 'image/jpeg' }),
    size_bytes: z.number().int().positive().openapi({ example: 850000 }),
  })
  .openapi('UploadBody')

const UploadTicket = z
  .object({
    key: z.string().openapi({ description: 'Clave del fichero: se envía después al crear la publicación, moto, historia…' }),
    upload_url: z.string(),
    method: z.literal('PUT'),
    headers: z.record(z.string(), z.string()),
    expires_in: z.number().openapi({ example: UPLOAD_URL_TTL_S }),
  })
  .openapi('UploadTicket')

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/uploads',
    tags: ['Ficheros'],
    summary: 'Pedir un enlace temporal para subir una foto, vídeo o trazado',
    description:
      'Devuelve un enlace PUT a R2 que caduca en 5 minutos y solo acepta el tipo indicado. Fotos: JPEG o WebP hasta 2 MB. ' +
      `Historias: además MP4 hasta 20 MB. Trazados GPS: JSON o GPX hasta 5 MB. Límite diario: ${DAILY_PHOTOS} fotos y ${DAILY_STORIES} historias.`,
    security: auth,
    request: { body: body(UploadBody) },
    responses: { 200: json(UploadTicket, 'Enlace de subida'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const rules = UPLOAD_PURPOSES[b.purpose]
    if (!(rules.types as readonly string[]).includes(b.content_type))
      throw badRequest('INVALID_CONTENT_TYPE', `Tipo no permitido para ${b.purpose}: usa ${rules.types.join(', ')}.`)
    if (b.size_bytes > rules.maxBytes)
      throw badRequest('FILE_TOO_LARGE', `El fichero supera ${Math.round(rules.maxBytes / 1024 / 1024)} MB.`)

    const column = b.purpose === 'story' ? 'stories' : b.purpose === 'track' ? null : 'photos'
    if (column) {
      const max = column === 'stories' ? DAILY_STORIES : DAILY_PHOTOS
      const db = c.env.DB
      const day = today()
      const row = await db
        .prepare(
          `INSERT INTO daily_usage (user_id, day, ${column}) VALUES (?1, ?2, 1)
           ON CONFLICT (user_id, day) DO UPDATE SET ${column} = ${column} + 1
           RETURNING ${column} AS n`,
        )
        .bind(me.id, day)
        .first<{ n: number }>()
      if ((row?.n ?? 0) > max) throw new ApiError(429, 'DAILY_LIMIT', `Has llegado al máximo diario (${max}). Vuelve mañana.`)
    }

    const key = `${keyPrefix(me.id, b.purpose)}${uuidv7()}.${extFor(b.content_type)}`
    const signed = await presignUpload(c.env, new URL(c.req.url).origin, key, b.content_type)
    // Tope de 9,5 GB del bucket (plan gratis de R2)
    await reserveStorage(c.env, b.size_bytes)
    return c.json({ key, upload_url: signed.url, method: 'PUT' as const, headers: signed.headers, expires_in: UPLOAD_URL_TTL_S }, 200)
  },
)

export default app

/**
 * Solo en local (DEV_AUTH=true y sin credenciales de R2): sube y sirve ficheros a través del Worker
 * para poder probar sin configurar R2. En producción estas rutas responden 404.
 */
export function registerDevMedia(router: ReturnType<typeof newRouter>) {
  router.put('/dev-media/*', async (c) => {
    if (c.env.DEV_AUTH !== 'true') return c.notFound()
    const key = c.req.path.replace('/dev-media/', '')
    await c.env.MEDIA.put(decodeURIComponent(key), c.req.raw.body, {
      httpMetadata: { contentType: c.req.header('Content-Type') ?? 'application/octet-stream' },
    })
    return c.body(null, 200)
  })
  router.get('/dev-media/*', async (c) => {
    if (c.env.DEV_AUTH !== 'true') return c.notFound()
    const obj = await c.env.MEDIA.get(decodeURIComponent(c.req.path.replace('/dev-media/', '')))
    if (!obj) return c.notFound()
    return new Response(obj.body, { headers: { 'Content-Type': obj.httpMetadata?.contentType ?? 'application/octet-stream' } })
  })
}

/** Fotos y vídeos servidos por la API (enlace firmado de mediaUrl). Fuera de /v1: sin token. */
export function registerMediaProxy(router: ReturnType<typeof newRouter>) {
  router.on(['GET', 'HEAD'], '/media/*', async (c) => {
    const key = c.req.path.replace('/media/', '').split('/').map(decodeURIComponent).join('/')
    const q = c.req.query()
    const ok = q['X-Amz-Signature']
      ? await verifyR2Link(c.env, key, q)
      : await verifyMediaLink(c.env, key, q.e, q.s)
    if (!ok) {
      return c.json({ error: { code: 'MEDIA_LINK_INVALID', message: 'Enlace caducado o no válido.' } }, 403)
    }
    const req = c.req.raw
    const obj = await c.env.MEDIA.get(key, { range: req.headers, onlyIf: req.headers })
    if (!obj) return c.json({ error: { code: 'NOT_FOUND', message: 'No existe.' } }, 404)
    const headers = new Headers()
    obj.writeHttpMetadata(headers)
    headers.set('ETag', obj.httpEtag)
    headers.set('Accept-Ranges', 'bytes')
    const left = q['X-Amz-Signature'] ? 600 : Math.max(0, Number(q.e) - Math.floor(Date.now() / 1000))
    headers.set('Cache-Control', `private, max-age=${left}`)
    headers.set('Content-Security-Policy', "default-src 'none'")
    if (!('body' in obj)) return new Response(null, { status: 304, headers })
    const r = obj.range as { offset?: number; length?: number; suffix?: number } | undefined
    if (r && req.headers.has('Range')) {
      const offset = r.suffix != null ? obj.size - r.suffix : (r.offset ?? 0)
      const length = r.suffix ?? r.length ?? obj.size - offset
      headers.set('Content-Range', `bytes ${offset}-${offset + length - 1}/${obj.size}`)
      headers.set('Content-Length', String(length))
      return new Response(c.req.method === 'HEAD' ? null : obj.body, { status: 206, headers })
    }
    headers.set('Content-Length', String(obj.size))
    return new Response(c.req.method === 'HEAD' ? null : obj.body, { status: 200, headers })
  })
}

export type { AppEnv }
