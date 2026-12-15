import { badRequest } from './errors'

/** Cursor opaco: base64url de un JSON con la posición de la última fila devuelta */
export function encodeCursor(value: Record<string, unknown>): string {
  const json = JSON.stringify(value)
  return btoa(String.fromCharCode(...new TextEncoder().encode(json)))
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/, '')
}

export function decodeCursor<T = Record<string, any>>(cursor?: string | null): T | null {
  if (!cursor) return null
  try {
    const b64 = cursor.replace(/-/g, '+').replace(/_/g, '/')
    const bin = atob(b64)
    const json = new TextDecoder().decode(Uint8Array.from(bin, (ch) => ch.charCodeAt(0)))
    return JSON.parse(json) as T
  } catch {
    throw badRequest('INVALID_CURSOR', 'El cursor no es válido.')
  }
}

/**
 * Recorta a `limit` filas (se piden limit + 1 para saber si hay más) y genera next_cursor.
 */
export function page<T extends Record<string, any>>(rows: T[], limit: number, cursorOf: (row: T) => Record<string, unknown>) {
  const hasMore = rows.length > limit
  const items = hasMore ? rows.slice(0, limit) : rows
  const next_cursor = hasMore ? encodeCursor(cursorOf(items[items.length - 1])) : null
  return { items, next_cursor }
}
