import { createRoute, z } from '@hono/zod-openapi'
import { getUserById } from '../lib/access'
import { emailSuggestion } from './admin-panel'
import { badRequest, conflict, notFound } from '../lib/errors'
import { now, uuidv7 } from '../lib/ids'
import { decodeCursor, page } from '../lib/pagination'
import { userSummary } from '../lib/present'
import { newRouter } from '../lib/router'
import type { Row } from '../lib/types'
import { auth, body, conflictError, errors, Id, IdParam, json, noContent, PageQuery, Paginated, Timestamp, UserSummary } from '../schemas/common'

const app = newRouter()

const TARGETS = ['user', 'post', 'post_comment', 'route', 'meetup', 'meetup_comment', 'story', 'message', 'club'] as const
const REASONS = ['spam', 'offensive', 'violence', 'nudity', 'dangerous_driving', 'other'] as const

/** Tabla y columna de cada tipo de contenido que se puede ocultar */
const HIDEABLE: Record<string, string> = {
  post: 'posts',
  post_comment: 'post_comments',
  route: 'routes',
  meetup: 'meetups',
  meetup_comment: 'meetup_comments',
  story: 'stories',
  message: 'messages',
}

// ---------- Denuncias (cualquier usuario) ----------
app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/reports',
    tags: ['Denuncias'],
    summary: 'Denunciar un usuario o un contenido',
    description: 'Una persona solo puede denunciar una vez cada cosa. Las revisa el administrador.',
    security: auth,
    request: {
      body: body(
        z
          .object({
            target_type: z.enum(TARGETS),
            target_id: Id,
            reason: z.enum(REASONS),
            details: z.string().max(500).nullish(),
          })
          .openapi('ReportBody'),
      ),
    },
    responses: { 201: json(z.object({ id: Id }), 'Denuncia enviada'), ...errors, ...conflictError },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const db = c.env.DB
    const table = b.target_type === 'user' ? 'users' : b.target_type === 'club' ? 'clubs' : HIDEABLE[b.target_type]
    if (!(await db.prepare(`SELECT 1 FROM ${table} WHERE id = ?`).bind(b.target_id).first())) throw notFound()
    if (b.target_type === 'user' && b.target_id === me.id) throw badRequest('SELF_REPORT', 'No puedes denunciarte a ti mismo.')
    const id = uuidv7()
    const r = await db
      .prepare('INSERT OR IGNORE INTO reports (id, reporter_id, target_type, target_id, reason, details) VALUES (?, ?, ?, ?, ?, ?)')
      .bind(id, me.id, b.target_type, b.target_id, b.reason, b.details ?? null)
      .run()
    if (!r.meta.changes) throw conflict('ALREADY_REPORTED', 'Ya habías denunciado esto.')
    return c.json({ id }, 201)
  },
)

// ---------- Sugerencias (cualquier usuario) ----------
app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/suggestions',
    tags: ['Denuncias'],
    summary: 'Enviar una sugerencia o avisar de un fallo',
    description: 'Las lee el administrador en el panel de escritorio. Como mucho 5 al día por persona.',
    security: auth,
    request: {
      body: body(
        z
          .object({
            category: z.enum(['idea', 'bug', 'other']).default('idea'),
            body: z.string().trim().min(3).max(2000),
            app_version: z.string().max(30).nullish(),
          })
          .openapi('SuggestionBody'),
      ),
    },
    responses: { 201: json(z.object({ id: Id }), 'Sugerencia enviada'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const db = c.env.DB
    const today = await db
      .prepare('SELECT count(*) AS n FROM suggestions WHERE user_id = ? AND created_at > ?')
      .bind(me.id, now() - 86400)
      .first<{ n: number }>()
    if ((today?.n ?? 0) >= 5) throw badRequest('TOO_MANY_SUGGESTIONS', 'Ya has enviado 5 sugerencias hoy. ¡Gracias! Prueba mañana.')
    const id = uuidv7()
    await db
      .prepare('INSERT INTO suggestions (id, user_id, category, body, app_version) VALUES (?, ?, ?, ?, ?)')
      .bind(id, me.id, b.category, b.body, b.app_version ?? null)
      .run()
    // Aviso por correo al administrador (en segundo plano)
    const mail = emailSuggestion(c.env, { ...b, user_id: me.id }).catch((e) => console.error('suggestion_email', e))
    try {
      c.executionCtx.waitUntil(mail)
    } catch {
      await mail
    }
    return c.json({ id }, 201)
  },
)

