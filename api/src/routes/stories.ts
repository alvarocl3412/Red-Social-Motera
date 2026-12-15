import { createRoute, z } from '@hono/zod-openapi'
import { canSeeRoute, loadVisibleUser, relationTo, getUserById } from '../lib/access'
import { badRequest, forbidden, notFound } from '../lib/errors'
import { now, uuidv7 } from '../lib/ids'
import { assertOwnMedia } from '../lib/media'
import { decodeCursor, page } from '../lib/pagination'
import { AUTHOR_COLS, pickAuthor, url, userSummary } from '../lib/present'
import { newRouter } from '../lib/router'
import type { Row } from '../lib/types'
import { auth, body, errors, Id, IdParam, json, MediaKey, noContent, PageQuery, Paginated, Timestamp, UserSummary } from '../schemas/common'

const app = newRouter()
const STORY_TTL_S = 24 * 3600
const STORY_FILTERS = ['normal', 'asfalto', 'atardecer', 'montana', 'vintage', 'intenso'] as const

const Story = z
  .object({
    id: Id,
    media_type: z.enum(['image', 'video']),
    media_url: z.string().nullable(),
    overlay_url: z.string().nullable().openapi({ description: 'Capa PNG transparente (texto, pegatinas, dibujo) para pintar encima' }),
    filter: z.string().nullable().openapi({ description: 'Filtro de color del vídeo (normal, asfalto, atardecer, montana, vintage, intenso)' }),
    duration_s: z.number().nullable(),
    width: z.number().nullable(),
    height: z.number().nullable(),
    place_name: z.string().nullable(),
    route_id: Id.nullable(),
    view_count: z.number().nullable().openapi({ description: 'Solo en mis historias' }),
    seen: z.boolean(),
    created_at: Timestamp,
    expires_at: Timestamp,
  })
  .openapi('Story')

const StoryGroup = z.object({ user: UserSummary, all_seen: z.boolean(), stories: z.array(Story) }).openapi('StoryGroup')

const StoryBody = z
  .object({
    media_type: z.enum(['image', 'video']),
    media_key: MediaKey.openapi({ description: 'Subido con /v1/uploads (purpose story)' }),
    overlay_key: MediaKey.nullish().openapi({ description: 'Capa PNG con texto, pegatinas y dibujo (purpose story)' }),
    filter: z.enum(STORY_FILTERS).nullish().openapi({ description: 'Filtro de color que el visor aplica al vídeo' }),
    duration_s: z.number().int().min(1).max(15).nullish().openapi({ description: 'Obligatorio en vídeos: de 1 a 15 segundos' }),
    width: z.number().int().positive().max(10000).nullish(),
    height: z.number().int().positive().max(10000).nullish(),
    place_name: z.string().max(100).nullish(),
    route_id: Id.nullish(),
  })
  .refine((b) => b.media_type === 'image' || b.duration_s, { message: 'Los vídeos necesitan duration_s', path: ['duration_s'] })
  .openapi('StoryBody')

const STORY_SELECT = `SELECT s.*, ${AUTHOR_COLS('a')} FROM stories s JOIN users a ON a.id = s.user_id`

async function presentStories(c: any, rows: Row[], viewerId: string) {
  if (!rows.length) return []
  const ids = rows.map((r) => r.id)
  const seen = await c.env.DB.prepare(`SELECT story_id FROM story_views WHERE viewer_id = ? AND story_id IN (${ids.map(() => '?').join(',')})`)
    .bind(viewerId, ...ids)
    .all()
  const seenSet = new Set((seen.results as Row[]).map((s) => s.story_id))
  return Promise.all(
    rows.map(async (s) => ({
      id: s.id,
      media_type: s.media_type,
      media_url: await url(c, s.media_key),
      overlay_url: s.overlay_key ? await url(c, s.overlay_key) : null,
      filter: s.filter ?? null,
      duration_s: s.duration_s,
      width: s.width,
      height: s.height,
      place_name: s.place_name,
      route_id: s.route_id,
      view_count: s.user_id === viewerId ? s.view_count : null,
      seen: s.user_id === viewerId || seenSet.has(s.id),
      created_at: s.created_at,
      expires_at: s.expires_at,
    })),
  )
}

