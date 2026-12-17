import { createRoute, z } from '@hono/zod-openapi'
import { checkAchievements } from '../lib/achievements'
import { getUserById, likePattern, loadVisibleUser } from '../lib/access'
import { badRequest, conflict, forbidden, notFound } from '../lib/errors'
import { notify } from '../lib/notify'
import { decodeCursor, page } from '../lib/pagination'
import { userSummary } from '../lib/present'
import { buildProfile } from '../lib/profile'
import { newRouter } from '../lib/router'
import type { Row } from '../lib/types'
import { auth, body, conflictError, errors, IdParam, json, noContent, PageQuery, Paginated, UserIdParam, UserSummary } from '../schemas/common'
import { FollowRequest, FollowResult, Profile, UserSearchBody } from '../schemas/users'

const app = newRouter()
const USER_COLS = 'u.id, u.username, u.display_name, u.avatar_key, u.is_private'

// ---------- Búsqueda ----------
app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/users/search',
    tags: ['Usuarios'],
    summary: 'Buscar moteros por nombre, usuario o ambos',
    description:
      'Busca por contenido parcial y sin distinguir mayúsculas. Si envías name y username, se tienen que cumplir los dos. ' +
      'No aparecen los usuarios bloqueados ni los que te han bloqueado.',
    security: auth,
    request: { body: body(UserSearchBody) },
    responses: { 200: json(Paginated(UserSummary, 'UserSearchPage'), 'Resultados ordenados por usuario'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const cur = decodeCursor<{ u: string }>(b.cursor)
    const where = [
      `NOT EXISTS (SELECT 1 FROM blocks WHERE (blocker_id = ?1 AND blocked_id = u.id) OR (blocker_id = u.id AND blocked_id = ?1))`,
    ]
    const vals: unknown[] = [me.id]
    if (b.name) {
      vals.push(likePattern(b.name))
      where.push(`u.display_name LIKE ?${vals.length} ESCAPE '\\'`)
    }
    if (b.username) {
      vals.push(likePattern(b.username))
      where.push(`u.username LIKE ?${vals.length} ESCAPE '\\'`)
    }
    if (cur) {
      vals.push(cur.u)
      where.push(`u.username > ?${vals.length}`)
    }
    vals.push(b.limit + 1)
    const r = await c.env.DB.prepare(
      `SELECT ${USER_COLS} FROM users u WHERE ${where.join(' AND ')} ORDER BY u.username COLLATE NOCASE LIMIT ?${vals.length}`,
    )
      .bind(...vals)
      .all<Row>()
    const p = page(r.results, b.limit, (row) => ({ u: row.username }))
    return c.json({ items: (await Promise.all(p.items.map((u) => userSummary(c, u)))) as any[], next_cursor: p.next_cursor }, 200)
  },
)

// ---------- Perfil ----------
app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/users/{id}',
    tags: ['Usuarios'],
    summary: 'Ver el perfil de un motero',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(Profile, 'Perfil'), ...errors },
  }),
  async (c) => {
    const owner = await getUserById(c.env.DB, c.req.valid('param').id)
    if (!owner) throw notFound()
    return c.json(await buildProfile(c, owner, c.get('user').id), 200)
  },
)

// ---------- Seguidores / seguidos ----------
const followList = (kind: 'followers' | 'following') =>
  createRoute({
    method: 'get',
    path: `/v1/users/{id}/${kind}`,
    tags: ['Seguir'],
    summary: kind === 'followers' ? 'Seguidores de un usuario' : 'A quién sigue un usuario',
    description: 'En cuentas privadas solo lo ven sus seguidores.',
    security: auth,
    request: { params: IdParam, query: PageQuery },
    responses: { 200: json(Paginated(UserSummary, 'UserPage'), 'Lista'), ...errors },
  })

for (const kind of ['followers', 'following'] as const) {
  app.openapi(followList(kind), async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const q = c.req.valid('query')
    const { rel } = await loadVisibleUser(c.env.DB, me.id, id)
    if (!rel.canSeeContent) throw forbidden('PRIVATE_ACCOUNT', 'Esta cuenta es privada.')
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const [mine, other] = kind === 'followers' ? ['following_id', 'follower_id'] : ['follower_id', 'following_id']
    const r = await c.env.DB.prepare(
      `SELECT ${USER_COLS}, f.created_at AS f_at FROM follows f JOIN users u ON u.id = f.${other}
       WHERE f.${mine} = ?1 AND f.status = 'accepted'
         AND (?2 IS NULL OR f.created_at < ?2 OR (f.created_at = ?2 AND u.id < ?3))
       ORDER BY f.created_at DESC, u.id DESC LIMIT ?4`,
    )
      .bind(id, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.f_at, id: row.id }))
    return c.json({ items: (await Promise.all(p.items.map((u) => userSummary(c, u)))) as any[], next_cursor: p.next_cursor }, 200)
  })
}

