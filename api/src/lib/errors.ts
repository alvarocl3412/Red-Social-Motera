import type { ContentfulStatusCode } from 'hono/utils/http-status'

/** Error de negocio que la API devuelve con el formato común { error: { code, message, details } } */
export class ApiError extends Error {
  constructor(
    public status: ContentfulStatusCode,
    public code: string,
    message: string,
    public details?: Record<string, unknown>,
  ) {
    super(message)
  }
}

export const badRequest = (code: string, message: string, details?: Record<string, unknown>) =>
  new ApiError(400, code, message, details)
export const unauthorized = (message = 'Necesitas iniciar sesión.') => new ApiError(401, 'UNAUTHORIZED', message)
export const forbidden = (code: string, message: string, details?: Record<string, unknown>) =>
  new ApiError(403, code, message, details)
export const notFound = (message = 'No existe o no tienes acceso.') => new ApiError(404, 'NOT_FOUND', message)
export const conflict = (code: string, message: string) => new ApiError(409, code, message)

/** Traduce errores de D1/SQLite (triggers y restricciones) a errores de la API */
export function fromDbError(err: unknown): ApiError | null {
  const msg = err instanceof Error ? err.message : String(err)
  if (msg.includes('under_16')) return badRequest('UNDER_16', 'Tienes que tener al menos 16 años.')
  if (msg.includes('max_5_tags')) return badRequest('MAX_5_TAGS', 'Puedes elegir como máximo 5 etiquetas.')
  if (msg.includes('wrong_ban_number')) return conflict('WRONG_BAN_NUMBER', 'El número de baneo no es el siguiente.')
  if (msg.includes('UNIQUE constraint failed: users.username'))
    return conflict('USERNAME_TAKEN', 'Ese nombre de usuario ya está en uso.')
  if (msg.includes('UNIQUE constraint failed: clubs.name'))
    return conflict('CLUB_NAME_TAKEN', 'Ya existe un club con ese nombre.')
  if (msg.includes('UNIQUE constraint failed: club_members.user_id'))
    return conflict('ALREADY_IN_CLUB', 'Ya perteneces a un club. Sal de él para unirte a otro.')
  if (msg.includes('UNIQUE constraint failed')) return conflict('ALREADY_EXISTS', 'Ya existe.')
  if (msg.includes('FOREIGN KEY constraint failed')) return badRequest('INVALID_REFERENCE', 'Algún id indicado no existe.')
  if (msg.includes('CHECK constraint failed')) return badRequest('INVALID_DATA', 'Algún dato no cumple las reglas.')
  return null
}
