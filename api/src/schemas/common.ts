import { z } from '@hono/zod-openapi'

export const ErrorSchema = z
  .object({
    error: z.object({
      code: z.string().openapi({ example: 'VALIDATION_ERROR' }),
      message: z.string().openapi({ example: 'El campo username no es válido.' }),
      details: z.record(z.string(), z.unknown()).optional(),
    }),
  })
  .openapi('Error')

const err = (description: string) => ({ description, content: { 'application/json': { schema: ErrorSchema } } })

/** Errores comunes de las rutas con sesión */
export const errors = {
  400: err('Datos no válidos'),
  401: err('Sin sesión, token falso o caducado'),
  403: err('Baneado, sin registrar o sin permiso'),
  404: err('No existe o no puedes verlo'),
  429: err('Demasiadas peticiones'),
} as const

export const conflictError = { 409: err('Ya existe') } as const

export const json = <T extends z.ZodType>(schema: T, description: string) => ({
  description,
  content: { 'application/json': { schema } },
})

export const body = <T extends z.ZodType>(schema: T, description?: string) => ({
  required: true,
  description,
  content: { 'application/json': { schema } },
})

export const noContent = { 204: { description: 'Hecho, sin contenido' } } as const

export const auth = [{ Bearer: [] as string[] }]

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

export const Id = z.string().regex(UUID_RE, 'Debe ser un UUID').openapi({ example: '01939a6e-1c2b-7d3e-8f40-1a2b3c4d5e6f' })

export const IdParam = z.object({ id: Id.openapi({ param: { name: 'id', in: 'path' } }) })
export const UserIdParam = z.object({ userId: Id.openapi({ param: { name: 'userId', in: 'path' } }) })
export const IdUserIdParams = z.object({
  id: Id.openapi({ param: { name: 'id', in: 'path' } }),
  userId: Id.openapi({ param: { name: 'userId', in: 'path' } }),
})

export const PageQuery = z.object({
  limit: z.coerce.number().int().min(1).max(50).default(20).openapi({ param: { name: 'limit', in: 'query' }, example: 20 }),
  cursor: z.string().max(500).optional().openapi({ param: { name: 'cursor', in: 'query' } }),
})

/** Paginación dentro del cuerpo (búsquedas POST) */
export const PageBody = {
  limit: z.number().int().min(1).max(50).default(20).openapi({ example: 20 }),
  cursor: z.string().max(500).nullish(),
}

export const Paginated = <T extends z.ZodType>(item: T, name: string) =>
  z
    .object({
      items: z.array(item),
      next_cursor: z.string().nullable().openapi({ description: 'null cuando no hay más resultados' }),
    })
    .openapi(name)

export const Lat = z.number().min(-90).max(90).openapi({ example: 40.4168 })
export const Lng = z.number().min(-180).max(180).openapi({ example: -3.7038 })
export const Timestamp = z.number().int().openapi({ description: 'Segundos Unix', example: 1767225600 })
export const MediaKey = z.string().min(1).max(300).openapi({ example: 'u/01939a6e-.../post_photo/01939a6f-....jpg' })

export const UserSummary = z
  .object({
    id: Id,
    username: z.string().openapi({ example: 'alvaro_r1' }),
    display_name: z.string().openapi({ example: 'Álvaro' }),
    avatar_url: z.string().nullable(),
    is_private: z.boolean(),
  })
  .openapi('UserSummary')

export const Ok = z.object({ ok: z.literal(true) }).openapi('Ok')