// ---------- Seguir ----------
app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/users/{id}/follow',
    tags: ['Seguir'],
    summary: 'Seguir a un motero',
    description: 'Si la cuenta es privada queda como solicitud pendiente hasta que la acepte.',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(FollowResult, 'Estado del seguimiento'), ...errors, ...conflictError },
  }),
  async (c) => {
    const me = c.get('user')
    const db = c.env.DB
    const { id } = c.req.valid('param')
    if (id === me.id) throw badRequest('SELF_FOLLOW', 'No puedes seguirte a ti mismo.')
    const { owner } = await loadVisibleUser(db, me.id, id)
    const existing = await db.prepare('SELECT status FROM follows WHERE follower_id = ? AND following_id = ?').bind(me.id, id).first()
    if (existing) throw conflict('ALREADY_FOLLOWING', 'Ya le sigues o tienes una solicitud pendiente.')
    const status = owner.is_private ? 'pending' : 'accepted'
    const stmts = [db.prepare('INSERT INTO follows (follower_id, following_id, status) VALUES (?, ?, ?)').bind(me.id, id, status)]
    if (status === 'accepted') {
      stmts.push(
        db.prepare('UPDATE users SET following_count = following_count + 1 WHERE id = ?').bind(me.id),
        db.prepare('UPDATE users SET followers_count = followers_count + 1 WHERE id = ?').bind(id),
      )
    }
    await db.batch(stmts)
    if (status === 'accepted') await checkAchievements(c, id)
    await notify(c, { userId: id, actorId: me.id, type: status === 'pending' ? 'follow_request' : 'follow', targetType: 'user', targetId: me.id })
    return c.json({ status } as { status: 'accepted' | 'pending' }, 200)
  },
)

/** Borra un seguimiento y ajusta contadores si estaba aceptado */
async function removeFollow(db: D1Database, follower: string, following: string) {
  const f = await db.prepare('SELECT status FROM follows WHERE follower_id = ? AND following_id = ?').bind(follower, following).first<{ status: string }>()
  if (!f) return false
  const stmts = [db.prepare('DELETE FROM follows WHERE follower_id = ? AND following_id = ?').bind(follower, following)]
  if (f.status === 'accepted') {
    stmts.push(
      db.prepare('UPDATE users SET following_count = max(following_count - 1, 0) WHERE id = ?').bind(follower),
      db.prepare('UPDATE users SET followers_count = max(followers_count - 1, 0) WHERE id = ?').bind(following),
    )
  }
  await db.batch(stmts)
  return true
}

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/users/{id}/follow',
    tags: ['Seguir'],
    summary: 'Dejar de seguir o cancelar una solicitud',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    if (!(await removeFollow(c.env.DB, c.get('user').id, c.req.valid('param').id))) throw notFound()
    return c.body(null, 204)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/me/followers/{userId}',
    tags: ['Seguir'],
    summary: 'Quitar a alguien de mis seguidores',
    security: auth,
    request: { params: UserIdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    if (!(await removeFollow(c.env.DB, c.req.valid('param').userId, c.get('user').id))) throw notFound()
    return c.body(null, 204)
  },
)

// ---------- Contactos (para enviar algo por chat) ----------
app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/me/contacts',
    tags: ['Seguir'],
    summary: 'Gente a la que sigo o que me sigue (para compartir por chat)',
    description:
      'Sin repetir y sin bloqueados, por nombre. Con q filtra por nombre visible o usuario. ' +
      'Primero los mutuos (nos seguimos), luego el resto.',
    security: auth,
    request: { query: z.object({ q: z.string().trim().max(50).optional(), limit: z.coerce.number().int().min(1).max(100).default(50) }) },
    responses: { 200: json(z.object({ items: z.array(UserSummary) }).openapi('Contacts'), 'Contactos'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const q = c.req.valid('query')
    const like = q.q ? likePattern(q.q) : null
    const r = await c.env.DB.prepare(
      `WITH rel AS (
         SELECT following_id AS uid, 1 AS mine FROM follows WHERE follower_id = ?1 AND status = 'accepted'
         UNION ALL
         SELECT follower_id AS uid, 2 AS mine FROM follows WHERE following_id = ?1 AND status = 'accepted'
       ), agg AS (SELECT uid, count(DISTINCT mine) AS n FROM rel GROUP BY uid)
       SELECT ${USER_COLS}, agg.n FROM agg JOIN users u ON u.id = agg.uid
       WHERE u.id <> ?1
         AND NOT EXISTS (SELECT 1 FROM blocks WHERE (blocker_id = ?1 AND blocked_id = u.id) OR (blocker_id = u.id AND blocked_id = ?1))
         AND (?2 IS NULL OR u.display_name LIKE ?2 ESCAPE '\\' OR u.username LIKE ?2 ESCAPE '\\')
       ORDER BY agg.n DESC, lower(coalesce(u.display_name, u.username)) LIMIT ?3`,
    )
      .bind(me.id, like, q.limit)
      .all<Row>()
    return c.json({ items: (await Promise.all(r.results.map((u) => userSummary(c, u)))) as any[] }, 200)
  },
)