// ---------- Administración (solo is_admin) ----------
const Report = z
  .object({
    id: Id,
    reporter: UserSummary.nullable(),
    target_type: z.enum(TARGETS),
    target_id: z.string(),
    target_owner_id: z.string().nullable().openapi({ description: 'Autor del contenido denunciado, para banearle' }),
    reason: z.enum(REASONS),
    details: z.string().nullable(),
    status: z.enum(['open', 'dismissed', 'removed']),
    reports_on_target: z.number().openapi({ description: 'Cuántas denuncias tiene ese mismo contenido' }),
    created_at: Timestamp,
  })
  .openapi('Report')

const OWNER_COL: Record<string, string> = {
  posts: 'user_id',
  post_comments: 'user_id',
  routes: 'user_id',
  meetups: 'organizer_id',
  meetup_comments: 'user_id',
  stories: 'user_id',
  messages: 'sender_id',
}

async function targetOwner(db: D1Database, type: string, id: string): Promise<string | null> {
  if (type === 'user') return id
  if (type === 'club') {
    const r = await db.prepare("SELECT user_id FROM club_members WHERE club_id = ? AND role = 'president'").bind(id).first<Row>()
    return r?.user_id ?? null
  }
  const table = HIDEABLE[type]
  const r = await db.prepare(`SELECT ${OWNER_COL[table]} AS owner FROM ${table} WHERE id = ?`).bind(id).first<Row>()
  return r?.owner ?? null
}

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/admin/reports',
    tags: ['Administración'],
    summary: 'Denuncias (por defecto, las abiertas)',
    security: auth,
    request: { query: PageQuery.extend({ status: z.enum(['open', 'dismissed', 'removed']).default('open').openapi({ param: { name: 'status', in: 'query' } }) }) },
    responses: { 200: json(Paginated(Report, 'ReportPage'), 'Denuncias, de la más antigua a la más nueva'), ...errors },
  }),
  async (c) => {
    const q = c.req.valid('query')
    const db = c.env.DB
    const cur = decodeCursor<{ t: number; id: string }>(q.cursor)
    const r = await db
      .prepare(
        `SELECT r.*, (SELECT count(*) FROM reports r2 WHERE r2.target_type = r.target_type AND r2.target_id = r.target_id) AS n
         FROM reports r WHERE r.status = ?1 AND (?2 IS NULL OR r.created_at > ?2 OR (r.created_at = ?2 AND r.id > ?3))
         ORDER BY r.created_at, r.id LIMIT ?4`,
      )
      .bind(q.status, cur?.t ?? null, cur?.id ?? '', q.limit + 1)
      .all<Row>()
    const p = page(r.results, q.limit, (row) => ({ t: row.created_at, id: row.id }))
    const items = await Promise.all(
      p.items.map(async (rep) => ({
        id: rep.id,
        reporter: await userSummary(c, await getUserById(db, rep.reporter_id)),
        target_type: rep.target_type,
        target_id: rep.target_id,
        target_owner_id: await targetOwner(db, rep.target_type, rep.target_id),
        reason: rep.reason,
        details: rep.details,
        status: rep.status,
        reports_on_target: rep.n,
        created_at: rep.created_at,
      })),
    )
    return c.json({ items: items as any[], next_cursor: p.next_cursor }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/admin/reports/{id}/resolve',
    tags: ['Administración'],
    summary: 'Cerrar una denuncia: descartarla o retirar el contenido',
    description:
      'remove oculta el contenido (is_hidden = 1) y cierra todas las denuncias abiertas sobre él. ' +
      'Para sancionar al autor usa POST /v1/admin/users/{id}/ban.',
    security: auth,
    request: { params: IdParam, body: body(z.object({ action: z.enum(['dismiss', 'remove']) }).openapi('ResolveReportBody')) },
    responses: { 200: json(z.object({ status: z.enum(['dismissed', 'removed']), closed_reports: z.number() }), 'Denuncia cerrada'), ...errors },
  }),
  async (c) => {
    const { id } = c.req.valid('param')
    const { action } = c.req.valid('json')
    const db = c.env.DB
    const rep = await db.prepare('SELECT * FROM reports WHERE id = ?').bind(id).first<Row>()
    if (!rep) throw notFound()
    const status = action === 'remove' ? 'removed' : 'dismissed'
    const stmts = []
    if (action === 'remove') {
      const table = HIDEABLE[rep.target_type]
      if (table) stmts.push(db.prepare(`UPDATE ${table} SET is_hidden = 1 WHERE id = ?`).bind(rep.target_id))
      if (rep.target_type === 'club') stmts.push(db.prepare('UPDATE clubs SET is_hidden = 1 WHERE id = ?').bind(rep.target_id))
    }
    stmts.push(
      db
        .prepare("UPDATE reports SET status = ?, resolved_at = ? WHERE target_type = ? AND target_id = ? AND (status = 'open' OR id = ?)")
        .bind(status, now(), rep.target_type, rep.target_id, id),
    )
    const res = await db.batch(stmts)
    return c.json({ status, closed_reports: res[res.length - 1].meta.changes } as { status: 'dismissed' | 'removed'; closed_reports: number }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/admin/content/{type}/{id}/visibility',
    tags: ['Administración'],
    summary: 'Ocultar o volver a mostrar un contenido',
    security: auth,
    request: {
      params: z.object({
        type: z.enum(['post', 'post_comment', 'route', 'meetup', 'meetup_comment', 'story', 'message', 'club']).openapi({ param: { name: 'type', in: 'path' } }),
        id: Id.openapi({ param: { name: 'id', in: 'path' } }),
      }),
      body: body(z.object({ hidden: z.boolean() }).openapi('VisibilityBody')),
    },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const { type, id } = c.req.valid('param')
    const table = type === 'club' ? 'clubs' : HIDEABLE[type]
    const r = await c.env.DB.prepare(`UPDATE ${table} SET is_hidden = ? WHERE id = ?`).bind(c.req.valid('json').hidden ? 1 : 0, id).run()
    if (!r.meta.changes) throw notFound()
    return c.body(null, 204)
  },
)

