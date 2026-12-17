import { z } from '@hono/zod-openapi'
import { Id, Lat, Lng, MediaKey, Timestamp, UserSummary } from './common'

export const Place = z
  .object({ name: z.string().nullable(), lat: z.number().nullable(), lng: z.number().nullable() })
  .openapi('Place')

export const Post = z
  .object({
    id: Id,
    author: UserSummary,
    body: z.string().nullable(),
    photos: z.array(
      z.object({ id: Id, url: z.string().nullable(), width: z.number().nullable(), height: z.number().nullable(), position: z.number() }),
    ),
    motorcycle_id: Id.nullable(),
    route_id: Id.nullable(),
    club_id: Id.nullable(),
    place: Place.nullable(),
    like_count: z.number(),
    comment_count: z.number(),
    liked_by_me: z.boolean(),
    created_at: Timestamp,
    updated_at: Timestamp,
  })
  .openapi('Post')

export const PhotoInput = z.object({
  key: MediaKey,
  width: z.number().int().positive().max(10000).nullish(),
  height: z.number().int().positive().max(10000).nullish(),
})

export const CreatePostBody = z
  .object({
    body: z.string().max(2200).nullish().openapi({ example: 'Subiendo el puerto de Navacerrada' }),
    photos: z.array(PhotoInput).max(10).default([]).openapi({ description: 'De 0 a 10 fotos subidas con /v1/uploads (purpose post_photo). Sin fotos, el texto es obligatorio.' }),
    motorcycle_id: Id.nullish(),
    route_id: Id.nullish(),
    club_id: Id.nullish().openapi({ description: 'Publicar en el muro de un club del que soy miembro' }),
    place_name: z.string().max(100).nullish(),
    place_lat: Lat.nullish(),
    place_lng: Lng.nullish(),
  })
  .openapi('CreatePostBody')

export const UpdatePostBody = z
  .object({
    body: z.string().max(2200).nullable().optional(),
    place_name: z.string().max(100).nullable().optional(),
    place_lat: Lat.nullable().optional(),
    place_lng: Lng.nullable().optional(),
  })
  .openapi('UpdatePostBody')

export const Comment = z
  .object({ id: Id, author: UserSummary, body: z.string(), created_at: Timestamp })
  .openapi('Comment')

export const CommentBody = z.object({ body: z.string().trim().min(1).max(500) }).openapi('CommentBody')
