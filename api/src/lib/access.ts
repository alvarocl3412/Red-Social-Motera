import type { Row, UserRow } from './types'
import { notFound } from './errors'

/** ¿Hay bloqueo en cualquiera de los dos sentidos? */
export async function isBlocked(db: D1Database, a: string, b: string): Promise<boolean> {
  if (a === b) return false
  const r = await db
    .prepare('SELECT 1 FROM blocks WHERE (blocker_id = ?1 AND blocked_id = ?2) OR (blocker_id = ?2 AND blocked_id = ?1) LIMIT 1')
    .bind(a, b)
    .first()
  return r !== null
}

/** Estado del seguimiento de follower → following: 'accepted' | 'pending' | null */
export async function followStatus(db: D1Database, follower: string, following: string): Promise<'accepted' | 'pending' | null> {
  const r = await db
    .prepare('SELECT status FROM follows WHERE follower_id = ? AND following_id = ?')
    .bind(follower, following)
    .first<{ status: 'accepted' | 'pending' }>()
  return r?.status ?? null
}

export async function getUserById(db: D1Database, id: string): Promise<UserRow | null> {
  return db.prepare('SELECT * FROM users WHERE id = ?').bind(id).first<UserRow>()
}

/**
 * Relación del visitante con un usuario. Si hay bloqueo se responde 404
 * para no confirmar que la cuenta existe.
 */
export async function relationTo(db: D1Database, viewerId: string, owner: Pick<UserRow, 'id' | 'is_private'>) {
  const isMe = viewerId === owner.id
  if (!isMe && (await isBlocked(db, viewerId, owner.id))) throw notFound()
  const follow = isMe ? null : await followStatus(db, viewerId, owner.id)
  const isFollower = isMe || follow === 'accepted'
  const canSeeContent = isMe || !owner.is_private || follow === 'accepted'
  return { isMe, follow, isFollower, canSeeContent }
}

/** Carga un usuario visible para el visitante o lanza 404 */
export async function loadVisibleUser(db: D1Database, viewerId: string, userId: string) {
  const owner = await getUserById(db, userId)
  if (!owner) throw notFound()
  const rel = await relationTo(db, viewerId, owner)
  return { owner, rel }
}

/** Visibilidad de una ruta según su campo visibility y la cuenta del autor */
export async function canSeeRoute(db: D1Database, viewerId: string, route: Row): Promise<boolean> {
  if (route.user_id === viewerId) return true
  if (route.is_hidden) return false
  if (route.visibility === 'private') return false
  const owner = await getUserById(db, route.user_id)
  if (!owner) return false
  const rel = await relationTo(db, viewerId, owner).catch(() => null)
  if (!rel) return false
  if (route.visibility === 'followers') return rel.isFollower
  return rel.canSeeContent
}

/** ¿Es miembro activo del club? Devuelve su rol o null */
export async function clubRole(db: D1Database, clubId: string, userId: string): Promise<'president' | 'admin' | 'member' | null> {
  const r = await db
    .prepare("SELECT role FROM club_members WHERE club_id = ? AND user_id = ? AND status = 'active'")
    .bind(clubId, userId)
    .first<{ role: 'president' | 'admin' | 'member' }>()
  return r?.role ?? null
}

/** Visibilidad de una quedada */
export async function canSeeMeetup(db: D1Database, viewerId: string, m: Row): Promise<boolean> {
  if (m.organizer_id === viewerId) return true
  if (m.is_hidden) return false
  const organizer = await getUserById(db, m.organizer_id)
  if (!organizer) return false
  const rel = await relationTo(db, viewerId, organizer).catch(() => null)
  if (!rel) return false
  if (m.club_id) {
    const club = await db.prepare('SELECT is_private FROM clubs WHERE id = ?').bind(m.club_id).first<{ is_private: number }>()
    if (club?.is_private && !(await clubRole(db, m.club_id, viewerId))) return false
    if (club && !club.is_private && m.visibility === 'public') return true
  }
  if (m.visibility === 'followers') return rel.isFollower
  return rel.canSeeContent
}

/** Visibilidad de una publicación */
export async function canSeePost(db: D1Database, viewerId: string, p: Row): Promise<boolean> {
  if (p.user_id === viewerId) return true
  if (p.is_hidden) return false
  const author = await getUserById(db, p.user_id)
  if (!author) return false
  const rel = await relationTo(db, viewerId, author).catch(() => null)
  if (!rel) return false
  if (p.club_id) {
    const club = await db.prepare('SELECT is_private FROM clubs WHERE id = ?').bind(p.club_id).first<{ is_private: number }>()
    if (!club) return false
    if (club.is_private) return (await clubRole(db, p.club_id, viewerId)) !== null
    return true
  }
  return rel.canSeeContent
}

/** Escapa % y _ para búsquedas LIKE parciales */
export const likePattern = (text: string) => `%${text.replace(/[\\%_]/g, (m) => '\\' + m)}%`
