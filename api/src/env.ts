import type { UserRow } from './lib/types'

export type Bindings = {
  DB: D1Database
  MEDIA: R2Bucket
  /** Ubicación en directo de las quedadas (un Durable Object por quedada) */
  MEETUP_LIVE: DurableObjectNamespace
  RL_IP?: RateLimit
  RL_USER?: RateLimit
  RL_WRITE?: RateLimit

  FIREBASE_PROJECT_ID: string
  FIREBASE_PROJECT_NUMBER: string
  APP_CHECK_REQUIRED: string
  SWAGGER_ENABLED: string
  DEV_AUTH: string
  RATE_LIMIT_ENABLED?: string

  R2_BUCKET_NAME: string
  R2_ACCOUNT_ID?: string
  R2_ACCESS_KEY_ID?: string
  R2_SECRET_ACCESS_KEY?: string
  /** 'true' = el móvil baja las fotos directamente de R2 (antes del arreglo del bloqueo). */
  MEDIA_DIRECT_R2?: string

  ORS_API_KEY?: string
  FCM_SERVICE_ACCOUNT?: string
  /** Clave del panel de administración de escritorio (wrangler secret put ADMIN_PANEL_KEY) */
  ADMIN_PANEL_KEY?: string
}

export type Variables = {
  firebaseUid: string
  user: UserRow
}

export type AppEnv = { Bindings: Bindings; Variables: Variables }
