-- Quedadas validadas para los logros (pedido de Alvaro, 2026-12-17).
-- · El organizador inicia la quedada a menos de 500 m de la salida (GPS);
--   se guarda dónde la inició para detectar inicios imposibles.
-- · Cada apuntado hace «check-in» con GPS a menos de 500 m mientras está
--   iniciada. Solo cuenta como asistente quien hizo check-in (y, si grabó la
--   ruta durante la quedada, con al menos la mitad del recorrido).
-- · Se cierra al finalizarla el organizador o sola a la duración estimada
--   + 2 h. Los logros de organizar y asistir se dan al cerrarla, una vez.
ALTER TABLE meetups ADD COLUMN duration_min INTEGER CHECK (duration_min IS NULL OR duration_min BETWEEN 30 AND 1440);
ALTER TABLE meetups ADD COLUMN started_lat REAL;
ALTER TABLE meetups ADD COLUMN started_lng REAL;
ALTER TABLE meetups ADD COLUMN closes_at INTEGER;   -- cierre automático (al iniciar: hora + duración + 2 h)
ALTER TABLE meetups ADD COLUMN closed_at INTEGER;   -- cerrada y logros repartidos (una sola vez)

CREATE INDEX idx_meetups_open ON meetups(closes_at) WHERE started_at IS NOT NULL AND closed_at IS NULL;
CREATE INDEX idx_meetups_organizer_started ON meetups(organizer_id, started_at) WHERE started_at IS NOT NULL;

CREATE TABLE meetup_checkins (
  meetup_id     TEXT NOT NULL REFERENCES meetups(id) ON DELETE CASCADE,
  user_id       TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  checked_in_at INTEGER NOT NULL DEFAULT (unixepoch()),
  lat           REAL NOT NULL,
  lng           REAL NOT NULL,
  distance_m    INTEGER NOT NULL CHECK (distance_m >= 0),
  counted       INTEGER NOT NULL DEFAULT 0 CHECK (counted IN (0, 1)), -- asistencia válida (se decide al cerrar)
  PRIMARY KEY (meetup_id, user_id)
);
CREATE INDEX idx_meetup_checkins_user ON meetup_checkins(user_id) WHERE counted = 1;
