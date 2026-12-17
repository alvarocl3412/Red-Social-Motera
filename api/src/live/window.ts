/** Ventana de la quedada en curso, en segundos respecto a la hora de la quedada. */
export const LIVE_BEFORE_S = 2 * 3600 // se puede iniciar desde 2 h antes
export const LIVE_AFTER_S = 12 * 3600 // quedadas antiguas sin closes_at: se cierran 12 h después

/** Duración que se supone si la quedada no la dice ni tiene ruta con tiempo. */
export const DEFAULT_DURATION_S = 4 * 3600
/** Margen tras la duración estimada antes de cerrarla sola. */
export const CLOSE_MARGIN_S = 2 * 3600

/** SQL: hora de cierre automático de la quedada [alias]. */
export const CLOSES_AT_SQL = (alias = 'm') => `coalesce(${alias}.closes_at, ${alias}.starts_at + ${LIVE_AFTER_S})`

/** SQL: la quedada [alias] está en curso (iniciada, sin finalizar ni cerrar, y antes de su cierre automático). [nowP] es el parámetro con «ahora». */
export const IN_PROGRESS_SQL = (nowP: string, alias = 'm') =>
  `(${alias}.started_at IS NOT NULL AND ${alias}.ended_at IS NULL AND ${alias}.closed_at IS NULL AND ${CLOSES_AT_SQL(alias)} >= ${nowP})`

export type LiveRow = {
  starts_at: number
  started_at?: number | null
  ended_at?: number | null
  closes_at?: number | null
  closed_at?: number | null
  status?: string
}

/** Hora a la que la quedada se cierra sola. */
export function closesAt(m: LiveRow) {
  return m.closes_at ?? m.starts_at + LIVE_AFTER_S
}

/** «not_started» · «in_progress» · «finished» */
export function liveState(m: LiveRow, nowS = Math.floor(Date.now() / 1000)) {
  if (!m.started_at) return 'not_started' as const
  if (m.ended_at || m.closed_at || nowS > closesAt(m)) return 'finished' as const
  return 'in_progress' as const
}
