-- Panel de administración: cuándo usó la app cada persona por última vez
-- (se actualiza como mucho cada 2 minutos por usuario) y una foto diaria de
-- los usuarios activos, para la gráfica de su evolución.
ALTER TABLE users ADD COLUMN last_active_at INTEGER;
CREATE INDEX idx_users_last_active ON users(last_active_at);
CREATE INDEX idx_users_created ON users(created_at);

-- Una fila por día (UTC), la escribe el cron diario.
CREATE TABLE stats_daily (
  day                TEXT PRIMARY KEY,            -- 'AAAA-MM-DD'
  total_users        INTEGER NOT NULL,
  active_1d          INTEGER NOT NULL,            -- usaron la app ese día
  active_15d         INTEGER NOT NULL,            -- en los 15 días hasta ese día
  new_users          INTEGER NOT NULL,
  created_at         INTEGER NOT NULL DEFAULT (unixepoch())
);
