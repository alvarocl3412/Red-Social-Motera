import type { Bindings } from '../env'
import { CLOSES_AT_SQL } from '../live/window'
import { checkAchievements } from './achievements'
import { now } from './ids'

/** Distancia máxima a la salida para iniciar la quedada o hacer check-in. */
export const CHECKIN_RADIUS_M = 500
/** Si un asistente graba la ruta durante la quedada, tiene que hacer al menos esta parte del recorrido… */
export const MIN_ROUTE_SHARE = 0.5
/** …o, si la quedada no tiene ruta, al menos estos km. */
export const MIN_RIDE_M = 10_000
/** Se tienen en cuenta las grabaciones que empiezan hasta 30 min antes de iniciar la quedada. */
const RIDE_EARLY_S = 30 * 60

/** Lo mínimo de un Context de Hono que usan notify y checkAchievements (vale también en el cron). */
type Ctx = { env: Bindings; executionCtx?: { waitUntil(p: Promise<unknown>): void } }

export function distanceM(lat1: number, lng1: number, lat2: number, lng2: number) {
  const R = 6_371_000
  const toRad = (d: number) => (d * Math.PI) / 180
  const dLat = toRad(lat2 - lat1)
  const dLng = toRad(lng2 - lng1)
  const s = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2
  return 2 * R * Math.asin(Math.sqrt(s))
}

/**
 * Cierra una quedada iniciada: corta el directo, decide quién asistió de
 * verdad y da los logros de organizar y asistir. Solo hace algo la primera
 * vez (closed_at). Con [award] = false (quedada cancelada) no cuenta a nadie.
 * Devuelve true si la ha cerrado ahora.
 */
export async function closeMeetup(c: Ctx, id: string, opts: { award?: boolean } = {}) {
  const db = c.env.DB
  const t = now()
  const res = await db
    .prepare('UPDATE meetups SET closed_at = ?1, ended_at = coalesce(ended_at, ?1) WHERE id = ?2 AND started_at IS NOT NULL AND closed_at IS NULL')
    .bind(t, id)
    .run()
  if (!res.meta.changes) return false

  try {
    const stub = c.env.MEETUP_LIVE.get(c.env.MEETUP_LIVE.idFromName(id))
    await stub.fetch('https://live/end', { method: 'POST' })
  } catch (e) {
    console.error('live_end_failed', e)
  }
  if (opts.award === false) return true

  const m = await db
    .prepare(
      `SELECT m.organizer_id, m.started_at, m.ended_at, m.status, r.distance_m AS route_m
       FROM meetups m LEFT JOIN routes r ON r.id = m.route_id WHERE m.id = ?`,
    )
    .bind(id)
    .first<{ organizer_id: string; started_at: number; ended_at: number; status: string; route_m: number | null }>()
  if (!m || m.status !== 'scheduled') return true

  // Apuntados (o el organizador) que hicieron check-in. Si grabaron durante
  // la quedada, la grabación más larga tiene que llegar al mínimo.
  const rows = await db
    .prepare(
      `SELECT ci.user_id,
              (SELECT max(distance_m) FROM rides r
                WHERE r.user_id = ci.user_id AND r.started_at <= ?2 AND r.ended_at >= ?3) AS ride_m
       FROM meetup_checkins ci
       JOIN meetup_attendees ma ON ma.meetup_id = ci.meetup_id AND ma.user_id = ci.user_id AND ma.response IN ('going', 'maybe')
       WHERE ci.meetup_id = ?1`,
    )
    .bind(id, m.ended_at, m.started_at - RIDE_EARLY_S)
    .all<{ user_id: string; ride_m: number | null }>()
  const minRide = m.route_m ? m.route_m * MIN_ROUTE_SHARE : MIN_RIDE_M
  const counted = rows.results.filter((r) => r.ride_m == null || r.ride_m >= minRide).map((r) => r.user_id)
  if (counted.length) {
    await db
      .prepare(`UPDATE meetup_checkins SET counted = 1 WHERE meetup_id = ? AND user_id IN (${counted.map(() => '?').join(',')})`)
      .bind(id, ...counted)
      .run()
  }
  for (const uid of new Set([m.organizer_id, ...counted])) {
    await checkAchievements(c as any, uid)
  }
  return true
}

/** Cron: cierra las quedadas que han pasado su hora de cierre automático. */
export async function closeExpiredMeetups(c: Ctx) {
  const r = await c.env.DB.prepare(
    `SELECT id FROM meetups m WHERE m.started_at IS NOT NULL AND m.closed_at IS NULL
       AND (m.ended_at IS NOT NULL OR ${CLOSES_AT_SQL('m')} < ?) LIMIT 200`,
  )
    .bind(now())
    .all<{ id: string; status: string }>()
  for (const { id } of r.results) {
    try {
      await closeMeetup(c, id)
    } catch (e) {
      console.error('close_meetup_failed', id, e)
    }
  }
  return r.results.length
}
