import { createRoute, z } from '@hono/zod-openapi'
import { canSeePost, canSeeRoute, clubRole, loadVisibleUser } from '../lib/access'
import { checkAchievements } from '../lib/achievements'
import { badRequest, forbidden, notFound } from '../lib/errors'
import { now, uuidv7 } from '../lib/ids'
import { assertOwnMedia } from '../lib/media'
import { notify } from '../lib/notify'
import { decodeCursor, encodeCursor, page } from '../lib/pagination'
import { POST_SELECT, presentPosts } from '../lib/posts'
import { AUTHOR_COLS, pickAuthor, userSummary } from '../lib/present'
import { newRouter } from '../lib/router'
import type { Row } from '../lib/types'
import { auth, body, errors, IdParam, json, noContent, PageQuery, Paginated } from '../schemas/common'
import { findNearbyMeetups, Meetup, presentMeetups } from './meetups'
import { Comment, CommentBody, CreatePostBody, Post, UpdatePostBody } from '../schemas/posts'

const app = newRouter()
const FEED_WINDOW_S = 30 * 86400
const FEED_MEETUP_RADIUS_KM = 50
const FEED_MEETUPS_MAX = 3

const FeedQuery = PageQuery.extend({
  lat: z.coerce.number().min(-90).max(90).optional().openapi({ param: { name: 'lat', in: 'query' }, description: 'Latitud actual del móvil (GPS)', example: 43.35 }),
  lng: z.coerce.number().min(-180).max(180).optional().openapi({ param: { name: 'lng', in: 'query' }, description: 'Longitud actual del móvil (GPS)', example: -4.05 }),
}).refine((q) => (q.lat === undefined) === (q.lng === undefined), { message: 'lat y lng van juntos', path: ['lat'] })

const FeedItem = z
  .object({
    kind: z.enum(['post', 'meetup']),
    post: Post.nullable(),
    meetup: Meetup.nullable(),
  })
  .openapi('FeedItem')

async function loadPost(c: any, id: string, viewerId: string) {
  const p = await c.env.DB.prepare(`${POST_SELECT} WHERE p.id = ?`).bind(id).first()
  if (!p || !(await canSeePost(c.env.DB, viewerId, p))) throw notFound()
  return p as Row
}

