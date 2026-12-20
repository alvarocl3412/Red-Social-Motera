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
export const READ_URL_TTL_S = 3600 // 1 hora como mínimo

/**
 * Los enlaces de lectura se firman con la hora en punto y valen 2 horas: así,
 * durante toda esa hora la misma foto tiene siempre el mismo enlace y el móvil
 * puede reutilizar la que ya descargó en vez de bajarla otra vez.
 */
const READ_URL_WINDOW_S = 3600

function readUrlDatetime(nowMs = Date.now()) {
  const start = Math.floor(nowMs / 1000 / READ_URL_WINDOW_S) * READ_URL_WINDOW_S
  return new Date(start * 1000).toISOString().replace(/[:-]|\.\d{3}/g, '')
}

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

// ---------- Fotos servidas por la propia API ----------
// Algunas operadoras españolas bloquean IPs de Cloudflare (r2.cloudflarestorage.com)
// durante el fútbol. Por eso el móvil pide las fotos a la API (/media/...), que las
// lee de R2 por dentro. El enlace va firmado con HMAC y caduca como el de R2.

const enc = new TextEncoder()

function b64url(bytes: ArrayBuffer) {
  let s = ''
  for (const b of new Uint8Array(bytes)) s += String.fromCharCode(b)
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}

async function hmacKey(secret: string) {
  return crypto.subtle.importKey('raw', enc.encode(`media:${secret}`), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'])
}

async function mediaSignature(secret: string, key: string, exp: number) {
  return b64url(await crypto.subtle.sign('HMAC', await hmacKey(secret), enc.encode(`${key}\n${exp}`)))
}

/** Clave usada para firmar los enlaces /media (la secreta de R2: ya existe en producción). */
function mediaSecret(env: Bindings) {
  return env.R2_SECRET_ACCESS_KEY ?? null
}

/** Comprueba el enlace /media/<key>?e=&s=. Devuelve la clave de R2 si vale. */
export async function verifyMediaLink(env: Bindings, key: string, e: string | undefined, s: string | undefined) {
  const secret = mediaSecret(env)
  const exp = Number(e)
  if (!secret || !s || !Number.isInteger(exp) || exp * 1000 < Date.now() || key.includes('..')) return false
  const expected = await mediaSignature(secret, key, exp)
  if (expected.length !== s.length) return false
  let diff = 0
  for (let i = 0; i < s.length; i++) diff |= expected.charCodeAt(i) ^ s.charCodeAt(i)
  return diff === 0
}

/**
 * Comprueba un enlace firmado de R2 que el móvil reenvía a /media porque R2 está
 * bloqueado: se vuelve a firmar con la misma fecha y se compara la firma.
 */
export async function verifyR2Link(env: Bindings, key: string, query: Record<string, string>) {
  if (!hasS3Credentials(env) || key.includes('..')) return false
  const date = query['X-Amz-Date'] ?? ''
  const expires = Number(query['X-Amz-Expires'])
  const given = query['X-Amz-Signature'] ?? ''
  const m = /^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z$/.exec(date)
  if (!m || !Number.isInteger(expires) || expires <= 0 || expires > 7 * 24 * 3600 || !given) return false
  const start = Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6])
  if (start + expires * 1000 < Date.now()) return false
  const url = objectUrl(env, key)
  url.searchParams.set('X-Amz-Expires', String(expires))
  const signed = new URL((await client(env).sign(new Request(url, { method: 'GET' }), { aws: { signQuery: true, datetime: date } })).url)
  const expected = signed.searchParams.get('X-Amz-Signature') ?? ''
  if (expected.length !== given.length) return false
  let diff = 0
  for (let i = 0; i < given.length; i++) diff |= expected.charCodeAt(i) ^ given.charCodeAt(i)
  return diff === 0
}

/**
 * Enlace firmado de lectura (entre 1 y 2 horas). Las fotos nunca son públicas para siempre.
 * [direct]: la app sabe pasarse a /media si R2 está bloqueado, así que recibe el enlace
 * de R2 (no gasta peticiones del Worker). Las apps antiguas reciben siempre el de /media.
 */
export async function mediaUrl(
  env: Bindings,
  origin: string,
  key: string | null | undefined,
  direct = false,
): Promise<string | null> {
  if (!key) return null
  if (!hasS3Credentials(env)) return `${origin}/dev-media/${key}`
  if (!direct && env.MEDIA_DIRECT_R2 !== 'true') {
    const start = Math.floor(Date.now() / 1000 / READ_URL_WINDOW_S) * READ_URL_WINDOW_S
    const exp = start + READ_URL_WINDOW_S + READ_URL_TTL_S
    const path = key.split('/').map(encodeURIComponent).join('/')
    return `${origin}/media/${path}?e=${exp}&s=${await mediaSignature(mediaSecret(env)!, key, exp)}`
  }
  const url = objectUrl(env, key)
  url.searchParams.set('X-Amz-Expires', String(READ_URL_TTL_S + READ_URL_WINDOW_S))
  const signed = await client(env).sign(new Request(url, { method: 'GET' }), {
    aws: { signQuery: true, datetime: readUrlDatetime() },
  })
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
  // El enlace de subida no limita el tamaño: se mira lo que de verdad se subió
  const purpose = purposes.find((p) => key.startsWith(keyPrefix(userId, p)))!
  const max = UPLOAD_PURPOSES[purpose].maxBytes
  if (head.size > max) {
    await env.MEDIA.delete(key)
    throw badRequest('FILE_TOO_LARGE', `El fichero supera ${Math.round(max / 1024 / 1024)} MB.`, { key })
  }
  return head
}