const Ban = z
  .object({ id: Id, ban_number: z.number(), reason: z.string(), starts_at: Timestamp, ends_at: Timestamp, report_id: z.string().nullable() })
  .openapi('Ban')

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/admin/users/{id}',
    tags: ['Administración'],
    summary: 'Ficha de moderación de un usuario (baneos y denuncias)',
    security: auth,
    request: { params: IdParam },
    responses: {
      200: json(
        z.object({
          user: UserSummary,
          ban_count: z.number(),
          banned_until: Timestamp.nullable(),
          bans: z.array(Ban),
          open_reports: z.number(),
        }),
        'Ficha',
      ),
      ...errors,
    },
  }),
  async (c) => {
    const db = c.env.DB
    const u = await getUserById(db, c.req.valid('param').id)
    if (!u) throw notFound()
    const bans = await db.prepare('SELECT id, ban_number, reason, starts_at, ends_at, report_id FROM user_bans WHERE user_id = ? ORDER BY ban_number').bind(u.id).all<z.infer<typeof Ban>>()
    const open = await db.prepare("SELECT count(*) AS n FROM reports WHERE target_type = 'user' AND target_id = ? AND status = 'open'").bind(u.id).first<{ n: number }>()
    return c.json({ user: (await userSummary(c, u))!, ban_count: u.ban_count, banned_until: u.banned_until, bans: bans.results, open_reports: open?.n ?? 0 }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/admin/users/{id}/ban',
    tags: ['Administración'],
    summary: 'Aplicar el siguiente baneo: 15 días, 30 días o eliminación de la cuenta',
    description:
      'Primer baneo: 15 días. Segundo: 30 días. Tercero: se borra la cuenta y su uid de Firebase queda bloqueado para siempre ' +
      '(no podrá volver a registrarse con esa cuenta de Google).',
    security: auth,
    request: {
      params: IdParam,
      body: body(z.object({ reason: z.string().trim().min(1).max(500), report_id: Id.nullish() }).openapi('BanBody')),
    },
    responses: {
      200: json(
        z.object({
          result: z.enum(['banned', 'account_deleted']),
          ban_number: z.number(),
          ends_at: Timestamp.nullable(),
        }),
        'Sanción aplicada',
      ),
      ...errors,
    },
  }),
  async (c) => {
    const admin = c.get('user')
    const { id } = c.req.valid('param')
    const b = c.req.valid('json')
    const db = c.env.DB
    const u = await getUserById(db, id)
    if (!u) throw notFound()
    if (u.id === admin.id) throw badRequest('SELF_BAN', 'No puedes banearte a ti mismo.')
    if (u.is_admin) throw badRequest('ADMIN_BAN', 'No se puede banear a un administrador.')

    if (u.ban_count >= 2) {
      // Tercer baneo: eliminación de la cuenta
      await db.batch([
        db
          .prepare('INSERT OR REPLACE INTO deleted_banned_accounts (firebase_uid, username, reason, deleted_by) VALUES (?, ?, ?, ?)')
          .bind(u.firebase_uid, u.username, b.reason, admin.id),
        db
          .prepare(
            `UPDATE users SET followers_count = max(followers_count - 1, 0)
             WHERE id IN (SELECT following_id FROM follows WHERE follower_id = ? AND status = 'accepted')`,
          )
          .bind(u.id),
        db
          .prepare(
            `UPDATE users SET following_count = max(following_count - 1, 0)
             WHERE id IN (SELECT follower_id FROM follows WHERE following_id = ? AND status = 'accepted')`,
          )
          .bind(u.id),
        db.prepare('DELETE FROM users WHERE id = ?').bind(u.id),
      ])
      const cleanup = (async () => {
        let cursor: string | undefined
        do {
          const list = await c.env.MEDIA.list({ prefix: `u/${u.id}/`, cursor })
          if (list.objects.length) await c.env.MEDIA.delete(list.objects.map((o) => o.key))
          cursor = list.truncated ? list.cursor : undefined
        } while (cursor)
      })().catch((e) => console.error('r2_cleanup_failed', e))
      try {
        c.executionCtx.waitUntil(cleanup)
      } catch {
        await cleanup
      }
      return c.json({ result: 'account_deleted' as const, ban_number: 3, ends_at: null }, 200)
    }

    const banNumber = u.ban_count + 1
    const startsAt = now()
    const endsAt = startsAt + (banNumber === 1 ? 15 : 30) * 86400
    await db
      .prepare('INSERT INTO user_bans (id, user_id, ban_number, reason, report_id, created_by, starts_at, ends_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)')
      .bind(uuidv7(), u.id, banNumber, b.reason, b.report_id ?? null, admin.id, startsAt, endsAt)
      .run()
    // Cierra la sesión push: se borran sus dispositivos
    await db.prepare('DELETE FROM devices WHERE user_id = ?').bind(u.id).run()
    return c.json({ result: 'banned' as const, ban_number: banNumber, ends_at: endsAt }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/admin/users/{id}/ban',
    tags: ['Administración'],
    summary: 'Deshacer el último baneo (por error)',
    description: 'No sirve para el tercero: una cuenta eliminada no se puede recuperar.',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(z.object({ ban_count: z.number(), banned_until: Timestamp.nullable() }), 'Baneo retirado'), ...errors },
  }),
  async (c) => {
    const db = c.env.DB
    const { id } = c.req.valid('param')
    const last = await db.prepare('SELECT id FROM user_bans WHERE user_id = ? ORDER BY ban_number DESC LIMIT 1').bind(id).first<Row>()
    if (!last) throw notFound('Este usuario no tiene baneos.')
    await db.prepare('DELETE FROM user_bans WHERE id = ?').bind(last.id).run()
    const u = await getUserById(db, id)
    return c.json({ ban_count: u!.ban_count, banned_until: u!.banned_until }, 200)
  },
)

export default app
