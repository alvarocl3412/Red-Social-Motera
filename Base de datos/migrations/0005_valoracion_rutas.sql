-- Red Social Motera - Migration 0005
-- Valoración de rutas de 1 a 5 "motos". Un voto por usuario y ruta (se puede cambiar o quitar).
-- La media se calcula como rating_sum / rating_count, que mantienen los triggers.

CREATE TABLE route_ratings (
  route_id           TEXT NOT NULL REFERENCES routes(id) ON DELETE CASCADE,
  user_id            TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  rating             INTEGER NOT NULL CHECK (rating BETWEEN 1 AND 5),
  created_at         INTEGER NOT NULL DEFAULT (unixepoch()),
  updated_at         INTEGER NOT NULL DEFAULT (unixepoch()),
  PRIMARY KEY (route_id, user_id)
) WITHOUT ROWID;
CREATE INDEX idx_route_ratings_user ON route_ratings(user_id, created_at DESC);

-- Totales en la ruta para mostrar media y nº de votos sin recalcular
ALTER TABLE routes ADD COLUMN rating_count INTEGER NOT NULL DEFAULT 0 CHECK (rating_count >= 0);
ALTER TABLE routes ADD COLUMN rating_sum   INTEGER NOT NULL DEFAULT 0 CHECK (rating_sum >= 0);

-- Para ordenar Descubrir por mejor valoradas
CREATE INDEX idx_routes_public_rating ON routes(rating_count DESC)
  WHERE visibility = 'public' AND is_hidden = 0;

-- No se puede valorar una ruta propia
CREATE TRIGGER trg_route_ratings_not_own
BEFORE INSERT ON route_ratings
WHEN NEW.user_id = (SELECT user_id FROM routes WHERE id = NEW.route_id)
BEGIN
  SELECT RAISE(ABORT, 'cannot rate own route');
END;

CREATE TRIGGER trg_route_ratings_insert
AFTER INSERT ON route_ratings
BEGIN
  UPDATE routes SET rating_count = rating_count + 1, rating_sum = rating_sum + NEW.rating
  WHERE id = NEW.route_id;
END;

CREATE TRIGGER trg_route_ratings_update
AFTER UPDATE OF rating ON route_ratings
BEGIN
  UPDATE routes SET rating_sum = rating_sum - OLD.rating + NEW.rating
  WHERE id = NEW.route_id;
END;

CREATE TRIGGER trg_route_ratings_delete
AFTER DELETE ON route_ratings
BEGIN
  UPDATE routes SET rating_count = rating_count - 1, rating_sum = rating_sum - OLD.rating
  WHERE id = OLD.route_id;
END;
