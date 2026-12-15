-- 0009: la moto de una ruta grabada tiene que ser del garaje del mismo usuario.
-- rides.motorcycle_id ya existía (opcional). La API pone la moto Principal si la app
-- no manda ninguna y permite cambiarla después (PATCH /v1/rides/{id}).

CREATE TRIGGER trg_rides_moto_owner_insert
BEFORE INSERT ON rides
WHEN NEW.motorcycle_id IS NOT NULL
 AND NOT EXISTS (SELECT 1 FROM motorcycles WHERE id = NEW.motorcycle_id AND user_id = NEW.user_id)
BEGIN
  SELECT RAISE(ABORT, 'motorcycle not in user garage');
END;

CREATE TRIGGER trg_rides_moto_owner_update
BEFORE UPDATE OF motorcycle_id ON rides
WHEN NEW.motorcycle_id IS NOT NULL
 AND NOT EXISTS (SELECT 1 FROM motorcycles WHERE id = NEW.motorcycle_id AND user_id = NEW.user_id)
BEGIN
  SELECT RAISE(ABORT, 'motorcycle not in user garage');
END;
