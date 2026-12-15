-- 0008: más logros (pedidos por Alvaro el 2026-12-09) y nuevo orden por grupos.
-- Grupos: 1-9 kilómetros, 10-19 rutas, 20-29 quedadas, 30-39 social, 40-49 club.
-- Las reglas de cada logro están en la API (src/lib/achievements.ts).

INSERT INTO achievements (code, name, description, sort_order) VALUES
  ('km_5000',                '5.000 km',                 'Llega a 5.000 km grabados', 3),
  ('km_25000',               '25.000 km',                'Llega a 25.000 km grabados', 5),
  ('km_40075',               'Vuelta al mundo',          'Llega a 40.075 km grabados, lo que mide el ecuador', 6),
  ('km_50000',               '50.000 km',                'Llega a 50.000 km grabados', 7),
  ('km_100000',              '100.000 km',               'Llega a 100.000 km grabados', 8),
  ('early_bird',             'Madrugador',               'Empieza una ruta entre las 5:00 y las 7:00', 12),
  ('night_rider',            'Nocturno',                 'Rueda de noche: una ruta que empieza o termina entre las 22:00 y las 5:00', 13),
  ('multi_day_trip',         'Viaje de varios días',     'Termina un viaje de dos días o más', 14),
  ('top_rated_route',        'Ruta de 4 motos',          'Una ruta tuya con media de 4 motos o más y al menos 5 votos', 15),
  ('first_meetup',           'Primera quedada',          'Asiste a tu primera quedada', 20),
  ('meetups_25',             '25 quedadas',              'Asiste a 25 quedadas', 22),
  ('first_meetup_organized', 'Organizador',              'Organiza tu primera quedada', 23),
  ('followers_100',          '100 seguidores',           'Llega a 100 seguidores', 31),
  ('club_founder',           'Fundador de club',         'Funda un club', 40);

-- Reordenar los 7 logros que ya existían dentro de sus grupos.
UPDATE achievements SET sort_order = 1  WHERE code = 'first_100km';
UPDATE achievements SET sort_order = 2  WHERE code = 'km_1000';
UPDATE achievements SET sort_order = 4  WHERE code = 'km_10000';
UPDATE achievements SET sort_order = 10 WHERE code = 'first_shared_route';
UPDATE achievements SET sort_order = 11 WHERE code = 'long_ride_300';
UPDATE achievements SET sort_order = 21 WHERE code = 'meetups_5';
UPDATE achievements SET sort_order = 30 WHERE code = 'first_post';
