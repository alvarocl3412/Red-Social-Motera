-- Red Social Motera - Migration 0004
-- Municipio y provincia del punto de salida de las quedadas.
-- Son NULL en las quedadas que ya existían; la API los exige al crear una nueva.

ALTER TABLE meetups ADD COLUMN meeting_point_city TEXT
  CHECK (meeting_point_city IS NULL OR length(meeting_point_city) BETWEEN 1 AND 100);
ALTER TABLE meetups ADD COLUMN meeting_point_province TEXT
  CHECK (meeting_point_province IS NULL OR length(meeting_point_province) BETWEEN 1 AND 100);

-- Para buscar quedadas por municipio
CREATE INDEX idx_meetups_city ON meetups(meeting_point_city COLLATE NOCASE, starts_at)
  WHERE status = 'scheduled' AND is_hidden = 0;
