import { createRoute, z } from '@hono/zod-openapi'
import type { AppEnv } from '../env'
import { ApiError, badRequest } from '../lib/errors'
import { today, uuidv7 } from '../lib/ids'
import { extFor, keyPrefix, presignUpload, UPLOAD_PURPOSES, UPLOAD_URL_TTL_S, type UploadPurpose } from '../lib/media'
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
export type { AppEnv }
