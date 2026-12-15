-- Quedadas «en curso»: el organizador pulsa «Iniciar quedada» y, al acabar,
-- «Finalizar quedada». Solo entre esos dos momentos se puede compartir la
-- ubicación en directo (Durable Object MeetupLive; las posiciones no van a D1).
-- Si no se finaliza, la API la da por terminada 12 h después de la hora.
ALTER TABLE meetups ADD COLUMN started_at INTEGER;
ALTER TABLE meetups ADD COLUMN ended_at INTEGER;
