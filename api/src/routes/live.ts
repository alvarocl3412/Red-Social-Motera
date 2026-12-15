import { Hono } from 'hono'
import type { AppEnv } from '../env'
import { canSeeMeetup } from '../lib/access'
import { ApiError, forbidden, notFound } from '../lib/errors'
import { url } from '../lib/present'
import type { LiveUser } from '../live/meetup-live'
import { LIVE_AFTER_S, liveState } from '../live/window'

/**
 * Ubicación en directo de una quedada (WebSocket). Pasa por los mismos
 * controles que el resto de /v1 (App Check, token, usuario no baneado) y
 * además: la quedada se puede ver, no está cancelada, estás apuntado
 * (voy / quizá) y está en curso (el organizador la ha iniciado y no la ha
 * finalizado; como mucho hasta 12 h después de la hora).
 */
const app = new Hono<AppEnv>()

app.get('/v1/meetups/:id/live', async (c) => {
  const me = c.get('user')
  const id = c.req.param('id')
  if (!/^[0-9a-f-]{36}$/i.test(id)) throw notFound()
  const db = c.env.DB
  const m = await db.prepare('SELECT * FROM meetups WHERE id = ?').bind(id).first<Record<string, any>>()
  if (!m || !(await canSeeMeetup(db, me.id, m))) throw notFound()
  if (m.status === 'cancelled') throw forbidden('MEETUP_CANCELLED', 'La quedada está cancelada.')
  const going = await db
    .prepare("SELECT 1 FROM meetup_attendees WHERE meetup_id = ? AND user_id = ? AND response IN ('going', 'maybe')")
    .bind(id, me.id)
    .first()
  if (!going) throw forbidden('NOT_ATTENDING', 'Apúntate a la quedada para ver dónde va el grupo.')
  const until = m.starts_at + LIVE_AFTER_S
  const state = liveState(m as any)
  if (state === 'not_started') throw forbidden('LIVE_NOT_STARTED', 'El organizador aún no ha iniciado la quedada.')
  if (state === 'finished') throw forbidden('LIVE_FINISHED', 'La quedada ya ha terminado.')
  if (c.req.header('Upgrade')?.toLowerCase() !== 'websocket') {
    throw new ApiError(426, 'UPGRADE_REQUIRED', 'Conecta por WebSocket.')
  }
  const blocks = await db
    .prepare('SELECT blocked_id AS id FROM blocks WHERE blocker_id = ?1 UNION SELECT blocker_id FROM blocks WHERE blocked_id = ?1')
    .bind(me.id)
    .all<{ id: string }>()
  const user: LiveUser = {
    id: me.id,
    username: me.username,
    display_name: me.display_name,
    avatar_url: await url(c, me.avatar_key),
    hide: blocks.results.map((b) => b.id),
    until,
  }
  const stub = c.env.MEETUP_LIVE.get(c.env.MEETUP_LIVE.idFromName(id))
  const headers = new Headers({ Upgrade: 'websocket', 'X-Live-User': JSON.stringify(user) })
  return stub.fetch('https://live/connect', { headers })
})

export default app
