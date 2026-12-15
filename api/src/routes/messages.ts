import { createRoute, z } from '@hono/zod-openapi'
import { followStatus, getUserById, isBlocked } from '../lib/access'
import { forbidden, notFound } from '../lib/errors'
import { now, uuidv7 } from '../lib/ids'
import { assertOwnMedia } from '../lib/media'
import { notify } from '../lib/notify'
import { decodeCursor, page } from '../lib/pagination'
import { AUTHOR_COLS, pickAuthor, url, userSummary } from '../lib/present'
import { newRouter } from '../lib/router'
import type { Row } from '../lib/types'
import { auth, body, errors, Id, IdParam, json, MediaKey, PageQuery, Paginated, Timestamp, UserSummary } from '../schemas/common'

const app = newRouter()

const Conversation = z
  .object({
    id: Id,
    other_user: UserSummary,
    last_message_at: Timestamp.nullable(),
    last_message_preview: z.string().nullable(),
    unread: z.boolean(),
    created_at: Timestamp,
  })
  .openapi('Conversation')

const Message = z
  .object({ id: Id, sender_id: Id, body: z.string().nullable(), image_url: z.string().nullable(), created_at: Timestamp })
  .openapi('Message')

async function presentConversation(c: any, conv: Row, meId: string) {
  const amA = conv.user_a_id === meId
  const lastRead = amA ? conv.user_a_last_read_at : conv.user_b_last_read_at
  return {
    id: conv.id,
    other_user: (await userSummary(c, pickAuthor(conv, 'o_')))!,
    last_message_at: conv.last_message_at,
    last_message_preview: conv.last_message_preview,
    unread: conv.last_message_at != null && conv.last_message_at > lastRead,
    created_at: conv.created_at,
  }
}

const CONV_SELECT = (meParam: string) =>
  `SELECT cv.*, ${AUTHOR_COLS('o', 'o_')} FROM conversations cv
   JOIN users o ON o.id = CASE WHEN cv.user_a_id = ${meParam} THEN cv.user_b_id ELSE cv.user_a_id END`

