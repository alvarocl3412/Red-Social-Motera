-- 0010: km del cuentakilómetros de cada moto (pedido por Alvaro el 2026-12-09).
-- Al crear o editar la moto, el usuario escribe los km que marca su cuentakilómetros.
-- Se guarda la parte que NO viene de Rodada: km de la moto = odometer_base_m + total_distance_m.
-- total_distance_m sigue siendo solo lo grabado con Rodada (es lo que cuenta para el perfil y los logros).

ALTER TABLE motorcycles ADD COLUMN odometer_base_m INTEGER NOT NULL DEFAULT 0 CHECK (odometer_base_m >= 0);
