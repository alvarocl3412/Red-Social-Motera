-- Red Social Motera - Migration 0002 (Entrega 2)
-- GPS recorder, km counter, achievements, stories, private messages.

-- ---------------------------------------------------------------------------
-- Recorded rides (summary only; the GPS track is a single file in R2)
-- ---------------------------------------------------------------------------
CREATE TABLE rides (
  id                 TEXT PRIMARY KEY,
  user_id            TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  motorcycle_id      TEXT REFERENCES motorcycles(id) ON DELETE SET NULL,
  route_id           TEXT REFERENCES routes(id) ON DELETE SET NULL, -- set if published as a route
  distance_m         INTEGER NOT NULL CHECK (distance_m >= 0),
  duration_s         INTEGER NOT NULL CHECK (duration_s >= 0),
  avg_speed_kmh      REAL,
  max_speed_kmh      REAL,
  started_at         INTEGER NOT NULL,
  ended_at           INTEGER NOT NULL,
  track_key          TEXT NOT NULL,     -- R2 key (full track, private)
  created_at         INTEGER NOT NULL DEFAULT (unixepoch()),
  CHECK (ended_at >= started_at)
);
CREATE INDEX idx_rides_user ON rides(user_id, started_at DESC);
CREATE INDEX idx_rides_moto ON rides(motorcycle_id, started_at DESC);

-- ---------------------------------------------------------------------------
-- Achievements
-- ---------------------------------------------------------------------------
CREATE TABLE achievements (
  id                 INTEGER PRIMARY KEY,
  code               TEXT NOT NULL UNIQUE,
  name               TEXT NOT NULL,
  description        TEXT NOT NULL,
  icon_key           TEXT,
  sort_order         INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE user_achievements (
  user_id            TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  achievement_id     INTEGER NOT NULL REFERENCES achievements(id) ON DELETE CASCADE,
  unlocked_at        INTEGER NOT NULL DEFAULT (unixepoch()),
  PRIMARY KEY (user_id, achievement_id)
);

-- Extra counter needed by "asististe a 5 quedadas"
ALTER TABLE users ADD COLUMN meetups_attended_count INTEGER NOT NULL DEFAULT 0;

INSERT INTO achievements (code, name, description, sort_order) VALUES
  ('first_100km', 'Primeros 100 km', 'Has grabado tus primeros 100 km', 1),
  ('km_1000', '1.000 km', 'Llevas 1.000 km grabados', 2),
  ('km_10000', '10.000 km', 'Llevas 10.000 km grabados', 3),
  ('first_shared_route', 'Primera ruta compartida', 'Has publicado tu primera ruta', 4),
  ('long_ride_300', 'Ruta de más de 300 km', 'Una sola ruta de más de 300 km', 5),
  ('meetups_5', '5 quedadas', 'Has asistido a 5 quedadas', 6),
  ('first_post', 'Primera publicación', 'Has publicado tu primera foto', 7);

-- ---------------------------------------------------------------------------
-- Stories (24 h). R2 lifecycle rule deletes files under stories/ after 1 day;
-- a daily cron in the Worker deletes expired rows.
-- ---------------------------------------------------------------------------
CREATE TABLE stories (
  id                 TEXT PRIMARY KEY,
  user_id            TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  media_type         TEXT NOT NULL CHECK (media_type IN ('image', 'video')),
  media_key          TEXT NOT NULL,
  duration_s         INTEGER CHECK (duration_s IS NULL OR duration_s BETWEEN 1 AND 15),
  width              INTEGER,
  height             INTEGER,
  place_name         TEXT,
  route_id           TEXT REFERENCES routes(id) ON DELETE SET NULL,
  view_count         INTEGER NOT NULL DEFAULT 0,
  is_hidden          INTEGER NOT NULL DEFAULT 0 CHECK (is_hidden IN (0, 1)),
  created_at         INTEGER NOT NULL DEFAULT (unixepoch()),
  expires_at         INTEGER NOT NULL,
  CHECK (media_type = 'image' OR duration_s IS NOT NULL)
);
CREATE INDEX idx_stories_user ON stories(user_id, expires_at);
CREATE INDEX idx_stories_expires ON stories(expires_at);

CREATE TABLE story_views (
  story_id           TEXT NOT NULL REFERENCES stories(id) ON DELETE CASCADE,
  viewer_id          TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  viewed_at          INTEGER NOT NULL DEFAULT (unixepoch()),
  PRIMARY KEY (story_id, viewer_id)
);

-- ---------------------------------------------------------------------------
-- Private messages (1 to 1)
-- ---------------------------------------------------------------------------
CREATE TABLE conversations (
  id                   TEXT PRIMARY KEY,
  user_a_id            TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  user_b_id            TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  user_a_last_read_at  INTEGER NOT NULL DEFAULT 0,
  user_b_last_read_at  INTEGER NOT NULL DEFAULT 0,
  last_message_at      INTEGER,
  last_message_preview TEXT,
  created_at           INTEGER NOT NULL DEFAULT (unixepoch()),
  CHECK (user_a_id < user_b_id),          -- always store the pair in the same order
  UNIQUE (user_a_id, user_b_id)
);
CREATE INDEX idx_conversations_b ON conversations(user_b_id, last_message_at DESC);
CREATE INDEX idx_conversations_a ON conversations(user_a_id, last_message_at DESC);

CREATE TABLE messages (
  id                 TEXT PRIMARY KEY,
  conversation_id    TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  sender_id          TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  body               TEXT CHECK (body IS NULL OR length(body) <= 2000),
  image_key          TEXT,
  is_hidden          INTEGER NOT NULL DEFAULT 0 CHECK (is_hidden IN (0, 1)),
  created_at         INTEGER NOT NULL DEFAULT (unixepoch()),
  CHECK (body IS NOT NULL OR image_key IS NOT NULL)
);
CREATE INDEX idx_messages_conversation ON messages(conversation_id, created_at DESC);
