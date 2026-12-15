-- 0012 · Etiquetas de ruta (Curvas, Puertos, Off-road) y provincia del usuario
-- Pedido por Alvaro el 2026-12-09.

-- ---------------------------------------------------------------------------
-- Provincias de España (código INE 1-52). Lista cerrada para el selector del registro.
-- ---------------------------------------------------------------------------
CREATE TABLE provinces (
  id    INTEGER PRIMARY KEY CHECK (id BETWEEN 1 AND 52),
  name  TEXT NOT NULL UNIQUE
);

INSERT INTO provinces (id, name) VALUES
  (1, 'Álava'), (2, 'Albacete'), (3, 'Alicante'), (4, 'Almería'), (5, 'Ávila'),
  (6, 'Badajoz'), (7, 'Islas Baleares'), (8, 'Barcelona'), (9, 'Burgos'), (10, 'Cáceres'),
  (11, 'Cádiz'), (12, 'Castellón'), (13, 'Ciudad Real'), (14, 'Córdoba'), (15, 'A Coruña'),
  (16, 'Cuenca'), (17, 'Girona'), (18, 'Granada'), (19, 'Guadalajara'), (20, 'Gipuzkoa'),
  (21, 'Huelva'), (22, 'Huesca'), (23, 'Jaén'), (24, 'León'), (25, 'Lleida'),
  (26, 'La Rioja'), (27, 'Lugo'), (28, 'Madrid'), (29, 'Málaga'), (30, 'Murcia'),
  (31, 'Navarra'), (32, 'Ourense'), (33, 'Asturias'), (34, 'Palencia'), (35, 'Las Palmas'),
  (36, 'Pontevedra'), (37, 'Salamanca'), (38, 'Santa Cruz de Tenerife'), (39, 'Cantabria'), (40, 'Segovia'),
  (41, 'Sevilla'), (42, 'Soria'), (43, 'Tarragona'), (44, 'Teruel'), (45, 'Toledo'),
  (46, 'Valencia'), (47, 'Valladolid'), (48, 'Bizkaia'), (49, 'Zamora'), (50, 'Zaragoza'),
  (51, 'Ceuta'), (52, 'Melilla');

-- Provincia del usuario. La API la exige al crear la cuenta; aquí queda nullable
-- solo por las cuentas creadas antes de esta migración. Una vez puesta no se puede quitar.
ALTER TABLE users ADD COLUMN province_id INTEGER REFERENCES provinces(id);
CREATE INDEX idx_users_province ON users(province_id);

CREATE TRIGGER trg_users_province_not_cleared
BEFORE UPDATE OF province_id ON users
WHEN OLD.province_id IS NOT NULL AND NEW.province_id IS NULL
BEGIN
  SELECT RAISE(ABORT, 'province required');
END;

-- ---------------------------------------------------------------------------
-- Etiquetas de ruta: lista cerrada. Una ruta puede tener 0 a 3 (una de cada).
-- ---------------------------------------------------------------------------
CREATE TABLE route_tags (
  route_id  TEXT NOT NULL REFERENCES routes(id) ON DELETE CASCADE,
  tag       TEXT NOT NULL CHECK (tag IN ('curves', 'mountain_pass', 'offroad')),
  PRIMARY KEY (route_id, tag)
) WITHOUT ROWID;
CREATE INDEX idx_route_tags_tag ON route_tags(tag, route_id);
