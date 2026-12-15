import { z } from '@hono/zod-openapi'
import { Id, MediaKey, Timestamp, UserSummary } from './common'

export const Username = z
  .string()
  .min(3)
  .max(30)
  .regex(/^[a-zA-Z0-9_.]+$/, 'Solo letras, números, punto y guion bajo')
  .openapi({ example: 'alvaro_r1' })

export const Tag = z
  .object({
    id: z.number().int(),
    slug: z.string().openapi({ example: 'trail' }),
    name: z.string().openapi({ example: 'Trail' }),
    group: z.enum(['bike', 'style']),
  })
  .openapi('Tag')

export const ProvinceId = z.number().int().min(1).max(52).openapi({ example: 39, description: 'Código INE de la provincia (1-52). Lista en GET /v1/provinces' })

export const Province = z
  .object({ id: z.number().int().openapi({ example: 39 }), name: z.string().openapi({ example: 'Cantabria' }) })
  .openapi('Province')

export const Profile = z
  .object({
    id: Id,
    username: z.string(),
    display_name: z.string(),
    bio: z.string().nullable(),
    avatar_url: z.string().nullable(),
    location_name: z.string().nullable().openapi({ description: 'Pueblo o zona, texto libre opcional' }),
    province: Province.nullable().openapi({ description: 'Solo es null en cuentas creadas antes de que fuera obligatoria' }),
    is_private: z.boolean(),
    followers_count: z.number().int(),
    following_count: z.number().int(),
    posts_count: z.number().int(),
    total_km: z.number().openapi({ example: 12345.6 }),
    tags: z.array(Tag),
    created_at: Timestamp,
    relationship: z
      .object({
        is_me: z.boolean(),
        following: z.enum(['accepted', 'pending', 'none']).openapi({ description: 'Si yo le sigo' }),
        follows_me: z.boolean(),
        can_see_content: z.boolean(),
      })
      .openapi({ description: 'Mi relación con este usuario' }),
  })
  .openapi('Profile')

export const MyProfile = Profile.extend({
  birth_date: z.string().openapi({ example: '1995-04-12', description: 'Privada: solo la ves tú' }),
  is_admin: z.boolean(),
  ban_count: z.number().int(),
}).openapi('MyProfile')

export const RegisterBody = z
  .object({
    username: Username,
    display_name: z.string().trim().min(1).max(50).openapi({ example: 'Álvaro' }),
    birth_date: z.iso.date().openapi({ example: '1995-04-12', description: 'AAAA-MM-DD. Mínimo 16 años.' }),
    is_private: z.boolean().default(false),
    bio: z.string().max(300).nullish(),
    location_name: z.string().max(100).nullish(),
    province_id: ProvinceId,
  })
  .openapi('RegisterBody')

export const UpdateMeBody = z
  .object({
    username: Username.optional(),
    display_name: z.string().trim().min(1).max(50).optional(),
    bio: z.string().max(300).nullable().optional(),
    avatar_key: MediaKey.nullable().optional().openapi({ description: 'Clave devuelta por POST /v1/uploads (purpose avatar)' }),
    location_name: z.string().max(100).nullable().optional(),
    province_id: ProvinceId.optional().openapi({ description: 'Se puede cambiar, pero no quitar' }),
    is_private: z.boolean().optional(),
  })
  .openapi('UpdateMeBody')

export const NotificationSettings = z
  .object({
    push_enabled: z.boolean(),
    notify_follows: z.boolean(),
    notify_likes: z.boolean(),
    notify_comments: z.boolean(),
    notify_meetups: z.boolean(),
    notify_messages: z.boolean(),
    notify_achievements: z.boolean(),
  })
  .openapi('NotificationSettings')

export const UserSearchBody = z
  .object({
    name: z.string().trim().min(1).max(50).optional().openapi({ description: 'Busca en el nombre visible', example: 'Álvaro' }),
    username: z.string().trim().min(1).max(30).optional().openapi({ description: 'Busca en el nombre de usuario', example: 'alvaro' }),
    limit: z.number().int().min(1).max(50).default(20),
    cursor: z.string().max(500).nullish(),
  })
  .refine((b) => b.name || b.username, { message: 'Indica name, username o ambos', path: ['name'] })
  .openapi('UserSearchBody')

export const FollowResult = z
  .object({ status: z.enum(['accepted', 'pending']) })
  .openapi('FollowResult')

export const FollowRequest = z.object({ user: UserSummary, created_at: Timestamp }).openapi('FollowRequest')
