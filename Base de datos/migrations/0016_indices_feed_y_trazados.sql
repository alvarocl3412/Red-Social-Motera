-- Índices para ir más rápido y gastar menos lecturas de D1:
-- 1. Inicio: las publicaciones de todos ordenadas por fecha (sin clubes ni ocultas).
CREATE INDEX idx_posts_feed ON posts(created_at DESC, id DESC) WHERE club_id IS NULL AND is_hidden = 0;
-- 2. Al borrar una ruta o un recorrido se mira si otro usa el mismo trazado.
CREATE INDEX idx_rides_track ON rides(track_key);
CREATE INDEX idx_routes_track ON routes(track_key) WHERE track_key IS NOT NULL;
