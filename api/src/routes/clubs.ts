import { IN_PROGRESS_SQL } from '../live/window'
import { createRoute, z } from '@hono/zod-openapi'
import { checkAchievements } from '../lib/achievements'
import { clubRole, getUserById, isBlocked, likePattern } from '../lib/access'
import { badRequest, conflict, forbidden, fromDbError, notFound } from '../lib/errors'
import { now, uuidv7 } from '../lib/ids'
import { assertOwnMedia } from '../lib/media'
import { decodeCursor, page } from '../lib/pagination'
import { POST_SELECT, presentPosts } from '../lib/posts'
import { AUTHOR_COLS, pickAuthor, url, userSummary } from '../lib/present'
import { notify } from '../lib/notify'
import { newRouter } from '../lib/router'
import type { Row } from '../lib/types'
import { auth, body, conflictError, errors, Id, IdParam, IdUserIdParams, json, MediaKey, noContent, PageBody, PageQuery, Paginated, Timestamp, UserSummary } from '../schemas/common'
import { Post } from '../schemas/posts'
import { Meetup, MEETUP_SELECT, presentMeetups } from './meetups'

const app = newRouter()

const Role = z.enum(['president', 'admin', 'member'])
const MemberStatus = z.enum(['invited', 'pending', 'active'])

const Club = z
  .object({
    id: Id,
    name: z.string().openapi({ example: 'Moteros de la Sierra' }),
    description: z.string().nullable(),
    logo_url: z.string().nullable(),
    is_private: z.boolean(),
    member_count: z.number(),
    my_membership: z.object({ role: Role, status: MemberStatus }).nullable(),
    chat_unread: z.number().int().nullable().openapi({ description: 'Mensajes del chat del club sin leer (null si no eres miembro activo)' }),
    created_at: Timestamp,
  })
  .openapi('Club')

const ClubBody = z
  .object({
    name: z.string().trim().min(3).max(60),
    description: z.string().max(1000).nullish(),
    logo_key: MediaKey.nullish().openapi({ description: 'Subido con /v1/uploads (purpose club_logo)' }),
    is_private: z.boolean().default(false).openapi({ description: 'Privado: hay que pedir entrar y solo los miembros ven su contenido' }),
  })
  .openapi('ClubBody')

const ClubPatch = z
  .object({
    name: z.string().trim().min(3).max(60).optional(),
    description: z.string().max(1000).nullable().optional(),
    logo_key: MediaKey.nullable().optional(),
    is_private: z.boolean().optional(),
  })
  .openapi('ClubPatch')

const ClubMember = z.object({ user: UserSummary, role: Role, status: MemberStatus, joined_at: Timestamp }).openapi('ClubMember')

/** Un usuario solo puede estar activo en un club (migración 0006) */
async function assertNoOtherClub(db: D1Database, userId: string, exceptClubId: string | null, who: 'me' | 'other' = 'me') {
  const other = await db
    .prepare("SELECT club_id FROM club_members WHERE user_id = ? AND status = 'active' AND club_id IS NOT ?")
    .bind(userId, exceptClubId)
    .first()
  if (other)
    throw conflict(
      'ALREADY_IN_CLUB',
      who === 'me' ? 'Ya perteneces a un club. Sal de él para unirte a otro.' : 'Este usuario ya pertenece a otro club.',
    )
}

async function membership(db: D1Database, clubId: string, userId: string) {
  return db.prepare('SELECT role, status FROM club_members WHERE club_id = ? AND user_id = ?').bind(clubId, userId).first<{ role: string; status: string }>()
}

async function chatUnread(db: D1Database, clubId: string, userId: string) {
  const r = await db
    .prepare(
      `SELECT count(*) AS n FROM club_messages
       WHERE club_id = ?1 AND sender_id <> ?2 AND is_hidden = 0
         AND created_at > (SELECT chat_last_read_at FROM club_members WHERE club_id = ?1 AND user_id = ?2)`,
    )
    .bind(clubId, userId)
    .first<{ n: number }>()
  return r?.n ?? 0
}

async function presentClub(c: any, club: Row, viewerId: string) {
  const m = await membership(c.env.DB, club.id, viewerId)
  return {
    id: club.id,
    name: club.name,
    description: club.description,
    logo_url: await url(c, club.logo_key),
    is_private: Boolean(club.is_private),
    member_count: club.member_count,
    my_membership: m ? { role: m.role, status: m.status } : null,
    chat_unread: m?.status === 'active' ? await chatUnread(c.env.DB, club.id, viewerId) : null,
    created_at: club.created_at,
  }
}

