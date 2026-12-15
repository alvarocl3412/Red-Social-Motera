import { OpenAPIHono } from '@hono/zod-openapi'
import type { AppEnv } from '../env'
import { badRequest } from './errors'

/** Router con validación: cualquier dato mal formado devuelve 400 con el campo que falla */
export const newRouter = () =>
  new OpenAPIHono<AppEnv>({
    defaultHook: (result) => {
      if (!result.success) {
        const issue = result.error.issues[0]
        const field = issue?.path?.join('.') || 'body'
        throw badRequest('VALIDATION_ERROR', `El campo ${field} no es válido: ${issue?.message ?? ''}`.trim(), {
          field,
          issues: result.error.issues.slice(0, 10).map((i) => ({ path: i.path.join('.'), message: i.message })),
        })
      }
    },
  })
