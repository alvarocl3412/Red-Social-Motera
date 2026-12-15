import type { Context } from 'hono'
import type { AppEnv } from '../env'
import { followStatus, relationTo } from './access'
import { url } from './present'
import { provinceOf } from './provinces'
import type { UserRow } from './types'

export async function tagsOf(db: D1Database, userId: string) {
  const r = await db
    .prepare(
      `SELECT t.id, t.slug, t.name, t.tag_group AS "group" FROM user_tags ut JOIN tags t ON t.id = ut.tag_id
       WHERE ut.user_id = ? ORDER BY t.tag_group, t.sort_order`,
    )
    .bind(userId)
    .all<{ id: number; slug: string; name: string; group: 'bike' | 'style' }>()
  return r.results
}

/** Perfil completo tal y como lo ve `viewerId` (lanza 404 si hay bloqueo) */
export async function buildProfile(c: Context<AppEnv>, owner: UserRow, viewerId: string) {
  const db = c.env.DB
  const rel = await relationTo(db, viewerId, owner)
  const followsMe = rel.isMe ? false : (await followStatus(db, owner.id, viewerId)) === 'accepted'
  return {
    id: owner.id,
    username: owner.username,
    display_name: owner.display_name,
    bio: owner.bio,
    avatar_url: await url(c, owner.avatar_key),
    location_name: owner.location_name,
    province: provinceOf(owner.province_id),
    is_private: Boolean(owner.is_private),
    followers_count: owner.followers_count,
    following_count: owner.following_count,
    posts_count: owner.posts_count,
    total_km: Math.round(owner.total_distance_m / 100) / 10,
    tags: await tagsOf(db, owner.id),
    created_at: owner.created_at,
    relationship: {
      is_me: rel.isMe,
      following: (rel.follow ?? 'none') as 'accepted' | 'pending' | 'none',
      follows_me: followsMe,
      can_see_content: rel.canSeeContent,
    },
  }
}

export async function buildMyProfile(c: Context<AppEnv>, me: UserRow) {
  return {
    ...(await buildProfile(c, me, me.id)),
    birth_date: me.birth_date,
    is_admin: Boolean(me.is_admin),
    ban_count: me.ban_count,
  }
}