async function loadClub(c: any, id: string, viewerId?: string) {
  const club = await c.env.DB.prepare('SELECT * FROM clubs WHERE id = ?').bind(id).first()
  if (!club) throw notFound()
  if (club.is_hidden && !(viewerId && (await clubRole(c.env.DB, id, viewerId)) === 'president')) throw notFound()
  return club as Row
}

/** Exige un cargo mínimo en el club */
async function requireRole(db: D1Database, clubId: string, userId: string, roles: string[]) {
  const role = await clubRole(db, clubId, userId)
  if (!role || !roles.includes(role)) throw forbidden('CLUB_ROLE', 'No tienes permiso en este club.')
  return role
}

async function requireContentAccess(c: any, club: Row, userId: string) {
  if (club.is_private && !(await clubRole(c.env.DB, club.id, userId))) throw forbidden('PRIVATE_CLUB', 'Este club es privado.')
}

// ---------- Búsqueda y mis clubes ----------
app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/clubs/search',
    tags: ['Clubes'],
    summary: 'Buscar clubes por nombre, descripción o ambos',
    security: auth,
    request: {
      body: body(
        z
          .object({
            name: z.string().trim().min(1).max(60).optional(),
            description: z.string().trim().min(1).max(100).optional(),
            ...PageBody,
          })
          .refine((b) => b.name || b.description, { message: 'Indica name, description o ambos', path: ['name'] })
          .openapi('ClubSearchBody'),
      ),
    },
    responses: { 200: json(Paginated(Club, 'ClubPage'), 'Clubes, por nombre'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const cur = decodeCursor<{ n: string }>(b.cursor)
    const where = ['is_hidden = 0']
    const vals: unknown[] = []
    if (b.name) {
      where.push("name LIKE ? ESCAPE '\\'")
      vals.push(likePattern(b.name))
    }
    if (b.description) {
      where.push("description LIKE ? ESCAPE '\\'")
      vals.push(likePattern(b.description))
    }
    if (cur) {
      where.push('name > ?')
      vals.push(cur.n)
    }
    const r = await c.env.DB.prepare(`SELECT * FROM clubs WHERE ${where.join(' AND ')} ORDER BY name COLLATE NOCASE LIMIT ?`)
      .bind(...vals, b.limit + 1)
      .all<Row>()
    const p = page(r.results, b.limit, (row) => ({ n: row.name }))
    return c.json({ items: (await Promise.all(p.items.map((x) => presentClub(c, x, me.id)))) as any[], next_cursor: p.next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/me/clubs',
    tags: ['Clubes'],
    summary: 'Mis clubes (y solicitudes o invitaciones pendientes)',
    security: auth,
    responses: { 200: json(z.object({ items: z.array(Club) }), 'Clubes'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const r = await c.env.DB.prepare(
      'SELECT cl.* FROM club_members cm JOIN clubs cl ON cl.id = cm.club_id WHERE cm.user_id = ? ORDER BY cm.status, cl.name COLLATE NOCASE LIMIT 200',
    )
      .bind(me.id)
      .all<Row>()
    return c.json({ items: (await Promise.all(r.results.map((x) => presentClub(c, x, me.id)))) as any[] }, 200)
  },
)

// ---------- CRUD ----------
app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/clubs',
    tags: ['Clubes'],
    summary: 'Crear un club (quien lo crea es el presidente)',
    description: 'Solo puedes estar en un club: si ya perteneces a otro, da 409 ALREADY_IN_CLUB.',
    security: auth,
    request: { body: body(ClubBody) },
    responses: { 201: json(Club, 'Club creado'), ...errors, ...conflictError },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const db = c.env.DB
    await assertNoOtherClub(db, me.id, null)
    if (b.logo_key) await assertOwnMedia(c.env, me.id, b.logo_key, ['club_logo'])
    const id = uuidv7()
    try {
      await db.batch([
        db.prepare('INSERT INTO clubs (id, name, description, logo_key, is_private, member_count, created_by) VALUES (?, ?, ?, ?, ?, 1, ?)')
          .bind(id, b.name, b.description ?? null, b.logo_key ?? null, b.is_private ? 1 : 0, me.id),
        db.prepare("INSERT INTO club_members (club_id, user_id, role, status) VALUES (?, ?, 'president', 'active')").bind(id, me.id),
      ])
    } catch (e) {
      throw fromDbError(e) ?? e
    }
    await checkAchievements(c, me.id)
    return c.json((await presentClub(c, await loadClub(c, id, me.id), me.id)) as any, 201)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/clubs/{id}',
    tags: ['Clubes'],
    summary: 'Ver un club',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(Club, 'Club'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    return c.json((await presentClub(c, await loadClub(c, c.req.valid('param').id, me.id), me.id)) as any, 200)
  },
)

app.openapi(
  createRoute({
    method: 'patch',
    path: '/v1/clubs/{id}',
    tags: ['Clubes'],
    summary: 'Editar el club (presidente o administradores del club)',
    security: auth,
    request: { params: IdParam, body: body(ClubPatch) },
    responses: { 200: json(Club, 'Club actualizado'), ...errors, ...conflictError },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const b = c.req.valid('json')
    const db = c.env.DB
    await loadClub(c, id, me.id)
    await requireRole(db, id, me.id, ['president', 'admin'])
    if (b.logo_key) await assertOwnMedia(c.env, me.id, b.logo_key, ['club_logo'])
    const cols = (['name', 'description', 'logo_key'] as const).filter((k) => b[k] !== undefined)
    const sets = cols.map((k) => `${k} = ?`)
    const vals: unknown[] = cols.map((k) => b[k] ?? null)
    if (b.is_private !== undefined) {
      sets.push('is_private = ?')
      vals.push(b.is_private ? 1 : 0)
    }
    if (!sets.length) throw badRequest('NOTHING_TO_UPDATE', 'No has enviado ningún cambio.')
    try {
      await db.prepare(`UPDATE clubs SET ${sets.join(', ')} WHERE id = ?`).bind(...vals, id).run()
    } catch (e) {
      throw fromDbError(e) ?? e
    }
    return c.json((await presentClub(c, await loadClub(c, id, me.id), me.id)) as any, 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/clubs/{id}',
    tags: ['Clubes'],
    summary: 'Borrar el club (solo el presidente)',
    description: 'Se borran sus publicaciones de muro. Las quedadas del club se conservan como quedadas normales.',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const db = c.env.DB
    await loadClub(c, id, me.id)
    await requireRole(db, id, me.id, ['president'])
    // Ajusta posts_count de los autores del muro antes del borrado en cascada
    await db.batch([
      db
        .prepare(
          `UPDATE users SET posts_count = max(posts_count - (SELECT count(*) FROM posts WHERE club_id = ?1 AND user_id = users.id), 0)
           WHERE id IN (SELECT user_id FROM posts WHERE club_id = ?1)`,
        )
        .bind(id),
      db.prepare('DELETE FROM clubs WHERE id = ?').bind(id),
    ])
    return c.body(null, 204)
  },
)

// ---------- Miembros ----------
app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/clubs/{id}/members',
    tags: ['Clubes'],
    summary: 'Miembros y cargos (en clubes privados, solo para miembros)',
    description: 'Los cargos del club ven también las solicitudes (pending) e invitaciones (invited) con ?status=.',
    security: auth,
    request: {
      params: IdParam,
      query: PageQuery.extend({ status: MemberStatus.default('active').openapi({ param: { name: 'status', in: 'query' } }) }),
    },
    responses: { 200: json(Paginated(ClubMember, 'ClubMemberPage'), 'Miembros'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const q = c.req.valid('query')
    const db = c.env.DB
    const club = await loadClub(c, id, me.id)
    await requireContentAccess(c, club, me.id)
    if (q.status !== 'active') await requireRole(db, id, me.id, ['president', 'admin'])
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await db
      .prepare(
        `SELECT ${AUTHOR_COLS('u', 'u_')}, cm.role, cm.status, cm.joined_at FROM club_members cm JOIN users u ON u.id = cm.user_id
         WHERE cm.club_id = ?1 AND cm.status = ?2 AND (?3 IS NULL OR cm.joined_at > ?3 OR (cm.joined_at = ?3 AND u.id > ?4))
         ORDER BY CASE cm.role WHEN 'president' THEN 0 WHEN 'admin' THEN 1 ELSE 2 END, cm.joined_at, u.id LIMIT ?5`,
      )
      .bind(id, q.status, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.joined_at, id: row.u_id }))
    const items = await Promise.all(
      p.items.map(async (m) => ({ user: (await userSummary(c, pickAuthor(m, 'u_')))!, role: m.role, status: m.status, joined_at: m.joined_at })),
    )
    return c.json({ items, next_cursor: p.next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/clubs/{id}/membership',
    tags: ['Clubes'],
    summary: 'Unirme al club (o aceptar una invitación)',
    description: 'Club público: entras directamente. Club privado: queda como solicitud pendiente salvo que tuvieras invitación. Solo puedes estar en un club: si ya perteneces a otro, da 409 ALREADY_IN_CLUB.',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(z.object({ status: MemberStatus }), 'Estado de mi pertenencia'), ...errors, ...conflictError },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const db = c.env.DB
    const club = await loadClub(c, id, me.id)
    const m = await membership(db, id, me.id)
    if (m?.status === 'active' || m?.status === 'pending') throw conflict('ALREADY_MEMBER', 'Ya eres miembro o tienes una solicitud pendiente.')
    await assertNoOtherClub(db, me.id, id)
    if (m?.status === 'invited' || !club.is_private) {
      await db.batch([
        db
          .prepare(
            `INSERT INTO club_members (club_id, user_id, role, status, joined_at) VALUES (?1, ?2, 'member', 'active', ?3)
             ON CONFLICT (club_id, user_id) DO UPDATE SET status = 'active', joined_at = ?3`,
          )
          .bind(id, me.id, now()),
        db.prepare('UPDATE clubs SET member_count = member_count + 1 WHERE id = ?').bind(id),
      ])
      return c.json({ status: 'active' as const }, 200)
    }
    await db.prepare("INSERT INTO club_members (club_id, user_id, role, status) VALUES (?, ?, 'member', 'pending')").bind(id, me.id).run()
    return c.json({ status: 'pending' as const }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/clubs/{id}/membership',
    tags: ['Clubes'],
    summary: 'Salir del club, cancelar mi solicitud o rechazar una invitación',
    description: 'El presidente no puede salir: antes tiene que pasar la presidencia a otro miembro o borrar el club.',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const db = c.env.DB
    const m = await membership(db, id, me.id)
    if (!m) throw notFound()
    if (m.role === 'president') throw badRequest('PRESIDENT_CANNOT_LEAVE', 'Pasa la presidencia a otro miembro antes de salir.')
    const stmts = [db.prepare('DELETE FROM club_members WHERE club_id = ? AND user_id = ?').bind(id, me.id)]
    if (m.status === 'active') stmts.push(db.prepare('UPDATE clubs SET member_count = max(member_count - 1, 0) WHERE id = ?').bind(id))
    await db.batch(stmts)
    return c.body(null, 204)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/clubs/{id}/invitations',
    tags: ['Clubes'],
    summary: 'Invitar a alguien al club (presidente o administradores)',
    security: auth,
    request: { params: IdParam, body: body(z.object({ user_id: Id }).openapi('ClubInviteBody')) },
    responses: { ...noContent, ...errors, ...conflictError },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const { user_id } = c.req.valid('json')
    const db = c.env.DB
    await loadClub(c, id, me.id)
    await requireRole(db, id, me.id, ['president', 'admin'])
    if (!(await getUserById(db, user_id)) || (await isBlocked(db, me.id, user_id))) throw notFound()
    const r = await db.prepare("INSERT OR IGNORE INTO club_members (club_id, user_id, role, status) VALUES (?, ?, 'member', 'invited')").bind(id, user_id).run()
    if (!r.meta.changes) throw conflict('ALREADY_MEMBER', 'Ya es miembro, está invitado o ha pedido entrar.')
    return c.body(null, 204)
  },
)

app.openapi(
  createRoute({
    method: 'patch',
    path: '/v1/clubs/{id}/members/{userId}',
    tags: ['Clubes'],
    summary: 'Aceptar una solicitud o cambiar el cargo de un miembro',
    description:
      'status active: acepta una solicitud (presidente o administradores). role: solo el presidente. ' +
      'Dar role president a otro miembro le pasa la presidencia y tú quedas como administrador.',
    security: auth,
    request: {
      params: IdUserIdParams,
      body: body(
        z
          .object({ status: z.literal('active').optional(), role: Role.optional() })
          .refine((b) => b.status || b.role, { message: 'Indica status o role', path: ['status'] })
          .openapi('ClubMemberPatch'),
      ),
    },
    responses: { 200: json(ClubMember, 'Miembro actualizado'), ...errors, ...conflictError },
  }),
  async (c) => {
    const me = c.get('user')
    const { id, userId } = c.req.valid('param')
    const b = c.req.valid('json')
    const db = c.env.DB
    await loadClub(c, id, me.id)
    const myRole = await requireRole(db, id, me.id, ['president', 'admin'])
    const target = await membership(db, id, userId)
    if (!target) throw notFound()
    if (b.status === 'active') {
      if (target.status !== 'pending') throw badRequest('NOT_PENDING', 'No hay ninguna solicitud pendiente de este usuario.')
      await assertNoOtherClub(db, userId, id, 'other')
      await db.batch([
        db.prepare("UPDATE club_members SET status = 'active', joined_at = ? WHERE club_id = ? AND user_id = ?").bind(now(), id, userId),
        db.prepare('UPDATE clubs SET member_count = member_count + 1 WHERE id = ?').bind(id),
      ])
    }
    if (b.role) {
      if (myRole !== 'president') throw forbidden('CLUB_ROLE', 'Solo el presidente cambia cargos.')
      if (userId === me.id) throw badRequest('SELF_ROLE', 'No puedes cambiar tu propio cargo.')
      if (target.status !== 'active' && !b.status) throw badRequest('NOT_ACTIVE', 'Solo los miembros activos pueden tener cargo.')
      if (b.role === 'president') {
        await db.batch([
          db.prepare("UPDATE club_members SET role = 'admin' WHERE club_id = ? AND user_id = ?").bind(id, me.id),
          db.prepare("UPDATE club_members SET role = 'president' WHERE club_id = ? AND user_id = ?").bind(id, userId),
        ])
      } else {
        await db.prepare('UPDATE club_members SET role = ? WHERE club_id = ? AND user_id = ?').bind(b.role, id, userId).run()
      }
    }
    const m = await db
      .prepare(`SELECT ${AUTHOR_COLS('u', 'u_')}, cm.role, cm.status, cm.joined_at FROM club_members cm JOIN users u ON u.id = cm.user_id WHERE cm.club_id = ? AND cm.user_id = ?`)
      .bind(id, userId)
      .first<Row>()
    return c.json({ user: (await userSummary(c, pickAuthor(m!, 'u_')))!, role: m!.role, status: m!.status, joined_at: m!.joined_at }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/clubs/{id}/members/{userId}',
    tags: ['Clubes'],
    summary: 'Expulsar a un miembro, rechazar una solicitud o retirar una invitación',
    description: 'Presidente o administradores. Un administrador no puede expulsar a otro administrador ni al presidente.',
    security: auth,
    request: { params: IdUserIdParams },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id, userId } = c.req.valid('param')
    const db = c.env.DB
    await loadClub(c, id, me.id)
    const myRole = await requireRole(db, id, me.id, ['president', 'admin'])
    const target = await membership(db, id, userId)
    if (!target) throw notFound()
    if (target.role === 'president' || (myRole === 'admin' && target.role === 'admin' && target.status === 'active'))
      throw forbidden('CLUB_ROLE', 'No puedes expulsar a este miembro.')
    const stmts = [db.prepare('DELETE FROM club_members WHERE club_id = ? AND user_id = ?').bind(id, userId)]
    if (target.status === 'active') stmts.push(db.prepare('UPDATE clubs SET member_count = max(member_count - 1, 0) WHERE id = ?').bind(id))
    await db.batch(stmts)
    return c.body(null, 204)
  },
)

// ---------- Muro y quedadas del club ----------
app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/clubs/{id}/posts',
    tags: ['Clubes'],
    summary: 'Muro del club',
    description: 'Para publicar en el muro usa POST /v1/posts con club_id.',
    security: auth,
    request: { params: IdParam, query: PageQuery },
    responses: { 200: json(Paginated(Post, 'ClubPostPage'), 'Publicaciones del club'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const q = c.req.valid('query')
    const club = await loadClub(c, id, me.id)
    await requireContentAccess(c, club, me.id)
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `${POST_SELECT}
       WHERE p.club_id = ?1 AND (p.is_hidden = 0 OR p.user_id = ?2)
         AND NOT EXISTS (SELECT 1 FROM blocks WHERE (blocker_id = ?2 AND blocked_id = p.user_id) OR (blocker_id = p.user_id AND blocked_id = ?2))
         AND (?3 IS NULL OR p.created_at < ?3 OR (p.created_at = ?3 AND p.id < ?4))
       ORDER BY p.created_at DESC, p.id DESC LIMIT ?5`,
    )
      .bind(id, me.id, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.created_at, id: row.id }))
    return c.json({ items: (await presentPosts(c, p.items, me.id)) as any[], next_cursor: p.next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/clubs/{id}/meetups',
    tags: ['Clubes'],
    summary: 'Próximas quedadas del club',
    description: 'Para crear una quedada del club usa POST /v1/meetups con club_id.',
    security: auth,
    request: { params: IdParam, query: PageQuery },
    responses: { 200: json(Paginated(Meetup, 'ClubMeetupPage'), 'Quedadas'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const q = c.req.valid('query')
    const club = await loadClub(c, id, me.id)
    await requireContentAccess(c, club, me.id)
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `${MEETUP_SELECT}
       WHERE m.club_id = ?1 AND m.status = 'scheduled' AND m.is_hidden = 0 AND (m.starts_at >= ?2 OR ${IN_PROGRESS_SQL('?2')})
         AND (?3 IS NULL OR m.starts_at > ?3 OR (m.starts_at = ?3 AND m.id > ?4))
       ORDER BY m.starts_at, m.id LIMIT ?5`,
    )
      .bind(id, now(), cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.starts_at, id: row.id }))
    return c.json({ items: (await presentMeetups(c, p.items, me.id)) as any[], next_cursor: p.next_cursor }, 200)
  },
)

// ---------- Chat general del club (migración 0007) ----------
const ClubMessage = z
  .object({ id: Id, sender: UserSummary, body: z.string().nullable(), image_url: z.string().nullable(), created_at: Timestamp })
  .openapi('ClubMessage')

const IdMessageIdParams = z.object({
  id: Id.openapi({ param: { name: 'id', in: 'path' } }),
  messageId: Id.openapi({ param: { name: 'messageId', in: 'path' } }),
})

async function presentClubMessage(c: any, m: Row) {
  return {
    id: m.id,
    sender: (await userSummary(c, pickAuthor(m)))!,
    body: m.body,
    image_url: await url(c, m.image_key),
    created_at: m.created_at,
  }
}

/** Solo los miembros activos usan el chat */
async function requireActiveMember(c: any, clubId: string, userId: string) {
  await loadClub(c, clubId, userId)
  const role = await clubRole(c.env.DB, clubId, userId)
  if (!role) throw forbidden('NOT_CLUB_MEMBER', 'El chat es solo para miembros del club.')
  return role
}

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/clubs/{id}/chat/messages',
    tags: ['Clubes'],
    summary: 'Mensajes del chat del club (del más nuevo al más antiguo)',
    security: auth,
    request: { params: IdParam, query: PageQuery },
    responses: { 200: json(Paginated(ClubMessage, 'ClubMessagePage'), 'Mensajes'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const q = c.req.valid('query')
    await requireActiveMember(c, id, me.id)
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await c.env.DB.prepare(
      `SELECT m.*, ${AUTHOR_COLS('a')} FROM club_messages m JOIN users a ON a.id = m.sender_id
       WHERE m.club_id = ?1 AND m.is_hidden = 0
         AND (?2 IS NULL OR m.created_at < ?2 OR (m.created_at = ?2 AND m.id < ?3))
       ORDER BY m.created_at DESC, m.id DESC LIMIT ?4`,
    )
      .bind(id, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.created_at, id: row.id }))
    return c.json({ items: (await Promise.all(p.items.map((m) => presentClubMessage(c, m)))) as any[], next_cursor: p.next_cursor }, 200)
  },
)

const CHAT_PUSH_MAX = 20

/**
 * Push del chat del club: a los miembros activos que no lo tienen silenciado y que estaban al día
 * (habían leído hasta el mensaje anterior). Así cada uno recibe un aviso por tanda de mensajes, no uno por mensaje.
 * Como mucho CHAT_PUSH_MAX avisos por mensaje, para no pasar el límite de llamadas del plan gratuito.
 */
async function notifyClubChat(c: any, clubId: string, senderId: string, messageId: string, ts: number) {
  const db = c.env.DB as D1Database
  const prev = await db
    .prepare('SELECT max(created_at) AS t FROM club_messages WHERE club_id = ? AND id != ? AND created_at <= ?')
    .bind(clubId, messageId, ts)
    .first<{ t: number | null }>()
  const r = await db
    .prepare(
      `SELECT cm.user_id FROM club_members cm
       WHERE cm.club_id = ?1 AND cm.status = 'active' AND cm.user_id != ?2 AND cm.chat_muted = 0
         AND (?3 IS NULL OR coalesce(cm.chat_last_read_at, cm.joined_at) >= ?3)
         AND NOT EXISTS (SELECT 1 FROM blocks WHERE (blocker_id = cm.user_id AND blocked_id = ?2) OR (blocker_id = ?2 AND blocked_id = cm.user_id))
       LIMIT ?4`,
    )
    .bind(clubId, senderId, prev?.t ?? null, CHAT_PUSH_MAX)
    .all<{ user_id: string }>()
  for (const m of r.results) await notify(c, { userId: m.user_id, actorId: senderId, type: 'club_message', targetType: 'club', targetId: clubId })
}

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/clubs/{id}/chat/messages',
    tags: ['Clubes'],
    summary: 'Escribir en el chat del club (texto, foto o ambos)',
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
          .openapi('SendClubMessageBody'),
      ),
    },
    responses: { 201: json(ClubMessage, 'Mensaje enviado'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const b = c.req.valid('json')
    const db = c.env.DB
    await requireActiveMember(c, id, me.id)
    if (b.image_key) await assertOwnMedia(c.env, me.id, b.image_key, ['message_image'])
    const mid = uuidv7()
    const ts = now()
    await db.batch([
      db.prepare('INSERT INTO club_messages (id, club_id, sender_id, body, image_key, created_at) VALUES (?, ?, ?, ?, ?, ?)')
        .bind(mid, id, me.id, b.body ?? null, b.image_key ?? null, ts),
      db.prepare('UPDATE club_members SET chat_last_read_at = ? WHERE club_id = ? AND user_id = ?').bind(ts, id, me.id),
    ])
    await notifyClubChat(c, id, me.id, mid, ts)
    const row = await db.prepare(`SELECT m.*, ${AUTHOR_COLS('a')} FROM club_messages m JOIN users a ON a.id = m.sender_id WHERE m.id = ?`).bind(mid).first<Row>()
    return c.json((await presentClubMessage(c, row!)) as any, 201)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/clubs/{id}/chat/messages/{messageId}',
    tags: ['Clubes'],
    summary: 'Borrar un mensaje del chat (su autor, o el presidente o un administrador)',
    security: auth,
    request: { params: IdMessageIdParams },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id, messageId } = c.req.valid('param')
    const role = await requireActiveMember(c, id, me.id)
    const m = await c.env.DB.prepare('SELECT sender_id FROM club_messages WHERE id = ? AND club_id = ? AND is_hidden = 0').bind(messageId, id).first<Row>()
    if (!m) throw notFound()
    if (m.sender_id !== me.id && role === 'member') throw forbidden('CLUB_ROLE', 'Solo puedes borrar tus mensajes.')
    await c.env.DB.prepare('UPDATE club_messages SET is_hidden = 1 WHERE id = ?').bind(messageId).run()
    return c.body(null, 204)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/clubs/{id}/chat/read',
    tags: ['Clubes'],
    summary: 'Marcar el chat del club como leído',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    await requireActiveMember(c, id, me.id)
    await c.env.DB.prepare('UPDATE club_members SET chat_last_read_at = ? WHERE club_id = ? AND user_id = ?').bind(now(), id, me.id).run()
    return c.body(null, 204)
  },
)

app.openapi(
  createRoute({
    method: 'patch',
    path: '/v1/clubs/{id}/chat/settings',
    tags: ['Clubes'],
    summary: 'Silenciar o activar las notificaciones del chat del club',
    security: auth,
    request: { params: IdParam, body: body(z.object({ muted: z.boolean() }).openapi('ClubChatSettings')) },
    responses: { 200: json(z.object({ muted: z.boolean() }), 'Ajuste guardado'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const { muted } = c.req.valid('json')
    await requireActiveMember(c, id, me.id)
    await c.env.DB.prepare('UPDATE club_members SET chat_muted = ? WHERE club_id = ? AND user_id = ?').bind(muted ? 1 : 0, id, me.id).run()
    return c.json({ muted }, 200)
  },
)

export default app
