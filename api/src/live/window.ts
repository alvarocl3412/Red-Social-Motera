/** Ventana de la ubicación en directo, en segundos respecto a la hora de la quedada. */
export const LIVE_BEFORE_S = 2 * 3600 // se puede iniciar desde 2 h antes
export const LIVE_AFTER_S = 12 * 3600 // y se cierra sola 12 h después

/** SQL: la quedada [alias] está en curso (iniciada, sin finalizar y dentro de la ventana). [nowP] es el parámetro con «ahora». */
export const IN_PROGRESS_SQL = (nowP: string, alias = 'm') =>
  `(${alias}.started_at IS NOT NULL AND ${alias}.ended_at IS NULL AND ${alias}.starts_at >= ${nowP} - ${LIVE_AFTER_S})`

export type LiveRow = { starts_at: number; started_at?: number | null; ended_at?: number | null; status?: string }

/** «not_started» · «in_progress» · «finished» */
export function liveState(m: LiveRow, nowS = Math.floor(Date.now() / 1000)) {
  if (!m.started_at) return 'not_started' as const
  if (m.ended_at || nowS > m.starts_at + LIVE_AFTER_S) return 'finished' as const
  return 'in_progress' as const
}
