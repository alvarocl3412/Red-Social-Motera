-- Historias: capa de efectos (texto, pegatinas y dibujo en PNG transparente)
-- y filtro de color, para que los vídeos también los lleven.
ALTER TABLE stories ADD COLUMN overlay_key TEXT;
ALTER TABLE stories ADD COLUMN filter TEXT;
