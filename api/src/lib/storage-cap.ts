import { ApiError } from './errors'
import type { Bindings } from '../env'

/** Tope del bucket: 9,5 GB, por debajo de los 10 GB gratis de R2. */
export const STORAGE_CAP_BYTES = 9.5 * 1024 ** 3

/** Mide el tamaño real del bucket (suma de todos los ficheros) y lo guarda. */
export async function measureStorage(env: Bindings): Promise<number> {
  let total = 0
  let cursor: string | undefined
  do {
    const page = await env.MEDIA.list({ cursor, limit: 1000 })
    for (const o of page.objects) total += o.size
    cursor = page.truncated ? page.cursor : undefined
  } while (cursor)
  await env.DB.prepare('UPDATE storage_usage SET measured_bytes = ?, pending_bytes = 0, measured_at = unixepoch() WHERE id = 1')
    .bind(total)
    .run()
  return total
}

async function tryReserve(db: D1Database, bytes: number) {
  const row = await db
    .prepare(
      `UPDATE storage_usage SET pending_bytes = pending_bytes + ?1
       WHERE id = 1 AND measured_bytes + pending_bytes + ?1 <= ?2
       RETURNING measured_at`,
    )
    .bind(bytes, STORAGE_CAP_BYTES)
    .first<{ measured_at: number | null }>()
  return row != null
}

/**
 * Reserva sitio para una subida. Si no cabe, vuelve a medir el bucket (por si
 * se borraron ficheros desde la última medición, como mucho una vez por hora)
 * y, si sigue sin caber, lanza 507 STORAGE_FULL.
 */
export async function reserveStorage(env: Bindings, bytes: number) {
  const db = env.DB
  if (await tryReserve(db, bytes)) return
  const last = await db.prepare('SELECT measured_at FROM storage_usage WHERE id = 1').first<{ measured_at: number | null }>()
  const stale = !last?.measured_at || last.measured_at < Math.floor(Date.now() / 1000) - 3600
  if (stale) {
    await measureStorage(env)
    if (await tryReserve(db, bytes)) return
  }
  throw new ApiError(507, 'STORAGE_FULL', 'El almacenamiento de fotos de MotoVerse está lleno. De momento no se pueden subir más fotos ni rutas.')
}
