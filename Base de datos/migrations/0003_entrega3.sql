-- Red Social Motera - Migration 0003 (Entrega 3)
-- Clubs. The route generator needs no new tables: generated routes are
-- stored in `routes` with source = 'generated'.

CREATE TABLE clubs (
  id                 TEXT PRIMARY KEY,
  name               TEXT NOT NULL UNIQUE COLLATE NOCASE CHECK (length(name) BETWEEN 3 AND 60),
  description        TEXT CHECK (description IS NULL OR length(description) <= 1000),
  logo_key           TEXT,
  is_private         INTEGER NOT NULL DEFAULT 0 CHECK (is_private IN (0, 1)),
  member_count       INTEGER NOT NULL DEFAULT 0,
  created_by         TEXT REFERENCES users(id) ON DELETE SET NULL,
  is_hidden          INTEGER NOT NULL DEFAULT 0 CHECK (is_hidden IN (0, 1)),
  created_at         INTEGER NOT NULL DEFAULT (unixepoch())
);

CREATE TABLE club_members (
  club_id            TEXT NOT NULL REFERENCES clubs(id) ON DELETE CASCADE,
  user_id            TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role               TEXT NOT NULL DEFAULT 'member' CHECK (role IN ('president', 'admin', 'member')),
  status             TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('invited', 'pending', 'active')),
  joined_at          INTEGER NOT NULL DEFAULT (unixepoch()),
  PRIMARY KEY (club_id, user_id)
);
CREATE INDEX idx_club_members_user ON club_members(user_id, status);
-- only one president per club
CREATE UNIQUE INDEX uq_club_president ON club_members(club_id) WHERE role = 'president';

-- Club wall posts and club meetups reuse the existing tables.
ALTER TABLE posts   ADD COLUMN club_id TEXT REFERENCES clubs(id) ON DELETE CASCADE;
ALTER TABLE meetups ADD COLUMN club_id TEXT REFERENCES clubs(id) ON DELETE SET NULL;
CREATE INDEX idx_posts_club   ON posts(club_id, created_at DESC) WHERE club_id IS NOT NULL;
CREATE INDEX idx_meetups_club ON meetups(club_id, starts_at) WHERE club_id IS NOT NULL;
