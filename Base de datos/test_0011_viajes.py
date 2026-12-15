# Prueba de la migración 0011: viajes de varios días (etapas) y paradas del grabador.
import sqlite3, os
d = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'migrations') + os.sep
db = sqlite3.connect(':memory:')
db.execute('PRAGMA foreign_keys = ON')
for f in sorted(x for x in os.listdir(d) if x.endswith('.sql') and x[:4] <= '0011'):
    db.executescript(open(d + f).read())
for u in ('a', 'b'):
    db.execute("INSERT INTO users (id, firebase_uid, username, display_name, birth_date) VALUES (?, ?, ?, ?, '1990-01-01')", (u, 'fb' + u, 'user_' + u, u))
db.execute("INSERT INTO trips (id, user_id, title) VALUES ('t1', 'a', 'Picos de Europa')")
ride = "INSERT INTO rides (id, user_id, distance_m, duration_s, started_at, ended_at, track_key, trip_id, day_number) VALUES (?, ?, 1000, 60, 0, 60, 'k', ?, ?)"
db.execute(ride, ('r1', 'a', 't1', 1)); db.execute(ride, ('r2', 'a', 't1', 2))
print('OK dos etapas en el mismo viaje')
for args, label in [(('r3', 'b', 't1', 1), 'etapa de otro usuario en mi viaje'), (('r4', 'a', 't1', 0), 'día 0')]:
    try: db.execute(ride, args); raise SystemExit('FALLO: ' + label)
    except sqlite3.IntegrityError as e: print('OK rejected:', label, '->', e)
stop = "INSERT INTO ride_stops (id, ride_id, kind, lat, lng, started_at, ended_at) VALUES (?, 'r1', ?, 43.1, -4.6, 10, ?)"
db.execute(stop, ('s1', 'food', 40)); db.execute(stop, ('s2', 'fuel', None))
for args, label in [(('s3', 'sleep', None), 'tipo de parada no válido'), (('s4', 'rest', 5), 'parada que acaba antes de empezar')]:
    try: db.execute(stop, args); raise SystemExit('FALLO: ' + label)
    except sqlite3.IntegrityError as e: print('OK rejected:', label, '->', e)
db.execute("DELETE FROM rides WHERE id = 'r1'")
assert db.execute("SELECT count(*) FROM ride_stops").fetchone()[0] == 0
print('OK borrar la etapa borra sus paradas')
db.execute("DELETE FROM trips WHERE id = 't1'")
assert db.execute("SELECT trip_id FROM rides WHERE id = 'r2'").fetchone()[0] is None
print('OK borrar el viaje deja la etapa como recorrido suelto')
print('ALL 0011 TESTS PASSED')
