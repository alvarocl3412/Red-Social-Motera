-- Sugerencias que los usuarios envían desde Ajustes de la app. Las lee el
-- administrador en el panel de escritorio.
CREATE TABLE suggestions (
  id          TEXT PRIMARY KEY,
  user_id     TEXT REFERENCES users(id) ON DELETE SET NULL,
  category    TEXT NOT NULL DEFAULT 'idea' CHECK (category IN ('idea', 'bug', 'other')),
  body        TEXT NOT NULL CHECK (length(body) BETWEEN 3 AND 2000),
  app_version TEXT CHECK (app_version IS NULL OR length(app_version) <= 30),
  status      TEXT NOT NULL DEFAULT 'new' CHECK (status IN ('new', 'read', 'done')),
  created_at  INTEGER NOT NULL DEFAULT (unixepoch()),
  read_at     INTEGER
);
CREATE INDEX idx_suggestions_created ON suggestions(created_at DESC);
CREATE INDEX idx_suggestions_new ON suggestions(created_at) WHERE status = 'new';

-- Ajustes del panel de administración (correo de avisos, clave de Resend…).
-- Solo los lee y escribe la API del panel (/admin/v1), con la clave del panel.
CREATE TABLE admin_settings (
  key        TEXT PRIMARY KEY,
  value      TEXT NOT NULL,
  updated_at INTEGER NOT NULL DEFAULT (unixepoch())
);
