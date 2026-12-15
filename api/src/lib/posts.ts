import type { Context } from 'hono'
import type { AppEnv } from '../env'
import { AUTHOR_COLS, pickAuthor, url, userSummary } from './present'
import type { Row } from './types'

export const POST_SELECT = `SELECT p.*, ${AUTHOR_COLS('a')} FROM posts p JOIN users a ON a.id = p.user_id`

/** Presenta varias publicaciones con 2 consultas extra en total (fotos y mis me gusta) */
export async function presentPosts(c: Context<AppEnv>, rows: Row[], viewerId: string) {
  if (!rows.length) return []
  const db = c.env.DB
  const ids = rows.map((r) => r.id)
  const ph = ids.map(() => '?').join(',')
  const [photos, likes] = await db.batch([
    db.prepare(`SELECT post_id, id, r2_key, width, height, position FROM post_photos WHERE post_id IN (${ph}) ORDER BY position`).bind(...ids),
    db.prepare(`SELECT post_id FROM post_likes WHERE user_id = ? AND post_id IN (${ph})`).bind(viewerId, ...ids),
  ])
  const liked = new Set((likes.results as Row[]).map((l) => l.post_id))
  const byPost = new Map<string, Row[]>()
  for (const p of photos.results as Row[]) byPost.set(p.post_id, [...(byPost.get(p.post_id) ?? []), p])
  return Promise.all(
    rows.map(async (p) => ({
      id: p.id as string,
      author: (await userSummary(c, pickAuthor(p)))!,
      body: p.body as string | null,
      photos: await Promise.all(
        (byPost.get(p.id) ?? []).map(async (f) => ({ id: f.id, url: await url(c, f.r2_key), width: f.width, height: f.height, position: f.position })),
      ),
      motorcycle_id: p.motorcycle_id as string | null,
      route_id: p.route_id as string | null,
      club_id: (p.club_id ?? null) as string | null,
      place: p.place_name || p.place_lat != null ? { name: p.place_name, lat: p.place_lat, lng: p.place_lng } : null,
      like_count: p.like_count as number,
      comment_count: p.comment_count as number,
      liked_by_me: liked.has(p.id),
      created_at: p.created_at as number,
      updated_at: p.updated_at as number,
    })),
  )
}