// ---------- Solicitudes ----------
app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/me/follow-requests',
    tags: ['Seguir'],
    summary: 'Solicitudes de seguimiento pendientes (cuentas privadas)',
    security: auth,
    request: { query: PageQuery },
    responses: { 200: json(Paginated(FollowRequest, 'FollowRequestPage'), 'Solicitudes'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const q = c.req.valid('query')
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `SELECT ${USER_COLS}, f.created_at AS f_at FROM follows f JOIN users u ON u.id = f.follower_id
       WHERE f.following_id = ?1 AND f.status = 'pending'
         AND (?2 IS NULL OR f.created_at < ?2 OR (f.created_at = ?2 AND u.id < ?3))
       ORDER BY f.created_at DESC, u.id DESC LIMIT ?4`,
    )
      .bind(me.id, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.f_at, id: row.id }))
    const items = await Promise.all(p.items.map(async (u) => ({ user: (await userSummary(c, u))!, created_at: u.f_at as number })))
    return c.json({ items, next_cursor: p.next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/me/follow-requests/{userId}',
    tags: ['Seguir'],
    summary: 'Aceptar una solicitud de seguimiento',
    security: auth,
    request: { params: UserIdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { userId } = c.req.valid('param')
    const db = c.env.DB
    const r = await db
      .prepare("UPDATE follows SET status = 'accepted' WHERE follower_id = ? AND following_id = ? AND status = 'pending'")
      .bind(userId, me.id)
      .run()
    if (!r.meta.changes) throw notFound()
    await db.batch([
      db.prepare('UPDATE users SET following_count = following_count + 1 WHERE id = ?').bind(userId),
      db.prepare('UPDATE users SET followers_count = followers_count + 1 WHERE id = ?').bind(me.id),
    ])
    await checkAchievements(c, me.id)
    await notify(c, { userId, actorId: me.id, type: 'follow_accepted', targetType: 'user', targetId: me.id })
    return c.body(null, 204)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/me/follow-requests/{userId}',
    tags: ['Seguir'],
    summary: 'Rechazar una solicitud de seguimiento',
    security: auth,
    request: { params: UserIdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const r = await c.env.DB.prepare("DELETE FROM follows WHERE follower_id = ? AND following_id = ? AND status = 'pending'")
      .bind(c.req.valid('param').userId, c.get('user').id)
      .run()
    if (!r.meta.changes) throw notFound()
    return c.body(null, 204)
  },
)

// ---------- Bloqueos ----------
app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/users/{id}/block',
    tags: ['Bloqueos'],
    summary: 'Bloquear a un usuario',
    description: 'Deja de seguiros mutuamente y ninguno verá el contenido del otro.',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const db = c.env.DB
    if (id === me.id) throw badRequest('SELF_BLOCK', 'No puedes bloquearte a ti mismo.')
    if (!(await getUserById(db, id))) throw notFound()
    await removeFollow(db, me.id, id)
    await removeFollow(db, id, me.id)
    await db.prepare('INSERT OR IGNORE INTO blocks (blocker_id, blocked_id) VALUES (?, ?)').bind(me.id, id).run()
    return c.body(null, 204)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/users/{id}/block',
    tags: ['Bloqueos'],
    summary: 'Desbloquear a un usuario',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const r = await c.env.DB.prepare('DELETE FROM blocks WHERE blocker_id = ? AND blocked_id = ?')
      .bind(c.get('user').id, c.req.valid('param').id)
      .run()
    if (!r.meta.changes) throw notFound()
    return c.body(null, 204)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/me/blocks',
    tags: ['Bloqueos'],
    summary: 'Usuarios que he bloqueado',
    security: auth,
    request: { query: PageQuery },
    responses: { 200: json(Paginated(UserSummary, 'BlockedPage'), 'Bloqueados'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const q = c.req.valid('query')
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `SELECT ${USER_COLS}, b.created_at AS b_at FROM blocks b JOIN users u ON u.id = b.blocked_id
       WHERE b.blocker_id = ?1 AND (?2 IS NULL OR b.created_at < ?2 OR (b.created_at = ?2 AND u.id < ?3))
       ORDER BY b.created_at DESC, u.id DESC LIMIT ?4`,
    )
      .bind(me.id, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.b_at, id: row.id }))
    return c.json({ items: (await Promise.all(p.items.map((u) => userSummary(c, u)))) as any[], next_cursor: p.next_cursor }, 200)
  },
)

export default app