async function myConversation(c: any, id: string, meId: string) {
  const conv = await c.env.DB.prepare(`${CONV_SELECT('?1')} WHERE cv.id = ?2 AND (cv.user_a_id = ?1 OR cv.user_b_id = ?1)`)
    .bind(meId, id)
    .first()
  if (!conv) throw notFound()
  return conv as Row
}

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/conversations',
    tags: ['Mensajes'],
    summary: 'Mis chats, del más reciente al más antiguo',
    security: auth,
    request: { query: PageQuery },
    responses: { 200: json(Paginated(Conversation, 'ConversationPage'), 'Chats'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const q = c.req.valid('query')
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `${CONV_SELECT('?1')}
       WHERE (cv.user_a_id = ?1 OR cv.user_b_id = ?1) AND cv.last_message_at IS NOT NULL
         AND (?2 IS NULL OR cv.last_message_at < ?2 OR (cv.last_message_at = ?2 AND cv.id < ?3))
       ORDER BY cv.last_message_at DESC, cv.id DESC LIMIT ?4`,
    )
      .bind(me.id, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.last_message_at, id: row.id }))
    return c.json({ items: await Promise.all(p.items.map((x) => presentConversation(c, x, me.id))), next_cursor: p.next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/conversations',
    tags: ['Mensajes'],
    summary: 'Abrir un chat con alguien (o recuperar el que ya existe)',
    description: 'Con una cuenta privada solo puedes escribir si os seguís en algún sentido. Nunca con bloqueos.',
    security: auth,
    request: { body: body(z.object({ user_id: Id }).openapi('OpenConversationBody')) },
    responses: { 200: json(Conversation, 'Chat'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { user_id } = c.req.valid('json')
    const db = c.env.DB
    if (user_id === me.id) throw forbidden('SELF_CHAT', 'No puedes escribirte a ti mismo.')
    const other = await getUserById(db, user_id)
    if (!other || (await isBlocked(db, me.id, user_id))) throw notFound()
    if (other.is_private) {
      const a = await followStatus(db, me.id, user_id)
      const b = await followStatus(db, user_id, me.id)
      if (a !== 'accepted' && b !== 'accepted') throw forbidden('PRIVATE_ACCOUNT', 'Solo puedes escribir a cuentas privadas si os seguís.')
    }
    const [ua, ub] = me.id < user_id ? [me.id, user_id] : [user_id, me.id]
    await db.prepare('INSERT OR IGNORE INTO conversations (id, user_a_id, user_b_id) VALUES (?, ?, ?)').bind(uuidv7(), ua, ub).run()
    const conv = await db.prepare('SELECT id FROM conversations WHERE user_a_id = ? AND user_b_id = ?').bind(ua, ub).first<Row>()
    return c.json(await presentConversation(c, await myConversation(c, conv!.id, me.id), me.id), 200)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/conversations/{id}/messages',
    tags: ['Mensajes'],
    summary: 'Mensajes de un chat (del más nuevo al más antiguo)',
    security: auth,
    request: { params: IdParam, query: PageQuery },
    responses: { 200: json(Paginated(Message, 'MessagePage'), 'Mensajes'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const q = c.req.valid('query')
    await myConversation(c, id, me.id)
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `SELECT * FROM messages WHERE conversation_id = ?1 AND (is_hidden = 0 OR sender_id = ?2)
         AND (?3 IS NULL OR created_at < ?3 OR (created_at = ?3 AND id < ?4))
       ORDER BY created_at DESC, id DESC LIMIT ?5`,
    )
      .bind(id, me.id, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.created_at, id: row.id }))
    const items = await Promise.all(
      p.items.map(async (m) => ({ id: m.id, sender_id: m.sender_id, body: m.body, image_url: await url(c, m.image_key), created_at: m.created_at })),
    )
    return c.json({ items, next_cursor: p.next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/conversations/{id}/messages',
    tags: ['Mensajes'],
    summary: 'Enviar un mensaje (texto, foto o ambos)',
    security: auth,
    request: {
      params: IdParam,
      body: body(
        z
          .object({
            body: z.string().trim().min(1).max(2000).nullish(),
            image_key: MediaKey.nullish().openapi({ description: 'Foto subida con /v1/uploads (purpose message_image)' }),
          })
          .refine((b) => b.body || b.image_key, { message: 'Escribe un texto o adjunta una foto', path: ['body'] })
          .openapi('SendMessageBody'),
      ),
    },
    responses: { 201: json(Message, 'Mensaje enviado'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const b = c.req.valid('json')
    const db = c.env.DB
    const conv = await myConversation(c, id, me.id)
    const otherId = conv.user_a_id === me.id ? conv.user_b_id : conv.user_a_id
    if (await isBlocked(db, me.id, otherId)) throw forbidden('BLOCKED', 'No puedes escribir a este usuario.')
    if (b.image_key) await assertOwnMedia(c.env, me.id, b.image_key, ['message_image'])
    const mid = uuidv7()
    const ts = now()
    const preview = b.body ? b.body.slice(0, 80) : '📷 Foto'
    const readCol = conv.user_a_id === me.id ? 'user_a_last_read_at' : 'user_b_last_read_at'
    await db.batch([
      db.prepare('INSERT INTO messages (id, conversation_id, sender_id, body, image_key, created_at) VALUES (?, ?, ?, ?, ?, ?)')
        .bind(mid, id, me.id, b.body ?? null, b.image_key ?? null, ts),
      db.prepare(`UPDATE conversations SET last_message_at = ?, last_message_preview = ?, ${readCol} = ? WHERE id = ?`).bind(ts, preview, ts, id),
    ])
    await notify(c, { userId: otherId, actorId: me.id, type: 'message', targetType: 'conversation', targetId: id })
    return c.json({ id: mid, sender_id: me.id, body: b.body ?? null, image_url: await url(c, b.image_key), created_at: ts }, 201)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/conversations/{id}/read',
    tags: ['Mensajes'],
    summary: 'Marcar el chat como leído',
    security: auth,
    request: { params: IdParam },
    responses: { 204: { description: 'Hecho' }, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const conv = await myConversation(c, id, me.id)
    const col = conv.user_a_id === me.id ? 'user_a_last_read_at' : 'user_b_last_read_at'
    await c.env.DB.prepare(`UPDATE conversations SET ${col} = ? WHERE id = ?`).bind(now(), id).run()
    return c.body(null, 204)
  },
)

export default app