async function loadStory(c: any, id: string, viewerId: string) {
  const s = await c.env.DB.prepare(`${STORY_SELECT} WHERE s.id = ?`).bind(id).first()
  if (!s) throw notFound()
  if (s.user_id !== viewerId) {
    if (s.is_hidden || s.expires_at <= now()) throw notFound()
    const owner = await getUserById(c.env.DB, s.user_id)
    const rel = await relationTo(c.env.DB, viewerId, owner!)
    if (!rel.canSeeContent) throw notFound()
  }
  return s as Row
}

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/stories',
    tags: ['Historias'],
    summary: 'Subir una historia (foto o vídeo de 1 a 15 s, dura 24 h)',
    security: auth,
    request: { body: body(StoryBody) },
    responses: { 201: json(Story, 'Historia publicada'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const db = c.env.DB
    const head = await assertOwnMedia(c.env, me.id, b.media_key, ['story'])
    const ct = head.httpMetadata?.contentType ?? ''
    if (b.media_type === 'video' && ct && !ct.startsWith('video/')) throw badRequest('MEDIA_TYPE_MISMATCH', 'El fichero no es un vídeo.')
    if (b.media_type === 'image' && ct && !ct.startsWith('image/')) throw badRequest('MEDIA_TYPE_MISMATCH', 'El fichero no es una foto.')
    if (b.overlay_key) {
      if (b.overlay_key === b.media_key) throw badRequest('INVALID_OVERLAY', 'La capa tiene que ser otro fichero.')
      const oh = await assertOwnMedia(c.env, me.id, b.overlay_key, ['story'])
      const oct = oh.httpMetadata?.contentType ?? ''
      if (oct && oct !== 'image/png' && oct !== 'image/webp') throw badRequest('MEDIA_TYPE_MISMATCH', 'La capa tiene que ser una imagen PNG o WebP.')
    }
    if (b.route_id) {
      const route = await db.prepare('SELECT * FROM routes WHERE id = ?').bind(b.route_id).first<Row>()
      if (!route || !(await canSeeRoute(db, me.id, route))) throw badRequest('INVALID_ROUTE', 'Esa ruta no existe o no puedes verla.')
    }
    const id = uuidv7()
    const ts = now()
    await db
      .prepare(
        `INSERT INTO stories (id, user_id, media_type, media_key, overlay_key, filter, duration_s, width, height, place_name, route_id, created_at, expires_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      )
      .bind(id, me.id, b.media_type, b.media_key, b.overlay_key ?? null, b.filter && b.filter !== 'normal' ? b.filter : null, b.media_type === 'video' ? b.duration_s : null, b.width ?? null, b.height ?? null,
        b.place_name ?? null, b.route_id ?? null, ts, ts + STORY_TTL_S)
      .run()
    const [s] = await presentStories(c, [await loadStory(c, id, me.id)], me.id)
    return c.json(s as any, 201)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/stories/feed',
    tags: ['Historias'],
    summary: 'Historias de las últimas 24 h de quien sigo (y las mías), agrupadas por usuario',
    description: 'Primero las mías, luego los usuarios con historias sin ver.',
    security: auth,
    responses: { 200: json(z.object({ items: z.array(StoryGroup) }), 'Historias agrupadas'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const r = await c.env.DB.prepare(
      `${STORY_SELECT}
       WHERE s.expires_at > ?2 AND s.is_hidden = 0
         AND (s.user_id = ?1 OR s.user_id IN (SELECT following_id FROM follows WHERE follower_id = ?1 AND status = 'accepted'))
       ORDER BY s.created_at LIMIT 500`,
    )
      .bind(me.id, now())
      .all<Row>()
    const presented = await presentStories(c, r.results, me.id)
    const groups = new Map<string, { user: any; stories: any[] }>()
    for (let i = 0; i < r.results.length; i++) {
      const row = r.results[i]
      if (!groups.has(row.user_id)) groups.set(row.user_id, { user: await userSummary(c, pickAuthor(row)), stories: [] })
      groups.get(row.user_id)!.stories.push(presented[i])
    }
    const items = [...groups.entries()]
      .map(([uid, g]) => ({ ...g, all_seen: g.stories.every((s) => s.seen), mine: uid === me.id }))
      .sort((a, b) => Number(b.mine) - Number(a.mine) || Number(a.all_seen) - Number(b.all_seen))
      .map(({ mine, ...g }) => g)
    return c.json({ items }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/users/{id}/stories',
    tags: ['Historias'],
    summary: 'Historias activas de un usuario',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(z.object({ items: z.array(Story) }), 'Historias'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { owner, rel } = await loadVisibleUser(c.env.DB, me.id, c.req.valid('param').id)
    if (!rel.canSeeContent) throw forbidden('PRIVATE_ACCOUNT', 'Esta cuenta es privada.')
    const r = await c.env.DB.prepare(`${STORY_SELECT} WHERE s.user_id = ? AND s.expires_at > ? AND (s.is_hidden = 0 OR s.user_id = ?) ORDER BY s.created_at`)
      .bind(owner.id, now(), me.id)
      .all<Row>()
    return c.json({ items: (await presentStories(c, r.results, me.id)) as any[] }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/stories/{id}/view',
    tags: ['Historias'],
    summary: 'Marcar una historia como vista',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const s = await loadStory(c, c.req.valid('param').id, me.id)
    if (s.user_id === me.id) return c.body(null, 204)
    const db = c.env.DB
    const r = await db.prepare('INSERT OR IGNORE INTO story_views (story_id, viewer_id) VALUES (?, ?)').bind(s.id, me.id).run()
    if (r.meta.changes) await db.prepare('UPDATE stories SET view_count = view_count + 1 WHERE id = ?').bind(s.id).run()
    return c.body(null, 204)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/stories/{id}/viewers',
    tags: ['Historias'],
    summary: 'Quién ha visto mi historia',
    security: auth,
    request: { params: IdParam, query: PageQuery },
    responses: { 200: json(Paginated(z.object({ user: UserSummary, viewed_at: Timestamp }), 'StoryViewerPage'), 'Personas que la han visto'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const q = c.req.valid('query')
    const s = await c.env.DB.prepare('SELECT user_id FROM stories WHERE id = ?').bind(id).first<Row>()
    if (!s || s.user_id !== me.id) throw notFound()
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `SELECT ${AUTHOR_COLS('u', 'u_')}, v.viewed_at FROM story_views v JOIN users u ON u.id = v.viewer_id
       WHERE v.story_id = ?1 AND (?2 IS NULL OR v.viewed_at < ?2 OR (v.viewed_at = ?2 AND u.id < ?3))
       ORDER BY v.viewed_at DESC, u.id DESC LIMIT ?4`,
    )
      .bind(id, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.viewed_at, id: row.u_id }))
    const items = await Promise.all(p.items.map(async (v) => ({ user: (await userSummary(c, pickAuthor(v, 'u_')))!, viewed_at: v.viewed_at })))
    return c.json({ items, next_cursor: p.next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/stories/{id}',
    tags: ['Historias'],
    summary: 'Borrar mi historia',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const s = await c.env.DB.prepare('SELECT user_id, media_key, overlay_key FROM stories WHERE id = ?').bind(c.req.valid('param').id).first<Row>()
    if (!s || s.user_id !== me.id) throw notFound()
    await c.env.DB.prepare('DELETE FROM stories WHERE id = ?').bind(c.req.valid('param').id).run()
    await c.env.MEDIA.delete([s.media_key, s.overlay_key].filter(Boolean) as string[])
    return c.body(null, 204)
  },
)

export default app
