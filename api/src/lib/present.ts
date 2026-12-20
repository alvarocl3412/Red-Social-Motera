import type { Context } from 'hono'
import type { AppEnv } from '../env'
import { mediaUrl } from './media'
import type { Row } from './types'

type C = Context<AppEnv>
const origin = (c: C) => new URL(c.req.url).origin

/** La app nueva manda X-Media-Direct: 1 (sabe usar /media si R2 está bloqueado). */
export const url = (c: C, key: string | null | undefined) =>
  mediaUrl(c.env, origin(c), key, c.req.header('X-Media-Direct') === '1')

/** Datos mínimos de un usuario para listas (nunca fecha de nacimiento ni uid de Firebase) */
export async function userSummary(c: C, u: Row | null | undefined) {
  if (!u) return null
  return {
    id: u.id as string,
    username: u.username as string,
    display_name: u.display_name as string,
    avatar_url: await url(c, u.avatar_key),
    is_private: Boolean(u.is_private),
  }
}

/** Columnas con prefijo para unir el autor en una sola consulta */
export const AUTHOR_COLS = (alias: string, prefix = 'author_') =>
  ['id', 'username', 'display_name', 'avatar_key', 'is_private'].map((col) => `${alias}.${col} AS ${prefix}${col}`).join(', ')

export function pickAuthor(row: Row, prefix = 'author_') {
  return {
    id: row[`${prefix}id`],
    username: row[`${prefix}username`],
    display_name: row[`${prefix}display_name`],
    avatar_key: row[`${prefix}avatar_key`],
    is_private: row[`${prefix}is_private`],
  }
}

export const bool = (v: unknown) => Boolean(v)
