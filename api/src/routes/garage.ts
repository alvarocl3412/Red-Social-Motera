import { createRoute, z } from '@hono/zod-openapi'
import { loadVisibleUser } from '../lib/access'
import { badRequest, forbidden, notFound } from '../lib/errors'
import { uuidv7 } from '../lib/ids'
import { assertOwnMedia } from '../lib/media'
import { url } from '../lib/present'
import { newRouter } from '../lib/router'
import type { Row } from '../lib/types'
import { auth, body, errors, Id, IdParam, json, MediaKey, noContent, Timestamp } from '../schemas/common'

const app = newRouter()

const MotoPhoto = z
  .object({ id: Id, url: z.string().nullable(), width: z.number().nullable(), height: z.number().nullable(), position: z.number() })
  .openapi('MotorcyclePhoto')

const Motorcycle = z
  .object({
    id: Id,
    user_id: Id,
    brand: z.string().openapi({ example: 'Honda' }),
    model: z.string().openapi({ example: 'Africa Twin' }),
    year: z.number().nullable().openapi({ example: 2022 }),
    displacement_cc: z.number().nullable().openapi({ example: 1084 }),
    description: z.string().nullable(),
    is_main: z.boolean(),
    odometer_km: z.number().openapi({ description: 'Km de la moto: los que puso el usuario + los grabados con MotoVerse', example: 18300 }),
    total_km: z.number().openapi({ description: 'Solo los km grabados con MotoVerse con esta moto' }),
    photos: z.array(MotoPhoto),
    created_at: Timestamp,
  })
  .openapi('Motorcycle')

const MotoBody = z
  .object({
    brand: z.string().trim().min(1).max(50),
    model: z.string().trim().min(1).max(80),
    year: z.number().int().min(1885).max(2100).nullish(),
    displacement_cc: z.number().int().positive().max(5000).nullish(),
    description: z.string().max(1000).nullish(),
    is_main: z.boolean().default(false).openapi({ description: 'Moto principal (solo una)' }),
    odometer_km: z
      .number()
      .int()
      .min(0)
      .max(2_000_000)
      .nullish()
      .openapi({ description: 'Km que marca ahora el cuentakilómetros. No cuentan para el perfil ni los logros.', example: 18000 }),
  })
  .openapi('MotorcycleBody')

const MotoPatch = MotoBody.partial().openapi('MotorcyclePatch')

async function present(c: any, m: Row) {
  const photos = await c.env.DB.prepare(
    'SELECT id, r2_key, width, height, position FROM motorcycle_photos WHERE motorcycle_id = ? ORDER BY position, created_at',
  )
    .bind(m.id)
    .all()
  return {
    id: m.id,
    user_id: m.user_id,
    brand: m.brand,
    model: m.model,
    year: m.year,
    displacement_cc: m.displacement_cc,
    description: m.description,
    is_main: Boolean(m.is_main),
    odometer_km: Math.round((m.odometer_base_m + m.total_distance_m) / 1000),
    total_km: Math.round(m.total_distance_m / 100) / 10,
    photos: await Promise.all(
      photos.results.map(async (p: Row) => ({ id: p.id, url: await url(c, p.r2_key), width: p.width, height: p.height, position: p.position })),
    ),
    created_at: m.created_at,
  }
}

async function myMoto(db: D1Database, userId: string, id: string) {
  const m = await db.prepare('SELECT * FROM motorcycles WHERE id = ? AND user_id = ?').bind(id, userId).first<Row>()
  if (!m) throw notFound()
  return m
}

