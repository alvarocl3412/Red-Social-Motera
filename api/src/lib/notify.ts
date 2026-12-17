import { SignJWT, importPKCS8 } from 'jose'
import type { Context } from 'hono'
import type { AppEnv, Bindings } from '../env'
import { uuidv7 } from './ids'

export type NotificationType =
  | 'follow'
  | 'follow_request'
  | 'follow_accepted'
  | 'like'
  | 'comment'
  | 'meetup_update'
  | 'meetup_cancelled'
  | 'meetup_started'
  | 'message'
  | 'club_message'
  | 'achievement'

const SETTING_FOR: Record<NotificationType, string> = {
  follow: 'notify_follows',
  follow_request: 'notify_follows',
  follow_accepted: 'notify_follows',
  like: 'notify_likes',
  comment: 'notify_comments',
  meetup_update: 'notify_meetups',
  meetup_cancelled: 'notify_meetups',
  meetup_started: 'notify_meetups',
  message: 'notify_messages',
  club_message: 'notify_messages',
  achievement: 'notify_achievements',
}

const TEXT: Record<NotificationType, (actor: string, detail?: string | null) => string> = {
  follow: (a) => `${a} ha empezado a seguirte`,
  follow_request: (a) => `${a} quiere seguirte`,
  follow_accepted: (a) => `${a} ha aceptado tu solicitud`,
  like: (a) => `A ${a} le gusta tu publicación`,
  comment: (a) => `${a} ha comentado tu publicación`,
  meetup_update: (_, detail) => detail ?? 'Una quedada a la que vas ha cambiado',
  meetup_cancelled: () => 'Una quedada a la que ibas se ha cancelado',
  meetup_started: (a) => `${a} ha iniciado la quedada. ¿Compartes tu ubicación con el grupo?`,
  message: (a) => `Nuevo mensaje de ${a}`,
  club_message: (a) => `${a} ha escrito en el chat del club`,
  achievement: (_, detail) => (detail ? `¡Logro conseguido: ${detail}!` : '¡Has conseguido un logro nuevo!'),
}

export type NewNotification = {
  userId: string
  actorId?: string | null
  type: NotificationType
  targetType?: string | null
  targetId?: string | null
  /** Texto extra para el push (p. ej. el nombre del logro). No se guarda. */
  detail?: string | null
}

/**
 * Guarda la notificación (salvo los mensajes, que ya tienen su chat) y envía el push
 * en segundo plano si el usuario lo tiene activado. Nunca notifica a uno mismo.
 */
export async function notify(c: Context<AppEnv>, n: NewNotification) {
  if (n.actorId && n.actorId === n.userId) return
  const db = c.env.DB
  // Los mensajes privados y del club no se guardan como notificación: ya tienen su chat.
  // «Quedada iniciada» solo es un push (vale en el momento).
  if (n.type !== 'message' && n.type !== 'club_message' && n.type !== 'meetup_started') {
    await db
      .prepare('INSERT INTO notifications (id, user_id, actor_id, type, target_type, target_id) VALUES (?, ?, ?, ?, ?, ?)')
      .bind(uuidv7(), n.userId, n.actorId ?? null, n.type, n.targetType ?? null, n.targetId ?? null)
      .run()
  }
  if (!c.env.FCM_SERVICE_ACCOUNT) return
  const task = sendPush(c.env, n).catch((e) => console.error('push_failed', e))
  try {
    c.executionCtx.waitUntil(task)
  } catch {
    await task
  }
}

async function sendPush(env: Bindings, n: NewNotification) {
  const db = env.DB
  const setting = SETTING_FOR[n.type]
  const s = await db
    .prepare(`SELECT push_enabled, ${setting} AS wanted FROM user_notification_settings WHERE user_id = ?`)
    .bind(n.userId)
    .first<{ push_enabled: number; wanted: number }>()
  if (s && (!s.push_enabled || !s.wanted)) return
  const devices = await db.prepare('SELECT id, fcm_token FROM devices WHERE user_id = ?').bind(n.userId).all<{ id: string; fcm_token: string }>()
  if (!devices.results.length) return
  const actor = n.actorId
    ? await db.prepare('SELECT display_name FROM users WHERE id = ?').bind(n.actorId).first<{ display_name: string }>()
    : null
  const body = TEXT[n.type](actor?.display_name ?? 'Alguien', n.detail)
  const sa = JSON.parse(env.FCM_SERVICE_ACCOUNT!) as { client_email: string; private_key: string; project_id?: string }
  const token = await googleAccessToken(sa)
  const project = sa.project_id ?? env.FIREBASE_PROJECT_ID
  for (const d of devices.results.slice(0, 10)) {
    const res = await fetch(`https://fcm.googleapis.com/v1/projects/${project}/messages:send`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        message: {
          token: d.fcm_token,
          notification: { title: 'MotoVerse', body },
          data: { type: n.type, target_type: n.targetType ?? '', target_id: n.targetId ?? '' },
        },
      }),
    })
    // Token caducado o desinstalada la app: se borra el dispositivo
    if (res.status === 404 || res.status === 400) {
      await db.prepare('DELETE FROM devices WHERE id = ?').bind(d.id).run()
    }
  }
}

const cachedTokens = new Map<string, { token: string; exp: number }>()

/** Token de acceso de Google con la cuenta de servicio de Firebase */
export async function googleAccessToken(
  sa: { client_email: string; private_key: string },
  scope = 'https://www.googleapis.com/auth/firebase.messaging',
) {
  const nowS = Math.floor(Date.now() / 1000)
  const cached = cachedTokens.get(scope)
  if (cached && cached.exp > nowS + 60) return cached.token
  const key = await importPKCS8(sa.private_key, 'RS256')
  const assertion = await new SignJWT({ scope })
    .setProtectedHeader({ alg: 'RS256', typ: 'JWT' })
    .setIssuer(sa.client_email)
    .setAudience('https://oauth2.googleapis.com/token')
    .setIssuedAt(nowS)
    .setExpirationTime(nowS + 3600)
    .sign(key)
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }),
  })
  if (!res.ok) throw new Error(`google_token_${res.status}`)
  const data = (await res.json()) as { access_token: string; expires_in: number }
  cachedTokens.set(scope, { token: data.access_token, exp: nowS + data.expires_in })
  return data.access_token
}
