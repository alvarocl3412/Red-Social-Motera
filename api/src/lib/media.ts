import { AwsClient } from 'aws4fetch'
import type { Bindings } from '../env'
import { ApiError, badRequest } from './errors'

export const UPLOAD_PURPOSES = {
  avatar: { types: ['image/jpeg', 'image/webp'], maxBytes: 2 * 1024 * 1024 },
  post_photo: { types: ['image/jpeg', 'image/webp'], maxBytes: 2 * 1024 * 1024 },
  motorcycle_photo: { types: ['image/jpeg', 'image/webp'], maxBytes: 2 * 1024 * 1024 },
  club_logo: { types: ['image/jpeg', 'image/webp'], maxBytes: 2 * 1024 * 1024 },
  message_image: { types: ['image/jpeg', 'image/webp'], maxBytes: 2 * 1024 * 1024 },
  story: { types: ['image/jpeg', 'image/webp', 'image/png', 'video/mp4'], maxBytes: 20 * 1024 * 1024 },
  track: { types: ['application/json', 'application/gpx+xml'], maxBytes: 5 * 1024 * 1024 },
} as const

export type UploadPurpose = keyof typeof UPLOAD_PURPOSES

const EXT: Record<string, string> = {
  'image/jpeg': 'jpg',
  'image/webp': 'webp',
  'image/png': 'png',
  'video/mp4': 'mp4',
  'application/json': 'json',
  'application/gpx+xml': 'gpx',
}

export const UPLOAD_URL_TTL_S = 300 // 5 minutos
export const READ_URL_TTL_S = 3600 // 1 hora

export const extFor = (contentType: string) => EXT[contentType] ?? 'bin'

/** Las claves de R2 siempre empiezan por u/<userId>/<purpose>/ */
export const keyPrefix = (userId: string, purpose: UploadPurpose) => `u/${userId}/${purpose}/`

function hasS3Credentials(env: Bindings) {
  return Boolean(env.R2_ACCOUNT_ID && env.R2_ACCESS_KEY_ID && env.R2_SECRET_ACCESS_KEY)
}

function client(env: Bindings) {
  return new AwsClient({
    accessKeyId: env.R2_ACCESS_KEY_ID!,
    secretAccessKey: env.R2_SECRET_ACCESS_KEY!,
    service: 's3',
    region: 'auto',
  })
}

function objectUrl(env: Bindings, key: string) {
  const path = key.split('/').map(encodeURIComponent).join('/')
  return new URL(`https://${env.R2_ACCOUNT_ID}.r2.cloudflarestorage.com/${env.R2_BUCKET_NAME}/${path}`)
}

/** Enlace firmado para subir un fichero directamente a R2 (solo ese tipo de contenido). */
export async function presignUpload(env: Bindings, origin: string, key: string, contentType: string) {
  if (!hasS3Credentials(env)) {
    if (env.DEV_AUTH !== 'true') throw new ApiError(503, 'MEDIA_DISABLED', 'La subida de fotos aún no está activada.')
    return { url: `${origin}/dev-media/${key}`, method: 'PUT' as const, headers: { 'Content-Type': contentType } }
  }
  const url = objectUrl(env, key)
  url.searchParams.set('X-Amz-Expires', String(UPLOAD_URL_TTL_S))
  const signed = await client(env).sign(new Request(url, { method: 'PUT', headers: { 'Content-Type': contentType } }), {
    aws: { signQuery: true, allHeaders: true },
  })
  return { url: signed.url, method: 'PUT' as const, headers: { 'Content-Type': contentType } }
}

/** Enlace firmado de lectura (1 hora). Las fotos nunca son públicas para siempre. */
export async function mediaUrl(env: Bindings, origin: string, key: string | null | undefined): Promise<string | null> {
  if (!key) return null
  if (!hasS3Credentials(env)) return `${origin}/dev-media/${key}`
  const url = objectUrl(env, key)
  url.searchParams.set('X-Amz-Expires', String(READ_URL_TTL_S))
  const signed = await client(env).sign(new Request(url, { method: 'GET' }), { aws: { signQuery: true } })
  return signed.url
}

/**
 * Comprueba que una clave de R2 pertenece al usuario, es del tipo esperado y el fichero existe.
 */
export async function assertOwnMedia(env: Bindings, userId: string, key: string, purposes: UploadPurpose[]) {
  if (!purposes.some((p) => key.startsWith(keyPrefix(userId, p))) || key.includes('..')) {
    throw badRequest('INVALID_MEDIA_KEY', 'El fichero no es tuyo o no es del tipo correcto.', { key })
  }
  const head = await env.MEDIA.head(key)
  if (!head) throw badRequest('MEDIA_NOT_UPLOADED', 'El fichero todavía no se ha subido.', { key })
  return head
}
