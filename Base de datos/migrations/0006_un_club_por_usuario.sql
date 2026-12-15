-- Red Social Motera - Migration 0006
-- Un usuario solo puede ser miembro ACTIVO de un club a la vez.
-- Las invitaciones y solicitudes pendientes no cuentan; al aceptarlas, la base de datos
-- rechaza el cambio si el usuario ya está activo en otro club.

CREATE UNIQUE INDEX uq_club_members_one_active_club ON club_members(user_id) WHERE status = 'active';
