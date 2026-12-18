import { createRoute, z } from '@hono/zod-openapi'
import { now } from '../lib/ids'
import { decodeCursor, page } from '../lib/pagination'
import { AUTHOR_COLS, pickAuthor, userSummary } from '../lib/present'
import { newRouter } from '../lib/router'
import type { Row } from '../lib/types'
import { notFound } from '../lib/errors'
import { auth, body, errors, Id, IdParam, json, noContent, PageQuery, Paginated, Timestamp, UserSummary } from '../schemas/common'

const app = newRouter()

const Notification = z
  .object({
    id: Id,
    type: z.enum(['follow', 'follow_request', 'follow_accepted', 'like', 'comment', 'meetup_update', 'meetup_cancelled', 'message', 'achievement']),
    actor: UserSummary.nullable(),
    target_type: z.string().nullable().openapi({ example: 'post' }),
    target_id: z.string().nullable(),
    achievement_name: z.string().nullable().openapi({ description: 'Nombre del logro (solo en las de tipo achievement)' }),
    read: z.boolean(),
    created_at: Timestamp,
  })
  .openapi('Notification')

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/me/notifications',
    tags: ['Notificaciones'],
    summary: 'Mis notificaciones (de la más nueva a la más antigua)',
    security: auth,
    request: { query: PageQuery },
    responses: { 200: json(Paginated(Notification, 'NotificationPage'), 'Notificaciones'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const q = c.req.valid('query')
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `SELECT n.*, ${AUTHOR_COLS('a')}, ach.name AS achievement_name
       FROM notifications n LEFT JOIN users a ON a.id = n.actor_id
       LEFT JOIN achievements ach ON n.type = 'achievement' AND ach.id = CAST(n.target_id AS INTEGER)
       WHERE n.user_id = ?1 AND (?2 IS NULL OR n.created_at < ?2 OR (n.created_at = ?2 AND n.id < ?3))
       ORDER BY n.created_at DESC, n.id DESC LIMIT ?4`,
    )
      .bind(me.id, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.created_at, id: row.id }))
    const items = await Promise.all(
      p.items.map(async (n) => ({
        id: n.id,
        type: n.type,
        actor: n.author_id ? await userSummary(c, pickAuthor(n)) : null,
        target_type: n.target_type,
        target_id: n.target_id,
        achievement_name: (n.achievement_name as string | null) ?? null,
        read: n.read_at !== null,
        created_at: n.created_at,
      })),
    )
    return c.json({ items: items as any[], next_cursor: p.next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/me/notifications/unread-count',
    tags: ['Notificaciones'],
    summary: 'Número de notificaciones y mensajes sin leer (para el globo rojo)',
    security: auth,
    responses: { 200: json(z.object({ notifications: z.number(), conversations: z.number() }), 'Contadores'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const db = c.env.DB
    const [n, conv] = await db.batch<{ n: number }>([
      db.prepare('SELECT count(*) AS n FROM notifications WHERE user_id = ? AND read_at IS NULL').bind(me.id),
      db
        .prepare(
          `SELECT count(*) AS n FROM conversations
           WHERE (user_a_id = ?1 AND last_message_at > user_a_last_read_at) OR (user_b_id = ?1 AND last_message_at > user_b_last_read_at)`,
        )
        .bind(me.id),
    ])
    return c.json({ notifications: n.results[0]?.n ?? 0, conversations: conv.results[0]?.n ?? 0 }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/me/notifications/read',
    tags: ['Notificaciones'],
    summary: 'Marcar notificaciones como leídas (todas si no se indican ids)',
    security: auth,
    request: { body: body(z.object({ ids: z.array(Id).max(100).optional() }).openapi('MarkReadBody')) },
    responses: { 200: json(z.object({ updated: z.number() }), 'Marcadas'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { ids } = c.req.valid('json')
    const db = c.env.DB
    const r = ids?.length
      ? await db
          .prepare(`UPDATE notifications SET read_at = ? WHERE user_id = ? AND read_at IS NULL AND id IN (${ids.map(() => '?').join(',')})`)
          .bind(now(), me.id, ...ids)
          .run()
      : await db.prepare('UPDATE notifications SET read_at = ? WHERE user_id = ? AND read_at IS NULL').bind(now(), me.id).run()
    return c.json({ updated: r.meta.changes }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/me/notifications/{id}',
    tags: ['Notificaciones'],
    summary: 'Borrar una de mis notificaciones (la campana)',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const r = await c.env.DB.prepare('DELETE FROM notifications WHERE id = ? AND user_id = ?').bind(id, me.id).run()
    if (!r.meta.changes) throw notFound()
    return c.body(null, 204)
  },
)

export default app
