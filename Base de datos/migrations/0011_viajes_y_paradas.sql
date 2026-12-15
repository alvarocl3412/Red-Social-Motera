-- 0011_viajes_y_paradas.sql
-- Viajes de varios días (etapas) y paradas del grabador ("Descansar": café, gasolina, foto, descanso).
-- Un viaje agrupa varios recorridos (rides); cada recorrido es una etapa con su número de día.

CREATE TABLE trips (
  id                 TEXT PRIMARY KEY,
  user_id            TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  title              TEXT NOT NULL CHECK (length(title) BETWEEN 1 AND 100),
  status             TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'closed')),
  created_at         INTEGER NOT NULL DEFAULT (unixepoch()),
  closed_at          INTEGER
);
CREATE INDEX idx_trips_user ON trips(user_id, created_at DESC);

ALTER TABLE rides ADD COLUMN trip_id TEXT REFERENCES trips(id) ON DELETE SET NULL;
ALTER TABLE rides ADD COLUMN day_number INTEGER CHECK (day_number IS NULL OR day_number BETWEEN 1 AND 60);
CREATE INDEX idx_rides_trip ON rides(trip_id, day_number) WHERE trip_id IS NOT NULL;

-- El viaje tiene que ser del mismo usuario que el recorrido
CREATE TRIGGER trg_rides_trip_owner_insert
BEFORE INSERT ON rides
WHEN NEW.trip_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM trips WHERE id = NEW.trip_id AND user_id = NEW.user_id)
BEGIN
  SELECT RAISE(ABORT, 'trip not owned by user');
END;
CREATE TRIGGER trg_rides_trip_owner_update
BEFORE UPDATE OF trip_id ON rides
WHEN NEW.trip_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM trips WHERE id = NEW.trip_id AND user_id = NEW.user_id)
BEGIN
  SELECT RAISE(ABORT, 'trip not owned by user');
END;

CREATE TABLE ride_stops (
  id                 TEXT PRIMARY KEY,
  ride_id            TEXT NOT NULL REFERENCES rides(id) ON DELETE CASCADE,
  kind               TEXT NOT NULL CHECK (kind IN ('food', 'fuel', 'photo', 'rest')),
  lat                REAL NOT NULL CHECK (lat BETWEEN -90 AND 90),
  lng                REAL NOT NULL CHECK (lng BETWEEN -180 AND 180),
  started_at         INTEGER NOT NULL,
  ended_at           INTEGER,
  CHECK (ended_at IS NULL OR ended_at >= started_at)
);
CREATE INDEX idx_ride_stops_ride ON ride_stops(ride_id, started_at);
