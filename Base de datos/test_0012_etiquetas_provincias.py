# Prueba de la migración 0012: etiquetas de ruta y provincia del usuario.
import sqlite3, os
d = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'migrations') + os.sep
db = sqlite3.connect(':memory:')
db.execute('PRAGMA foreign_keys = ON')
for f in sorted(x for x in os.listdir(d) if x.endswith('.sql') and x[:4] <= '0012'):
    db.executescript(open(d + f).read())
assert db.execute('SELECT count(*) FROM provinces').fetchone()[0] == 52
assert db.execute('SELECT name FROM provinces WHERE id = 39').fetchone()[0] == 'Cantabria'
print('OK 52 provincias (39 = Cantabria)')
ins = "INSERT INTO users (id, firebase_uid, username, display_name, birth_date, province_id) VALUES (?, ?, ?, ?, '1990-01-01', ?)"
db.execute(ins, ('a', 'fa', 'user_a', 'A', 39))
def fails(sql, args, label):
    try: db.execute(sql, args); raise SystemExit('FALLO: ' + label)
    except sqlite3.IntegrityError as e: print('OK rejected:', label, '->', e)
fails(ins, ('b', 'fb', 'user_b', 'B', 53), 'provincia 53 (no existe)')
fails('UPDATE users SET province_id = NULL WHERE id = ?', ('a',), 'quitar la provincia')
db.execute('UPDATE users SET province_id = 28 WHERE id = ?', ('a',)); print('OK cambiar de provincia')
db.execute("INSERT INTO routes (id, user_id, title, origin_lat, origin_lng, destination_lat, destination_lng) VALUES ('r1', 'a', 'Puertos', 43, -4, 43.1, -4.1)")
for t in ('curves', 'mountain_pass', 'offroad'): db.execute('INSERT INTO route_tags VALUES (?, ?)', ('r1', t))
print('OK ruta con las 3 etiquetas')
fails('INSERT INTO route_tags VALUES (?, ?)', ('r1', 'curves'), 'etiqueta repetida')
fails('INSERT INTO route_tags VALUES (?, ?)', ('r1', 'beach'), 'etiqueta que no existe')
db.execute("DELETE FROM routes WHERE id = 'r1'")
assert db.execute('SELECT count(*) FROM route_tags').fetchone()[0] == 0
print('OK al borrar la ruta se borran sus etiquetas')
print('TODO OK')
