-- 0014 · Tope de almacenamiento en R2 (plan gratis: 10 GB).
-- Pedido por Alvaro el 2026-12-10: la API rechaza nuevas subidas al acercarse a 9,5 GB.
-- measured_bytes = lo que mide el cron (suma real de los ficheros del bucket).
-- pending_bytes  = lo reservado por las subidas pedidas desde la última medición.
CREATE TABLE IF NOT EXISTS storage_usage (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  measured_bytes INTEGER NOT NULL DEFAULT 0,
  pending_bytes INTEGER NOT NULL DEFAULT 0,
  measured_at INTEGER
);
INSERT OR IGNORE INTO storage_usage (id) VALUES (1);