// ---------- Feed ----------
app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/feed',
    tags: ['Publicaciones'],
    summary: 'Mi inicio: primero publicaciones mías y de quien sigo, luego de otros moteros; con quedadas públicas cerca de mí',
    description:
      'Sin las publicaciones de rutas (esas salen en Rutas y en el perfil). De la más nueva a la más antigua. Primero salen las mías y las de quien sigo de los últimos 30 días; ' +
      'cuando se acaban, siguen las de cuentas públicas que no sigo (sin bloqueados) de los últimos 30 días, ' +
      'y después todas las más antiguas (de quien sigo y públicas) por fecha. ' +
      'Si la app manda lat y lng (la ubicación actual del móvil), en la primera página se intercalan hasta 3 quedadas públicas ' +
      `próximas a menos de ${FEED_MEETUP_RADIUS_KM} km, de cualquier usuario, de la más cercana a la más lejana (posiciones 2, 5 y 8).`,
    security: auth,
    request: { query: FeedQuery },
    responses: { 200: json(Paginated(FeedItem, 'FeedPage'), 'Publicaciones y quedadas cercanas'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const q = c.req.valid('query')
    // Las publicaciones de rutas (route_id) no salen en el inicio.
    // Tres tramos, uno detrás de otro, sin repetir ni saltarse ninguna:
    //   'f' = mías y de quien sigo (últimos 30 días)
    //   'o' = de otros moteros con cuenta pública (últimos 30 días)
    //   'r' = el resto, más antiguas, de todos los anteriores por fecha
    const cur = decodeCursor<{ t: number; id: string; ph?: 'f' | 'o' | 'r' }>(q.cursor)
    const since = now() - FEED_WINDOW_S
    const followed = `(p.user_id = ?1 OR p.user_id IN (SELECT following_id FROM follows WHERE follower_id = ?1 AND status = 'accepted'))`
    const publicOther = `(a.is_private = 0
           AND NOT EXISTS (SELECT 1 FROM blocks WHERE (blocker_id = ?1 AND blocked_id = p.user_id) OR (blocker_id = p.user_id AND blocked_id = ?1)))`
    const base = `${POST_SELECT}
       WHERE p.is_hidden = 0 AND p.club_id IS NULL AND p.route_id IS NULL
         AND (?3 IS NULL OR p.created_at < ?3 OR (p.created_at = ?3 AND p.id < ?4))`
    const order = 'ORDER BY p.created_at DESC, p.id DESC LIMIT ?5'
    const phases = [
      { ph: 'f' as const, sql: `${base} AND p.created_at >= ?2 AND ${followed} ${order}` },
      { ph: 'o' as const, sql: `${base} AND p.created_at >= ?2 AND NOT ${followed} AND ${publicOther} ${order}` },
      { ph: 'r' as const, sql: `${base} AND p.created_at < ?2 AND (${followed} OR ${publicOther}) ${order}` },
    ]
    const run = (sql: string, from: { t: number; id: string } | null, n: number) =>
      c.env.DB.prepare(sql).bind(me.id, since, from?.t ?? null, from?.id ?? '', n + 1).all<Row>()
    const key = (row: Row) => ({ t: row.created_at, id: row.id })

    let idx = Math.max(phases.findIndex((x) => x.ph === (cur?.ph ?? 'f')), 0)
    // t = 9e15: empezar el tramo desde el principio
    let from: { t: number; id: string } | null = cur && cur.t < 9e15 ? cur : null
    const rows: Row[] = []
    let next_cursor: string | null = null
    while (idx < phases.length) {
      const need = q.limit - rows.length
      const res = (await run(phases[idx].sql, from, need)).results
      if (res.length > need) {
        rows.push(...res.slice(0, need))
        next_cursor = encodeCursor({ ...key(rows[rows.length - 1]), ph: phases[idx].ph })
        break
      }
      rows.push(...res)
      idx++
      from = null
      if (rows.length >= q.limit) {
        if (idx < phases.length) next_cursor = encodeCursor({ t: 9e15, id: '', ph: phases[idx].ph })
        break
      }
    }

    const items: any[] = (await presentPosts(c, rows, me.id)).map((post) => ({ kind: 'post', post, meetup: null }))
    if (!cur && q.lat !== undefined && q.lng !== undefined) {
      const near = { lat: q.lat, lng: q.lng! }
      const found = await findNearbyMeetups(c, me.id, near, FEED_MEETUP_RADIUS_KM, { publicOnly: true, max: 100 })
      const meetups = await presentMeetups(c, found.slice(0, FEED_MEETUPS_MAX), me.id, near)
      meetups.forEach((meetup, i) => items.splice(Math.min(1 + i * 3, items.length), 0, { kind: 'meetup', post: null, meetup }))
    }
    return c.json({ items, next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/users/{id}/posts',
    tags: ['Publicaciones'],
    summary: 'Publicaciones de un usuario',
    security: auth,
    request: { params: IdParam, query: PageQuery },
    responses: { 200: json(Paginated(Post, 'UserPostPage'), 'Publicaciones'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const q = c.req.valid('query')
    const { rel } = await loadVisibleUser(c.env.DB, me.id, id)
    if (!rel.canSeeContent) throw forbidden('PRIVATE_ACCOUNT', 'Esta cuenta es privada.')
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `${POST_SELECT}
       WHERE p.user_id = ?1 AND p.club_id IS NULL AND (p.is_hidden = 0 OR p.user_id = ?2)
         AND (?3 IS NULL OR p.created_at < ?3 OR (p.created_at = ?3 AND p.id < ?4))
       ORDER BY p.created_at DESC, p.id DESC LIMIT ?5`,
    )
      .bind(id, me.id, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.created_at, id: row.id }))
    return c.json({ items: (await presentPosts(c, p.items, me.id)) as any[], next_cursor: p.next_cursor }, 200)
  },
)

// ---------- CRUD ----------
app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/posts',
    tags: ['Publicaciones'],
    summary: 'Crear una publicación (texto y/o de 1 a 10 fotos; lugar opcional)',
    security: auth,
    request: { body: body(CreatePostBody) },
    responses: { 201: json(Post, 'Publicación creada'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const db = c.env.DB
    if (b.photos.length === 0 && !b.body?.trim())
      throw badRequest('EMPTY_POST', 'Escribe una descripción o añade al menos una foto.')
    const keys = new Set(b.photos.map((p) => p.key))
    if (keys.size !== b.photos.length) throw badRequest('DUPLICATED_PHOTO', 'Hay fotos repetidas.')
    for (const p of b.photos) await assertOwnMedia(c.env, me.id, p.key, ['post_photo'])
    if (b.motorcycle_id && !(await db.prepare('SELECT 1 FROM motorcycles WHERE id = ? AND user_id = ?').bind(b.motorcycle_id, me.id).first()))
      throw badRequest('INVALID_MOTORCYCLE', 'Esa moto no está en tu garaje.')
    if (b.route_id) {
      const route = await db.prepare('SELECT * FROM routes WHERE id = ?').bind(b.route_id).first<Row>()
      if (!route || !(await canSeeRoute(db, me.id, route))) throw badRequest('INVALID_ROUTE', 'Esa ruta no existe o no puedes verla.')
    }
    if (b.club_id && !(await clubRole(db, b.club_id, me.id))) throw forbidden('NOT_CLUB_MEMBER', 'No eres miembro de ese club.')
    const id = uuidv7()
    await db.batch([
      db
        .prepare(
          `INSERT INTO posts (id, user_id, body, motorcycle_id, route_id, club_id, place_name, place_lat, place_lng)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        )
        .bind(id, me.id, b.body ?? null, b.motorcycle_id ?? null, b.route_id ?? null, b.club_id ?? null, b.place_name ?? null, b.place_lat ?? null, b.place_lng ?? null),
      ...b.photos.map((p, i) =>
        db
          .prepare('INSERT INTO post_photos (id, post_id, r2_key, width, height, position) VALUES (?, ?, ?, ?, ?, ?)')
          .bind(uuidv7(), id, p.key, p.width ?? null, p.height ?? null, i),
      ),
      db.prepare('UPDATE users SET posts_count = posts_count + 1 WHERE id = ?').bind(me.id),
    ])
    await checkAchievements(c, me.id)
    const [post] = await presentPosts(c, [await loadPost(c, id, me.id)], me.id)
    return c.json(post as any, 201)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/posts/{id}',
    tags: ['Publicaciones'],
    summary: 'Ver una publicación',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(Post, 'Publicación'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const [post] = await presentPosts(c, [await loadPost(c, c.req.valid('param').id, me.id)], me.id)
    return c.json(post as any, 200)
  },
)

app.openapi(
  createRoute({
    method: 'patch',
    path: '/v1/posts/{id}',
    tags: ['Publicaciones'],
    summary: 'Editar el texto o el lugar de mi publicación (las fotos no se cambian)',
    security: auth,
    request: { params: IdParam, body: body(UpdatePostBody) },
    responses: { 200: json(Post, 'Publicación actualizada'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const b = c.req.valid('json')
    const post = await loadPost(c, id, me.id)
    if (post.user_id !== me.id) throw notFound()
    const cols = ['body', 'place_name', 'place_lat', 'place_lng'] as const
    const present = cols.filter((k) => b[k] !== undefined)
    if (!present.length) throw badRequest('NOTHING_TO_UPDATE', 'No has enviado ningún cambio.')
    await c.env.DB.prepare(`UPDATE posts SET ${present.map((k) => `${k} = ?`).join(', ')}, updated_at = ? WHERE id = ?`)
      .bind(...present.map((k) => b[k] ?? null), now(), id)
      .run()
    const [fresh] = await presentPosts(c, [await loadPost(c, id, me.id)], me.id)
    return c.json(fresh as any, 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/posts/{id}',
    tags: ['Publicaciones'],
    summary: 'Borrar mi publicación',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const db = c.env.DB
    const post = await db.prepare('SELECT user_id FROM posts WHERE id = ?').bind(id).first<Row>()
    if (!post || post.user_id !== me.id) throw notFound()
    const photos = await db.prepare('SELECT r2_key FROM post_photos WHERE post_id = ?').bind(id).all<{ r2_key: string }>()
    await db.batch([
      db.prepare('DELETE FROM posts WHERE id = ?').bind(id),
      db.prepare('UPDATE users SET posts_count = max(posts_count - 1, 0) WHERE id = ?').bind(me.id),
    ])
    if (photos.results.length) await c.env.MEDIA.delete(photos.results.map((p) => p.r2_key))
    return c.body(null, 204)
  },
)

// ---------- Me gusta ----------
app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/posts/{id}/like',
    tags: ['Publicaciones'],
    summary: 'Dar me gusta',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(z.object({ like_count: z.number() }), 'Me gusta guardado'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const db = c.env.DB
    const post = await loadPost(c, id, me.id)
    const r = await db.prepare('INSERT OR IGNORE INTO post_likes (post_id, user_id) VALUES (?, ?)').bind(id, me.id).run()
    if (r.meta.changes) {
      await db.prepare('UPDATE posts SET like_count = like_count + 1 WHERE id = ?').bind(id).run()
      await notify(c, { userId: post.user_id, actorId: me.id, type: 'like', targetType: 'post', targetId: id })
    }
    const n = await db.prepare('SELECT like_count FROM posts WHERE id = ?').bind(id).first<{ like_count: number }>()
    return c.json({ like_count: n!.like_count }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/posts/{id}/like',
    tags: ['Publicaciones'],
    summary: 'Quitar me gusta',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(z.object({ like_count: z.number() }), 'Me gusta quitado'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const db = c.env.DB
    await loadPost(c, id, me.id)
    const r = await db.prepare('DELETE FROM post_likes WHERE post_id = ? AND user_id = ?').bind(id, me.id).run()
    if (r.meta.changes) await db.prepare('UPDATE posts SET like_count = max(like_count - 1, 0) WHERE id = ?').bind(id).run()
    const n = await db.prepare('SELECT like_count FROM posts WHERE id = ?').bind(id).first<{ like_count: number }>()
    return c.json({ like_count: n!.like_count }, 200)
  },
)

// ---------- Comentarios ----------
app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/posts/{id}/comments',
    tags: ['Publicaciones'],
    summary: 'Comentarios de una publicación (del más antiguo al más nuevo)',
    security: auth,
    request: { params: IdParam, query: PageQuery },
    responses: { 200: json(Paginated(Comment, 'CommentPage'), 'Comentarios'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const q = c.req.valid('query')
    await loadPost(c, id, me.id)
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `SELECT cm.id, cm.body, cm.created_at, ${AUTHOR_COLS('a')} FROM post_comments cm JOIN users a ON a.id = cm.user_id
       WHERE cm.post_id = ?1 AND cm.is_hidden = 0
         AND NOT EXISTS (SELECT 1 FROM blocks WHERE (blocker_id = ?2 AND blocked_id = cm.user_id) OR (blocker_id = cm.user_id AND blocked_id = ?2))
         AND (?3 IS NULL OR cm.created_at > ?3 OR (cm.created_at = ?3 AND cm.id > ?4))
       ORDER BY cm.created_at, cm.id LIMIT ?5`,
    )
      .bind(id, me.id, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.created_at, id: row.id }))
    const items = await Promise.all(
      p.items.map(async (cm) => ({ id: cm.id, author: (await userSummary(c, pickAuthor(cm)))!, body: cm.body, created_at: cm.created_at })),
    )
    return c.json({ items, next_cursor: p.next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/posts/{id}/comments',
    tags: ['Publicaciones'],
    summary: 'Comentar una publicación',
    security: auth,
    request: { params: IdParam, body: body(CommentBody) },
    responses: { 201: json(Comment, 'Comentario creado'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const db = c.env.DB
    const post = await loadPost(c, id, me.id)
    const cid = uuidv7()
    const text = c.req.valid('json').body
    await db.batch([
      db.prepare('INSERT INTO post_comments (id, post_id, user_id, body) VALUES (?, ?, ?, ?)').bind(cid, id, me.id, text),
      db.prepare('UPDATE posts SET comment_count = comment_count + 1 WHERE id = ?').bind(id),
    ])
    await notify(c, { userId: post.user_id, actorId: me.id, type: 'comment', targetType: 'post', targetId: id })
    return c.json({ id: cid, author: (await userSummary(c, me))!, body: text, created_at: now() }, 201)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/comments/{id}',
    tags: ['Publicaciones'],
    summary: 'Borrar un comentario (mío o en una publicación mía)',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const db = c.env.DB
    const cm = await db
      .prepare('SELECT cm.user_id, cm.post_id, p.user_id AS post_owner FROM post_comments cm JOIN posts p ON p.id = cm.post_id WHERE cm.id = ?')
      .bind(id)
      .first<Row>()
    if (!cm || (cm.user_id !== me.id && cm.post_owner !== me.id)) throw notFound()
    await db.batch([
      db.prepare('DELETE FROM post_comments WHERE id = ?').bind(id),
      db.prepare('UPDATE posts SET comment_count = max(comment_count - 1, 0) WHERE id = ?').bind(cm.post_id),
    ])
    return c.body(null, 204)
  },
)

export default app
