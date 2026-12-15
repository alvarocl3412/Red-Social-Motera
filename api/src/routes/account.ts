import { createRoute, z } from '@hono/zod-openapi'
import { badRequest, conflict, forbidden, fromDbError, notFound } from '../lib/errors'
import { now, uuidv7 } from '../lib/ids'
import { assertOwnMedia } from '../lib/media'
import { buildMyProfile } from '../lib/profile'
import { newRouter } from '../lib/router'
import type { UserRow } from '../lib/types'
import { auth, body, conflictError, errors, Id, json, noContent, Ok } from '../schemas/common'
import { MyProfile, NotificationSettings, Province, RegisterBody, Tag, UpdateMeBody } from '../schemas/users'
import { PROVINCES } from '../lib/provinces'

const app = newRouter()

// ---------- Salud ----------
app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/health',
    tags: ['Sistema'],
    summary: 'Comprueba que la API funciona (sin login)',
    responses: { 200: json(z.object({ status: z.literal('ok'), time: z.number() }), 'La API responde') },
  }),
  (c) => c.json({ status: 'ok' as const, time: now() }, 200),
)

// ---------- Registro ----------
app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/auth/register',
    tags: ['Cuenta'],
    summary: 'Crea el perfil tras el primer login con Google',
    description:
      'Se llama una sola vez, después de iniciar sesión con Google en Firebase. Exige al menos 16 años. ' +
      'Si la cuenta fue eliminada por un tercer baneo, devuelve 403 ACCOUNT_DELETED.',
    security: auth,
    request: { body: body(RegisterBody) },
    responses: { 201: json(MyProfile, 'Perfil creado'), ...errors, ...conflictError },
  }),
  async (c) => {
    const uid = c.get('firebaseUid')
    const b = c.req.valid('json')
    const db = c.env.DB
    if (await db.prepare('SELECT 1 FROM deleted_banned_accounts WHERE firebase_uid = ?').bind(uid).first())
      throw forbidden('ACCOUNT_DELETED', 'Esta cuenta fue eliminada por incumplir las normas.')
    if (await db.prepare('SELECT 1 FROM users WHERE firebase_uid = ?').bind(uid).first())
      throw conflict('ALREADY_REGISTERED', 'Ya tienes un perfil creado.')
    const id = uuidv7()
    try {
      await db.batch([
        db
          .prepare(
            `INSERT INTO users (id, firebase_uid, username, display_name, birth_date, is_private, bio, location_name, province_id)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
          )
          .bind(id, uid, b.username, b.display_name, b.birth_date, b.is_private ? 1 : 0, b.bio ?? null, b.location_name ?? null, b.province_id),
        db.prepare('INSERT INTO user_notification_settings (user_id) VALUES (?)').bind(id),
      ])
    } catch (e) {
      throw fromDbError(e) ?? e
    }
    const me = await db.prepare('SELECT * FROM users WHERE id = ?').bind(id).first<UserRow>()
    return c.json(await buildMyProfile(c, me!), 201)
  },
)

// ---------- Mi cuenta ----------
app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/me',
    tags: ['Cuenta'],
    summary: 'Mi perfil (incluye fecha de nacimiento)',
    security: auth,
    responses: { 200: json(MyProfile, 'Mi perfil'), ...errors },
  }),
  async (c) => c.json(await buildMyProfile(c, c.get('user')), 200),
)

app.openapi(
  createRoute({
    method: 'patch',
    path: '/v1/me',
    tags: ['Cuenta'],
    summary: 'Editar mi perfil',
    description: 'Solo se envían los campos que cambian. Al pasar de privada a pública se aceptan las solicitudes pendientes.',
    security: auth,
    request: { body: body(UpdateMeBody) },
    responses: { 200: json(MyProfile, 'Perfil actualizado'), ...errors, ...conflictError },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const db = c.env.DB
    if (b.avatar_key) await assertOwnMedia(c.env, me.id, b.avatar_key, ['avatar'])
    const sets: string[] = []
    const vals: unknown[] = []
    const set = (col: string, v: unknown) => {
      sets.push(`${col} = ?`)
      vals.push(v)
    }
    if (b.username !== undefined) set('username', b.username)
    if (b.display_name !== undefined) set('display_name', b.display_name)
    if (b.bio !== undefined) set('bio', b.bio)
    if (b.avatar_key !== undefined) set('avatar_key', b.avatar_key)
    if (b.location_name !== undefined) set('location_name', b.location_name)
    if (b.province_id !== undefined) set('province_id', b.province_id)
    if (b.is_private !== undefined) set('is_private', b.is_private ? 1 : 0)
    if (!sets.length) throw badRequest('NOTHING_TO_UPDATE', 'No has enviado ningún cambio.')
    set('updated_at', now())
    const stmts = [db.prepare(`UPDATE users SET ${sets.join(', ')} WHERE id = ?`).bind(...vals, me.id)]
    if (b.is_private === false && me.is_private) {
      // Cuenta pública: las solicitudes pendientes pasan a aceptadas
      stmts.push(
        db
          .prepare(
            `UPDATE users SET followers_count = followers_count +
               (SELECT count(*) FROM follows WHERE following_id = ?1 AND status = 'pending') WHERE id = ?1`,
          )
          .bind(me.id),
        db
          .prepare(
            `UPDATE users SET following_count = following_count + 1
             WHERE id IN (SELECT follower_id FROM follows WHERE following_id = ? AND status = 'pending')`,
          )
          .bind(me.id),
        db.prepare("UPDATE follows SET status = 'accepted' WHERE following_id = ? AND status = 'pending'").bind(me.id),
      )
    }
    try {
      await db.batch(stmts)
    } catch (e) {
      throw fromDbError(e) ?? e
    }
    const fresh = await db.prepare('SELECT * FROM users WHERE id = ?').bind(me.id).first<UserRow>()
    return c.json(await buildMyProfile(c, fresh!), 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/me',
    tags: ['Cuenta'],
    summary: 'Borrar mi cuenta y todo su contenido',
    description: 'Borra el perfil y, en cascada, publicaciones, motos, rutas, etc. La app debe borrar también el usuario de Firebase.',
    security: auth,
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const db = c.env.DB
    // Ajusta contadores de las personas relacionadas antes del borrado en cascada
    await db.batch([
      db
        .prepare(
          `UPDATE users SET followers_count = max(followers_count - 1, 0)
           WHERE id IN (SELECT following_id FROM follows WHERE follower_id = ? AND status = 'accepted')`,
        )
        .bind(me.id),
      db
        .prepare(
          `UPDATE users SET following_count = max(following_count - 1, 0)
           WHERE id IN (SELECT follower_id FROM follows WHERE following_id = ? AND status = 'accepted')`,
        )
        .bind(me.id),
      db.prepare('DELETE FROM users WHERE id = ?').bind(me.id),
    ])
    // Ficheros en R2 (en segundo plano, por tandas)
    const cleanup = (async () => {
      let cursor: string | undefined
      do {
        const list = await c.env.MEDIA.list({ prefix: `u/${me.id}/`, cursor })
        if (list.objects.length) await c.env.MEDIA.delete(list.objects.map((o) => o.key))
        cursor = list.truncated ? list.cursor : undefined
      } while (cursor)
    })().catch((e) => console.error('r2_cleanup_failed', e))
    try {
      c.executionCtx.waitUntil(cleanup)
    } catch {
      await cleanup
    }
    return c.body(null, 204)
  },
)

// ---------- Ajustes de notificaciones ----------
const SETTINGS_COLS = [
  'push_enabled',
  'notify_follows',
  'notify_likes',
  'notify_comments',
  'notify_meetups',
  'notify_messages',
  'notify_achievements',
] as const

async function readSettings(db: D1Database, userId: string) {
  await db.prepare('INSERT OR IGNORE INTO user_notification_settings (user_id) VALUES (?)').bind(userId).run()
  const r = await db.prepare(`SELECT ${SETTINGS_COLS.join(', ')} FROM user_notification_settings WHERE user_id = ?`).bind(userId).first<Record<string, number>>()
  return Object.fromEntries(SETTINGS_COLS.map((k) => [k, Boolean(r?.[k])])) as z.infer<typeof NotificationSettings>
}

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/me/notification-settings',
    tags: ['Notificaciones'],
    summary: 'Ver qué notificaciones push tengo activadas',
    security: auth,
    responses: { 200: json(NotificationSettings, 'Ajustes'), ...errors },
  }),
  async (c) => c.json(await readSettings(c.env.DB, c.get('user').id), 200),
)

app.openapi(
  createRoute({
    method: 'patch',
    path: '/v1/me/notification-settings',
    tags: ['Notificaciones'],
    summary: 'Activar o desactivar tipos de notificación',
    security: auth,
    request: { body: body(NotificationSettings.partial().openapi('NotificationSettingsPatch')) },
    responses: { 200: json(NotificationSettings, 'Ajustes actualizados'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const db = c.env.DB
    await readSettings(db, me.id)
    const entries = SETTINGS_COLS.filter((k) => b[k] !== undefined)
    if (entries.length) {
      await db
        .prepare(`UPDATE user_notification_settings SET ${entries.map((k) => `${k} = ?`).join(', ')}, updated_at = ? WHERE user_id = ?`)
        .bind(...entries.map((k) => (b[k] ? 1 : 0)), now(), me.id)
        .run()
    }
    return c.json(await readSettings(db, me.id), 200)
  },
)

// ---------- Dispositivos (push) ----------
const Device = z.object({ id: Id, platform: z.enum(['android', 'ios']), last_seen_at: z.number() }).openapi('Device')

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/me/devices',
    tags: ['Notificaciones'],
    summary: 'Registrar este móvil para recibir notificaciones push (token FCM)',
    security: auth,
    request: {
      body: body(z.object({ fcm_token: z.string().min(20).max(4096), platform: z.enum(['android', 'ios']) }).openapi('DeviceBody')),
    },
    responses: { 200: json(Device, 'Dispositivo registrado'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const db = c.env.DB
    const id = uuidv7()
    const ts = now()
    // Si el token ya existía (otro usuario en el mismo móvil), pasa a este usuario
    await db
      .prepare(
        `INSERT INTO devices (id, user_id, fcm_token, platform, last_seen_at) VALUES (?, ?, ?, ?, ?)
         ON CONFLICT (fcm_token) DO UPDATE SET user_id = excluded.user_id, platform = excluded.platform, last_seen_at = excluded.last_seen_at`,
      )
      .bind(id, me.id, b.fcm_token, b.platform, ts)
      .run()
    const d = await db.prepare('SELECT id, platform, last_seen_at FROM devices WHERE fcm_token = ?').bind(b.fcm_token).first<z.infer<typeof Device>>()
    return c.json(d!, 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/me/devices/{id}',
    tags: ['Notificaciones'],
    summary: 'Quitar un móvil (al cerrar sesión)',
    security: auth,
    request: { params: z.object({ id: Id.openapi({ param: { name: 'id', in: 'path' } }) }) },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const { id } = c.req.valid('param')
    const r = await c.env.DB.prepare('DELETE FROM devices WHERE id = ? AND user_id = ?').bind(id, c.get('user').id).run()
    if (!r.meta.changes) throw notFound()
    return c.body(null, 204)
  },
)

// ---------- Provincias ----------
app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/provinces',
    tags: ['Etiquetas'],
    summary: 'Las 52 provincias, para el selector del registro',
    description: 'Lista fija, ordenada por nombre. No necesita haber creado el perfil.',
    security: auth,
    responses: { 200: json(z.object({ items: z.array(Province) }), 'Provincias'), ...errors },
  }),
  async (c) => {
    const items = Object.entries(PROVINCES)
      .map(([id, name]) => ({ id: Number(id), name }))
      .sort((a, b) => a.name.localeCompare(b.name, 'es'))
    return c.json({ items }, 200)
  },
)

// ---------- Etiquetas ----------
app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/tags',
    tags: ['Etiquetas'],
    summary: 'Lista cerrada de etiquetas de motero',
    security: auth,
    responses: { 200: json(z.object({ items: z.array(Tag) }), 'Etiquetas activas'), ...errors },
  }),
  async (c) => {
    const r = await c.env.DB.prepare(
      'SELECT id, slug, name, tag_group AS "group" FROM tags WHERE is_active = 1 ORDER BY tag_group, sort_order',
    ).all<z.infer<typeof Tag>>()
    return c.json({ items: r.results }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'put',
    path: '/v1/me/tags',
    tags: ['Etiquetas'],
    summary: 'Elegir mis etiquetas (máximo 5, sustituye las anteriores)',
    security: auth,
    request: {
      body: body(z.object({ tag_ids: z.array(z.number().int().positive()).max(5).openapi({ example: [2, 13] }) }).openapi('MyTagsBody')),
    },
    responses: { 200: json(z.object({ items: z.array(Tag) }), 'Mis etiquetas'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const ids = [...new Set(c.req.valid('json').tag_ids)]
    const db = c.env.DB
    if (ids.length) {
      const found = await db
        .prepare(`SELECT count(*) AS n FROM tags WHERE is_active = 1 AND id IN (${ids.map(() => '?').join(',')})`)
        .bind(...ids)
        .first<{ n: number }>()
      if (found?.n !== ids.length) throw badRequest('INVALID_TAG', 'Alguna etiqueta no existe.')
    }
    try {
      await db.batch([
        db.prepare('DELETE FROM user_tags WHERE user_id = ?').bind(me.id),
        ...ids.map((t) => db.prepare('INSERT INTO user_tags (user_id, tag_id) VALUES (?, ?)').bind(me.id, t)),
      ])
    } catch (e) {
      throw fromDbError(e) ?? e
    }
    const r = await db
      .prepare(
        `SELECT t.id, t.slug, t.name, t.tag_group AS "group" FROM user_tags ut JOIN tags t ON t.id = ut.tag_id
         WHERE ut.user_id = ? ORDER BY t.tag_group, t.sort_order`,
      )
      .bind(me.id)
      .all<z.infer<typeof Tag>>()
    return c.json({ items: r.results }, 200)
  },
)

export default app