app.openapi(
  createRoute({
    method: 'get',
    path: '/v1/users/{id}/motorcycles',
    tags: ['Garaje'],
    summary: 'Garaje de un usuario (0 o más motos)',
    security: auth,
    request: { params: IdParam },
    responses: { 200: json(z.object({ items: z.array(Motorcycle) }), 'Motos'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const { rel } = await loadVisibleUser(c.env.DB, me.id, id)
    if (!rel.canSeeContent) throw forbidden('PRIVATE_ACCOUNT', 'Esta cuenta es privada.')
    const r = await c.env.DB.prepare('SELECT * FROM motorcycles WHERE user_id = ? ORDER BY is_main DESC, created_at').bind(id).all<Row>()
    return c.json({ items: await Promise.all(r.results.map((m) => present(c, m))) }, 200)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/me/motorcycles',
    tags: ['Garaje'],
    summary: 'Añadir una moto a mi garaje',
    security: auth,
    request: { body: body(MotoBody) },
    responses: { 201: json(Motorcycle, 'Moto creada'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const b = c.req.valid('json')
    const db = c.env.DB
    const id = uuidv7()
    const stmts = []
    if (b.is_main) stmts.push(db.prepare('UPDATE motorcycles SET is_main = 0 WHERE user_id = ?').bind(me.id))
    stmts.push(
      db
        .prepare(
          'INSERT INTO motorcycles (id, user_id, brand, model, year, displacement_cc, description, is_main, odometer_base_m) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
        )
        .bind(id, me.id, b.brand, b.model, b.year ?? null, b.displacement_cc ?? null, b.description ?? null, b.is_main ? 1 : 0, (b.odometer_km ?? 0) * 1000),
    )
    await db.batch(stmts)
    return c.json(await present(c, await myMoto(db, me.id, id)), 201)
  },
)

app.openapi(
  createRoute({
    method: 'patch',
    path: '/v1/me/motorcycles/{id}',
    tags: ['Garaje'],
    summary: 'Editar una de mis motos',
    security: auth,
    request: { params: IdParam, body: body(MotoPatch) },
    responses: { 200: json(Motorcycle, 'Moto actualizada'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const b = c.req.valid('json')
    const db = c.env.DB
    const current = await myMoto(db, me.id, id)
    const cols = ['brand', 'model', 'year', 'displacement_cc', 'description'] as const
    const sets: string[] = []
    const vals: unknown[] = []
    for (const col of cols) {
      if (b[col] !== undefined) {
        sets.push(`${col} = ?`)
        vals.push(b[col])
      }
    }
    if (b.is_main !== undefined) {
      sets.push('is_main = ?')
      vals.push(b.is_main ? 1 : 0)
    }
    if (b.odometer_km !== undefined && b.odometer_km !== null) {
      // Lo que marca ahora el cuentakilómetros menos lo ya grabado con MotoVerse
      sets.push('odometer_base_m = ?')
      vals.push(Math.max(b.odometer_km * 1000 - current.total_distance_m, 0))
    }
    if (!sets.length) throw badRequest('NOTHING_TO_UPDATE', 'No has enviado ningún cambio.')
    const stmts = []
    if (b.is_main) stmts.push(db.prepare('UPDATE motorcycles SET is_main = 0 WHERE user_id = ?').bind(me.id))
    stmts.push(db.prepare(`UPDATE motorcycles SET ${sets.join(', ')} WHERE id = ?`).bind(...vals, id))
    await db.batch(stmts)
    return c.json(await present(c, await myMoto(db, me.id, id)), 200)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/me/motorcycles/{id}',
    tags: ['Garaje'],
    summary: 'Quitar una moto de mi garaje',
    security: auth,
    request: { params: IdParam },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const db = c.env.DB
    await myMoto(db, me.id, id)
    const photos = await db.prepare('SELECT r2_key FROM motorcycle_photos WHERE motorcycle_id = ?').bind(id).all<{ r2_key: string }>()
    await db.prepare('DELETE FROM motorcycles WHERE id = ?').bind(id).run()
    if (photos.results.length) await c.env.MEDIA.delete(photos.results.map((p) => p.r2_key))
    return c.body(null, 204)
  },
)

app.openapi(
  createRoute({
    method: 'post',
    path: '/v1/me/motorcycles/{id}/photos',
    tags: ['Garaje'],
    summary: 'Añadir una foto a una moto (subida antes con /v1/uploads, purpose motorcycle_photo)',
    security: auth,
    request: {
      params: IdParam,
      body: body(
        z
          .object({
            key: MediaKey,
            width: z.number().int().positive().max(10000).nullish(),
            height: z.number().int().positive().max(10000).nullish(),
            position: z.number().int().min(0).max(19).default(0),
          })
          .openapi('MotorcyclePhotoBody'),
      ),
    },
    responses: { 201: json(Motorcycle, 'Moto con la foto añadida'), ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id } = c.req.valid('param')
    const b = c.req.valid('json')
    const db = c.env.DB
    await myMoto(db, me.id, id)
    const n = await db.prepare('SELECT count(*) AS n FROM motorcycle_photos WHERE motorcycle_id = ?').bind(id).first<{ n: number }>()
    if ((n?.n ?? 0) >= 20) throw badRequest('MAX_PHOTOS', 'Una moto puede tener como máximo 20 fotos.')
    await assertOwnMedia(c.env, me.id, b.key, ['motorcycle_photo'])
    await db
      .prepare('INSERT INTO motorcycle_photos (id, motorcycle_id, r2_key, width, height, position) VALUES (?, ?, ?, ?, ?, ?)')
      .bind(uuidv7(), id, b.key, b.width ?? null, b.height ?? null, b.position)
      .run()
    return c.json(await present(c, await myMoto(db, me.id, id)), 201)
  },
)

app.openapi(
  createRoute({
    method: 'delete',
    path: '/v1/me/motorcycles/{id}/photos/{photoId}',
    tags: ['Garaje'],
    summary: 'Borrar una foto de una moto',
    security: auth,
    request: {
      params: z.object({
        id: Id.openapi({ param: { name: 'id', in: 'path' } }),
        photoId: Id.openapi({ param: { name: 'photoId', in: 'path' } }),
      }),
    },
    responses: { ...noContent, ...errors },
  }),
  async (c) => {
    const me = c.get('user')
    const { id, photoId } = c.req.valid('param')
    const db = c.env.DB
    await myMoto(db, me.id, id)
    const p = await db.prepare('SELECT r2_key FROM motorcycle_photos WHERE id = ? AND motorcycle_id = ?').bind(photoId, id).first<{ r2_key: string }>()
    if (!p) throw notFound()
    await db.prepare('DELETE FROM motorcycle_photos WHERE id = ?').bind(photoId).run()
    await c.env.MEDIA.delete(p.r2_key)
    return c.body(null, 204)
  },
)

export default app
