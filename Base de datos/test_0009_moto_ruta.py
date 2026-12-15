# Prueba de la migración 0009: la moto de una ruta tiene que ser del garaje del mismo usuario.
import sqlite3
d = 'migrations/'
db = sqlite3.connect(':memory:')
db.execute('PRAGMA foreign_keys = ON')
for f in ['0001_entrega1.sql', '0002_entrega2.sql', '0003_entrega3.sql', '0004_municipio_quedadas.sql',
          '0005_valoracion_rutas.sql', '0006_un_club_por_usuario.sql', '0007_chat_club.sql',
          '0008_mas_logros.sql', '0009_moto_de_la_ruta.sql']:
    db.executescript(open(d + f).read())
for u in ('a', 'b'):
    db.execute("INSERT INTO users (id, firebase_uid, username, display_name, birth_date) VALUES (?, ?, ?, ?, '1990-01-01')", (u, 'fb' + u, 'user_' + u, u))
db.execute("INSERT INTO motorcycles (id, user_id, brand, model, is_main) VALUES ('ma', 'a', 'Yamaha', 'MT-07', 1)")
db.execute("INSERT INTO motorcycles (id, user_id, brand, model) VALUES ('mb', 'b', 'Honda', 'CB500X')")
ride = "INSERT INTO rides (id, user_id, motorcycle_id, distance_m, duration_s, started_at, ended_at, track_key) VALUES (?, 'a', ?, 1000, 60, 0, 60, 'k')"
db.execute(ride, ('r1', 'ma'))
print('OK ruta con moto propia')
db.execute(ride, ('r2', None))
print('OK ruta sin moto')
try:
    db.execute(ride, ('r3', 'mb')); raise SystemExit('FALLO: aceptó moto de otro usuario')
except sqlite3.IntegrityError as e:
    print('OK rejected: moto de otro al grabar ->', e)
try:
    db.execute("UPDATE rides SET motorcycle_id = 'mb' WHERE id = 'r1'"); raise SystemExit('FALLO: aceptó cambiar a moto de otro')
except sqlite3.IntegrityError as e:
    print('OK rejected: cambiar a moto de otro ->', e)
db.execute("DELETE FROM motorcycles WHERE id = 'ma'")
assert db.execute("SELECT motorcycle_id FROM rides WHERE id = 'r1'").fetchone()[0] is None
print('OK borrar la moto deja la ruta sin moto')
print('ALL 0009 TESTS PASSED')
