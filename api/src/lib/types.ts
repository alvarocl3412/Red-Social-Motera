export type UserRow = {
  id: string
  firebase_uid: string
  username: string
  display_name: string
  bio: string | null
  avatar_key: string | null
  location_name: string | null
  province_id: number | null
  is_private: number
  is_admin: number
  ban_count: number
  banned_until: number | null
  birth_date: string
  followers_count: number
  following_count: number
  posts_count: number
  total_distance_m: number
  meetups_attended_count: number
  created_at: number
  updated_at: number
  /** Último uso de la app (se guarda como mucho cada 2 minutos) */
  last_active_at: number | null
}

export type Row = Record<string, any>
