-- Red Social Motera - Migration 0007
-- Chat general de cada club (además del muro). Solo escriben y leen los miembros activos.

CREATE TABLE club_messages (
  id                 TEXT PRIMARY KEY,
  club_id            TEXT NOT NULL REFERENCES clubs(id) ON DELETE CASCADE,
  sender_id          TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  body               TEXT CHECK (body IS NULL OR length(body) <= 2000),
  image_key          TEXT,
  is_hidden          INTEGER NOT NULL DEFAULT 0 CHECK (is_hidden IN (0, 1)),  -- borrado por su autor o por un admin
  created_at         INTEGER NOT NULL DEFAULT (unixepoch()),
  CHECK (body IS NOT NULL OR image_key IS NOT NULL)
);
CREATE INDEX idx_club_messages_club ON club_messages(club_id, created_at DESC);

-- Hasta dónde ha leído cada miembro (para el contador de no leídos) y si ha silenciado el chat
ALTER TABLE club_members ADD COLUMN chat_last_read_at INTEGER NOT NULL DEFAULT 0;
ALTER TABLE club_members ADD COLUMN chat_muted INTEGER NOT NULL DEFAULT 0 CHECK (chat_muted IN (0, 1));
