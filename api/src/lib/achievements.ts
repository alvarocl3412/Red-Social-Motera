import type { Context } from 'hono'
import type { AppEnv } from '../env'
import { notify } from './notify'

/**
 * Recalcula las asistencias a quedadas y desbloquea los logros que el usuario ya cumple.
 * Devuelve los códigos desbloqueados ahora.
 */
export async function checkAchievements(c: Context<AppEnv>, userId: string): Promise<string[]> {
  const db = c.env.DB
  await db
    .prepare(
      // Solo cuentan las asistencias validadas al cerrar la quedada (check-in
      // con GPS en la salida); apuntarse sin ir no suma.
      `UPDATE users SET meetups_attended_count = (
         SELECT count(*) FROM meetup_checkins ci JOIN meetups m ON m.id = ci.meetup_id
         WHERE ci.user_id = ?1 AND ci.counted = 1 AND m.status = 'scheduled' AND m.closed_at IS NOT NULL
       ) WHERE id = ?1`,
    )
    .bind(userId)
    .run()

  // Hora de Madrid aproximada: +2 h de abril a octubre (verano), +1 h el resto.
  const madridHour = (col: string) =>
    `CAST(strftime('%H', ${col} + CASE WHEN strftime('%m', ${col}, 'unixepoch') BETWEEN '04' AND '10' THEN 7200 ELSE 3600 END, 'unixepoch') AS INTEGER)`
  const s = await db
    .prepare(
      `SELECT u.total_distance_m, u.posts_count, u.meetups_attended_count, u.followers_count,
              (SELECT count(*) FROM routes WHERE user_id = u.id AND visibility <> 'private') AS routes_count,
              (SELECT coalesce(max(distance_m), 0) FROM rides WHERE user_id = u.id) AS longest_ride_m,
              EXISTS (SELECT 1 FROM rides r WHERE r.user_id = u.id
                        AND ${madridHour('r.started_at')} BETWEEN 5 AND 6) AS early_ride,
              EXISTS (SELECT 1 FROM rides r WHERE r.user_id = u.id
                        AND (${madridHour('r.started_at')} >= 22 OR ${madridHour('r.started_at')} < 5
                          OR ${madridHour('r.ended_at')} >= 22 OR ${madridHour('r.ended_at')} < 5)) AS night_ride,
              EXISTS (SELECT 1 FROM routes WHERE user_id = u.id
                        AND rating_count >= 5 AND rating_sum >= 4 * rating_count) AS top_rated,
              EXISTS (SELECT 1 FROM meetups WHERE organizer_id = u.id AND status = 'scheduled' AND closed_at IS NOT NULL) AS organized,
              EXISTS (SELECT 1 FROM clubs WHERE created_by = u.id) AS founded_club,
              EXISTS (SELECT 1 FROM trips t WHERE t.user_id = u.id AND t.status = 'closed'
                        AND (SELECT count(DISTINCT day_number) FROM rides WHERE trip_id = t.id) >= 2) AS multi_day
       FROM users u WHERE u.id = ?`,
    )
    .bind(userId)
    .first<{
      total_distance_m: number; posts_count: number; meetups_attended_count: number; followers_count: number
      routes_count: number; longest_ride_m: number; early_ride: number; night_ride: number
      top_rated: number; organized: number; founded_club: number; multi_day: number
    }>()
  if (!s) return []

  const earned: string[] = []
  const km = s.total_distance_m / 1000
  for (const [code, limit] of [
    ['first_100km', 100], ['km_1000', 1000], ['km_5000', 5000], ['km_10000', 10000],
    ['km_25000', 25000], ['km_40075', 40075], ['km_50000', 50000], ['km_100000', 100000],
  ] as const) {
    if (km >= limit) earned.push(code)
  }
  if (s.routes_count >= 1) earned.push('first_shared_route')
  if (s.longest_ride_m >= 300_000) earned.push('long_ride_300')
  if (s.early_ride) earned.push('early_bird')
  if (s.night_ride) earned.push('night_rider')
  if (s.multi_day) earned.push('multi_day_trip')
  if (s.top_rated) earned.push('top_rated_route')
  if (s.meetups_attended_count >= 1) earned.push('first_meetup')
  if (s.meetups_attended_count >= 5) earned.push('meetups_5')
  if (s.meetups_attended_count >= 25) earned.push('meetups_25')
  if (s.organized) earned.push('first_meetup_organized')
  if (s.posts_count >= 1) earned.push('first_post')
  if (s.followers_count >= 100) earned.push('followers_100')
  if (s.founded_club) earned.push('club_founder')
  if (!earned.length) return []

  const placeholders = earned.map(() => '?').join(',')
  const fresh = await db
    .prepare(
      `SELECT a.id, a.code, a.name FROM achievements a
       WHERE a.code IN (${placeholders})
         AND NOT EXISTS (SELECT 1 FROM user_achievements ua WHERE ua.user_id = ? AND ua.achievement_id = a.id)`,
    )
    .bind(...earned, userId)
    .all<{ id: number; code: string; name: string }>()
  if (!fresh.results.length) return []

  // Si llegan dos peticiones a la vez (p. ej. la app pide los logros dos
  // veces), las dos ven el logro como nuevo: solo avisa la que de verdad lo
  // guarda, para no mandar el mismo logro repetido.
  const saved = await db.batch(
    fresh.results.map((a) =>
      db.prepare('INSERT OR IGNORE INTO user_achievements (user_id, achievement_id) VALUES (?, ?)').bind(userId, a.id),
    ),
  )
  const won = fresh.results.filter((_, i) => (saved[i]?.meta?.changes ?? 0) > 0)
  for (const a of won) {
    await notify(c, { userId, type: 'achievement', targetType: 'achievement', targetId: String(a.id), detail: a.name })
  }
  return won.map((a) => a.code)
}
